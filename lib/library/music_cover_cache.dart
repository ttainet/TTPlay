import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

/// Deduplicated local cache for cover images extracted from audio file tags
/// (ID3 APIC / FLAC PICTURE / MP4 covr). Identical covers across tracks of an
/// album hash to the same file on disk.
class MusicCoverCache {
  MusicCoverCache(this.directoryPath);

  static const String uriPrefix = 'localcover:';
  static const int maxBytes = 4 * 1024 * 1024;

  final String directoryPath;

  static bool isLocalCover(String? source) => source != null && source.startsWith(uriPrefix);

  static String? filePathOf(String? source) => isLocalCover(source) ? source!.substring(uriPrefix.length) : null;

  Future<String?> put(Uint8List bytes, {String? mime}) async {
    if (bytes.isEmpty || bytes.length > maxBytes) return null;
    final ext = _detectExt(bytes, mime);
    if (ext == null) return null;
    final hash = sha256.convert(bytes).toString();
    final dir = Directory(directoryPath);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    final filePath = p.join(directoryPath, '$hash.$ext');
    final file = File(filePath);
    if (!await file.exists()) {
      await file.writeAsBytes(bytes, flush: true);
    }
    return '$uriPrefix$filePath';
  }

  static String? _detectExt(Uint8List bytes, String? mime) {
    if (bytes.length >= 3 && bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF) {
      return 'jpg';
    }
    if (bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47) {
      return 'png';
    }
    if (bytes.length >= 12 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      return 'webp';
    }
    final m = mime?.toLowerCase() ?? '';
    if (m.contains('png')) return 'png';
    if (m.contains('jpeg') || m.contains('jpg')) return 'jpg';
    if (m.contains('webp')) return 'webp';
    return null;
  }
}
