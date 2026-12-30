import 'storage_path.dart';

/// Which driver backs a mount.
enum StorageKind {
  local('local'),
  webdav('webdav'),
  quark('quark'),
  smb('smb'),
  oauthDrive('oauth_drive');

  const StorageKind(this.id);

  final String id;

  static StorageKind? fromId(String id) {
    for (final kind in values) {
      if (kind.id == id) return kind;
    }
    return null;
  }
}

/// A user-configured storage location.
///
/// [config] holds non-sensitive settings and [secrets] holds credentials
/// (passwords, cookies). They are kept apart so the registry can encrypt the
/// secrets at rest and exports can leave them out.
class StorageMount {
  const StorageMount({
    required this.id,
    required this.kind,
    required this.displayName,
    this.config = const {},
    this.secrets = const {},
    this.createdAt,
  });

  final String id;
  final StorageKind kind;
  final String displayName;
  final Map<String, Object?> config;
  final Map<String, String> secrets;
  final DateTime? createdAt;

  bool get canScanOnDevice {
    if (!id.startsWith('member:')) return true;
    if (kind == StorageKind.local || configString('originalMountId') != null) return false;
    return switch (kind) {
      StorageKind.quark => secret(MountKeys.secretCookie) != null,
      StorageKind.oauthDrive => secret(MountKeys.secretOAuthGrant) != null,
      _ => true,
    };
  }

  Map<String, dynamic> get folderSelection => {
    'includes': configStringList(MountKeys.includePaths),
    'excludes': configStringList(MountKeys.excludePaths),
    'musicIncludes': configStringList(MountKeys.musicIncludePaths),
    if (kind == StorageKind.local) 'localContentType': localContentType,
  };

  List<String> get musicIncludePaths => configStringList(MountKeys.musicIncludePaths);

  String get localContentType =>
      configString(MountKeys.localContentType) == MountContentTypes.music
          ? MountContentTypes.music
          : MountContentTypes.video;

  bool get hasMusicScope => kind == StorageKind.local
      ? localContentType == MountContentTypes.music
      : musicIncludePaths.isNotEmpty;

  bool get hasVideoScope {
    if (kind == StorageKind.local) {
      return localContentType != MountContentTypes.music;
    }
    final videoIncludes = configStringList(MountKeys.includePaths);
    return videoIncludes.isNotEmpty || musicIncludePaths.isEmpty;
  }

  /// Validates that [videoPaths] and [musicPaths] do not overlap or contain
  /// one another. Returns an error message when invalid, otherwise null.
  static String? validateFolderOverlap(List<String> videoPaths, List<String> musicPaths) {
    final normVideos = [for (final p in videoPaths) StoragePath.normalize(p)];
    final normMusics = [for (final p in musicPaths) StoragePath.normalize(p)];
    for (final v in normVideos) {
      for (final m in normMusics) {
        if (v == m) return '目录 $m 不能同时作为影视目录和音乐目录';
        if (v == StoragePath.root || m == StoragePath.root) {
          return '根目录不能与另一种媒体目录同时启用';
        }
        if (m.startsWith('$v/')) return '音乐目录 $m 不能在影视目录 $v 内部';
        if (v.startsWith('$m/')) return '影视目录 $v 不能在音乐目录 $m 内部';
      }
    }
    return null;
  }

  bool get hasPortableCredentials =>
      kind == StorageKind.webdav ||
      kind == StorageKind.smb ||
      kind == StorageKind.quark ||
      kind == StorageKind.oauthDrive;

  bool get hasSyncableCredentials => switch (kind) {
    StorageKind.webdav || StorageKind.smb => true,
    StorageKind.quark => secret(MountKeys.secretCookie) != null,
    StorageKind.oauthDrive => secret(MountKeys.secretOAuthGrant) != null,
    StorageKind.local => false,
  };

  static const connectionKeys = [
    MountKeys.baseUrl,
    MountKeys.host,
    MountKeys.share,
    MountKeys.rootPath,
    MountKeys.domain,
    MountKeys.username,
    MountKeys.fallbackUrl,
    MountKeys.fallbackUrls,
    MountKeys.isLanOnly,
    MountKeys.allowInsecureTls,
    MountKeys.quarkMode,
  ];

  Map<String, dynamic> portableCredentials() => switch (kind) {
    StorageKind.quark => {
      'config': {MountKeys.quarkMode: configString(MountKeys.quarkMode) ?? 'pc'},
      'secrets': {
        MountKeys.secretCookie: ?secrets[MountKeys.secretCookie],
        'verifiedAccountUid': ?secrets['verifiedAccountUid'],
      },
    },
    StorageKind.oauthDrive => {
      'config': {
        for (final k in [
          MountKeys.driveProvider,
          MountKeys.driveServer,
          MountKeys.driveAccount,
          MountKeys.driveAccountLabel,
          MountKeys.driveRoot,
          MountKeys.driveFolder,
        ])
          k: ?config[k],
      },
      'secrets': {MountKeys.secretOAuthGrant: ?secrets[MountKeys.secretOAuthGrant]},
    },
    _ => {
      'config': {for (final k in connectionKeys) k: ?config[k]},
      'secrets': {MountKeys.secretPassword: ?secrets[MountKeys.secretPassword]},
    },
  };

  StorageMount copyWith({String? displayName, Map<String, Object?>? config, Map<String, String>? secrets}) {
    return StorageMount(
      id: id,
      kind: kind,
      displayName: displayName ?? this.displayName,
      config: config ?? this.config,
      secrets: secrets ?? this.secrets,
      createdAt: createdAt,
    );
  }

  String? configString(String key) {
    final value = config[key];
    return value is String && value.isNotEmpty ? value : null;
  }

  int? configInt(String key) {
    final value = config[key];
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value);
    return null;
  }

  bool configBool(String key, {bool fallback = false}) {
    final value = config[key];
    return value is bool ? value : fallback;
  }

  String? secret(String key) {
    final value = secrets[key];
    return value != null && value.isNotEmpty ? value : null;
  }

  List<String> configStringList(String key) {
    final value = config[key];
    if (value is! List) return const [];
    return [
      for (final entry in value)
        if (entry is String && entry.trim().isNotEmpty) entry.trim(),
    ];
  }

  bool isExcludedPath(String mountRelativePath) {
    final excludes = configStringList(MountKeys.excludePaths);
    if (excludes.isEmpty) return false;
    final norm = StoragePath.normalize(mountRelativePath);
    for (final raw in excludes) {
      final ex = StoragePath.normalize(raw);
      if (ex == StoragePath.root) return true;
      if (norm == ex || norm.startsWith('$ex/')) return true;
    }
    return false;
  }

  /// Whether scanning may descend into [dirPath], allowing ancestor directories
  /// along the way to any configured [MountKeys.includePaths] prefix.
  bool canTraverseDirectory(String dirPath) {
    final normDir = StoragePath.normalize(dirPath);
    if (isExcludedPath(normDir)) return false;
    final includes = configStringList(MountKeys.includePaths);
    if (includes.isEmpty) return true;
    if (normDir == StoragePath.root) return true;
    for (final raw in includes) {
      final inc = StoragePath.normalize(raw);
      if (inc == StoragePath.root || normDir == inc || normDir.startsWith('$inc/') || inc.startsWith('$normDir/')) {
        return true;
      }
    }
    return false;
  }

  /// Whether a file at [filePath] belongs to the configured include/exclude
  /// filters for this mount.
  bool isFileAllowed(String filePath) {
    final normFile = StoragePath.normalize(filePath);
    if (isExcludedPath(normFile)) return false;
    final includes = configStringList(MountKeys.includePaths);
    if (includes.isEmpty) return true;
    for (final raw in includes) {
      final inc = StoragePath.normalize(raw);
      if (inc == StoragePath.root || normFile == inc || normFile.startsWith('$inc/')) {
        return true;
      }
    }
    return false;
  }

  bool _isUnderMusicInclude(String normPath) {
    for (final raw in musicIncludePaths) {
      final m = StoragePath.normalize(raw);
      if (m == StoragePath.root || normPath == m || normPath.startsWith('$m/')) {
        return true;
      }
    }
    return false;
  }

  /// Whether video scanning may descend into [dirPath].
  bool canTraverseVideoDirectory(String dirPath) {
    if (!hasVideoScope) return false;
    final normDir = StoragePath.normalize(dirPath);
    if (_isUnderMusicInclude(normDir)) return false;
    return canTraverseDirectory(normDir);
  }

  /// Whether a video/subtitle/NFO file at [filePath] is within video scope.
  bool isVideoFileAllowed(String filePath) {
    if (!hasVideoScope) return false;
    final normFile = StoragePath.normalize(filePath);
    if (_isUnderMusicInclude(normFile)) return false;
    return isFileAllowed(normFile);
  }

  /// Whether music scanning may descend into [dirPath].
  bool canTraverseMusicDirectory(String dirPath) {
    if (!hasMusicScope) return false;
    final normDir = StoragePath.normalize(dirPath);
    if (isExcludedPath(normDir)) return false;
    if (kind == StorageKind.local) return true;
    if (normDir == StoragePath.root) return true;
    for (final raw in musicIncludePaths) {
      final inc = StoragePath.normalize(raw);
      if (inc == StoragePath.root || normDir == inc || normDir.startsWith('$inc/') || inc.startsWith('$normDir/')) {
        return true;
      }
    }
    return false;
  }

  /// Whether an audio/lyric/cover file at [filePath] is within music scope.
  bool isMusicFileAllowed(String filePath) {
    if (!hasMusicScope) return false;
    final normFile = StoragePath.normalize(filePath);
    if (isExcludedPath(normFile)) return false;
    if (kind == StorageKind.local) return true;
    return _isUnderMusicInclude(normFile);
  }
}

abstract final class MountContentTypes {
  static const String video = 'video';
  static const String music = 'music';
}

/// Config and secret keys shared between the drivers and the mount editor.
abstract final class MountKeys {
  /// Local: absolute directory on this device. SMB: optional sub-folder of
  /// the share to treat as the mount root.
  static const String rootPath = 'rootPath';

  /// SMB: server name or address, the share on it, and an optional domain.
  static const String host = 'host';
  static const String share = 'share';
  static const String domain = 'domain';

  /// WebDAV: collection URL, e.g. `https://nas.example/dav/media`.
  static const String baseUrl = 'baseUrl';

  /// Optional external fallback URL (WebDAV) or host/DDNS (SMB) when primary is unreachable.
  static const String fallbackUrl = 'fallbackUrl';

  /// Ordered fallback endpoints. The singular key remains readable for local
  /// configurations created before multiple endpoints were supported.
  static const String fallbackUrls = 'fallbackUrls';
  static const String isLanOnly = 'isLanOnly';
  static const String includePaths = 'includePaths';
  static const String excludePaths = 'excludePaths';
  static const String musicIncludePaths = 'musicIncludePaths';
  static const String localContentType = 'localContentType';

  static const String username = 'username';
  static const String allowInsecureTls = 'allowInsecureTls';

  /// Quark: folder id to treat as the mount root. `0` is the drive root.
  static const String rootFolderId = 'rootFolderId';

  /// Quark: the path of [rootFolderId] as the user picked it. Display only;
  /// the id is what addresses the folder.
  static const String rootFolderPath = 'rootFolderPath';

  /// Quark: minimum gap between two API calls, in milliseconds.
  static const String requestIntervalMs = 'requestIntervalMs';

  /// Quark: which client's sign-in and API the mount uses; a
  /// `QuarkMode` name. Absent means the PC client.
  static const String quarkMode = 'quarkMode';

  /// Per-mount opt-in for automatic incremental scan checks (only takes effect
  /// after at least one manual scan has completed).
  static const String autoIncrementalScan = 'autoIncrementalScan';

  /// Automatic incremental scan interval in minutes.
  static const String autoIncrementalIntervalMinutes = 'autoIncrementalIntervalMinutes';
  static const int defaultAutoIncrementalIntervalMinutes = 15;
  static const List<int> autoIncrementalIntervalPresets = [5, 15, 30, 60, 120];

  static String formatAutoIncrementalInterval(int minutes) {
    if (minutes % 60 == 0 && minutes >= 60) {
      return '${minutes ~/ 60} 小时';
    }
    return '$minutes 分钟';
  }

  static const String driveProvider = 'driveProvider';
  static const String driveServer = 'driveServer';
  static const String driveAccount = 'driveAccount';
  static const String driveAccountLabel = 'driveAccountLabel';
  static const String driveRoot = 'driveRoot';
  static const String driveFolder = 'driveFolder';

  static const String secretPassword = 'password';
  static const String secretCookie = 'cookie';
  static const String secretOAuthGrant = 'oauthGrant';
}

extension StorageMountFallbacks on StorageMount {
  List<String> get fallbackAddresses {
    final configured = configStringList(MountKeys.fallbackUrls);
    if (configured.isNotEmpty) return configured;
    final legacy = configString(MountKeys.fallbackUrl);
    return legacy == null ? const [] : [legacy];
  }
}
