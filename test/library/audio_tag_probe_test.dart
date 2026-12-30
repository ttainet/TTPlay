import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ttplay/library/audio_tag_probe.dart';
import 'package:ttplay/library/media_probe.dart';

ProbeRangeReader _memoryReader(Uint8List data) {
  return (int start, int length) async {
    if (start >= data.length || length <= 0) return Uint8List(0);
    final end = (start + length).clamp(0, data.length);
    return Uint8List.sublistView(data, start, end);
  };
}

void _writeUint32Be(BytesBuilder b, int v) {
  b.add([(v >> 24) & 0xFF, (v >> 16) & 0xFF, (v >> 8) & 0xFF, v & 0xFF]);
}

void _writeUint32Le(BytesBuilder b, int v) {
  b.add([v & 0xFF, (v >> 8) & 0xFF, (v >> 16) & 0xFF, (v >> 24) & 0xFF]);
}

void _writeSynchsafe(BytesBuilder b, int v) {
  b.add([(v >> 21) & 0x7F, (v >> 14) & 0x7F, (v >> 7) & 0x7F, v & 0x7F]);
}

Uint8List _buildFlacBytes() {
  final out = BytesBuilder();
  out.add(ascii.encode('fLaC'));

  // 1. STREAMINFO (block type 0, 34 bytes)
  // sampleRate=44100 (0xAC44), channels=2 (encoded 1), bps=16 (encoded 15), totalSamples=44100*210
  out.add([0x00, 0x00, 0x00, 34]);
  final si = Uint8List(34);
  const sr = 44100;
  const chMinus1 = 1;
  const bpsMinus1 = 15;
  const samples = 44100 * 210; // 210s = 210000ms
  si[10] = (sr >> 12) & 0xFF;
  si[11] = (sr >> 4) & 0xFF;
  si[12] = ((sr & 0x0F) << 4) | ((chMinus1 & 0x07) << 1) | ((bpsMinus1 >> 4) & 0x01);
  si[13] = ((bpsMinus1 & 0x0F) << 4) | ((samples >> 32) & 0x0F);
  si[14] = (samples >> 24) & 0xFF;
  si[15] = (samples >> 16) & 0xFF;
  si[16] = (samples >> 8) & 0xFF;
  si[17] = samples & 0xFF;
  out.add(si);

  // 2. VORBIS_COMMENT (block type 4)
  final comments = BytesBuilder();
  final vendor = utf8.encode('TTPlayTest');
  _writeUint32Le(comments, vendor.length);
  comments.add(vendor);
  final tags = [
    'TITLE=晴天',
    'ARTIST=周杰伦',
    'ALBUMARTIST=周杰伦',
    'ALBUM=叶惠美',
    'TRACKNUMBER=3/11',
    'DISCNUMBER=1/1',
    'DATE=2003-07-31',
    'GENRE=Pop',
    'LYRICS=[00:01.00]故事的小黄花',
    'ISRC=TWK230300103',
  ];
  _writeUint32Le(comments, tags.length);
  for (final tag in tags) {
    final bytes = utf8.encode(tag);
    _writeUint32Le(comments, bytes.length);
    comments.add(bytes);
  }
  final vcBytes = comments.takeBytes();
  out.add([0x04, (vcBytes.length >> 16) & 0xFF, (vcBytes.length >> 8) & 0xFF, vcBytes.length & 0xFF]);
  out.add(vcBytes);

  // 3. PICTURE (block type 6, last block 0x86)
  final pic = BytesBuilder();
  _writeUint32Be(pic, 3); // front cover
  final mime = ascii.encode('image/jpeg');
  _writeUint32Be(pic, mime.length);
  pic.add(mime);
  _writeUint32Be(pic, 0); // desc len
  _writeUint32Be(pic, 600);
  _writeUint32Be(pic, 600);
  _writeUint32Be(pic, 24);
  _writeUint32Be(pic, 0);
  final imgData = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10]);
  _writeUint32Be(pic, imgData.length);
  pic.add(imgData);
  final picBytes = pic.takeBytes();
  out.add([0x86, (picBytes.length >> 16) & 0xFF, (picBytes.length >> 8) & 0xFF, picBytes.length & 0xFF]);
  out.add(picBytes);

  // Padding audio bytes
  out.add(Uint8List(1024));
  return out.takeBytes();
}

Uint8List _buildMp3Bytes() {
  final frames = BytesBuilder();

  void addTextFrame(String id, String value) {
    final encoded = utf8.encode(value);
    frames.add(ascii.encode(id));
    _writeUint32Be(frames, encoded.length + 1); // ID3v2.3 non-synchsafe size
    frames.add([0x00, 0x00]); // flags
    frames.addByte(3); // UTF-8
    frames.add(encoded);
  }

  addTextFrame('TIT2', 'Track One');
  addTextFrame('TPE1', 'Artist A');
  addTextFrame('TPE2', 'Album Artist');
  addTextFrame('TALB', 'Test Album');
  addTextFrame('TRCK', '2/10');
  addTextFrame('TPOS', '1/2');
  addTextFrame('TDRC', '2020');

  // APIC frame
  final apic = BytesBuilder();
  apic.addByte(0); // latin1
  apic.add(ascii.encode('image/png'));
  apic.addByte(0);
  apic.addByte(3); // front cover
  apic.addByte(0); // empty desc
  apic.add([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
  final apicBytes = apic.takeBytes();
  frames.add(ascii.encode('APIC'));
  _writeUint32Be(frames, apicBytes.length);
  frames.add([0x00, 0x00]);
  frames.add(apicBytes);

  final tagBody = frames.takeBytes();
  final out = BytesBuilder();
  out.add(ascii.encode('ID3'));
  out.add([3, 0, 0]); // v2.3
  _writeSynchsafe(out, tagBody.length);
  out.add(tagBody);

  // Valid MPEG-1 Layer III frame (44100Hz, stereo, 128kbps => 1152 samples/frame) + Xing header (1000 frames)
  final mpeg = Uint8List(512);
  mpeg[0] = 0xFF;
  mpeg[1] = 0xFB; // MPEG1 Layer3 no CRC
  mpeg[2] = 0x90; // 128kbps (idx 9), 44100Hz (idx 0)
  mpeg[3] = 0x00; // Stereo
  const xingStart = 4 + 32; // MPEG1 stereo sideInfo = 32
  mpeg.setRange(xingStart, xingStart + 4, ascii.encode('Xing'));
  mpeg[xingStart + 7] = 0x01; // frames flag
  const xingFrames = 1000;
  mpeg[xingStart + 8] = (xingFrames >> 24) & 0xFF;
  mpeg[xingStart + 9] = (xingFrames >> 16) & 0xFF;
  mpeg[xingStart + 10] = (xingFrames >> 8) & 0xFF;
  mpeg[xingStart + 11] = xingFrames & 0xFF;
  out.add(mpeg);

  return out.takeBytes();
}

Uint8List _buildM4aBytes() {
  Uint8List box(String type, List<int> payload) {
    final b = BytesBuilder();
    _writeUint32Be(b, 8 + payload.length);
    b.add(latin1.encode(type));
    b.add(payload);
    return b.takeBytes();
  }

  Uint8List textAtom(String atom, String value) {
    final dataPayload = BytesBuilder();
    dataPayload.add([0, 0, 0, 1]); // UTF-8 dataType=1
    dataPayload.add([0, 0, 0, 0]);
    dataPayload.add(utf8.encode(value));
    return box(atom, box('data', dataPayload.takeBytes()));
  }

  // mvhd v0: timescale=1000, duration=185000 (185s)
  final mvhd = Uint8List(100);
  final bd = ByteData.sublistView(mvhd);
  bd.setUint32(12, 1000, Endian.big);
  bd.setUint32(16, 185000, Endian.big);

  final ilstPayload = BytesBuilder()
    ..add(textAtom('\u00A9nam', 'AAC Song'))
    ..add(textAtom('\u00A9ART', 'AAC Singer'))
    ..add(textAtom('aART', 'AAC Album Artist'))
    ..add(textAtom('\u00A9alb', 'AAC Album'))
    ..add(textAtom('\u00A9day', '2022'))
    ..add(
      box(
        'trkn',
        box('data', [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 4, 0, 12, 0, 0]),
      ),
    );
  final ilst = box('ilst', ilstPayload.takeBytes());
  final meta = box('meta', [0, 0, 0, 0, ...ilst]);
  final udta = box('udta', meta);
  final moov = box('moov', [...box('mvhd', mvhd), ...udta]);
  final ftyp = box('ftyp', [...ascii.encode('M4A '), 0, 0, 0, 0]);
  return Uint8List.fromList([...ftyp, ...moov]);
}

void main() {
  group('AudioTagProbe', () {
    test('probes FLAC streaminfo, vorbis comments, lyrics, duration and cover', () async {
      final flac = _buildFlacBytes();
      final info = await AudioTagProbe.probe(_memoryReader(flac), flac.length, '03 - 晴天.flac');
      expect(info, isNotNull);
      expect(info!.codec, 'flac');
      expect(info.title, '晴天');
      expect(info.artist, '周杰伦');
      expect(info.albumArtist, '周杰伦');
      expect(info.album, '叶惠美');
      expect(info.trackNumber, 3);
      expect(info.discNumber, 1);
      expect(info.parsedYear, 2003);
      expect(info.genre, 'Pop');
      expect(info.lyrics, '[00:01.00]故事的小黄花');
      expect(info.isrc, 'TWK230300103');
      expect(info.durationMs, 210000);
      expect(info.sampleRate, 44100);
      expect(info.channels, 2);
      expect(info.bitsPerSample, 16);
      expect(info.coverMime, 'image/jpeg');
      expect(info.coverBytes, [0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10]);
    });

    test('probes MP3 ID3v2.3 tags, APIC cover and Xing VBR duration', () async {
      final mp3 = _buildMp3Bytes();
      final info = await AudioTagProbe.probe(_memoryReader(mp3), mp3.length, '02.mp3');
      expect(info, isNotNull);
      expect(info!.codec, 'mp3');
      expect(info.title, 'Track One');
      expect(info.artist, 'Artist A');
      expect(info.albumArtist, 'Album Artist');
      expect(info.album, 'Test Album');
      expect(info.trackNumber, 2);
      expect(info.discNumber, 1);
      expect(info.parsedYear, 2020);
      expect(info.sampleRate, 44100);
      // 1000 * 1152 * 1000 / 44100 ≈ 26122 ms
      expect(info.durationMs, closeTo(26122, 5));
      expect(info.coverMime, 'image/png');
      expect(info.coverBytes, isNotEmpty);
    });

    test('probes M4A/MP4 mvhd duration and ilst atoms', () async {
      final m4a = _buildM4aBytes();
      final info = await AudioTagProbe.probe(_memoryReader(m4a), m4a.length, 'song.m4a');
      expect(info, isNotNull);
      expect(info!.title, 'AAC Song');
      expect(info.artist, 'AAC Singer');
      expect(info.albumArtist, 'AAC Album Artist');
      expect(info.album, 'AAC Album');
      expect(info.parsedYear, 2022);
      expect(info.trackNumber, 4);
      expect(info.durationMs, 185000);
    });
  });
}
