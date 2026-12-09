import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:clock/clock.dart';

import '../../utils/app_logger.dart';
import '../../utils/quark_scan_log.dart';
import '../direct_url_source.dart';
import '../http_range_reader.dart';
import '../playback_prefetch_cache.dart';
import '../request_throttle.dart';
import '../storage_driver.dart';
import '../storage_mount.dart';
import '../storage_path.dart';
import '../stream_variant.dart';
import 'quark_pc_device_store.dart';
import 'quark_pc_session.dart';
import 'quark_transport.dart';
import 'quark_wsg.dart';

/// Which Quark client a mount signs in as. Each has its own login, its own
/// credentials and its own API, so a mount keeps the mode it was set up with.
enum QuarkMode {
  web,
  pc,
  tv;

  /// The modes a mount can be set up with today.
  static const Set<QuarkMode> supported = {pc};

  bool get supportsIncremental => this == pc;

  static QuarkMode parse(String? name) => values.firstWhere((m) => m.name == name, orElse: () => pc);
}

class QuarkAccountInfo {
  const QuarkAccountInfo({this.uid, this.memberType, this.usedBytes, this.totalBytes});

  final String? uid;
  final String? memberType;
  final int? usedBytes;
  final int? totalBytes;

  bool get supportsMultiConnectionPlayback => isMultiConnectionMemberType(memberType);

  static bool isMultiConnectionMemberType(String? memberType) => switch (memberType?.trim().toUpperCase()) {
    'SUPER_VIP' || 'SVIP' || 'Z_VIP' || 'EXP_SVIP' => true,
    _ => false,
  };
}

/// Thrown when Quark rejects a desktop (`PC`) API request because the account
/// has reached its PC-client device limit (error code `32009`).
class QuarkDeviceLimitException extends StorageException {
  const QuarkDeviceLimitException({required this.rawDetail, String? message})
    : super(StorageErrorKind.other, message ?? defaultMessage);

  static const String defaultMessage = '夸克 PC 客户端设备数已达上限（code 32009），请清理旧设备或改用「飞牛 FN 授权」登录';

  final String rawDetail;
}

enum QuarkDownloadTier {
  standard(connections: 4, chunkMiB: 2),
  superVip(connections: 8, chunkMiB: 2);

  const QuarkDownloadTier({required this.connections, required this.chunkMiB});

  final int connections;
  final int chunkMiB;

  static QuarkDownloadTier forAccount(QuarkAccountInfo? account) =>
      QuarkAccountInfo.isMultiConnectionMemberType(account?.memberType) ? superVip : standard;

  BulkReadOptions get options =>
      BulkReadOptions(connections: connections, chunkSize: chunkMiB * BulkReadOptions.bytesPerMiB);
}

/// Quark cloud drive, through one of its private clients.
///
/// The account is addressed by `fid`, so the driver keeps a path → fid map
/// filled in as directories are listed, and every call goes through a
/// [RequestThrottle] — Quark flags accounts that list too quickly. How a
/// request is signed and where play info comes from is the only thing that
/// differs between the web and desktop clients; a [QuarkTransport] owns that,
/// leaving the directory, listing, read and caching logic here mode-agnostic.
///
/// Besides the original file, Quark serves the renditions it transcoded
/// itself; see [streamVariants].
class QuarkStorageDriver
    implements
        StorageDriver,
        StreamVariantSource,
        ParallelReadSource,
        PrefetchReadSource,
        DirectUrlReadSource,
        AccountProbeSource {
  QuarkStorageDriver({
    required String cookie,
    QuarkMode mode = QuarkMode.web,
    String rootFolderId = defaultRootFolderId,
    Duration requestInterval = defaultRequestInterval,
    void Function(String cookie)? onCookieChanged,
    HttpClient? httpClient,
    Uri? apiBase,
    Uri? playApiBase,
    QuarkPcDevice? fallbackDevice,
    String? initialMemberType,
    PlaybackPrefetchCache? playbackCache,
  }) : supportsIncremental = mode.supportsIncremental,
       _mode = mode,
       _apiBase = apiBase ?? Uri.parse('https://drive-pc.quark.cn/1/clouddrive'),
       _client = httpClient ?? HttpClient(),
       _throttle = RequestThrottle(requestInterval),
       _lastMemberType = initialMemberType?.trim().isNotEmpty == true ? initialMemberType!.trim() : null {
    _transport = mode == QuarkMode.pc
        ? QuarkPcTransport(
            session: QuarkPcSession.parse(cookie.trim(), fallbackDevice: fallbackDevice),
            wsg: QuarkWsg(),
            playInfoBase: _apiBase,
          )
        : QuarkWebTransport(
            cookie: cookie,
            // The web client reads play info from drive.quark.cn, not the
            // desktop host the rest of the API is reached on.
            playApiBase: playApiBase ?? apiBase ?? Uri.parse('https://drive.quark.cn/1/clouddrive'),
            onCookieChanged: onCookieChanged,
          );
    _client
      ..connectionTimeout = const Duration(seconds: 15)
      ..userAgent = _transport.userAgent;
    _reader = HttpRangeReader(_client, maxSingleRangeBytes: _directMaxRangeBytes);
    _playbackCache = playbackCache ?? PlaybackPrefetchCache(_client);
    _folderIds[StoragePath.root] = rootFolderId.isEmpty ? defaultRootFolderId : rootFolderId;
  }

  factory QuarkStorageDriver.fromMount(
    StorageMount mount, {
    void Function(String cookie)? onCookieChanged,
    QuarkPcDevice? fallbackDevice,
    String? initialMemberType,
  }) {
    final mode = QuarkMode.parse(mount.configString(MountKeys.quarkMode));
    if (!QuarkMode.supported.contains(mode)) {
      throw StorageException(
        StorageErrorKind.unsupported,
        mode == QuarkMode.web ? '网页版已停用，请使用 PC 客户端重新扫码登录' : '当前仅支持夸克 PC 客户端模式，请使用 PC 客户端重新扫码登录',
      );
    }
    final cookie = mount.secret(MountKeys.secretCookie);
    if (cookie == null) {
      throw const StorageException(StorageErrorKind.unauthorized, 'Quark mount has no credentials');
    }
    final intervalMs = mount.configInt(MountKeys.requestIntervalMs);
    return QuarkStorageDriver(
      cookie: cookie,
      mode: mode,
      rootFolderId: mount.configString(MountKeys.rootFolderId) ?? defaultRootFolderId,
      requestInterval: intervalMs == null
          ? defaultRequestInterval
          : Duration(milliseconds: intervalMs.clamp(minRequestIntervalMs, 60000)),
      onCookieChanged: onCookieChanged,
      fallbackDevice: fallbackDevice ?? QuarkPcDeviceStore.cached,
      initialMemberType: initialMemberType,
    );
  }

  static const String defaultRootFolderId = '0';
  static const int deviceLimitErrorCode = 32009;
  static const Duration defaultRequestInterval = Duration(milliseconds: 1000);
  static const int minRequestIntervalMs = 200;

  static bool isDeviceLimitResponse(Object? code, String message) {
    if (code is num && code.toInt() == deviceLimitErrorCode) return true;
    return message.toLowerCase().contains('device limit');
  }

  static bool isDeviceLimitError(Object? error) {
    if (error is QuarkDeviceLimitException) return true;
    final text = switch (error) {
      StorageException(:final message) => message,
      final String s => s,
      _ => null,
    };
    if (text == null) return false;
    final lower = text.toLowerCase();
    return lower.contains('code $deviceLimitErrorCode') || lower.contains('device limit');
  }

  static const int _pageSize = 100;
  static const int searchPageSize = 100;
  static const Duration _linkLifetime = Duration(minutes: 30);

  /// Upper bound per upstream `Range` request when streaming on a single
  /// connection. Quark's `dl-pc-*` CDN drops single-connection throughput to
  /// ~100 KB/s on large/open-ended ranges, while staying at full speed below
  /// its ~19.5 MiB `range_size` threshold.
  static const int _directMaxRangeBytes = 16 * 1024 * 1024;

  final bool supportsIncremental;
  final QuarkMode _mode;
  String get rootFolderId => _folderIds[StoragePath.root]!;

  late final QuarkTransport _transport;
  final Uri _apiBase;
  final HttpClient _client;
  final RequestThrottle _throttle;
  String? _lastMemberType;
  String? get lastMemberType => _lastMemberType;

  void seedMemberType(String? memberType) {
    final trimmed = memberType?.trim();
    if (trimmed != null && trimmed.isNotEmpty) {
      _lastMemberType = trimmed;
    }
  }

  late final HttpRangeReader _reader;
  late final PlaybackPrefetchCache _playbackCache;

  final Map<String, String> _folderIds = {};
  final Map<String, StorageLink> _links = {};
  final Map<String, StorageLink> _rawLinks = {};
  final Map<String, ({List<StreamVariant> variants, DateTime expiresAt})> _variants = {};
  Future<QuarkAccountInfo>? _accountInfo;
  DateTime? _accountInfoExpiresAt;

  Future<QuarkAccountInfo> accountInfo() {
    final pending = _accountInfo;
    final expiresAt = _accountInfoExpiresAt;
    if (pending != null && (expiresAt == null || clock.now().isBefore(expiresAt))) return pending;
    _accountInfoExpiresAt = null;
    return _accountInfo = _loadAccountInfo();
  }

  Future<QuarkAccountInfo> _loadAccountInfo() async {
    try {
      final response = await _api('GET', '/member');
      final data = response['data'];
      if (data is! Map<String, dynamic>) {
        throw const StorageException(StorageErrorKind.other, 'Quark: invalid member response');
      }

      final member = data['member_type'];
      final memberType = member is String && member.trim().isNotEmpty ? member.trim() : null;
      _lastMemberType = memberType;
      final used = data['use_capacity'];
      final total = data['total_capacity'];
      final transportUid = switch (_transport) {
        QuarkPcTransport(:final session) when session.uid.trim().isNotEmpty => session.uid.trim(),
        _ => null,
      };
      final apiUid = (data['uid'] ?? data['user_id'])?.toString().trim();
      final uid = (apiUid != null && apiUid.isNotEmpty && apiUid != '0') ? apiUid : transportUid;
      _accountInfoExpiresAt = clock.now().add(const Duration(minutes: 2));
      return QuarkAccountInfo(
        uid: uid,
        memberType: memberType,
        usedBytes: used is int && used >= 0 ? used : null,
        totalBytes: total is int && total > 0 ? total : null,
      );
    } catch (_) {
      _accountInfo = null;
      rethrow;
    }
  }

  /// Quark's rendition names, best first.
  static const List<String> renditions = ['4k', '2k', 'super', 'high', 'normal', 'low'];

  @override
  List<String> get variantOrder => renditions;
  static const Duration _variantLifetime = Duration(minutes: 20);

  @override
  StorageKind get kind => StorageKind.quark;

  @override
  Future<List<StreamVariant>> streamVariants(StorageEntry entry, {bool forceRefresh = false}) async {
    final fid = entry.id ?? (await stat(entry.path)).id!;
    return _loadVariants(fid, forceRefresh: forceRefresh);
  }

  Future<List<StreamVariant>> _loadVariants(String fid, {required bool forceRefresh}) async {
    final cached = _variants[fid];
    if (!forceRefresh && cached != null && cached.expiresAt.isAfter(clock.now())) return cached.variants;

    final (rows, headers) = await _transport.playInfo(fid, _api);
    final expiresAt = clock.now().add(_variantLifetime);
    final variants = <StreamVariant>[];
    StorageLink? bestRawLink;
    var bestRawRank = renditions.length + 1;

    int rankId(String id) {
      final index = renditions.indexOf(id);
      return index < 0 ? renditions.length : index;
    }

    for (final row in rows) {
      if (row is! Map || row['accessable'] == false) continue;
      final id = row['resolution'];
      final info = row['video_info'];
      final link = info is Map ? info['url'] : null;
      final url = link is String ? Uri.tryParse(link) : null;
      if (id is! String || url == null || !url.hasScheme) continue;
      if (variants.any((v) => v.id == id)) continue;
      final width = info['width'];
      final height = info['height'];
      final format = info['format'];
      final isHls = url.path.toLowerCase().endsWith('.m3u8') || (format is String && format.contains('m3u8'));
      variants.add(
        StreamVariant(
          id: id,
          url: url,
          headers: headers,
          width: width is num ? width.toInt() : null,
          height: height is num ? height.toInt() : null,
          isHls: isHls,
        ),
      );
      if (!isHls && row['trans_status'] == 'raw') {
        final rank = rankId(id);
        if (rank < bestRawRank) {
          bestRawRank = rank;
          bestRawLink = StorageLink(url, headers: headers, expiresAt: expiresAt);
        }
      }
    }

    variants.sort((a, b) => rankId(a.id).compareTo(rankId(b.id)));
    _variants[fid] = (variants: variants, expiresAt: expiresAt);
    if (bestRawLink != null) {
      _rawLinks[fid] = bestRawLink;
    } else {
      _rawLinks.remove(fid);
    }
    final summary = [for (final v in variants) '${v.id}:${v.isHls ? 'hls' : 'mp4'}'].join(',');
    appLogger.d(
      'Quark variants: mode=${_mode.name} accel=false '
      'member=${_lastMemberType ?? 'unknown'} '
      'count=${variants.length} [$summary]',
    );
    return variants;
  }

  @override
  Future<void> check() => _transport.check(_api, _folderIds[StoragePath.root]!);

  @override
  Future<DriveAccountSnapshot> probeAccount() async {
    final info = await accountInfo();
    return DriveAccountSnapshot(memberTier: info.memberType, usedBytes: info.usedBytes, totalBytes: info.totalBytes);
  }

  @override
  void seedAccountSnapshot(DriveAccountSnapshot snapshot) => seedMemberType(snapshot.memberTier);

  @override
  Future<List<StorageEntry>> list(String path, {StorageEntry? parent}) async {
    final normalized = StoragePath.normalize(path);
    final folderId = parent?.id ?? await _resolveFolderId(normalized);
    return _listFolder(normalized, folderId);
  }

  Future<List<({StorageEntry entry, String parentId, int updatedAt})>> searchUpdatedPage(
    int page, {
    int size = searchPageSize,
  }) async {
    final response = await _api(
      'GET',
      '/file/search',
      query: {'q': '', 'cat': 'video', '_sort': 'updated_at:desc', '_page': '$page', '_size': '$size'},
    );
    return [
      for (final row in _fileRows(response))
        if (row['updated_at'] case final num updatedAt when updatedAt > 0)
          (
            entry: _entryFromRow(StoragePath.root, row) ?? (throw _invalidFileResponse),
            parentId: row['pdir_fid'] is String ? row['pdir_fid'] as String : '',
            updatedAt: updatedAt.toInt(),
          )
        else
          throw _invalidFileResponse,
    ];
  }

  Future<List<({String id, String name})>> folderAncestry(String id) async {
    if (id == defaultRootFolderId) return const [];
    final response = await _folderPage(id, 1, size: 1, fetchFullPath: true);
    final data = response['data'];
    final rows = data is Map ? data['full_path'] : null;
    if (rows is! List) throw _invalidFileResponse;
    final ancestry = <({String id, String name})>[];
    for (final row in rows) {
      if (row is! Map) throw _invalidFileResponse;
      if (row['fid'] == defaultRootFolderId) continue;
      final entry = _entryFromRow(StoragePath.root, row);
      if (entry == null) throw _invalidFileResponse;
      ancestry.add((id: entry.id!, name: entry.name));
    }
    if (ancestry.lastOrNull?.id != id) throw _invalidFileResponse;
    return ancestry;
  }

  static const _invalidFileResponse = StorageException(StorageErrorKind.other, 'Quark: invalid file response');

  List<Map> _fileRows(Map<String, dynamic> response) {
    final data = response['data'];
    final rows = data is Map ? data['list'] : null;
    if (rows is! List || rows.any((row) => row is! Map)) throw _invalidFileResponse;
    return rows.cast<Map>();
  }

  @override
  Future<StorageEntry> stat(String path) async {
    final normalized = StoragePath.normalize(path);
    if (normalized == StoragePath.root) {
      return StorageEntry(path: StoragePath.root, name: '', isDirectory: true, id: _folderIds[StoragePath.root]);
    }
    final siblings = await list(StoragePath.parent(normalized));
    for (final entry in siblings) {
      if (entry.path == normalized) return entry;
    }
    throw StorageException(StorageErrorKind.notFound, 'Not found: $normalized');
  }

  /// Resolve the current file version before a Windows download is bound to
  /// it. A subsequent GET must also obtain a fresh origin link for that file.
  Future<StorageEntry> refreshDownloadEntry(String path) async {
    final entry = await stat(path);
    _links.remove(entry.id);
    _rawLinks.remove(entry.id);
    _playbackCache.evictFile(entry.id ?? entry.path);
    return entry;
  }

  @override
  bool get playbackPrefetchEnabled => false;

  @override
  bool get nativeStreamEnabled => true;

  @override
  Future<DirectPlaybackSource> resolveDirectPlayback(StorageEntry entry, {bool forceRefresh = false}) async {
    final totalSize = entry.size ?? (await stat(entry.path)).size ?? 0;
    final link = await _linkFor(entry, forceRefresh: forceRefresh, preferRawPlay: _transport.prefersRawPlayInfo);
    // Multi-connection playback buffering is disabled in this release; always
    // stream over a single connection regardless of membership or legacy config.
    return DirectPlaybackSource(
      link: link,
      totalSize: totalSize,
      profile: DriveTransferProfile(
        minConnections: 1,
        maxConnections: 1,
        windowBytes: Platform.isAndroid ? 16 * 1024 * 1024 : 24 * 1024 * 1024,
        minSegmentBytes: 2 * 1024 * 1024,
        maxSegmentBytes: 16 * 1024 * 1024,
        directMaxRangeBytes: _directMaxRangeBytes,
        allowRuntimeMaxUpgrade: false,
        userAgent: _transport.userAgent,
      ),
    );
  }

  @override
  Stream<List<int>> openReadVariantPlayback({
    required String cacheKey,
    required PlaybackConnectionCounter connections,
    required Future<({Uri url, Map<String, String> headers})> Function({required bool forceRefresh}) resolve,
    required int start,
    required int end,
    required int totalSize,
  }) {
    return _playbackCache.read(
      fileKey: cacheKey,
      connections: connections,
      resolve: ({required bool forceRefresh}) async {
        final resolved = await resolve(forceRefresh: forceRefresh);
        return StorageLink(resolved.url, headers: resolved.headers);
      },
      start: start,
      end: end,
      totalSize: totalSize,
    );
  }

  @override
  Stream<List<int>> openRead(StorageEntry entry, {int start = 0, int? end}) {
    return _reader.read(
      ({required bool forceRefresh}) => _linkFor(entry, forceRefresh: forceRefresh),
      start: start,
      end: end,
      expectedSize: end == null ? entry.size : null,
    );
  }

  @override
  Stream<List<int>> openReadParallel(
    StorageEntry entry, {
    int start = 0,
    required int end,
    required int connections,
    required int chunkSize,
  }) async* {
    QuarkAccountInfo? account;
    try {
      account = await accountInfo();
    } on StorageException {
      // Membership can be temporarily unavailable even if the file is readable.
      // Use the standard range until the tier can be confirmed.
    }
    final options = QuarkDownloadTier.forAccount(account).options;
    yield* _reader.read(
      ({required bool forceRefresh}) => _linkFor(entry, forceRefresh: forceRefresh),
      start: start,
      end: end,
      connections: options.effectiveConnections,
      chunkSize: options.effectiveChunkSize,
      expectedSize: entry.size,
    );
  }

  Future<String> _resolveFolderId(String path) async {
    final known = _folderIds[path];
    if (known != null) return known;

    // Walk down from the deepest ancestor whose id is already known.
    final segments = StoragePath.segments(path);
    var depth = segments.length - 1;
    while (depth > 0 && !_folderIds.containsKey('/${segments.sublist(0, depth).join('/')}')) {
      depth--;
    }
    for (var i = depth; i < segments.length; i++) {
      final parentPath = i == 0 ? StoragePath.root : '/${segments.sublist(0, i).join('/')}';
      await _listFolder(parentPath, _folderIds[parentPath]!);
      final childPath = '/${segments.sublist(0, i + 1).join('/')}';
      if (!_folderIds.containsKey(childPath)) {
        throw StorageException(StorageErrorKind.notFound, 'Not found: $childPath');
      }
    }
    return _folderIds[path]!;
  }

  Future<List<StorageEntry>> _listFolder(String path, String folderId) async {
    final entries = <StorageEntry>[];
    for (var page = 1; ; page++) {
      final json = await _folderPage(folderId, page);
      final rows = _fileRows(json);
      for (final row in rows) {
        final entry = _entryFromRow(path, row);
        if (entry == null) continue;
        entries.add(entry);
        if (entry.isDirectory) _folderIds[entry.path] = entry.id!;
      }
      final metadata = json['metadata'];
      final total = metadata is Map && metadata['_total'] is num ? (metadata['_total'] as num).toInt() : null;
      if (rows.length < _pageSize || (total != null && page * _pageSize >= total)) break;
    }
    return entries;
  }

  Future<Map<String, dynamic>> _folderPage(
    String folderId,
    int page, {
    int size = _pageSize,
    bool fetchFullPath = false,
  }) {
    return _api(
      'GET',
      '/file/sort',
      query: {
        'pdir_fid': folderId,
        '_size': '$size',
        '_page': '$page',
        '_fetch_total': '1',
        '_sort': 'file_type:asc,file_name:asc',
        if (fetchFullPath) '_fetch_full_path': '1',
      },
    );
  }

  StorageEntry? _entryFromRow(String parentPath, Map<dynamic, dynamic> row) {
    final fid = row['fid'];
    final name = row['file_name'];
    if (fid is! String || fid.isEmpty || name is! String || name.isEmpty) return null;
    // A name that would change meaning when normalized cannot be addressed by path.
    if (name == '.' || name == '..' || name.contains('/') || name.contains('\\')) return null;
    final isFile = row['dir'] is bool ? row['dir'] == false : row['file'] == true;
    final createdAt = row['created_at'];
    final updatedAt = row['updated_at'];
    final size = row['size'];
    final md5 = row['md5'];
    return StorageEntry(
      path: StoragePath.join(parentPath, name),
      name: name,
      isDirectory: !isFile,
      size: isFile && size is num ? size.toInt() : null,
      createdAt: createdAt is num && createdAt > 0 ? DateTime.fromMillisecondsSinceEpoch(createdAt.toInt()) : null,
      modifiedAt: updatedAt is num ? DateTime.fromMillisecondsSinceEpoch(updatedAt.toInt()) : null,
      id: fid,
      contentHash: isFile && md5 is String && md5.isNotEmpty ? md5 : null,
    );
  }

  Future<StorageLink> _linkFor(StorageEntry entry, {required bool forceRefresh, bool preferRawPlay = false}) async {
    final fid = entry.id ?? (await stat(entry.path)).id!;
    if (forceRefresh) {
      _links.remove(fid);
      _rawLinks.remove(fid);
    } else {
      if (preferRawPlay && _transport.prefersRawPlayInfo) {
        final raw = _rawLinks[fid];
        if (raw != null && raw.expiresAt!.isAfter(clock.now())) {
          return StorageLink(raw.url, headers: await _transport.refreshHeaders(raw.headers), expiresAt: raw.expiresAt);
        }
        final cached = _links[fid];
        final variantsCached = _variants[fid]?.expiresAt.isAfter(clock.now()) ?? false;
        if (variantsCached && cached != null && cached.expiresAt!.isAfter(clock.now())) {
          return StorageLink(
            cached.url,
            headers: await _transport.refreshHeaders(cached.headers),
            expiresAt: cached.expiresAt,
          );
        }
      } else {
        final cached = _links[fid];
        if (cached != null && cached.expiresAt!.isAfter(clock.now())) {
          // Session cookies or signed tokens may have rotated since caching.
          return StorageLink(
            cached.url,
            headers: await _transport.refreshHeaders(cached.headers),
            expiresAt: cached.expiresAt,
          );
        }
        if (_transport.prefersRawPlayInfo) {
          final raw = _rawLinks[fid];
          if (raw != null && raw.expiresAt!.isAfter(clock.now())) {
            return StorageLink(
              raw.url,
              headers: await _transport.refreshHeaders(raw.headers),
              expiresAt: raw.expiresAt,
            );
          }
        }
      }
    }

    if (preferRawPlay && _transport.prefersRawPlayInfo) {
      final variantsCached = !forceRefresh && (_variants[fid]?.expiresAt.isAfter(clock.now()) ?? false);
      if (!variantsCached) {
        try {
          await _loadVariants(fid, forceRefresh: forceRefresh);
        } on StorageException catch (e) {
          if (e.kind == StorageErrorKind.unauthorized || e.kind == StorageErrorKind.rateLimited) {
            rethrow;
          }
        }
      }
      final raw = _rawLinks[fid];
      if (raw != null) {
        appLogger.d(
          'Quark link: mode=${_mode.name} source=raw_play accel=false '
          'member=${_lastMemberType ?? 'unknown'} host=${raw.url.host}',
        );
        return StorageLink(raw.url, headers: await _transport.refreshHeaders(raw.headers), expiresAt: raw.expiresAt);
      }
    }

    try {
      final (uri, headers) = await _transport.downloadLink(fid, _api);
      final link = StorageLink(uri, headers: headers, expiresAt: clock.now().add(_linkLifetime));
      _links[fid] = link;
      appLogger.d(
        'Quark link: mode=${_mode.name} source=download accel=false '
        'member=${_lastMemberType ?? 'unknown'} host=${uri.host}',
      );
      return link;
    } on StorageException catch (e) {
      if (preferRawPlay ||
          !_transport.prefersRawPlayInfo ||
          e.kind == StorageErrorKind.unauthorized ||
          e.kind == StorageErrorKind.rateLimited) {
        rethrow;
      }
      await _loadVariants(fid, forceRefresh: true);
      final raw = _rawLinks[fid];
      if (raw != null) {
        appLogger.d(
          'Quark link: mode=${_mode.name} source=raw_play accel=false '
          'member=${_lastMemberType ?? 'unknown'} host=${raw.url.host}',
        );
        return raw;
      }
      rethrow;
    }
  }

  Future<Map<String, dynamic>> _api(
    String method,
    String path, {
    Map<String, String> query = const {},
    Map<String, Object?>? body,
    Uri? base,
    List<String>? setCookies,
    // PC mode: WSG-encrypt the JSON body (play info needs this); send [cookie]
    // as the request's Cookie header (the play-scoped `__kuus`).
    bool wsgBody = false,
    String? cookie,
  }) async {
    final apiBase = base ?? _apiBase;
    final fileRequest = path == '/file/search' || path == '/file/sort';
    final firstSearch = QuarkScanLog.isManual && path == '/file/search' && query['_page'] == '1';
    final trace = fileRequest && (debugLoggingEnabled || QuarkScanLog.isManual);
    final timer = trace ? (Stopwatch()..start()) : null;
    final label = trace
        ? '$method $path mode=${_mode.name} page=${query['_page']} size=${query['_size']}'
              '${query['_fetch_full_path'] == '1' ? ' 目录祖先查询' : ''}'
        : '';
    void logRequest(String message) => firstSearch ? QuarkScanLog.event(message) : QuarkScanLog.detail(message);
    int? receivedStatus;
    num? receivedCode;
    var queuedMs = 0;
    final pending = _throttle.run(() async {
      queuedMs = timer?.elapsedMilliseconds ?? 0;
      final url = apiBase.replace(
        path: '${apiBase.path}$path',
        queryParameters: {...await _transport.baseQuery(), ...query},
      );
      final int status;
      final String text;
      try {
        final request = await _client.openUrl(method, url);
        request.headers
          ..set(HttpHeaders.refererHeader, quarkReferer)
          ..set(HttpHeaders.acceptHeader, 'application/json, text/plain, */*');
        await _transport.authorize(request, cookie: cookie);
        if (body != null) await _transport.writeBody(request, body, wsgBody: wsgBody);
        if (trace) logRequest('发送 $label');
        final response = await request.close().timeout(const Duration(seconds: 30));
        status = response.statusCode;
        receivedStatus = status;
        // Raw, because dart:io refuses to parse some of the values Quark sends.
        setCookies?.addAll(response.headers[HttpHeaders.setCookieHeader] ?? const []);
        _transport.absorbResponse(response);
        text = await utf8.decodeStream(response).timeout(const Duration(seconds: 30));
      } on SocketException catch (e) {
        throw StorageException(StorageErrorKind.network, 'Cannot reach Quark', cause: e);
      } on HandshakeException catch (e) {
        throw StorageException(StorageErrorKind.network, 'TLS handshake with Quark failed', cause: e);
      } on TimeoutException catch (e) {
        throw StorageException(StorageErrorKind.network, 'Quark request timed out', cause: e);
      } on HttpException catch (e) {
        throw StorageException(StorageErrorKind.network, e.message, cause: e);
      }

      Object? decoded;
      try {
        decoded = jsonDecode(text);
      } on FormatException {
        decoded = null;
      }
      final json = decoded is Map<String, dynamic> ? decoded : null;
      final code = json?['code'];
      if (code is num) receivedCode = code;
      final apiStatus = json?['status'];
      final failed =
          status >= 400 || json == null || (code is num && code != 0) || (apiStatus is num && apiStatus >= 400);
      if (!failed) return json;

      final message = json?['message'] is String ? json!['message'] as String : 'HTTP $status';
      var detail = 'Quark: $message';
      if (path == '/file/search' || path == '/file/sort') {
        final page = query['_page'];
        final operation = query['_fetch_full_path'] == '1' ? '$path (folder ancestry)' : path;
        final context = [operation, if (page != null) 'page $page', 'HTTP $status', if (code is num) 'code $code'];
        detail = '$detail [${context.join(', ')}]';
      }
      if (isDeviceLimitResponse(code, message)) {
        throw QuarkDeviceLimitException(rawDetail: detail);
      }
      throw StorageException(_errorKind(status, apiStatus, message), detail);
    });
    if (!trace) return pending;
    try {
      final json = await pending;
      final data = json['data'];
      final rows = data is Map ? data['list'] : null;
      logRequest(
        '响应 $label HTTP=$receivedStatus 条目=${rows is List ? rows.length : '未知'} 排队=${queuedMs}ms 总耗时=${timer!.elapsedMilliseconds}ms',
      );
      return json;
    } catch (error) {
      final kind = error is StorageException ? error.kind.name : error.runtimeType.toString();
      QuarkScanLog.warning(
        '失败 $label HTTP=${receivedStatus ?? '无响应'} code=${receivedCode ?? '-'} 错误=$kind 排队=${queuedMs}ms 总耗时=${timer!.elapsedMilliseconds}ms',
      );
      rethrow;
    }
  }

  static StorageErrorKind _errorKind(int httpStatus, Object? apiStatus, String message) {
    final effective = apiStatus is num && apiStatus >= 400 ? apiStatus.toInt() : httpStatus;
    if (effective == HttpStatus.unauthorized || message.toLowerCase().contains('require login')) {
      return StorageErrorKind.unauthorized;
    }
    if (effective == HttpStatus.tooManyRequests) return StorageErrorKind.rateLimited;
    if (effective == HttpStatus.notFound) return StorageErrorKind.notFound;
    return StorageErrorKind.other;
  }

  @override
  Future<void> close() async {
    _playbackCache.clear();
    _client.close(force: true);
  }
}
