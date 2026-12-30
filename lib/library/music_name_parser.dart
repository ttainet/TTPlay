class ParsedMusicPath {
  const ParsedMusicPath({
    this.artist,
    this.albumArtist,
    this.album,
    this.title,
    this.year,
    this.discNumber,
    this.trackNumber,
  });

  final String? artist;
  final String? albumArtist;
  final String? album;
  final String? title;
  final int? year;
  final int? discNumber;
  final int? trackNumber;
}

/// Parses Artist / Album (Year) / Disc / Track metadata from a mount-relative
/// audio file path when embedded audio tags are incomplete or absent.
abstract final class MusicNameParser {
  static final RegExp _discFolderPattern = RegExp(r'^(?:cd|disc|disk)\s*0*(\d{1,2})$', caseSensitive: false);
  static final RegExp _discTrackPrefix = RegExp(r'^(\d)[.-](\d{1,3})(?:\s*[-–.]\s*|\s+)(.+)$');
  static final RegExp _trackPrefix = RegExp(r'^(?:\[(\d{1,3})\]|\((\d{1,3})\)|(\d{1,3}))(?:\s*[-–.]\s*|\s+)(.+)$');
  static final RegExp _yearEndParen = RegExp(r'^(.*?)\s*[\(\[]?(19\d{2}|20\d{2})[\)\]]?\s*$');
  static final RegExp _yearStart = RegExp(r'^[\(\[]?(19\d{2}|20\d{2})[\)\]]?\s*[-–._]?\s*(.+)$');
  static final RegExp _noiseBracket = RegExp(
    r'\s*[\[\(](?:flac|mp3|alac|ape|wav|dsd|hi-?res|lossless|320k(?:bps)?|24bit[^\]\)]*|16bit[^\]\)]*|explicit|clean|web|cd\s*rip)[\]\)]',
    caseSensitive: false,
  );
  static final RegExp _genericMusicRoot = RegExp(
    r'^(?:music|音乐|songs|audio|lossless|无损音乐|albums?|hires|hi-res|flac|mp3|itunes)$',
    caseSensitive: false,
  );

  static ParsedMusicPath parse(String mountRelativePath, {List<String> scopedPrefixes = const []}) {
    final normalized = mountRelativePath.replaceAll('\\', '/');
    var segments = normalized.split('/').where((s) => s.isNotEmpty).toList();
    if (segments.isEmpty) return const ParsedMusicPath();

    // Strip the matched music root directory prefix if present, so
    // `/Music/Jay Chou/Fantasy/01.flac` parses segments `['Jay Chou', 'Fantasy', '01.flac']`.
    for (final prefix in scopedPrefixes) {
      final pSegs = prefix.replaceAll('\\', '/').split('/').where((s) => s.isNotEmpty).toList();
      if (pSegs.isNotEmpty && segments.length > pSegs.length) {
        var matches = true;
        for (var i = 0; i < pSegs.length; i++) {
          if (segments[i].toLowerCase() != pSegs[i].toLowerCase()) {
            matches = false;
            break;
          }
        }
        if (matches) {
          segments = segments.sublist(pSegs.length);
          break;
        }
      }
    }

    final fileName = segments.removeLast();
    final stem = _stripExt(fileName);

    int? discNumber;
    int? trackNumber;
    var titlePart = stem;

    final dtMatch = _discTrackPrefix.firstMatch(stem.trim());
    if (dtMatch != null) {
      discNumber = int.tryParse(dtMatch.group(1)!);
      trackNumber = int.tryParse(dtMatch.group(2)!);
      titlePart = dtMatch.group(3)!;
    } else {
      final tMatch = _trackPrefix.firstMatch(stem.trim());
      if (tMatch != null) {
        final rawNum = tMatch.group(1) ?? tMatch.group(2) ?? tMatch.group(3);
        final parsedNum = rawNum == null ? null : int.tryParse(rawNum);
        // Avoid interpreting a release year like "2024 Something" as track #2024
        if (parsedNum != null && parsedNum > 0 && parsedNum <= 199) {
          trackNumber = parsedNum;
          titlePart = tMatch.group(4)!;
        }
      }
    }

    String? filenameArtist;
    var cleanTitle = _cleanText(titlePart);
    final dashParts = cleanTitle.split(RegExp(r'\s+[-–]\s+'));
    if (dashParts.length >= 2 && dashParts.first.isNotEmpty && dashParts.sublist(1).join(' - ').isNotEmpty) {
      filenameArtist = dashParts.first.trim();
      cleanTitle = dashParts.sublist(1).join(' - ').trim();
    }

    // Remove generic root directory names if no explicit scoped prefix stripped them
    while (segments.length > 2 && _genericMusicRoot.hasMatch(segments.first.trim())) {
      segments.removeAt(0);
    }

    // Check trailing Disc/CD folder
    if (segments.isNotEmpty) {
      final discMatch = _discFolderPattern.firstMatch(segments.last.trim());
      if (discMatch != null) {
        discNumber ??= int.tryParse(discMatch.group(1)!);
        segments.removeLast();
      }
    }

    String? artist;
    String? album;
    int? year;

    if (segments.length >= 2) {
      artist = _cleanText(segments[segments.length - 2]);
      final parsedAlbum = _extractAlbumAndYear(segments.last);
      album = parsedAlbum.album;
      year = parsedAlbum.year;
    } else if (segments.length == 1) {
      final folder = _cleanText(segments.single);
      final folderDash = folder.split(RegExp(r'\s+[-–]\s+'));
      if (folderDash.length >= 2) {
        artist = folderDash.first.trim();
        final parsedAlbum = _extractAlbumAndYear(folderDash.sublist(1).join(' - '));
        album = parsedAlbum.album;
        year = parsedAlbum.year;
      } else if (!_genericMusicRoot.hasMatch(folder)) {
        final parsedAlbum = _extractAlbumAndYear(folder);
        album = parsedAlbum.album;
        year = parsedAlbum.year;
      }
    }

    artist ??= filenameArtist;

    return ParsedMusicPath(
      artist: (artist == null || artist.isEmpty) ? null : artist,
      albumArtist: (artist == null || artist.isEmpty) ? null : artist,
      album: (album == null || album.isEmpty) ? null : album,
      title: cleanTitle.isEmpty ? stem : cleanTitle,
      year: year,
      discNumber: discNumber,
      trackNumber: trackNumber,
    );
  }

  static ({String album, int? year}) _extractAlbumAndYear(String raw) {
    final clean = _cleanText(raw);
    final startMatch = _yearStart.firstMatch(clean);
    if (startMatch != null) {
      return (
        year: int.tryParse(startMatch.group(1)!),
        album: _cleanText(startMatch.group(2)!),
      );
    }
    final endMatch = _yearEndParen.firstMatch(clean);
    if (endMatch != null && endMatch.group(1)!.trim().isNotEmpty) {
      return (
        album: _cleanText(endMatch.group(1)!),
        year: int.tryParse(endMatch.group(2)!),
      );
    }
    return (album: clean, year: null);
  }

  static String _stripExt(String name) {
    final dot = name.lastIndexOf('.');
    if (dot <= 0) return name;
    return name.substring(0, dot);
  }

  static String _cleanText(String raw) => raw.replaceAll(_noiseBracket, '').replaceAll(RegExp(r'\s{2,}'), ' ').trim();
}
