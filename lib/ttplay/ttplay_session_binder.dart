import 'dart:async';
import 'dart:convert';
import 'dart:io' show SocketException;

import 'package:drift/drift.dart' show Variable;
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../aggregator/aggregator_provider.dart';
import '../iptv/iptv_provider.dart';
import '../library/deterministic_keys.dart';
import '../library/local_library_client.dart';
import '../library/scrapers/server_metadata_provider.dart';
import '../library_cloud/cloud_api_client.dart';
import '../library_cloud/cloud_external_mirror_store.dart';
import '../library_cloud/cloud_mount_mirror.dart';
import '../library_cloud/cloud_projection_engine.dart';
import '../library_cloud/projection_sync.dart';
import '../library_cloud/member_library_sync.dart';
import '../library_cloud/member_sync_outbox.dart';
import '../library_cloud/scan_session_runner.dart';
import '../library_cloud/source_repository.dart';
import '../media/ids.dart';
import '../media/library_change_event.dart';
import '../providers/multi_server_provider.dart';
import '../services/cloud_synced_settings_bridge.dart';
import '../services/multi_server_manager.dart';
import '../services/sync_config_store.dart';
import '../session/app_session_controller.dart';
import '../session/app_session_models.dart';
import '../utils/app_logger.dart';
import '../utils/library_content_notifier.dart';
import '../utils/platform_detector.dart';
import 'ttplay_admin_service.dart';
import 'ttplay_api_client.dart';
import 'ttplay_external_server_client.dart';
import 'ttplay_server_client.dart';

/// Synchronizes [AppSessionController] mode transitions (`offline` vs
/// `selfHosted`) with [MultiServerManager] and [MultiServerProvider].
class TtplaySessionBinder extends ChangeNotifier {
  TtplaySessionBinder({
    required this.sessionController,
    required this.serverManager,
    required this.localLibraryClient,
    this.syncConfigStore,
    this.settingsSyncBridge,
    bool Function()? isTv,
    this.httpClientFactory,
    this.onLocalLibraryMutated,
  }) : _isTv = isTv ?? PlatformDetector.isTV {
    sessionController.beforeAccountChange = _detachAccount;
    localLibraryClient.scrapeRunner?.hydrationProgress.addListener(_handleHydrationProgressChanged);
  }

  Future<void> _detachAccount() async {
    final previousScope = sessionController.selfHostedSession?.scopeKey;
    _syncGeneration++;
    final active = _activeSync;
    final pending = _cloudProjectionEngine?.closeForSessionChange();
    final memberPending = _memberLibrary?.close();
    final watchPending = _watchOutbox?.close();
    final refresh = _pendingProjectionRefresh;
    final removed = _directCloudExternalServerIds;
    _clearSelfHostedState(retainedScope: previousScope);
    _syncVisibleServerIds(includeLocal: true, removedDirectExternalIds: removed);
    await pending;
    await memberPending;
    await watchPending;
    await refresh;
    try {
      await active;
    } catch (_) {
      /* Old session disconnected during transition. */
    }
  }

  final AppSessionController sessionController;
  final MultiServerManager serverManager;
  final LocalLibraryClient localLibraryClient;
  final SyncConfigStore? syncConfigStore;
  final CloudSyncedSettingsBridge? settingsSyncBridge;
  final bool Function() _isTv;
  final http.Client Function()? httpClientFactory;
  final VoidCallback? onLocalLibraryMutated;

  MultiServerProvider? _multiServerProvider;
  IptvProvider? _iptvProvider;
  AggregatorProvider? _aggregatorProvider;
  TtplayApiClient? _apiClient;
  TtplayAdminService? _adminService;
  MemberSyncOutbox? _watchOutbox;
  MemberLibrarySync? _memberLibrary;
  CloudApiClient? _cloudApiClient;
  CloudSourceRepository? _cloudSourceRepository;
  CloudScanSessionRunner? _cloudScanRunner;
  CloudProjectionSyncClient? _cloudProjectionSync;
  CloudMountMirror? _cloudMountMirror;
  CloudProjectionEngine? _cloudProjectionEngine;
  TtplayServerClient? _primaryClient;
  List<TtplayExternalServerClient> _externalClients = const [];
  List<TtplayExternalServerSummary> _externalSummaries = const [];
  Set<String> _directCloudExternalServerIds = const {};
  final Set<String> _recentlyVerifiedExternalServerIds = <String>{};
  String? _boundSessionKey;
  Object? _lastExternalRefreshError;
  Object? _syncError;
  int _awaitingSync = 0;
  DateTime? _lastCompletedSync;
  Future<CloudSyncResult?>? _activeSync;
  bool _hasInitialConfigRefresh = false;
  bool get needsReauthentication => _syncError is CloudApiException && (_syncError as CloudApiException).isUnauthorized;
  bool get needsLibraryKey =>
      sessionController.selfHostedSession?.accountId != null &&
      sessionController.selfHostedSession?.masterKeyB64 == null;
  bool get hasCompletedSync => _lastCompletedSync != null;
  bool get hasSyncError => _syncError != null;
  bool get hasAwaitingSync => _awaitingSync > 0;
  String? get lastMatchConflict => _memberLibrary?.lastMatchConflict;

  void dismissMatchConflict(String notice) {
    if (_memberLibrary?.lastMatchConflict != notice) return;
    _memberLibrary?.lastMatchConflict = null;
    notifyListeners();
  }

  String get syncStatus {
    if (needsReauthentication) return '需要重新登录';
    if (isCloudProjectionSyncing) return '正在同步';
    if (_syncError is SocketException || _syncError is TimeoutException || _syncError is http.ClientException) {
      return '等待联网';
    }
    if (_syncError != null) return '同步未完成，等待重试';
    if (needsLibraryKey) return '媒体源密钥未解锁';
    if (_awaitingSync > 0) return '仍有 $_awaitingSync 项待同步';
    final last = _lastCompletedSync;
    if (last == null) return '等待同步';
    return '上次同步 ${last.hour.toString().padLeft(2, '0')}:${last.minute.toString().padLeft(2, '0')}';
  }

  /// Active restored-catalog poster/title hydration progress, if any.
  ({int completed, int total})? get catalogHydrationProgress {
    final hp = localLibraryClient.scrapeRunner?.hydrationProgress.value;
    if (hp != null && hp.active && hp.total > 0) {
      return (completed: hp.completed, total: hp.total);
    }
    return null;
  }

  void _handleHydrationProgressChanged() {
    if (!_disposed) notifyListeners();
  }

  Future<({int records, int mounts, int rejected})> pendingSummary() async {
    final scope = sessionController.selfHostedSession?.scopeKey;
    if (scope == null) return (records: 0, mounts: 0, rejected: 0);
    final row = await localLibraryClient.repository.database.customSelect(
      '''SELECT COUNT(*) + (SELECT COUNT(*) FROM library_items WHERE scope=? AND sync_mark IS NOT NULL) AS records,COUNT(failure) AS rejected,
        (SELECT COUNT(*) FROM member_mount_owners WHERE scope=? AND config_rev!=synced_config_rev) + (SELECT COUNT(*) FROM member_portable_credentials WHERE scope=? AND op IS NOT NULL) + (SELECT COUNT(*) FROM member_source_configs WHERE scope=? AND op IS NOT NULL) AS mounts
        FROM member_sync_outbox WHERE scope=?''',
      variables: List.filled(5, Variable.withString(scope)),
    ).getSingle();
    return (records: row.read<int>('records'), mounts: row.read<int>('mounts'), rejected: row.read<int>('rejected'));
  }

  Future<int> pendingMutationCount() async {
    final summary = await pendingSummary();
    return summary.records + summary.mounts;
  }

  int _syncGeneration = 0;
  bool _disposed = false;
  Future<void>? _pendingProjectionRefresh;
  Timer? _startupCloudSyncTimer;
  Timer? _batchSyncTimer;
  Timer? _postScanSyncTimer1;
  Timer? _postScanSyncTimer2;
  Timer? _memberSyncTimer;
  Timer? _catalogSyncDebounceTimer;
  Timer? _queuedResyncTimer;
  bool _resyncPending = false;
  static const Duration _memberSyncInterval = Duration(minutes: 1);

  DateTime? get lastRemoteScanStateAt => _memberLibrary?.lastRemoteScanStateAt;

  TtplayApiClient? get activeApiClient => _apiClient;
  TtplayAdminService? get adminService =>
      _apiClient == null ? null : (_adminService ??= TtplayAdminService(_apiClient!));
  CloudApiClient? get cloudApiClient => _cloudApiClient;
  CloudSourceRepository? get cloudSourceRepository => _cloudSourceRepository;
  CloudScanSessionRunner? get cloudScanRunner => _cloudScanRunner;
  CloudProjectionSyncClient? get cloudProjectionSync => _cloudProjectionSync;
  CloudMountMirror? get cloudMountMirror => _cloudMountMirror;
  CloudProjectionEngine? get cloudProjectionEngine => _cloudProjectionEngine;
  TtplayServerClient? get primaryClient => _primaryClient;
  List<TtplayExternalServerClient> get externalClients => List.unmodifiable(_externalClients);
  List<TtplayExternalServerSummary> get externalServerSummaries => List.unmodifiable(_externalSummaries);
  bool get isSelfHostedActive => _primaryClient != null || _cloudProjectionEngine != null;
  bool get isMediaLibraryV1Active => _cloudProjectionEngine != null && _primaryClient == null;
  bool get isCloudProjectionSyncing => _activeSync != null || _cloudProjectionEngine?.isSyncing == true;
  Object? get lastExternalRefreshError => _lastExternalRefreshError;

  static bool _isMediaLibraryV1(SelfHostedSession session) =>
      session.accountId != null && session.accountId!.isNotEmpty;

  void attachMultiServerProvider(MultiServerProvider provider) {
    _multiServerProvider = provider;
  }

  static String accountScopeKeyFor(SelfHostedSession session) => session.scopeKey;

  void attachIptvProvider(IptvProvider provider) {
    _iptvProvider = provider;
    final session = sessionController.selfHostedSession;
    if (sessionController.isSelfHosted && session != null) {
      unawaited(provider.setSessionScope(isSelfHosted: true, accountScopeKey: accountScopeKeyFor(session)));
    } else {
      unawaited(_restoreOfflineIptvScope(provider));
    }
  }

  void attachAggregatorProvider(AggregatorProvider provider) {
    _aggregatorProvider = provider;
    final session = sessionController.selfHostedSession;
    if (sessionController.isSelfHosted && session != null) {
      unawaited(provider.setSessionScope(isSelfHosted: true, accountScopeKey: accountScopeKeyFor(session)));
    } else {
      unawaited(_restoreOfflineAggregatorScope(provider));
    }
  }

  Future<void> _restoreOfflineAggregatorScope(AggregatorProvider provider) async {
    final row = await localLibraryClient.repository.database
        .customSelect('SELECT scope FROM member_sync_active WHERE singleton=1')
        .getSingleOrNull();
    if (_disposed || sessionController.isSelfHosted || _aggregatorProvider != provider) return;
    await provider.setSessionScope(isSelfHosted: false, accountScopeKey: row?.read<String>('scope'));
  }

  Future<void> _restoreOfflineIptvScope(IptvProvider provider) async {
    final row = await localLibraryClient.repository.database
        .customSelect('SELECT scope FROM member_sync_active WHERE singleton=1')
        .getSingleOrNull();
    if (_disposed || sessionController.isSelfHosted || _iptvProvider != provider) return;
    await provider.setSessionScope(isSelfHosted: false, accountScopeKey: row?.read<String>('scope'));
  }

  /// Synchronously binds the active self-hosted session before Frame 1 on cold start.
  ///
  /// For `media_library` v1 sessions, [localLibraryClient] remains registered as
  /// the unified library (combining local folders with cloud-projected items).
  void seedSelfHostedSynchronously(SelfHostedSession session) {
    if (_disposed) return;
    _syncGeneration++;
    unawaited(_iptvProvider?.setSessionScope(isSelfHosted: true, accountScopeKey: accountScopeKeyFor(session)));
    unawaited(_aggregatorProvider?.setSessionScope(isSelfHosted: true, accountScopeKey: accountScopeKeyFor(session)));
    if (_isMediaLibraryV1(session)) {
      final removedDirect = _directCloudExternalServerIds;
      _apiClient = null;
      _adminService = null;
      _primaryClient = null;
      _externalClients = const [];
      _externalSummaries = const [];
      _directCloudExternalServerIds = const {};
      _boundSessionKey = _sessionKeyFor(session);
      _lastExternalRefreshError = null;
      _bindCloudClients(session);
      configureLocalLibraryClientLabels(localLibraryClient);
      serverManager.clearSelfHostedServers();
      serverManager.registerLocalLibrary(localLibraryClient);
      _syncVisibleServerIds(includeLocal: true, removedDirectExternalIds: removedDirect);
      return;
    }

    final api = TtplayApiClient(
      baseUrl: session.serverUrl,
      accessToken: session.accessToken,
      httpClient: httpClientFactory?.call(),
    );
    final primary = TtplayServerClient(
      api: api,
      session: session,
      includePendingShelf: !_isTv(),
      onRawEvent: _handleRawSseEvent,
    );
    configureTtplayServerClientLabels(primary);

    final removedDirect = _directCloudExternalServerIds;
    _apiClient = api;
    _adminService = null;
    _bindCloudClients(session);
    _primaryClient = primary;
    _externalClients = const [];
    _externalSummaries = const [];
    _directCloudExternalServerIds = const {};
    _boundSessionKey = _sessionKeyFor(session);
    _lastExternalRefreshError = null;

    serverManager.unregisterLocalLibrary();
    serverManager.registerSelfHostedServers(primary, const []);
    _syncVisibleServerIds(includeLocal: false, removedDirectExternalIds: removedDirect);
  }

  /// Reconciles server registrations with the current [AppSessionController] state.
  Future<void> syncFromSession({
    bool refreshExternalServers = true,
    bool awaitCloudSync = true,
    Duration cloudSyncDelay = Duration.zero,
  }) async {
    if (_disposed) return;
    final gen = ++_syncGeneration;

    if (sessionController.isSelfHosted && sessionController.selfHostedSession != null) {
      final session = sessionController.selfHostedSession!;
      unawaited(_iptvProvider?.setSessionScope(isSelfHosted: true, accountScopeKey: accountScopeKeyFor(session)));
      unawaited(_aggregatorProvider?.setSessionScope(isSelfHosted: true, accountScopeKey: accountScopeKeyFor(session)));
      final sessionKey = _sessionKeyFor(session);
      if (_isMediaLibraryV1(session)) {
        final needsRebind = _cloudProjectionEngine == null || _boundSessionKey != sessionKey || _primaryClient != null;
        if (needsRebind) {
          final removedDirect = _directCloudExternalServerIds;
          _apiClient?.close();
          _apiClient = null;
          _adminService = null;
          _primaryClient = null;
          _externalClients = const [];
          _externalSummaries = const [];
          _directCloudExternalServerIds = const {};
          _boundSessionKey = sessionKey;
          _lastExternalRefreshError = null;
          _bindCloudClients(session);
          configureLocalLibraryClientLabels(localLibraryClient);
          serverManager.clearSelfHostedServers();
          await localLibraryClient.refreshMounts();
          if (_disposed || gen != _syncGeneration) return;
          serverManager.registerLocalLibrary(localLibraryClient);
          _syncVisibleServerIds(includeLocal: true, removedDirectExternalIds: removedDirect);
          if (!_disposed) notifyListeners();
        } else {
          await localLibraryClient.refreshMounts();
          if (_disposed || gen != _syncGeneration) return;
        }
        if (refreshExternalServers) {
          _startupCloudSyncTimer?.cancel();
          _startupCloudSyncTimer = null;
          if (awaitCloudSync) {
            try {
              await syncCloudProjection(full: false);
            } catch (e) {
              appLogger.w('Initial media_library cloud projection sync failed: $e');
              if (!_disposed) {
                unawaited(localLibraryClient.mountManager.probeAll());
              }
            }
          } else if (cloudSyncDelay > Duration.zero) {
            _startupCloudSyncTimer = Timer(cloudSyncDelay, () {
              _startupCloudSyncTimer = null;
              if (_disposed || gen != _syncGeneration) return;
              unawaited(_triggerSafeIncrementalProjection());
            });
          } else {
            unawaited(_triggerSafeIncrementalProjection());
          }
        }
        return;
      }

      if (_primaryClient == null || _boundSessionKey != sessionKey) {
        final api = TtplayApiClient(
          baseUrl: session.serverUrl,
          accessToken: session.accessToken,
          httpClient: httpClientFactory?.call(),
        );
        final primary = TtplayServerClient(
          api: api,
          session: session,
          includePendingShelf: !_isTv(),
          onRawEvent: _handleRawSseEvent,
        );
        configureTtplayServerClientLabels(primary);

        final removedDirect = _directCloudExternalServerIds;
        _apiClient = api;
        _adminService = null;
        _bindCloudClients(session);
        _primaryClient = primary;
        _externalClients = const [];
        _externalSummaries = const [];
        _directCloudExternalServerIds = const {};
        _boundSessionKey = sessionKey;
        _lastExternalRefreshError = null;

        serverManager.unregisterLocalLibrary();
        serverManager.registerSelfHostedServers(primary, const []);
        _syncVisibleServerIds(includeLocal: false, removedDirectExternalIds: removedDirect);
        if (!_disposed) notifyListeners();
      }
      if (refreshExternalServers) {
        if (awaitCloudSync) {
          await this.refreshExternalServers();
        } else {
          unawaited(
            this.refreshExternalServers().catchError((Object e) {
              appLogger.w('Background external server refresh failed: $e');
            }),
          );
        }
      }
      return;
    }

    if (sessionController.isOffline) {
      final removedDirect = _directCloudExternalServerIds;
      final active = await localLibraryClient.repository.database
          .customSelect('SELECT scope FROM member_sync_active WHERE singleton=1')
          .getSingleOrNull();
      if (_disposed || gen != _syncGeneration) return;
      _clearSelfHostedState(retainedScope: active?.read<String>('scope'));
      configureLocalLibraryClientLabels(localLibraryClient);
      await localLibraryClient.refreshMounts();
      if (_disposed || gen != _syncGeneration) return;
      serverManager.registerLocalLibrary(localLibraryClient);
      _syncVisibleServerIds(includeLocal: true, removedDirectExternalIds: removedDirect);
      if (!_disposed) notifyListeners();
      return;
    }

    // Logged out to mode selection: drop self-hosted clients while leaving any
    // previously registered LocalLibraryClient intact for Setup/Auth flows.
    final removedDirect = _directCloudExternalServerIds;
    final active = await localLibraryClient.repository.database
        .customSelect('SELECT scope FROM member_sync_active WHERE singleton=1')
        .getSingleOrNull();
    if (_disposed || gen != _syncGeneration) return;
    _clearSelfHostedState(retainedScope: active?.read<String>('scope'));
    _syncVisibleServerIds(includeLocal: true, removedDirectExternalIds: removedDirect);
    if (!_disposed) notifyListeners();
  }

  /// Refreshes the list of enabled external Emby/Jellyfin servers proxied
  /// through the active `ttplay-server`.
  Future<void> refreshExternalServers() async {
    if (_disposed) return;
    final api = _apiClient;
    final primary = _primaryClient;
    if (api == null || primary == null) return;
    final gen = _syncGeneration;

    try {
      final summaries = await api.fetchExternalServers();
      if (_disposed || gen != _syncGeneration || !identical(_apiClient, api) || !identical(_primaryClient, primary)) {
        return;
      }
      final enabled = summaries.where((s) => s.enabled && s.id.isNotEmpty).toList(growable: false);
      final clients = [for (final s in enabled) TtplayExternalServerClient(api: api, server: s)];
      _externalSummaries = summaries;
      _externalClients = clients;
      _lastExternalRefreshError = null;
      serverManager.registerSelfHostedServers(primary, clients);
      _syncVisibleServerIds(includeLocal: false);
      if (!_disposed) notifyListeners();
    } catch (e) {
      if (_disposed || gen != _syncGeneration || !identical(_apiClient, api)) return;
      _lastExternalRefreshError = e;
      appLogger.w('Failed to refresh ttplay-server external servers: $e');
      if (!_disposed) notifyListeners();
    }
  }

  void _handleRawSseEvent(String event, Map<String, dynamic> data) {
    if (event == 'ext_servers_changed' && !_disposed) {
      unawaited(refreshExternalServers());
    }
  }

  /// Triggers a cloud-to-local snapshot or incremental projection sync for the
  /// active `media_library` v1 session, mounts any decrypted cloud Emby /
  /// Jellyfin servers directly, and refreshes [localLibraryClient].
  Future<CloudSyncResult?> syncCloudProjection({
    bool full = false,
    bool refreshConfig = false,
    bool queueIfBusy = false,
  }) {
    final current = _activeSync;
    if (current != null) {
      if (queueIfBusy) _resyncPending = true;
      return current;
    }
    final engine = _cloudProjectionEngine;
    if (_disposed || engine == null) return Future.value(null);
    final boundToken = sessionController.selfHostedSession?.accessToken;
    final future = _runProjection(full: full, refreshConfig: refreshConfig)
        .then(
          (result) {
            if (identical(_cloudProjectionEngine, engine)) {
              _syncError = null;
              _lastCompletedSync = DateTime.now();
              _hasInitialConfigRefresh = true;
            }
            return result;
          },
          onError: (Object error, StackTrace stack) {
            if (identical(_cloudProjectionEngine, engine)) {
              _syncError = error;
              if (error is CloudApiException && error.isUnauthorized) {
                Timer.run(() async {
                  if (_disposed ||
                      sessionController.isBusy ||
                      sessionController.selfHostedSession?.accessToken != boundToken) {
                    return;
                  }
                  try {
                    await sessionController.selectOfflineMode(requireRenewal: true);
                    await syncFromSession();
                  } catch (e) {
                    appLogger.w('Could not lock expired member session: $e');
                  }
                });
              }
            }
            Error.throwWithStackTrace(error, stack);
          },
        )
        .whenComplete(() {
          if (identical(_cloudProjectionEngine, engine)) {
            _activeSync = null;
            if (!_disposed) {
              notifyListeners();
              if (_resyncPending) {
                _resyncPending = false;
                _queuedResyncTimer?.cancel();
                _queuedResyncTimer = Timer(const Duration(milliseconds: 200), () {
                  _queuedResyncTimer = null;
                  unawaited(_triggerSafeIncrementalProjection());
                });
              }
            }
          }
        });
    _activeSync = future;
    notifyListeners();
    return future;
  }

  Future<CloudSyncResult?> _runProjection({bool full = false, bool refreshConfig = false}) async {
    final engine = _cloudProjectionEngine;
    if (engine == null || _disposed) return null;
    final totalSw = Stopwatch()..start();
    final engineSw = Stopwatch()..start();
    unawaited(sessionController.refreshAccountProfile());
    final shouldRefreshConfig = full || refreshConfig || !_hasInitialConfigRefresh;
    final member = _memberLibrary;
    await member?.run(refreshConfig: shouldRefreshConfig);
    if (_disposed || engine != _cloudProjectionEngine) return null;
    final res = full ? await engine.syncFullSnapshot() : await engine.syncIncremental(refreshKv: shouldRefreshConfig);
    await _watchOutbox?.drain();
    final engineMs = engineSw.elapsedMilliseconds;
    var pendingWaitMs = 0;
    var mountExternalMs = 0;
    var refreshMountsMs = 0;
    final libraryChanged =
        member?.changed == true ||
        res.fullReset ||
        res.hasChanges ||
        res.itemsProjected > 0 ||
        res.filesProjected > 0 ||
        res.emptyShellsPruned > 0;
    if (!_disposed && identical(engine, _cloudProjectionEngine)) {
      final pending = _pendingProjectionRefresh;
      if (pending != null) {
        final sw = Stopwatch()..start();
        await pending;
        pendingWaitMs = sw.elapsedMilliseconds;
      } else if (full || libraryChanged) {
        final extSw = Stopwatch()..start();
        await _mountDirectCloudExternalServers();
        mountExternalMs = extSw.elapsedMilliseconds;
        final mountsSw = Stopwatch()..start();
        await localLibraryClient.refreshMounts();
        refreshMountsMs = mountsSw.elapsedMilliseconds;
        if (!_disposed) {
          unawaited(localLibraryClient.mountManager.probeAll());
        }
        if (libraryChanged) {
          _notifyLocalLibraryMutated();
        }
        notifyListeners();
      }
      if (libraryChanged || full) {
        final runner = localLibraryClient.scrapeRunner;
        if (runner != null) {
          unawaited(
            runner
                .hydratePendingRestoredCatalog(onBatchApplied: () => localLibraryClient.onPostersRestored?.call())
                .catchError((Object e) {
                  appLogger.d('Proactive restored poster hydration deferred: $e');
                  return false;
                }),
          );
        }
      }
    }
    appLogger.d(
      'TtplayBinder timing (syncCloudProjection): full=$full total=${totalSw.elapsedMilliseconds}ms '
      'engine=${engineMs}ms pendingWait=${pendingWaitMs}ms mountExternal=${mountExternalMs}ms '
      'refreshMounts=${refreshMountsMs}ms hasChanges=${res.hasChanges}',
    );
    if (identical(engine, _cloudProjectionEngine)) _awaitingSync = await pendingMutationCount();
    return res;
  }

  Future<void> _refreshProjectedLibrary() {
    final existing = _pendingProjectionRefresh;
    if (existing != null) return existing;
    late final Future<void> f;
    f = () async {
      final totalSw = Stopwatch()..start();
      var mountExternalMs = 0;
      var refreshMountsMs = 0;
      try {
        if (_disposed) return;
        final extSw = Stopwatch()..start();
        await _mountDirectCloudExternalServers();
        mountExternalMs = extSw.elapsedMilliseconds;
        final mountsSw = Stopwatch()..start();
        await localLibraryClient.refreshMounts();
        refreshMountsMs = mountsSw.elapsedMilliseconds;
        if (_disposed) return;
        unawaited(localLibraryClient.mountManager.probeAll());
        _notifyLocalLibraryMutated();
        notifyListeners();
        appLogger.d(
          'TtplayBinder timing (_refreshProjectedLibrary): total=${totalSw.elapsedMilliseconds}ms '
          'mountExternal=${mountExternalMs}ms refreshMounts=${refreshMountsMs}ms',
        );
      } finally {
        if (identical(_pendingProjectionRefresh, f)) {
          _pendingProjectionRefresh = null;
        }
      }
    }();
    _pendingProjectionRefresh = f;
    return f;
  }

  void _notifyLocalLibraryMutated() {
    onLocalLibraryMutated?.call();
    LibraryContentNotifier().notifyChanged(
      LibraryChangeEvent(serverId: ServerId(LocalLibraryClient.localServerId), itemsAdded: true, itemsUpdated: true),
    );
  }

  void _handleCloudRunnerChanged() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  void _cancelCloudSyncTimers() {
    _startupCloudSyncTimer?.cancel();
    _startupCloudSyncTimer = null;
    _batchSyncTimer?.cancel();
    _batchSyncTimer = null;
    _postScanSyncTimer1?.cancel();
    _postScanSyncTimer1 = null;
    _postScanSyncTimer2?.cancel();
    _postScanSyncTimer2 = null;
    _memberSyncTimer?.cancel();
    _memberSyncTimer = null;
    _catalogSyncDebounceTimer?.cancel();
    _catalogSyncDebounceTimer = null;
    _queuedResyncTimer?.cancel();
    _queuedResyncTimer = null;
  }

  void scheduleCatalogSync({Duration delay = const Duration(seconds: 2)}) {
    if (_disposed || _cloudProjectionEngine == null) return;
    _catalogSyncDebounceTimer?.cancel();
    _catalogSyncDebounceTimer = Timer(delay, () {
      _catalogSyncDebounceTimer = null;
      unawaited(_triggerSafeIncrementalProjection(queueIfBusy: true));
    });
  }

  void _startMemberSyncTimer() {
    _memberSyncTimer?.cancel();
    if (_disposed || _cloudProjectionEngine == null) return;
    _memberSyncTimer = Timer.periodic(_memberSyncInterval, (_) {
      if (_memberLibrary != null) unawaited(_triggerSafeIncrementalProjection());
    });
  }

  Future<void> _triggerSafeIncrementalProjection({bool queueIfBusy = false}) async {
    if (_disposed || _cloudProjectionEngine == null) return;
    try {
      await syncCloudProjection(full: false, queueIfBusy: queueIfBusy);
    } catch (e) {
      appLogger.d('Background cloud projection sync skipped: $e');
      if (!_disposed) {
        unawaited(localLibraryClient.mountManager.probeAll());
      }
    }
  }

  void markCloudSourceRecentlyVerified({String? sourceId, String? externalServerMachineId}) {
    if (sourceId != null && sourceId.isNotEmpty) {
      _cloudMountMirror?.markSourceRecentlyVerified(sourceId);
    }
    if (externalServerMachineId != null && externalServerMachineId.isNotEmpty) {
      _recentlyVerifiedExternalServerIds.add(externalServerMachineId);
    }
  }

  String? externalServerIdForCloudSource(String sourceId) {
    final mirror = _cloudMountMirror;
    if (mirror == null) return null;
    final targetId = 'cloud-$sourceId';
    for (final conn in mirror.lastExternalConnections) {
      if (conn.id == targetId) return conn.serverMachineId;
    }
    return null;
  }

  Future<void> probeCloudReachability() async {
    if (_disposed) return;
    await Future.wait([
      localLibraryClient.mountManager.probeAll(force: true),
      serverManager.probeSelfHostedExternals(),
    ]);
  }

  /// Registers decrypted cloud `emby` / `jellyfin` sources as direct
  /// MediaBrowser clients on [serverManager] (no server relay), defaulting
  /// unverified endpoints to offline until async probing confirms reachability.
  Future<void> _mountDirectCloudExternalServers() async {
    final mirror = _cloudMountMirror;
    if (mirror == null || _disposed || !isMediaLibraryV1Active) return;
    final previousDirectIds = _directCloudExternalServerIds;
    final conns = mirror.lastExternalConnections;
    final seedOnline = <String>{..._recentlyVerifiedExternalServerIds, ...mirror.consumeSeededExternalServerIds()};
    _recentlyVerifiedExternalServerIds.clear();

    await serverManager.syncDirectCloudExternalConnections(conns, seedOnlineServerIds: seedOnline);
    if (_disposed || !identical(mirror, _cloudMountMirror)) return;
    _directCloudExternalServerIds = {for (final c in conns) c.serverMachineId};
    _syncVisibleServerIds(
      includeLocal: true,
      removedDirectExternalIds: previousDirectIds.difference(_directCloudExternalServerIds),
    );
  }

  void _bindCloudClients(SelfHostedSession session) {
    _cancelCloudSyncTimers();
    _cloudProjectionEngine?.stopListeningEvents();
    _cloudScanRunner?.removeListener(_handleCloudRunnerChanged);
    _cloudScanRunner?.dispose();
    _cloudApiClient?.close();
    final cloudApi = CloudApiClient(
      baseUrl: session.serverUrl,
      accessToken: session.accessToken,
      httpClient: httpClientFactory?.call(),
    );
    Uint8List? masterKeyProvider() {
      final raw = session.masterKeyB64;
      if (raw == null || raw.isEmpty) return null;
      try {
        return Uint8List.fromList(base64Decode(raw));
      } catch (_) {
        return null;
      }
    }

    final repo = CloudSourceRepository(api: cloudApi, masterKeyProvider: masterKeyProvider, keyEpoch: session.keyEpoch);
    final key = masterKeyProvider();
    final device = session.deviceId;
    _memberLibrary = key != null && key.length == 32 && device != null && session.accountId != null
        ? MemberLibrarySync(
            localLibraryClient.repository.database,
            localLibraryClient.mountManager,
            cloudApi,
            session.scopeKey,
            device,
            key,
          )
        : null;
    final syncClient = CloudProjectionSyncClient(cloudApi, memberOnly: true);
    final mirror = CloudMountMirror(
      sourceRepository: repo,
      mountRegistry: localLibraryClient.mountManager.registry,
      mountManager: localLibraryClient.mountManager,
      externalMirrorStore: CloudExternalMirrorStore(localLibraryClient.repository.database),
      accountScopeKey: accountScopeKeyFor(session),
    );
    final engine = CloudProjectionEngine(
      db: localLibraryClient.repository.database,
      syncClient: syncClient,
      mountMirror: mirror,
      syncConfigStore: syncConfigStore,
      onLibraryUpdated: () {
        if (!_disposed) {
          unawaited(_refreshProjectedLibrary());
        }
      },
      onMemberLibraryChanged: () => unawaited(_triggerSafeIncrementalProjection(queueIfBusy: true)),
      onUserDataUpdated: () {
        if (!_disposed) {
          _notifyLocalLibraryMutated();
        }
      },
      onSyncStateChanged: (_) {
        if (!_disposed) {
          notifyListeners();
        }
      },
    );
    final runner = CloudScanSessionRunner(
      api: cloudApi,
      onBatchCommitted: (_, added, changed) {
        if (_disposed || (added == 0 && changed == 0)) return;
        if (_batchSyncTimer?.isActive == true) return;
        _batchSyncTimer = Timer(const Duration(seconds: 4), () {
          _batchSyncTimer = null;
          unawaited(_triggerSafeIncrementalProjection());
        });
      },
      onScanFinished: (summary) {
        if (_disposed) return;
        _batchSyncTimer?.cancel();
        _batchSyncTimer = null;
        unawaited(_triggerSafeIncrementalProjection());
        if (summary.filesReported > 0) {
          _postScanSyncTimer1?.cancel();
          _postScanSyncTimer1 = Timer(const Duration(seconds: 3), () {
            _postScanSyncTimer1 = null;
            unawaited(_triggerSafeIncrementalProjection());
          });
          _postScanSyncTimer2?.cancel();
          _postScanSyncTimer2 = Timer(const Duration(seconds: 10), () {
            _postScanSyncTimer2 = null;
            unawaited(_triggerSafeIncrementalProjection());
          });
        }
      },
    )..addListener(_handleCloudRunnerChanged);

    _cloudApiClient = cloudApi;
    _cloudSourceRepository = repo;
    _cloudScanRunner = runner;
    _cloudProjectionSync = syncClient;
    _cloudMountMirror = mirror;
    _cloudProjectionEngine = engine;
    final metadata = ServerMetadataProvider.officialEndpoint(session);
    localLibraryClient.metadataServerUrl = metadata.serverUrl;
    localLibraryClient.metadataAccessToken = metadata.accessToken;
    final outbox = session.accountId == null
        ? null
        : MemberSyncOutbox(localLibraryClient.repository.database, cloudApi, session.scopeKey);
    _watchOutbox = outbox;
    _lastCompletedSync = null;
    _hasInitialConfigRefresh = false;
    final bridge = _CloudUserDataBridgeImpl(syncClient, engine, outbox, () async {
      if (!identical(_cloudProjectionEngine, engine)) return;
      if (_lastCompletedSync == null) await syncCloudProjection();
      if (identical(_cloudProjectionEngine, engine)) await outbox?.drain();
    });
    localLibraryClient.cloudUserDataBridge = bridge;
    final configStore = syncConfigStore;
    if (configStore != null) {
      configStore.cloudBridge = bridge;
      settingsSyncBridge?.attach(configStore);
    }
    if (session.accountId != null && session.accountId!.isNotEmpty) {
      engine.startListeningEvents();
      _startMemberSyncTimer();
    }
  }

  void _clearSelfHostedState({String? retainedScope}) {
    _activeSync = null;
    _syncError = null;
    _lastCompletedSync = null;
    _hasInitialConfigRefresh = false;
    _awaitingSync = 0;
    _resyncPending = false;
    final primaryRegistered = _primaryClient != null && serverManager.isSelfHostedServer(_primaryClient!.serverId);
    final staleApi = _apiClient;
    _cancelCloudSyncTimers();
    _cloudProjectionEngine?.stopListeningEvents();
    _cloudScanRunner?.removeListener(_handleCloudRunnerChanged);
    _cloudScanRunner?.dispose();
    settingsSyncBridge?.detach();
    syncConfigStore?.cloudBridge = null;
    localLibraryClient.cloudUserDataBridge = null;
    localLibraryClient.metadataServerUrl = ServerMetadataProvider.defaultOfficialMetadataUrl;
    localLibraryClient.metadataAccessToken = null;
    _cloudApiClient?.close();
    unawaited(_memberLibrary?.close());
    _memberLibrary = null;
    unawaited(_watchOutbox?.close());
    _watchOutbox = null;
    _cloudApiClient = null;
    _cloudSourceRepository = null;
    _cloudScanRunner = null;
    _cloudProjectionSync = null;
    _cloudMountMirror = null;
    _cloudProjectionEngine = null;
    _apiClient = null;
    _adminService = null;
    _primaryClient = null;
    _externalClients = const [];
    _externalSummaries = const [];
    _directCloudExternalServerIds = const {};
    _recentlyVerifiedExternalServerIds.clear();
    _boundSessionKey = null;
    _lastExternalRefreshError = null;
    unawaited(_iptvProvider?.setSessionScope(isSelfHosted: false, accountScopeKey: retainedScope));
    unawaited(_aggregatorProvider?.setSessionScope(isSelfHosted: false, accountScopeKey: retainedScope));
    serverManager.clearSelfHostedServers();
    if (!primaryRegistered) {
      staleApi?.close();
    }
  }

  void _syncVisibleServerIds({required bool includeLocal, Set<String> removedDirectExternalIds = const {}}) {
    final provider = _multiServerProvider;
    if (provider == null) return;
    final current = serverManager.visibleServerIds;
    if (current == null) return;
    final next = <String>{
      for (final id in current)
        if (id != TtplayServerClient.primaryServerId &&
            !TtplayExternalServerClient.isExternalServerId(id) &&
            !removedDirectExternalIds.contains(id) &&
            (includeLocal || id != LocalLibraryClient.localServerId))
          id,
      if (includeLocal && serverManager.registeredServerIds.contains(LocalLibraryClient.localServerId))
        LocalLibraryClient.localServerId,
      ...serverManager.selfHostedServerIds,
    };
    provider.setVisibleServerIds(next);
  }

  String _sessionKeyFor(SelfHostedSession session) => '${session.serverUrl}|${session.accessToken}';

  @override
  void dispose() {
    if (_disposed) return;
    if (sessionController.beforeAccountChange == _detachAccount) sessionController.beforeAccountChange = null;
    localLibraryClient.scrapeRunner?.hydrationProgress.removeListener(_handleHydrationProgressChanged);
    _disposed = true;
    _multiServerProvider = null;
    _iptvProvider = null;
    _aggregatorProvider = null;
    _cancelCloudSyncTimers();
    _cloudProjectionEngine?.stopListeningEvents();
    _cloudScanRunner?.removeListener(_handleCloudRunnerChanged);
    _cloudScanRunner?.dispose();
    settingsSyncBridge?.detach();
    syncConfigStore?.cloudBridge = null;
    localLibraryClient.cloudUserDataBridge = null;
    _cloudApiClient?.close();
    unawaited(_memberLibrary?.close());
    _memberLibrary = null;
    unawaited(_watchOutbox?.close());
    _watchOutbox = null;
    _cloudApiClient = null;
    _cloudSourceRepository = null;
    _cloudScanRunner = null;
    _cloudProjectionSync = null;
    _cloudMountMirror = null;
    _cloudProjectionEngine = null;
    _apiClient = null;
    _adminService = null;
    _primaryClient = null;
    _externalClients = const [];
    _externalSummaries = const [];
    _boundSessionKey = null;
    super.dispose();
  }
}

class _CloudUserDataBridgeImpl implements LocalCloudUserDataBridge {
  _CloudUserDataBridgeImpl(this._sync, this._engine, this.outbox, this._flush);
  final Future<void> Function() _flush;
  final MemberSyncOutbox? outbox;
  @override
  bool get usesDurableOutbox => outbox != null;
  @override
  Future<void> flushOutbox() => _flush();

  final CloudProjectionSyncClient _sync;
  final CloudProjectionEngine _engine;

  @override
  Future<bool> hydrateCloudItemDetail(int localItemId, String workKey) =>
      _engine.hydrateItemDetailFromCloud(localItemId, workKey);

  @override
  Future<void> pushProgress({
    required String workKey,
    int seasonNumber = 0,
    int episodeNumber = 0,
    required int positionMs,
    int? durationMs,
    bool? watched,
  }) => outbox != null
      ? _flush()
      : _sync.upsertProgress(
          workKey: workKey,
          seasonNumber: seasonNumber,
          episodeNumber: episodeNumber,
          positionMs: positionMs,
          durationMs: durationMs,
          watched: watched,
        );

  @override
  Future<void> pushFavorite({required String workKey, required bool isFavorite}) =>
      outbox != null ? _flush() : (isFavorite ? _sync.addFavorite(workKey) : _sync.removeFavorite(workKey));

  @override
  Future<void> pushHideContinue({required String workKey, int seasonNumber = 0, int episodeNumber = 0}) {
    if (outbox != null) return _flush();
    final isEpisode = seasonNumber > 0 || episodeNumber > 0;
    final progressKey = DeterministicKeys.generateProgressKey(
      workKey: workKey,
      kind: isEpisode ? 'show' : 'movie',
      seasonNum: isEpisode ? seasonNumber : -1,
      episodeNum: isEpisode ? episodeNumber : -1,
    );
    return _sync.hideContinueWatching(progressKey);
  }

  @override
  Future<void> putCloudKv({
    required String scope,
    required String namespace,
    required String key,
    required Map<String, dynamic> value,
    String? workKey,
  }) => _sync.putKv(scope: scope, namespace: namespace, key: key, value: value, workKey: workKey);

  @override
  Future<void> deleteCloudKv({required String scope, required String namespace, required String key}) =>
      _sync.deleteKv(scope: scope, namespace: namespace, key: key);

  @override
  Future<String?> createCloudList({
    required String kind,
    required String title,
    String? summary,
    String? tmdbId,
    bool shared = false,
  }) async {
    try {
      final created = await _sync.createList(
        kind: kind,
        title: title,
        summary: summary,
        tmdbId: tmdbId,
        shared: shared,
      );
      return created['id'] as String?;
    } on CloudApiException catch (e) {
      if (shared && e.isForbidden) {
        final created = await _sync.createList(
          kind: kind,
          title: title,
          summary: summary,
          tmdbId: tmdbId,
          shared: false,
        );
        return created['id'] as String?;
      }
      rethrow;
    }
  }

  @override
  Future<void> deleteCloudList(String cloudListId) => _sync.deleteList(cloudListId);

  @override
  Future<void> addCloudListEntry({
    required String cloudListId,
    required String workKey,
    int? seasonNumber,
    int? episodeNumber,
    int? sortOrder,
  }) => _sync.addListEntry(
    listId: cloudListId,
    workKey: workKey,
    seasonNumber: seasonNumber,
    episodeNumber: episodeNumber,
    sortOrder: sortOrder,
  );

  @override
  Future<void> removeCloudListEntry({required String cloudListId, required String entryKey}) =>
      _sync.removeListEntry(listId: cloudListId, entryKey: entryKey);
}
