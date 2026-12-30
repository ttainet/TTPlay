import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'media_probe.dart';

class AudioTagInfo {
  const AudioTagInfo({
    this.title,
    this.artist,
    this.albumArtist,
    this.album,
    this.trackNumber,
    this.discNumber,
    this.year,
    this.genre,
    this.durationMs,
    this.bitrateKbps,
    this.sampleRate,
    this.channels,
    this.bitsPerSample,
    this.codec,
    this.lyrics,
    this.isrc,
    this.mbid,
    this.albumMbid,
    this.coverBytes,
    this.coverMime,
  });

  final String? title;
  final String? artist;
  final String? albumArtist;
  final String? album;
  final int? trackNumber;
  final int? discNumber;
  final String? year;
  final String? genre;
  final int? durationMs;
  final int? bitrateKbps;
  final int? sampleRate;
  final int? channels;
  final int? bitsPerSample;
  final String? codec;
  final String? lyrics;
  final String? isrc;
  final String? mbid;
  final String? albumMbid;
  final Uint8List? coverBytes;
  final String? coverMime;

  bool get hasCoreTags =>
      (title != null && title!.isNotEmpty) ||
      (artist != null && artist!.isNotEmpty) ||
      (album != null && album!.isNotEmpty);

  int? get parsedYear {
    final raw = year?.trim();
    if (raw == null || raw.isEmpty) return null;
    final m = RegExp(r'(19\d{2}|20\d{2})').firstMatch(raw);
    return m == null ? null : int.tryParse(m.group(1)!);
  }
}

/// Pure-Dart range-based audio metadata & embedded artwork probe.
/// Reads only headers/tag boxes (and tail 128B/8KB when supported) via
/// [ProbeRangeReader], so cloud/WebDAV/SMB files never need full downloads.
abstract final class AudioTagProbe {
  static const int _maxTagBudget = 8 * 1024 * 1024;
  static const int _maxCoverBytes = 4 * 1024 * 1024;

  static Future<AudioTagInfo?> probe(
    ProbeRangeReader read,
    int? fileSize,
    String fileName, {
    bool extractCover = true,
  }) async {
    final ext = _extensionOf(fileName);
    final head = await _safeRead(read, 0, 64);
    if (head.isEmpty) return null;

    if (_matchesAscii(head, 0, 'fLaC')) {
      return _probeFlac(read, fileSize, extractCover: extractCover);
    }
    if (_matchesAscii(head, 0, 'ID3') || ext == 'mp3') {
      return _probeMp3(read, fileSize, head, extractCover: extractCover);
    }
    if (head.length >= 12 && _matchesAscii(head, 4, 'ftyp') || const {'m4a', 'mp4', 'aac', 'm4b'}.contains(ext)) {
      return _probeMp4(read, fileSize, extractCover: extractCover, fallbackExt: ext);
    }
    if (_matchesAscii(head, 0, 'OggS') || ext == 'ogg' || ext == 'opus') {
      return _probeOgg(read, fileSize, head, ext);
    }
    if (_matchesAscii(head, 0, 'RIFF') && head.length >= 12 && _matchesAscii(head, 8, 'WAVE')) {
      return _probeWav(read, fileSize, head);
    }
    if (_matchesAscii(head, 0, 'DSD ')) {
      return _probeDsf(read, fileSize, head, extractCover: extractCover);
    }
    if (_matchesAscii(head, 0, 'MAC ')) {
      return const AudioTagInfo(codec: 'ape');
    }
    return ext.isEmpty ? null : AudioTagInfo(codec: ext);
  }

  static Future<Uint8List> _safeRead(ProbeRangeReader read, int start, int length) async {
    try {
      if (length <= 0) return Uint8List(0);
      return await read(start, length);
    } catch (_) {
      return Uint8List(0);
    }
  }

  static String _extensionOf(String name) {
    final dot = name.lastIndexOf('.');
    if (dot < 0 || dot == name.length - 1) return '';
    return name.substring(dot + 1).toLowerCase();
  }

  static bool _matchesAscii(Uint8List bytes, int offset, String ascii) {
    if (offset < 0 || offset + ascii.length > bytes.length) return false;
    for (var i = 0; i < ascii.length; i++) {
      if (bytes[offset + i] != ascii.codeUnitAt(i)) return false;
    }
    return true;
  }

  // ─── FLAC ─────────────────────────────────────────────────────────────

  static Future<AudioTagInfo?> _probeFlac(
    ProbeRangeReader read,
    int? fileSize, {
    required bool extractCover,
  }) async {
    var offset = 4;
    int? sampleRate;
    int? channels;
    int? bps;
    int? totalSamples;
    final comments = <String, List<String>>{};
    Uint8List? coverBytes;
    String? coverMime;
    var coverPriority = -1;

    while (offset < _maxTagBudget) {
      final header = await _safeRead(read, offset, 4);
      if (header.length < 4) break;
      final isLast = (header[0] & 0x80) != 0;
      final blockType = header[0] & 0x7F;
      final length = (header[1] << 16) | (header[2] << 8) | header[3];
      offset += 4;
      if (length < 0 || offset + length > _maxTagBudget) break;

      if (blockType == 0 && length >= 34) {
        final data = await _safeRead(read, offset, length);
        if (data.length >= 34) {
          sampleRate = (data[10] << 12) | (data[11] << 4) | (data[12] >> 4);
          channels = ((data[12] >> 1) & 0x07) + 1;
          bps = (((data[12] & 0x01) << 4) | (data[13] >> 4)) + 1;
          totalSamples = ((data[13] & 0x0F) << 32) |
              (data[14] << 24) |
              (data[15] << 16) |
              (data[16] << 8) |
              data[17];
        }
      } else if (blockType == 4 && length > 8) {
        final data = await _safeRead(read, offset, length);
        _parseVorbisComments(data, 0, comments);
      } else if (blockType == 6 && extractCover && length <= _maxCoverBytes) {
        final data = await _safeRead(read, offset, length);
        final pic = _parseFlacPicture(data);
        if (pic != null && (coverPriority < 0 || pic.picType == 3 && coverPriority != 3)) {
          coverBytes = pic.bytes;
          coverMime = pic.mime;
          coverPriority = pic.picType;
        }
      }

      offset += length;
      if (isLast) break;
    }

    int? durationMs;
    if (sampleRate != null && sampleRate > 0 && totalSamples != null && totalSamples > 0) {
      durationMs = ((totalSamples * 1000) / sampleRate).round();
    }
    int? bitrateKbps;
    if (fileSize != null && durationMs != null && durationMs > 0) {
      bitrateKbps = (((fileSize - offset).clamp(0, fileSize) * 8) / durationMs).round();
    }

    return _buildFromVorbisMap(
      comments,
      durationMs: durationMs,
      bitrateKbps: bitrateKbps,
      sampleRate: sampleRate,
      channels: channels,
      bitsPerSample: bps,
      codec: 'flac',
      coverBytes: coverBytes,
      coverMime: coverMime,
    );
  }

  static void _parseVorbisComments(Uint8List data, int start, Map<String, List<String>> out) {
    if (start + 8 > data.length) return;
    final bd = ByteData.sublistView(data);
    var pos = start;
    final vendorLen = bd.getUint32(pos, Endian.little);
    pos += 4;
    if (pos + vendorLen + 4 > data.length) return;
    pos += vendorLen;
    final count = bd.getUint32(pos, Endian.little);
    pos += 4;
    for (var i = 0; i < count && pos + 4 <= data.length; i++) {
      final itemLen = bd.getUint32(pos, Endian.little);
      pos += 4;
      if (itemLen < 0 || pos + itemLen > data.length) break;
      final entry = utf8.decode(data.sublist(pos, pos + itemLen), allowMalformed: true);
      pos += itemLen;
      final eq = entry.indexOf('=');
      if (eq > 0) {
        final k = entry.substring(0, eq).trim().toUpperCase();
        final v = entry.substring(eq + 1).trim();
        if (v.isNotEmpty) {
          (out[k] ??= <String>[]).add(v);
        }
      }
    }
  }

  static ({int picType, String mime, Uint8List bytes})? _parseFlacPicture(Uint8List data) {
    if (data.length < 32) return null;
    final bd = ByteData.sublistView(data);
    var pos = 0;
    final picType = bd.getUint32(pos, Endian.big);
    pos += 4;
    final mimeLen = bd.getUint32(pos, Endian.big);
    pos += 4;
    if (pos + mimeLen + 4 > data.length) return null;
    final mime = ascii.decode(data.sublist(pos, pos + mimeLen), allowInvalid: true).trim();
    pos += mimeLen;
    final descLen = bd.getUint32(pos, Endian.big);
    pos += 4;
    if (pos + descLen + 20 > data.length) return null;
    pos += descLen + 16; // skip width, height, depth, indexed colors
    final imgLen = bd.getUint32(pos, Endian.big);
    pos += 4;
    if (imgLen <= 0 || pos + imgLen > data.length) return null;
    return (picType: picType, mime: mime, bytes: data.sublist(pos, pos + imgLen));
  }

  static AudioTagInfo _buildFromVorbisMap(
    Map<String, List<String>> m, {
    int? durationMs,
    int? bitrateKbps,
    int? sampleRate,
    int? channels,
    int? bitsPerSample,
    String? codec,
    Uint8List? coverBytes,
    String? coverMime,
  }) {
    String? first(List<String> keys) {
      for (final k in keys) {
        final list = m[k];
        if (list != null && list.isNotEmpty) return list.first;
      }
      return null;
    }

    return AudioTagInfo(
      title: first(['TITLE']),
      artist: first(['ARTIST']),
      albumArtist: first(['ALBUMARTIST', 'ALBUM ARTIST', 'ENSEMBLE']),
      album: first(['ALBUM']),
      trackNumber: _parseSlashInt(first(['TRACKNUMBER', 'TRACK'])),
      discNumber: _parseSlashInt(first(['DISCNUMBER', 'DISC', 'TPOS'])),
      year: first(['DATE', 'YEAR', 'ORIGINALDATE']),
      genre: first(['GENRE']),
      lyrics: first(['LYRICS', 'UNSYNCEDLYRICS']),
      isrc: first(['ISRC']),
      mbid: first(['MUSICBRAINZ_TRACKID', 'MUSICBRAINZ_RELEASETRACKID']),
      albumMbid: first(['MUSICBRAINZ_ALBUMID']),
      durationMs: durationMs,
      bitrateKbps: bitrateKbps,
      sampleRate: sampleRate,
      channels: channels,
      bitsPerSample: bitsPerSample,
      codec: codec,
      coverBytes: coverBytes,
      coverMime: coverMime,
    );
  }

  // ─── MP3 / ID3v2 + ID3v1 + MPEG Frame ─────────────────────────────────

  static Future<AudioTagInfo?> _probeMp3(
    ProbeRangeReader read,
    int? fileSize,
    Uint8List head, {
    required bool extractCover,
  }) async {
    String? title;
    String? artist;
    String? albumArtist;
    String? album;
    int? trackNumber;
    int? discNumber;
    String? year;
    String? genre;
    String? lyrics;
    String? isrc;
    String? mbid;
    String? albumMbid;
    Uint8List? coverBytes;
    String? coverMime;
    var coverPriority = -1;

    var audioStart = 0;
    if (head.length >= 10 && _matchesAscii(head, 0, 'ID3')) {
      final major = head[3];
      final flags = head[5];
      final tagSize = _synchsafeInt(head, 6);
      audioStart = 10 + tagSize;
      if ((flags & 0x10) != 0) audioStart += 10; // footer

      final readLen = math.min(tagSize, _maxTagBudget);
      if (readLen > 0) {
        final body = await _safeRead(read, 10, readLen);
        var pos = 0;
        if ((flags & 0x40) != 0 && body.length >= 4) {
          // Extended header
          final extSize = major >= 4 ? _synchsafeInt(body, 0) : _uint32Be(body, 0);
          pos += major >= 4 ? extSize : (extSize + 4);
        }

        while (pos < body.length) {
          if (major == 2) {
            if (pos + 6 > body.length) break;
            if (body[pos] == 0) break;
            final id2 = latin1.decode(body.sublist(pos, pos + 3));
            final fSize = (body[pos + 3] << 16) | (body[pos + 4] << 8) | body[pos + 5];
            pos += 6;
            if (fSize <= 0 || pos + fSize > body.length) break;
            final payload = body.sublist(pos, pos + fSize);
            pos += fSize;
            final mappedId = _id3v22Map[id2];
            if (mappedId != null) {
              _handleId3Frame(
                mappedId,
                payload,
                extractCover: extractCover,
                onTitle: (v) => title ??= v,
                onArtist: (v) => artist ??= v,
                onAlbumArtist: (v) => albumArtist ??= v,
                onAlbum: (v) => album ??= v,
                onTrack: (v) => trackNumber ??= v,
                onDisc: (v) => discNumber ??= v,
                onYear: (v) => year ??= v,
                onGenre: (v) => genre ??= v,
                onLyrics: (v) => lyrics ??= v,
                onIsrc: (v) => isrc ??= v,
                onMbid: (v) => mbid ??= v,
                onAlbumMbid: (v) => albumMbid ??= v,
                onCover: (type, mime, bytes) {
                  if (coverPriority < 0 || (type == 3 && coverPriority != 3)) {
                    coverPriority = type;
                    coverMime = mime;
                    coverBytes = bytes;
                  }
                },
              );
            }
          } else {
            if (pos + 10 > body.length) break;
            if (body[pos] == 0) break;
            final frameId = latin1.decode(body.sublist(pos, pos + 4));
            final fSize = major >= 4 ? _synchsafeInt(body, pos + 4) : _uint32Be(body, pos + 4);
            final frameFlags = (body[pos + 8] << 8) | body[pos + 9];
            pos += 10;
            if (fSize <= 0 || pos + fSize > body.length) break;
            final payload = (frameFlags & 0x0080) != 0
                ? Uint8List(0) // encrypted/compressed frame skipped
                : body.sublist(pos, pos + fSize);
            pos += fSize;
            if (payload.isEmpty) continue;
            _handleId3Frame(
              frameId,
              payload,
              extractCover: extractCover,
              onTitle: (v) => title ??= v,
              onArtist: (v) => artist ??= v,
              onAlbumArtist: (v) => albumArtist ??= v,
              onAlbum: (v) => album ??= v,
              onTrack: (v) => trackNumber ??= v,
              onDisc: (v) => discNumber ??= v,
              onYear: (v) => year ??= v,
              onGenre: (v) => genre ??= v,
              onLyrics: (v) => lyrics ??= v,
              onIsrc: (v) => isrc ??= v,
              onMbid: (v) => mbid ??= v,
              onAlbumMbid: (v) => albumMbid ??= v,
              onCover: (type, mime, bytes) {
                if (coverPriority < 0 || (type == 3 && coverPriority != 3)) {
                  coverPriority = type;
                  coverMime = mime;
                  coverBytes = bytes;
                }
              },
            );
          }
        }
      }
    }

    // ID3v1 fallback at tail 128B if still missing core metadata
    var tailTagSize = 0;
    if (fileSize != null && fileSize >= 128 && (title == null || artist == null || album == null)) {
      final tail = await _safeRead(read, fileSize - 128, 128);
      if (tail.length == 128 && _matchesAscii(tail, 0, 'TAG')) {
        tailTagSize = 128;
        title ??= _decodeTagText(tail.sublist(3, 33));
        artist ??= _decodeTagText(tail.sublist(33, 63));
        album ??= _decodeTagText(tail.sublist(63, 93));
        year ??= _decodeTagText(tail.sublist(93, 97));
        if (tail[125] == 0 && tail[126] > 0) {
          trackNumber ??= tail[126];
        }
      }
    }

    // Parse first MPEG frame + Xing/VBRI for duration & sample rate
    final mpegProbe = await _safeRead(read, audioStart, 4096);
    final mpegInfo = _parseMp3Duration(mpegProbe, fileSize, audioStart, tailTagSize);

    return AudioTagInfo(
      title: title,
      artist: artist,
      albumArtist: albumArtist,
      album: album,
      trackNumber: trackNumber,
      discNumber: discNumber,
      year: year,
      genre: genre,
      lyrics: lyrics,
      isrc: isrc,
      mbid: mbid,
      albumMbid: albumMbid,
      durationMs: mpegInfo.durationMs,
      bitrateKbps: mpegInfo.bitrateKbps,
      sampleRate: mpegInfo.sampleRate,
      channels: mpegInfo.channels,
      codec: 'mp3',
      coverBytes: coverBytes,
      coverMime: coverMime,
    );
  }

  static const _id3v22Map = {
    'TT2': 'TIT2',
    'TP1': 'TPE1',
    'TP2': 'TPE2',
    'TAL': 'TALB',
    'TRK': 'TRCK',
    'TPA': 'TPOS',
    'TYE': 'TYER',
    'TCO': 'TCON',
    'ULT': 'USLT',
    'PIC': 'APIC',
  };

  static void _handleId3Frame(
    String id,
    Uint8List payload, {
    required bool extractCover,
    required void Function(String) onTitle,
    required void Function(String) onArtist,
    required void Function(String) onAlbumArtist,
    required void Function(String) onAlbum,
    required void Function(int) onTrack,
    required void Function(int) onDisc,
    required void Function(String) onYear,
    required void Function(String) onGenre,
    required void Function(String) onLyrics,
    required void Function(String) onIsrc,
    required void Function(String) onMbid,
    required void Function(String) onAlbumMbid,
    required void Function(int picType, String mime, Uint8List bytes) onCover,
  }) {
    switch (id) {
      case 'TIT2':
        final v = _decodeId3TextFrame(payload);
        if (v != null) onTitle(v);
      case 'TPE1':
        final v = _decodeId3TextFrame(payload);
        if (v != null) onArtist(v);
      case 'TPE2':
        final v = _decodeId3TextFrame(payload);
        if (v != null) onAlbumArtist(v);
      case 'TALB':
        final v = _decodeId3TextFrame(payload);
        if (v != null) onAlbum(v);
      case 'TRCK':
        final v = _parseSlashInt(_decodeId3TextFrame(payload));
        if (v != null) onTrack(v);
      case 'TPOS':
        final v = _parseSlashInt(_decodeId3TextFrame(payload));
        if (v != null) onDisc(v);
      case 'TDRC':
      case 'TYER':
      case 'TDOR':
        final v = _decodeId3TextFrame(payload);
        if (v != null) onYear(v);
      case 'TCON':
        var v = _decodeId3TextFrame(payload);
        if (v != null) {
          v = v.replaceFirst(RegExp(r'^\(\d+\)'), '').trim();
          if (v.isNotEmpty) onGenre(v);
        }
      case 'TSRC':
        final v = _decodeId3TextFrame(payload);
        if (v != null) onIsrc(v);
      case 'USLT':
        if (payload.length > 4) {
          final enc = payload[0];
          final split = _splitNullTerminated(payload, 4, enc);
          final text = _decodeId3String(enc, payload.sublist(split.nextPos));
          if (text != null && text.isNotEmpty) onLyrics(text);
        }
      case 'TXXX':
        if (payload.length > 1) {
          final enc = payload[0];
          final split = _splitNullTerminated(payload, 1, enc);
          final desc = split.text?.trim().toLowerCase() ?? '';
          final val = _decodeId3String(enc, payload.sublist(split.nextPos));
          if (val != null && val.isNotEmpty) {
            if (desc == 'album artist' || desc == 'albumartist') {
              onAlbumArtist(val);
            } else if (desc == 'isrc') {
              onIsrc(val);
            } else if (desc == 'musicbrainz album id') {
              onAlbumMbid(val);
            } else if (desc == 'musicbrainz track id' || desc == 'musicbrainz release track id') {
              onMbid(val);
            }
          }
        }
      case 'APIC':
        if (extractCover && payload.length > 4 && payload.length <= _maxCoverBytes) {
          final enc = payload[0];
          var pos = 1;
          final mimeEnd = payload.indexOf(0, pos);
          if (mimeEnd < 0 || mimeEnd >= payload.length - 2) return;
          final mime = ascii.decode(payload.sublist(pos, mimeEnd), allowInvalid: true).trim();
          pos = mimeEnd + 1;
          if (pos >= payload.length) return;
          final picType = payload[pos];
          pos += 1;
          final desc = _splitNullTerminated(payload, pos, enc);
          if (desc.nextPos < payload.length) {
            onCover(picType, mime.isEmpty ? 'image/jpeg' : mime, payload.sublist(desc.nextPos));
          }
        }
    }
  }

  static String? _decodeId3TextFrame(Uint8List payload) {
    if (payload.isEmpty) return null;
    if (payload.length == 1) return null;
    return _decodeId3String(payload[0], payload.sublist(1));
  }

  static String? _decodeId3String(int enc, Uint8List bytes) {
    // Strip trailing null bytes
    var end = bytes.length;
    if (enc == 1 || enc == 2) {
      while (end >= 2 && bytes[end - 1] == 0 && bytes[end - 2] == 0) {
        end -= 2;
      }
    } else {
      while (end > 0 && bytes[end - 1] == 0) {
        end--;
      }
    }
    if (end <= 0) return null;
    final slice = bytes.sublist(0, end);
    String raw;
    switch (enc) {
      case 0:
        raw = _decodeTagText(slice) ?? '';
      case 1:
        raw = _decodeUtf16WithBom(slice);
      case 2:
        raw = _decodeUtf16(slice, littleEndian: false);
      case 3:
      default:
        raw = utf8.decode(slice, allowMalformed: true);
    }
    final cleaned = raw.replaceAll('\u0000', '').trim();
    return cleaned.isEmpty ? null : cleaned;
  }

  static String? _decodeTagText(Uint8List bytes) {
    var end = bytes.length;
    while (end > 0 && bytes[end - 1] == 0) {
      end--;
    }
    if (end <= 0) return null;
    final sub = bytes.sublist(0, end);
    try {
      final s = utf8.decode(sub, allowMalformed: false).trim();
      return s.isEmpty ? null : s;
    } on FormatException {
      final s = latin1.decode(sub).trim();
      return s.isEmpty ? null : s;
    }
  }

  static String _decodeUtf16WithBom(Uint8List bytes) {
    if (bytes.length < 2) return '';
    if (bytes[0] == 0xFF && bytes[1] == 0xFE) {
      return _decodeUtf16(bytes.sublist(2), littleEndian: true);
    }
    if (bytes[0] == 0xFE && bytes[1] == 0xFF) {
      return _decodeUtf16(bytes.sublist(2), littleEndian: false);
    }
    return _decodeUtf16(bytes, littleEndian: true);
  }

  static String _decodeUtf16(Uint8List bytes, {required bool littleEndian}) {
    final len = bytes.length & ~1;
    final units = <int>[];
    for (var i = 0; i < len; i += 2) {
      final u = littleEndian ? (bytes[i] | (bytes[i + 1] << 8)) : ((bytes[i] << 8) | bytes[i + 1]);
      if (u == 0) break;
      units.add(u);
    }
    return String.fromCharCodes(units);
  }

  static ({String? text, int nextPos}) _splitNullTerminated(Uint8List bytes, int start, int enc) {
    if (start >= bytes.length) return (text: null, nextPos: bytes.length);
    if (enc == 1 || enc == 2) {
      for (var i = start; i + 1 < bytes.length; i += 2) {
        if (bytes[i] == 0 && bytes[i + 1] == 0) {
          return (text: _decodeId3String(enc, bytes.sublist(start, i)), nextPos: i + 2);
        }
      }
      return (text: null, nextPos: bytes.length);
    }
    final idx = bytes.indexOf(0, start);
    if (idx < 0) return (text: null, nextPos: bytes.length);
    return (text: _decodeId3String(enc, bytes.sublist(start, idx)), nextPos: idx + 1);
  }

  static ({int? durationMs, int? bitrateKbps, int? sampleRate, int? channels}) _parseMp3Duration(
    Uint8List buf,
    int? fileSize,
    int audioStart,
    int tailTagSize,
  ) {
    const bitratesMpeg1L3 = [0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320, 0];
    const bitratesMpeg2L3 = [0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160, 0];
    const sampleRatesMpeg1 = [44100, 48000, 32000, 0];
    const sampleRatesMpeg2 = [22050, 24000, 16000, 0];
    const sampleRatesMpeg25 = [11025, 12000, 8000, 0];

    for (var i = 0; i + 4 <= buf.length; i++) {
      if (buf[i] != 0xFF || (buf[i + 1] & 0xE0) != 0xE0) continue;
      final versionBits = (buf[i + 1] >> 3) & 0x03;
      final layerBits = (buf[i + 1] >> 1) & 0x03;
      final brIndex = (buf[i + 2] >> 4) & 0x0F;
      final srIndex = (buf[i + 2] >> 2) & 0x03;
      final channelMode = (buf[i + 3] >> 6) & 0x03;

      if (versionBits == 1 || layerBits == 0 || brIndex == 0 || brIndex == 15 || srIndex == 3) {
        continue;
      }

      final isMpeg1 = versionBits == 3;
      final sampleRate = switch (versionBits) {
        3 => sampleRatesMpeg1[srIndex],
        2 => sampleRatesMpeg2[srIndex],
        _ => sampleRatesMpeg25[srIndex],
      };
      if (sampleRate == 0) continue;
      final bitrateKbps = (isMpeg1 && layerBits == 1) ? bitratesMpeg1L3[brIndex] : bitratesMpeg2L3[brIndex];
      final channels = channelMode == 3 ? 1 : 2;
      final samplesPerFrame = isMpeg1 ? 1152 : 576;

      // Check Xing / Info header
      final sideInfoSize = isMpeg1 ? (channels == 1 ? 17 : 32) : (channels == 1 ? 9 : 17);
      final xingOffset = i + 4 + sideInfoSize;
      if (xingOffset + 12 <= buf.length &&
          (_matchesAscii(buf, xingOffset, 'Xing') || _matchesAscii(buf, xingOffset, 'Info'))) {
        final xFlags = _uint32Be(buf, xingOffset + 4);
        if ((xFlags & 0x01) != 0 && xingOffset + 12 <= buf.length) {
          final frames = _uint32Be(buf, xingOffset + 8);
          if (frames > 0) {
            final durMs = ((frames * samplesPerFrame * 1000) / sampleRate).round();
            final avgBr = fileSize != null && durMs > 0
                ? (((fileSize - audioStart - tailTagSize).clamp(0, fileSize) * 8) / durMs).round()
                : bitrateKbps;
            return (durationMs: durMs, bitrateKbps: avgBr, sampleRate: sampleRate, channels: channels);
          }
        }
      }

      // Check VBRI header
      final vbriOffset = i + 36;
      if (vbriOffset + 18 <= buf.length && _matchesAscii(buf, vbriOffset, 'VBRI')) {
        final frames = _uint32Be(buf, vbriOffset + 14);
        if (frames > 0) {
          final durMs = ((frames * samplesPerFrame * 1000) / sampleRate).round();
          return (durationMs: durMs, bitrateKbps: bitrateKbps, sampleRate: sampleRate, channels: channels);
        }
      }

      // Fallback CBR estimate
      int? durMs;
      if (fileSize != null && bitrateKbps > 0) {
        final audioBytes = (fileSize - audioStart - tailTagSize).clamp(0, fileSize);
        durMs = ((audioBytes * 8) / bitrateKbps).round();
      }
      return (durationMs: durMs, bitrateKbps: bitrateKbps, sampleRate: sampleRate, channels: channels);
    }
    return (durationMs: null, bitrateKbps: null, sampleRate: null, channels: null);
  }

  // ─── M4A / MP4 ────────────────────────────────────────────────────────

  static Future<AudioTagInfo?> _probeMp4(
    ProbeRangeReader read,
    int? fileSize, {
    required bool extractCover,
    required String fallbackExt,
  }) async {
    var offset = 0;
    Uint8List? moovBytes;
    final limit = fileSize ?? 64 * 1024 * 1024;
    for (var boxes = 0; boxes < 64 && offset + 8 <= limit; boxes++) {
      final hdr = await _safeRead(read, offset, 16);
      if (hdr.length < 8) break;
      var boxSize = _uint32Be(hdr, 0);
      final boxType = latin1.decode(hdr.sublist(4, 8));
      var headerLen = 8;
      if (boxSize == 1 && hdr.length >= 16) {
        boxSize = _uint64Be(hdr, 8);
        headerLen = 16;
      } else if (boxSize == 0) {
        if (fileSize != null) boxSize = fileSize - offset;
      }
      if (boxSize < headerLen) break;
      if (boxType == 'moov') {
        final payloadLen = math.min(boxSize - headerLen, _maxTagBudget);
        moovBytes = await _safeRead(read, offset + headerLen, payloadLen);
        break;
      }
      offset += boxSize;
    }

    if (moovBytes == null) {
      return AudioTagInfo(codec: fallbackExt == 'alac' ? 'alac' : 'aac');
    }

    int? durationMs;
    int? sampleRate;
    int? channels;
    String? title;
    String? artist;
    String? albumArtist;
    String? album;
    int? trackNumber;
    int? discNumber;
    String? year;
    String? genre;
    String? lyrics;
    Uint8List? coverBytes;
    String? coverMime;
    var codec = fallbackExt == 'm4a' ? 'aac' : fallbackExt;

    void walkMoov(Uint8List buf, int start, int end, String path) {
      var pos = start;
      while (pos + 8 <= end) {
        final size = _uint32Be(buf, pos);
        if (size < 8 || pos + size > end) break;
        final type = latin1.decode(buf.sublist(pos + 4, pos + 8));
        final payloadStart = pos + 8;
        final payloadEnd = pos + size;

        if (type == 'mvhd' && payloadStart + 20 <= payloadEnd) {
          final version = buf[payloadStart];
          if (version == 0 && payloadStart + 20 <= payloadEnd) {
            final timescale = _uint32Be(buf, payloadStart + 12);
            final dur = _uint32Be(buf, payloadStart + 16);
            if (timescale > 0) durationMs = ((dur * 1000) / timescale).round();
          } else if (version == 1 && payloadStart + 32 <= payloadEnd) {
            final timescale = _uint32Be(buf, payloadStart + 20);
            final dur = _uint64Be(buf, payloadStart + 24);
            if (timescale > 0) durationMs = ((dur * 1000) / timescale).round();
          }
        } else if (type == 'alac') {
          codec = 'alac';
        } else if (type == 'mp4a' && payloadStart + 28 <= payloadEnd) {
          channels ??= (buf[payloadStart + 16] << 8) | buf[payloadStart + 17];
          final sr = (buf[payloadStart + 24] << 8) | buf[payloadStart + 25];
          if (sr > 0) sampleRate ??= sr;
        } else if (type == 'ilst') {
          _parseIlst(
            buf,
            payloadStart,
            payloadEnd,
            extractCover: extractCover,
            onTag: (atom, dataType, payload) {
              switch (atom) {
                case '\u00A9nam':
                  title ??= _mp4Text(payload);
                case '\u00A9ART':
                  artist ??= _mp4Text(payload);
                case 'aART':
                  albumArtist ??= _mp4Text(payload);
                case '\u00A9alb':
                  album ??= _mp4Text(payload);
                case '\u00A9day':
                  year ??= _mp4Text(payload);
                case '\u00A9gen':
                  genre ??= _mp4Text(payload);
                case '\u00A9lyr':
                  lyrics ??= _mp4Text(payload);
                case 'trkn':
                  if (payload.length >= 4) trackNumber ??= (payload[2] << 8) | payload[3];
                case 'disk':
                  if (payload.length >= 4) discNumber ??= (payload[2] << 8) | payload[3];
                case 'covr':
                  if (extractCover && coverBytes == null && payload.length <= _maxCoverBytes) {
                    coverBytes = payload;
                    coverMime = dataType == 14 ? 'image/png' : 'image/jpeg';
                  }
              }
            },
          );
        } else if (type == 'udta' || type == 'trak' || type == 'mdia' || type == 'minf' || type == 'stbl') {
          walkMoov(buf, payloadStart, payloadEnd, '$path/$type');
        } else if (type == 'meta' && payloadStart + 4 <= payloadEnd) {
          walkMoov(buf, payloadStart + 4, payloadEnd, '$path/meta');
        } else if (type == 'stsd' && payloadStart + 8 <= payloadEnd) {
          walkMoov(buf, payloadStart + 8, payloadEnd, '$path/stsd');
        }

        pos = payloadEnd;
      }
    }

    walkMoov(moovBytes, 0, moovBytes.length, 'moov');

    int? bitrateKbps;
    if (fileSize != null && durationMs != null && durationMs! > 0) {
      bitrateKbps = ((fileSize * 8) / durationMs!).round();
    }

    return AudioTagInfo(
      title: title,
      artist: artist,
      albumArtist: albumArtist,
      album: album,
      trackNumber: trackNumber,
      discNumber: discNumber,
      year: year,
      genre: genre,
      lyrics: lyrics,
      durationMs: durationMs,
      bitrateKbps: bitrateKbps,
      sampleRate: sampleRate,
      channels: channels,
      codec: codec,
      coverBytes: coverBytes,
      coverMime: coverMime,
    );
  }

  static void _parseIlst(
    Uint8List buf,
    int start,
    int end, {
    required bool extractCover,
    required void Function(String atom, int dataType, Uint8List payload) onTag,
  }) {
    var pos = start;
    while (pos + 8 <= end) {
      final size = _uint32Be(buf, pos);
      if (size < 8 || pos + size > end) break;
      final atom = latin1.decode(buf.sublist(pos + 4, pos + 8));
      var dPos = pos + 8;
      final atomEnd = pos + size;
      while (dPos + 16 <= atomEnd) {
        final dSize = _uint32Be(buf, dPos);
        if (dSize < 16 || dPos + dSize > atomEnd) break;
        final dTypeName = latin1.decode(buf.sublist(dPos + 4, dPos + 8));
        if (dTypeName == 'data') {
          final dataType = buf[dPos + 11];
          final payload = buf.sublist(dPos + 16, dPos + dSize);
          onTag(atom, dataType, payload);
        }
        dPos += dSize;
      }
      pos = atomEnd;
    }
  }

  static String? _mp4Text(Uint8List bytes) {
    final s = utf8.decode(bytes, allowMalformed: true).trim();
    return s.isEmpty ? null : s;
  }

  // ─── OGG / OPUS ───────────────────────────────────────────────────────

  static Future<AudioTagInfo?> _probeOgg(
    ProbeRangeReader read,
    int? fileSize,
    Uint8List head,
    String ext,
  ) async {
    final probeBuf = await _safeRead(read, 0, 16384);
    if (probeBuf.length < 32) return AudioTagInfo(codec: ext.isEmpty ? 'ogg' : ext);

    var sampleRate = 48000;
    int? channels;
    var codec = ext == 'opus' ? 'opus' : 'vorbis';
    final comments = <String, List<String>>{};

    // Extract Vorbis or Opus header & comment packets across OggS pages
    final opusHeadIdx = _indexOfAscii(probeBuf, 'OpusHead');
    if (opusHeadIdx >= 0 && opusHeadIdx + 18 <= probeBuf.length) {
      codec = 'opus';
      channels = probeBuf[opusHeadIdx + 9];
      sampleRate = 48000; // Opus granule rate is always 48kHz
    } else {
      final vorbisIdIdx = _indexOfAscii(probeBuf, '\x01vorbis');
      if (vorbisIdIdx >= 0 && vorbisIdIdx + 16 <= probeBuf.length) {
        codec = 'vorbis';
        channels = probeBuf[vorbisIdIdx + 11];
        sampleRate = ByteData.sublistView(probeBuf).getUint32(vorbisIdIdx + 12, Endian.little);
      }
    }

    final opusTagsIdx = _indexOfAscii(probeBuf, 'OpusTags');
    if (opusTagsIdx >= 0) {
      _parseVorbisComments(probeBuf, opusTagsIdx + 8, comments);
    } else {
      final vorbisCommentIdx = _indexOfAscii(probeBuf, '\x03vorbis');
      if (vorbisCommentIdx >= 0) {
        _parseVorbisComments(probeBuf, vorbisCommentIdx + 7, comments);
      }
    }

    int? durationMs;
    if (fileSize != null && fileSize > 64 && sampleRate > 0) {
      final tailStart = math.max(0, fileSize - 16384);
      final tail = await _safeRead(read, tailStart, fileSize - tailStart);
      final lastOgg = _lastIndexOfAscii(tail, 'OggS');
      if (lastOgg >= 0 && lastOgg + 14 <= tail.length) {
        final granule = ByteData.sublistView(tail).getInt64(lastOgg + 6, Endian.little);
        if (granule > 0) {
          durationMs = ((granule * 1000) / sampleRate).round();
        }
      }
    }

    int? bitrateKbps;
    if (fileSize != null && durationMs != null && durationMs > 0) {
      bitrateKbps = ((fileSize * 8) / durationMs).round();
    }

    return _buildFromVorbisMap(
      comments,
      durationMs: durationMs,
      bitrateKbps: bitrateKbps,
      sampleRate: sampleRate,
      channels: channels,
      codec: codec,
    );
  }

  // ─── WAV / DSF ────────────────────────────────────────────────────────

  static Future<AudioTagInfo?> _probeWav(ProbeRangeReader read, int? fileSize, Uint8List head) async {
    final buf = await _safeRead(read, 0, 512);
    if (buf.length < 44) return const AudioTagInfo(codec: 'pcm');
    final bd = ByteData.sublistView(buf);
    var pos = 12;
    int? channels;
    int? sampleRate;
    int? byteRate;
    int? bps;
    int? dataSize;
    while (pos + 8 <= buf.length) {
      final id = latin1.decode(buf.sublist(pos, pos + 4));
      final size = bd.getUint32(pos + 4, Endian.little);
      pos += 8;
      if (id == 'fmt ' && pos + 16 <= buf.length) {
        channels = bd.getUint16(pos + 2, Endian.little);
        sampleRate = bd.getUint32(pos + 4, Endian.little);
        byteRate = bd.getUint32(pos + 8, Endian.little);
        bps = bd.getUint16(pos + 14, Endian.little);
      } else if (id == 'data') {
        dataSize = size;
        break;
      }
      pos += size + (size.isOdd ? 1 : 0);
    }
    int? durationMs;
    if (byteRate != null && byteRate > 0) {
      final bytes = dataSize ?? (fileSize != null ? fileSize - pos : null);
      if (bytes != null && bytes > 0) {
        durationMs = ((bytes * 1000) / byteRate).round();
      }
    }
    return AudioTagInfo(
      durationMs: durationMs,
      bitrateKbps: byteRate == null ? null : (byteRate * 8 / 1000).round(),
      sampleRate: sampleRate,
      channels: channels,
      bitsPerSample: bps,
      codec: 'pcm',
    );
  }

  static Future<AudioTagInfo?> _probeDsf(
    ProbeRangeReader read,
    int? fileSize,
    Uint8List head, {
    required bool extractCover,
  }) async {
    final buf = await _safeRead(read, 0, 128);
    if (buf.length < 80) return const AudioTagInfo(codec: 'dsd');
    final bd = ByteData.sublistView(buf);
    final metadataOffset = bd.getUint64(20, Endian.little);
    final channels = bd.getUint32(52, Endian.little);
    final sampleRate = bd.getUint32(56, Endian.little);
    final bps = bd.getUint32(60, Endian.little);
    final sampleCount = bd.getUint64(64, Endian.little);
    final durationMs = sampleRate > 0 && sampleCount > 0 ? ((sampleCount * 1000) / sampleRate).round() : null;

    if (metadataOffset > 0 && metadataOffset < (fileSize ?? 1 << 50)) {
      final id3Head = await _safeRead(read, metadataOffset, 10);
      if (id3Head.length == 10 && _matchesAscii(id3Head, 0, 'ID3')) {
        final mp3 = await _probeMp3(
          (s, l) => read(metadataOffset + s, l),
          fileSize != null ? fileSize - metadataOffset : null,
          id3Head,
          extractCover: extractCover,
        );
        if (mp3 != null) {
          return AudioTagInfo(
            title: mp3.title,
            artist: mp3.artist,
            albumArtist: mp3.albumArtist,
            album: mp3.album,
            trackNumber: mp3.trackNumber,
            discNumber: mp3.discNumber,
            year: mp3.year,
            genre: mp3.genre,
            lyrics: mp3.lyrics,
            isrc: mp3.isrc,
            mbid: mp3.mbid,
            albumMbid: mp3.albumMbid,
            durationMs: durationMs ?? mp3.durationMs,
            sampleRate: sampleRate,
            channels: channels,
            bitsPerSample: bps,
            codec: 'dsd',
            coverBytes: mp3.coverBytes,
            coverMime: mp3.coverMime,
          );
        }
      }
    }

    return AudioTagInfo(
      durationMs: durationMs,
      sampleRate: sampleRate,
      channels: channels,
      bitsPerSample: bps,
      codec: 'dsd',
    );
  }

  // ─── Helpers ──────────────────────────────────────────────────────────

  static int? _parseSlashInt(String? raw) {
    if (raw == null) return null;
    final clean = raw.trim().split('/').first.trim();
    final v = int.tryParse(clean);
    return v != null && v > 0 ? v : null;
  }

  static int _synchsafeInt(Uint8List b, int o) =>
      ((b[o] & 0x7F) << 21) | ((b[o + 1] & 0x7F) << 14) | ((b[o + 2] & 0x7F) << 7) | (b[o + 3] & 0x7F);

  static int _uint32Be(Uint8List b, int o) => (b[o] << 24) | (b[o + 1] << 16) | (b[o + 2] << 8) | b[o + 3];

  static int _uint64Be(Uint8List b, int o) => (_uint32Be(b, o) << 32) | _uint32Be(b, o + 4);

  static int _indexOfAscii(Uint8List buf, String target) {
    final pat = latin1.encode(target);
    outer:
    for (var i = 0; i <= buf.length - pat.length; i++) {
      for (var j = 0; j < pat.length; j++) {
        if (buf[i + j] != pat[j]) continue outer;
      }
      return i;
    }
    return -1;
  }

  static int _lastIndexOfAscii(Uint8List buf, String target) {
    final pat = latin1.encode(target);
    outer:
    for (var i = buf.length - pat.length; i >= 0; i--) {
      for (var j = 0; j < pat.length; j++) {
        if (buf[i + j] != pat[j]) continue outer;
      }
      return i;
    }
    return -1;
  }
}
