import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:unorm_dart/unorm_dart.dart' as unorm;
import 'package:uuid/uuid.dart';

import '../storage/drivers/quark_pc_session.dart';
import '../storage/storage_mount.dart';

/// Generates normalized paths and deterministic identifiers shared across
/// devices so local Drift rows can be mapped cleanly onto sync entities.
abstract final class DeterministicKeys {
  static final RegExp _cookieUidPattern = RegExp(r'(?:^|[;&\s])(?:__uid|uid|puid)=([^;&\s]+)');

  /// Extracts a stable Quark account UID from verified metadata or a stored
  /// PC session / cookie secret, returning null when none is known.
  static String? extractQuarkUid(StorageMount mount) {
    for (final candidate in [mount.secret('verifiedAccountUid'), mount.configString('linkedQuarkUid')]) {
      final trimmed = candidate?.trim();
      if (trimmed != null && trimmed.isNotEmpty && trimmed != '0') return trimmed;
    }
    final rawSecret = mount.secret(MountKeys.secretCookie)?.trim();
    if (rawSecret == null || rawSecret.isEmpty) return null;
    final sessionUid = QuarkPcSession.parse(rawSecret).uid.trim();
    if (sessionUid.isNotEmpty && sessionUid != '0') return sessionUid;
    final cookieUid = _cookieUidPattern.firstMatch(rawSecret)?.group(1)?.trim() ?? '';
    if (cookieUid.isNotEmpty && cookieUid != '0') return cookieUid;
    return null;
  }

  /// Normalizes a mount-relative path with URL decoding, POSIX separators,
  /// `.`/`..` clamping at root, and Unicode NFC normalization so macOS/iOS NFD
  /// filenames produce the same hash as Windows/Android NFC filenames.
  static String normalizeMountPath(String rawPath) {
    var decoded = rawPath;
    try {
      decoded = Uri.decodeFull(rawPath);
    } catch (_) {
      // Keep malformed percent sequences verbatim instead of failing scans.
    }

    final segments = <String>[];
    for (final segment in decoded.replaceAll('\\', '/').split('/')) {
      final trimmed = segment.trim();
      if (trimmed.isEmpty || trimmed == '.') continue;
      if (trimmed == '..') {
        if (segments.isNotEmpty) segments.removeLast();
        continue;
      }
      segments.add(unorm.nfc(trimmed));
    }
    return '/${segments.join('/')}';
  }

  /// Creates a persistent UUID v4 local mount row identifier.
  static String newSourceId() => const Uuid().v4();

  static final RegExp _safeSourceIdSegment = RegExp(r'^[a-zA-Z0-9_-]{1,64}$');

  static String _oauthDrivePrefix(String? provider) => switch (provider?.trim()) {
    'quark-fn' => 'quark_fn',
    '115' => 'drive_115',
    '123' => 'drive_123',
    'aliyun' => 'drive_aliyun',
    'baidu' => 'drive_baidu',
    'onedrive-personal' => 'drive_onedrive',
    '189' => 'drive_189',
    'guangyapan' => 'drive_guangyapan',
    '139' => 'drive_139',
    final other? when other.isNotEmpty =>
      'drive_${other.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_').replaceAll(RegExp(r'^_+|_+$'), '')}',
    _ => 'drive_unknown',
  };

  /// Computes a canonical fingerprint for deduplicating mounts added
  /// independently on multiple devices before synchronization.
  ///
  /// The primary endpoint and login define a remote source. Fallback endpoints
  /// are routes to the same source and do not change its identity.
  static String canonicalSourceKey(StorageMount mount) {
    switch (mount.kind) {
      case StorageKind.oauthDrive:
        final prefix = _oauthDrivePrefix(mount.configString(MountKeys.driveProvider));
        final subject = (mount.configString(MountKeys.driveAccount) ?? '').trim();
        return '${prefix}_$subject';
      case StorageKind.local:
        final root = normalizeMountPath(mount.configString(MountKeys.rootPath) ?? '/');
        return 'local:$root';
      case StorageKind.quark:
        final uid = extractQuarkUid(mount) ?? _extractQuarkUid(mount.secret(MountKeys.secretCookie));
        return 'quark_pc_$uid';
      case StorageKind.smb:
        final host = (mount.configString(MountKeys.host) ?? '').trim().toLowerCase();
        final share = (mount.configString(MountKeys.share) ?? '').trim().toLowerCase();
        final domain = mount.configString(MountKeys.domain)?.trim().toLowerCase() ?? '';
        final user = mount.configString(MountKeys.username)?.trim() ?? '';
        return 'smb:${jsonEncode([host, share, domain, user])}';
      case StorageKind.webdav:
        final rawUrl = (mount.configString(MountKeys.baseUrl) ?? '').trim();
        final uri = Uri.tryParse(rawUrl);
        if (uri == null || uri.host.isEmpty) {
          return 'webdav://${rawUrl.toLowerCase()}';
        }
        final scheme = uri.scheme.toLowerCase();
        final host = uri.host.toLowerCase();
        final isDefaultPort = (scheme == 'http' && uri.port == 80) || (scheme == 'https' && uri.port == 443);
        final port = uri.hasPort && !isDefaultPort ? uri.port : null;
        final normPath = normalizeMountPath(uri.path);
        final user = mount.configString(MountKeys.username)?.trim() ?? '';
        return 'webdav:${jsonEncode([scheme, host, port, normPath, if (uri.hasQuery) sha256.convert(utf8.encode(uri.query)).toString(), user])}';
    }
  }

  /// Normalizes legacy canonical source keys (e.g. `quark:<uid>:<rootFolderId>`,
  /// `quark_<uid>`, `drive:<provider>:<subject>:<root>`) so comparisons stay
  /// compatible across upgrades and peers.
  static String normalizeCanonicalSourceKey(String rawKey) {
    final trimmed = rawKey.trim();
    if (trimmed.isEmpty) return '';
    if (trimmed.startsWith('quark:')) {
      final rest = trimmed.substring('quark:'.length);
      final sep = rest.indexOf(':');
      final uid = sep == -1 ? rest : rest.substring(0, sep);
      return 'quark_pc_$uid';
    }
    if (trimmed.startsWith('quark_') && !trimmed.startsWith('quark_pc_') && !trimmed.startsWith('quark_fn_')) {
      return 'quark_pc_${trimmed.substring('quark_'.length)}';
    }
    if (trimmed.startsWith('drive:')) {
      final parts = trimmed.split(':');
      if (parts.length >= 3) {
        final prefix = _oauthDrivePrefix(parts[1]);
        final subject = parts[2].trim();
        return '${prefix}_$subject';
      }
    }
    if (trimmed.startsWith('smb://')) {
      final rest = trimmed.substring('smb://'.length);
      final parts = rest.split('/').where((s) => s.isNotEmpty).toList();
      if (parts.length >= 2) {
        return 'smb://${parts[0].toLowerCase()}/${parts[1].toLowerCase()}';
      }
      return trimmed.toLowerCase();
    }
    return trimmed;
  }

  static bool sameCanonicalSourceKey(String a, String b) {
    final na = normalizeCanonicalSourceKey(a);
    final nb = normalizeCanonicalSourceKey(b);
    return na.isNotEmpty && na == nb;
  }

  /// Computes a colon-free deterministic mount identifier (`quark_pc_<uid>`,
  /// `quark_fn_<uid>`, `drive_115_<uid>`, `smb_<hash24>`, `webdav_<hash24>`,
  /// `local_<hash24>`).
  ///
  /// Colons are forbidden because `mount:<mountId>:<path>` artwork sources
  /// split on `':'`.
  static String deterministicSourceId(StorageMount mount) {
    final canonicalKey = canonicalSourceKey(mount);
    final hash = sha256.convert(utf8.encode(canonicalKey)).toString().substring(0, 24);
    switch (mount.kind) {
      case StorageKind.quark:
        final uid = extractQuarkUid(mount) ?? _extractQuarkUid(mount.secret(MountKeys.secretCookie));
        if (uid != 'anonymous' && _safeSourceIdSegment.hasMatch(uid)) {
          return 'quark_pc_$uid';
        }
        return 'quark_pc_$hash';
      case StorageKind.oauthDrive:
        final prefix = _oauthDrivePrefix(mount.configString(MountKeys.driveProvider));
        final subject = (mount.configString(MountKeys.driveAccount) ?? '').trim();
        if (subject.isNotEmpty && _safeSourceIdSegment.hasMatch(subject)) {
          return '${prefix}_$subject';
        }
        return '${prefix}_$hash';
      case StorageKind.smb:
        return 'smb_$hash';
      case StorageKind.webdav:
        return 'webdav_$hash';
      case StorageKind.local:
        return 'local_$hash';
    }
  }

  /// Normalizes a work key, mapping legacy `work:<kind>:<provider>:<id>` values
  /// onto `<provider>:<kind>:<id>`.
  static String canonicalizeWorkKey(String? raw) {
    final trimmed = raw?.trim() ?? '';
    if (trimmed.isEmpty) return '';
    if (trimmed.startsWith('work:')) {
      final parts = trimmed.split(':');
      if (parts.length >= 4) {
        final kind = parts[1];
        final provider = parts[2];
        final extId = parts.sublist(3).join(':');
        if (kind.isNotEmpty && provider.isNotEmpty && extId.isNotEmpty) {
          return '$provider:$kind:$extId';
        }
      }
    }
    return trimmed;
  }

  /// Computes the deterministic `work_key` for a matched movie or show item,
  /// returning `null` for unmatched/pending placeholders.
  static String? workKeyForMatchedItem({
    required String kind,
    String? tmdbId,
    String? bangumiId,
    String? doubanId,
    String? imdbId,
    String? tvdbId,
    String? metadataSource,
    required String libraryType,
    required String sortTitle,
    int? year,
  }) {
    if (libraryType == 'pending') return null;
    final cleanTmdb = tmdbId?.trim() ?? '';
    if (cleanTmdb.isNotEmpty) return 'tmdb:$kind:$cleanTmdb';
    final cleanBangumi = bangumiId?.trim() ?? '';
    if (cleanBangumi.isNotEmpty) return 'bangumi:$kind:$cleanBangumi';
    final cleanDouban = doubanId?.trim() ?? '';
    if (cleanDouban.isNotEmpty) return 'douban:$kind:$cleanDouban';
    final cleanImdb = imdbId?.trim() ?? '';
    if (cleanImdb.isNotEmpty) return 'imdb:$kind:$cleanImdb';
    final cleanTvdb = tvdbId?.trim() ?? '';
    if (cleanTvdb.isNotEmpty) return 'tvdb:$kind:$cleanTvdb';
    final cleanSource = metadataSource?.trim() ?? '';
    if (cleanSource.isEmpty) return null;
    return 'nfo:$kind:$sortTitle:${year ?? 0}';
  }

  static final RegExp _nfoSuffixPattern = RegExp(r':s\d+(?::e\d+)?$');
  static final RegExp _rawProviderWorkKeyPattern = RegExp(
    r'^(tmdb|douban|bangumi|imdb|tvdb|nfo):(movie|show):',
    caseSensitive: false,
  );
  static final RegExp _publicArtworkWorkKeyPattern = RegExp(
    r'^((tmdb|douban|bangumi|anilist|imdb|tvdb):(movie|show):[^:]+(?::s\d+(?::e\d+)?)?|(itunes|deezer|mb):(artist|album):[^:]+)$',
    caseSensitive: false,
  );

  /// Whether [workKey] identifies a public metadata work, season, or episode
  /// whose artwork can be resolved dynamically via `/api/v1/metadata/artwork?work_key=...`.
  static bool isPublicArtworkWorkKey(String? workKey) {
    final trimmed = workKey?.trim();
    if (trimmed == null || trimmed.isEmpty) return false;
    return _publicArtworkWorkKeyPattern.hasMatch(trimmed);
  }

  /// Builds a deterministic server-relative artwork path for [workKey] and [type]
  /// (`poster`, `backdrop`, `logo`, `still`), or `null` for non-public keys (e.g. `nfo:`).
  static String? workArtworkPath(String? workKey, String type) {
    final trimmed = workKey?.trim();
    if (trimmed == null || !isPublicArtworkWorkKey(trimmed)) return null;
    return '/api/v1/metadata/artwork?work_key=${Uri.encodeQueryComponent(trimmed)}&type=$type';
  }

  /// Extracts a human-readable title and optional year from an `nfo:<kind>:<title>:<year>` key.
  static ({String title, int? year})? parseNfoWorkKey(String? workKey) {
    final trimmed = workKey?.trim();
    if (trimmed == null || !trimmed.startsWith('nfo:')) return null;
    final base = trimmed.replaceFirst(_nfoSuffixPattern, '');
    final secondColon = base.indexOf(':', 4);
    if (secondColon < 0) return null;
    final lastColon = base.lastIndexOf(':');
    if (lastColon <= secondColon) return null;
    final title = base.substring(secondColon + 1, lastColon).trim();
    if (title.isEmpty) return null;
    final parsedYear = int.tryParse(base.substring(lastColon + 1).trim());
    return (title: title, year: (parsedYear != null && parsedYear > 0) ? parsedYear : null);
  }

  /// Whether [value] looks like an internal `provider:kind:id` placeholder key.
  static bool isRawProviderWorkKey(String? value) {
    final trimmed = value?.trim();
    if (trimmed == null || trimmed.isEmpty) return false;
    return _rawProviderWorkKeyPattern.hasMatch(trimmed);
  }

  static String _extractQuarkUid(String? secret) {
    final trimmed = secret?.trim() ?? '';
    if (trimmed.isEmpty) return 'anonymous';
    final parsedUid = QuarkPcSession.parse(trimmed).uid.trim();
    if (parsedUid.isNotEmpty) return parsedUid;
    final match = _cookieUidPattern.firstMatch(trimmed);
    final cookieUid = match?.group(1)?.trim() ?? '';
    if (cookieUid.isNotEmpty) return cookieUid;
    return sha256.convert(utf8.encode(trimmed)).toString().substring(0, 16);
  }

  /// Generates the deterministic file identifier `sha256(sourceId:normPath)`.
  static String generateFileId({required String sourceId, required String mountRelativePath}) {
    final normPath = normalizeMountPath(mountRelativePath);
    return sha256.convert(utf8.encode('$sourceId:$normPath')).toString().substring(0, 32);
  }

  /// Generates a deterministic work key (`tmdb:movie:693134`, `bangumi:show:...`)
  /// or falls back to `raw:<hash>` using normalized file name and byte size.
  static String generateWorkKey({
    required int matchStatus,
    required String kind,
    String? provider,
    String? externalId,
    required String fileName,
    required int fileSize,
  }) {
    final cleanProvider = provider?.trim().toLowerCase();
    final cleanExternalId = externalId?.trim();
    if (matchStatus >= 3 &&
        cleanProvider != null &&
        cleanProvider.isNotEmpty &&
        cleanExternalId != null &&
        cleanExternalId.isNotEmpty) {
      return '$cleanProvider:$kind:$cleanExternalId';
    }
    final cleanName = unorm.nfc(fileName.trim()).toLowerCase();
    final hash = sha256.convert(utf8.encode('$cleanName:$fileSize')).toString().substring(0, 24);
    return 'raw:$hash';
  }

  /// Generates the deterministic watch progress key for a movie or episode.
  static String generateProgressKey({
    required String workKey,
    required String kind,
    int seasonNum = -1,
    int episodeNum = -1,
  }) {
    if (kind == 'show' && seasonNum >= 0 && episodeNum >= 0) {
      return '$workKey:s$seasonNum:e$episodeNum';
    }
    return workKey;
  }

  /// Generates a deterministic list identifier shared across devices for
  /// synced collections and user playlists.
  static String generateListKey({required String kind, required String title, String? tmdbId}) {
    final cleanTmdb = tmdbId?.trim();
    if (kind == 'collection' && cleanTmdb != null && cleanTmdb.isNotEmpty) {
      return 'col:tmdb:$cleanTmdb';
    }
    final normKind = kind.trim().toLowerCase();
    final normTitle = unorm.nfc(title.trim()).toLowerCase();
    final hash = sha256.convert(utf8.encode('$normKind:$normTitle')).toString().substring(0, 24);
    return 'list:$normKind:$hash';
  }
}
