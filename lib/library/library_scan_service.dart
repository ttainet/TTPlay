import 'dart:async';

import 'package:clock/clock.dart';
import 'package:drift/drift.dart' show Variable;
import 'package:flutter/foundation.dart';

import '../library_cloud/cloud_mount_mirror.dart';
import '../storage/drivers/quark_storage_driver.dart';
import '../storage/mount_manager.dart';
import '../storage/storage_driver.dart';
import '../storage/storage_mount.dart';
import '../storage/storage_path.dart';
import '../utils/app_logger.dart';
import '../utils/quark_scan_log.dart';
import 'library_repository.dart';
import 'library_scanner.dart';
import 'member_scan_state_store.dart';
import 'music_cover_cache.dart';
import 'music_scanner.dart';

class LibraryScrapeOutcome {
  const LibraryScrapeOutcome({this.note, this.hasChanges = false});

  final String? note;
  final bool hasChanges;
}

/// Looks up metadata for every title waiting for it. Returns the outcome with
/// an optional early-stop message and whether any items changed state.
typedef LibraryScrapeFunction =
    Future<LibraryScrapeOutcome> Function({
      bool retryUnmatched,
      Set<String>? mountIds,
      bool refreshMatched,
      bool allowKindChange,
      int? refreshBeforeMs,
      bool Function()? isCancelled,
      void Function(int done, int total)? onProgress,
    });

enum LibraryUpdateMode { incremental, full }

class LibraryUpdate {
  LibraryUpdate(this.mode, this.mountIds);

  final LibraryUpdateMode mode;
  final Set<String> mountIds;
  final cancel = ScanCancelToken();
  final _finished = Completer<void>();
  final scrapingMounts = <String>{};
  bool scanning = false;
  bool scraping = false;
  int? filesSeen;
  int scraped = 0;
  int scrapeTotal = 0;
  String? _error;
  bool _refreshWhenFinished = false;
  bool _streamingScrapePaused = false;
  bool _hasScrapeChanges = false;
  bool _pendingLibraryRefresh = false;
  bool _retryUnmatchedInFinalPass = false;
  Future<void> Function({required bool retryUnmatched, required bool restart})? _triggerManualScrape;
  bool get isBackground => mode == LibraryUpdateMode.incremental;
}

/// What the UI shows for one mount's scanning.
class MountScanStatus {
  const MountScanStatus({this.progress, this.error, this.lastResult});

  /// Non-null while a scan is running.
  final ScanProgress? progress;

  /// Why the last scan stopped, when it failed.
  final String? error;
  final ScanResult? lastResult;

  bool get isRunning => progress != null;
}

/// What the UI shows for metadata lookup, which covers the whole library
/// rather than one mount.
class LibraryScrapeStatus {
  const LibraryScrapeStatus({this.running = false, this.done = 0, this.total = 0, this.note, this.runs = 0});

  final bool running;
  final int done;
  final int total;

  /// Why the last run stopped early, when it did.
  final String? note;

  /// Counts finished runs, so views can tell that the library changed.
  final int runs;
}

/// Runs library scans and metadata lookups and publishes their progress.
/// Individual scans can run side by side. A media library update owns the scanner
/// through both traversal and metadata lookup.
class LibraryScanService extends ChangeNotifier {
  static const automaticInterval = Duration(minutes: 1);
  static const manualIncrementalCooldown = Duration(seconds: 45);

  LibraryScanService({
    required this.repository,
    required LibraryScanner scanner,
    required MountManager mounts,
    this.scrape,
    this.musicScanner,
    this.scrapeMusic,
    this.musicCoverCacheProvider,
    this.onLibraryChanged,
    this.onCatalogChanged,
    this.onScopedCatalogChanged,
    this.isLocalLibraryWritable,
    this.backgroundIntervalProvider,
  }) : _libraryScanner = scanner,
       _mountManager = mounts;

  final LibraryScrapeFunction? scrape;
  final MusicScanner? musicScanner;
  final Future<int> Function({
    bool retryUnmatched,
    ScanCancelToken? cancel,
    void Function(int done, int total)? onProgress,
  })? scrapeMusic;
  final Future<MusicCoverCache> Function()? musicCoverCacheProvider;
  final bool Function()? isLocalLibraryWritable;
  final Duration Function()? backgroundIntervalProvider;

  bool get _canWriteLocalLibrary => isLocalLibraryWritable?.call() ?? true;

  /// Called when a scan or scrape changed what the library holds.
  void Function()? onLibraryChanged;

  /// Called with touched mount ids after scans, JIT refreshes, or scrapes finish.
  void Function(Set<String>? mountIds)? onCatalogChanged;

  /// Optional scoped catalog change callback passing the updated directory prefixes.
  void Function(Set<String>? mountIds, {Set<String>? directoryPrefixes})? onScopedCatalogChanged;

  void _emitCatalogChanged(Set<String>? mountIds, {Set<String>? directoryPrefixes}) {
    final scoped = onScopedCatalogChanged;
    if (scoped != null) {
      scoped(mountIds, directoryPrefixes: directoryPrefixes);
    } else {
      onCatalogChanged?.call(mountIds);
    }
  }

  final Set<VoidCallback> _libraryListeners = {};

  /// Registers [listener] to run, like [onLibraryChanged], whenever what the
  /// library holds changed. Views that show library content (the library
  /// list, the home hubs) each add one.
  void addLibraryListener(VoidCallback listener) => _libraryListeners.add(listener);

  void removeLibraryListener(VoidCallback listener) => _libraryListeners.remove(listener);

  /// While a lookup runs, titles land on their shelves one by one; views are
  /// told at most this often, so they fill in without reloading per title.
  static const Duration _liveRefreshInterval = Duration(seconds: 5);
  DateTime? _lastLiveRefresh;
  DateTime? _lastManualIncrementalAt;

  /// Tells every view that the library changed outside a scan or lookup:
  /// a manual match, a removed mount.
  void notifyLibraryChanged() => _libraryChanged();

  /// Notifies UI listeners AND triggers catalog sync reconciliation for out-of-band
  /// mutations (e.g. manual match).
  void notifyCatalogMutated({Set<String>? mountIds}) {
    _libraryChanged();
    _emitCatalogChanged(mountIds);
  }

  void _libraryChanged() {
    if (_disposed) return;
    _lastLiveRefresh = clock.now();
    onLibraryChanged?.call();
    for (final listener in _libraryListeners.toList()) {
      listener();
    }
  }

  final LibraryRepository repository;
  final LibraryScanner _libraryScanner;
  final MountManager _mountManager;

  bool _scanningMusic = false;
  bool _scrapingMusic = false;
  final Set<String> _scanningMusicMountIds = {};
  MusicScanProgress? _musicScanProgress;
  ({int done, int total}) _musicScrapeProgress = (done: 0, total: 0);
  String? _musicScanError;
  bool _lastMusicErrorIsScrape = false;
  ScanCancelToken? _musicCancel;

  bool get isScanningMusic => _scanningMusic;
  bool get isScrapingMusic => _scrapingMusic;
  bool get isBusyMusic => _scanningMusic || _scrapingMusic;
  Set<String> get scanningMusicMountIds => Set.unmodifiable(_scanningMusicMountIds);
  MusicScanProgress? get musicScanProgress => _musicScanProgress;
  ({int done, int total}) get musicScrapeProgress => _musicScrapeProgress;
  String? get musicScanError => _musicScanError;
  bool get lastMusicErrorIsScrape => _lastMusicErrorIsScrape;

  final Map<String, MountScanStatus> _status = {};
  final Map<String, ScanCancelToken> _running = {};
  final Map<String, Completer<void>> _scanCompleters = {};
  LibraryScrapeStatus _scrapeStatus = const LibraryScrapeStatus();
  Future<void>? _scrapeRun;
  bool _scrapeAgain = false;
  bool _retryUnmatchedAgain = false;
  bool _allowKindChangeAgain = false;
  bool _scrapeCancelled = false;
  bool _scrapeAfterUpdate = false;
  bool _retryUnmatchedAfterUpdate = false;
  bool _allowKindChangeAfterUpdate = false;
  bool _disposed = false;
  LibraryUpdate? _update;
  ({LibraryUpdateMode mode, String message})? _updateError;
  bool _checkingAutomatic = false;
  DateTime? _automaticPausedUntil;
  final _automaticFailures =
      <String, ({int attempts, DateTime retryAt, String? rejectedCookie, String? overflowCheckpoint})>{};
  final Map<int, DateTime> _lastShowJitRefresh = {};

  LibraryUpdate? get update => _update;
  ({LibraryUpdateMode mode, String message})? get updateError => _updateError;

  int? get standaloneScanFiles {
    if (_update != null || _running.isEmpty) return null;
    return _running.keys.fold<int>(0, (total, id) => total + (_status[id]?.progress?.filesSeen ?? 0));
  }

  bool canScan(String mountId) => _update == null && !_running.containsKey(mountId);

  static bool supportsIncremental(StorageMount mount) =>
      mount.hasVideoScope &&
      mount.kind == StorageKind.quark &&
      QuarkMode.parse(mount.configString(MountKeys.quarkMode)).supportsIncremental;

  Future<bool> hasIncrementalBaseline(StorageMount mount) => _libraryScanner.hasQuarkBaseline(mount);

  String? _incrementalBlocker(bool Function() canRun) {
    if (_disposed) return '扫描服务已关闭';
    if (!_canWriteLocalLibrary) return '本机媒体库只读';
    if (_checkingAutomatic) return '已有增量检查正在运行';
    if (_update != null || _running.isNotEmpty) return '已有媒体库任务正在运行';
    if (!canRun()) return '页面或调度条件已变化';
    return null;
  }

  /// A forced (toolbar) check bypasses the automatic opt-in and interval.
  /// Both modes still require a local baseline, credentials and an online mount.
  Future<Duration> checkIncrementalUpdates({
    required bool Function() canRun,
    bool force = false,
    Set<String>? allowedMountIds,
  }) async {
    final interval = backgroundIntervalProvider?.call() ?? automaticInterval;
    final blocker = _incrementalBlocker(canRun);
    if (blocker != null) {
      if (QuarkScanLog.isManual) QuarkScanLog.event('跳过增量检查，$blocker');
      return interval;
    }
    final now = clock.now();
    final pausedUntil = _automaticPausedUntil;
    if (!force && pausedUntil != null && now.isBefore(pausedUntil)) return pausedUntil.difference(now);
    _checkingAutomatic = true;
    try {
      var nextCheck = interval;
      final due = <StorageMount>[];
      final mounts = (await _mountManager.registry.list()).where((m) => m.kind == StorageKind.quark).toList();
      bool local(StorageMount m) => m.canScanOnDevice && !CloudMountMirror.isCloudMountId(m.id);
      _automaticFailures.removeWhere((id, _) => !mounts.any((m) => m.id == id && local(m)));
      for (final mount in mounts) {
        final cookie = mount.secret(MountKeys.secretCookie);
        final skip = switch (mount) {
          _ when !local(mount) => '此挂载不在本机扫描',
          _ when allowedMountIds != null && !allowedMountIds.contains(mount.id) => '不在本次检查范围',
          _ when !force && !mount.configBool(MountKeys.autoIncrementalScan) => '未开启自动增量扫描',
          _ when !_mountManager.isMountOnline(mount.id) =>
            _mountManager.statusOf(mount.id) == MountOnlineStatus.authExpired ? '登录已过期' : '挂载离线',
          _ when !supportsIncremental(mount) => '当前夸克模式不支持增量',
          _ when cookie == null => '缺少登录凭据',
          _ => null,
        };
        void skipped(String reason) =>
            QuarkScanLog.event('${QuarkScanLog.source(mount.id)} ${force ? '手动' : '后台'}增量跳过，$reason');

        if (skip != null) {
          skipped(skip);
          continue;
        }
        final lastScan = await _libraryScanner.quarkLastSuccessfulScan(mount);
        if (lastScan == null) {
          skipped('当前根目录没有可用的增量断点，需要先完成一次全量扫描');
          continue;
        }
        var failure = _automaticFailures[mount.id];
        if (failure != null && failure.overflowCheckpoint != null) {
          final state = await (repository.database.select(
            repository.database.libraryScanStates,
          )..where((t) => t.mountId.equals(mount.id))).getSingleOrNull();
          if (state?.quarkCheckpoint == failure.overflowCheckpoint) {
            if (!force) {
              skipped('变更过多，等待电脑端全量扫描重置基线');
              continue;
            }
          } else {
            _automaticFailures.remove(mount.id);
            failure = null;
          }
        }
        if (failure != null && failure.rejectedCookie == cookie) {
          skipped('上次鉴权失败，等待更新登录凭据');
          continue;
        }
        if (failure != null && now.isBefore(failure.retryAt) && failure.rejectedCookie == null) {
          skipped('上次请求失败，${(failure.retryAt.difference(now).inMilliseconds / 1000).ceil()} 秒后重试');
          continue;
        }
        final elapsed = now.difference(lastScan);
        if (!force && !elapsed.isNegative && elapsed < interval) {
          final remaining = interval - elapsed;
          if (remaining < nextCheck) nextCheck = remaining;
          continue;
        }
        due.add(mount);
        if (QuarkScanLog.isManual && !mount.configBool(MountKeys.autoIncrementalScan)) {
          QuarkScanLog.event('${QuarkScanLog.source(mount.id)} 后台自动增量已关闭，本次按手动刷新检查');
        }
      }
      if (QuarkScanLog.isManual) QuarkScanLog.event('检查到 ${mounts.length} 个夸克挂载，选中 ${due.length} 个执行增量');
      if (canRun()) {
        final started = await _updateMounts(due, LibraryUpdateMode.incremental, canRun: canRun);
        if (!started && due.isNotEmpty && QuarkScanLog.isManual) QuarkScanLog.event('扫描未启动，服务状态或运行中的任务已变化');
      } else if (QuarkScanLog.isManual) {
        QuarkScanLog.event('扫描未启动，页面或调度条件已变化');
      }
      return nextCheck;
    } finally {
      _checkingAutomatic = false;
    }
  }

  Future<bool> updateMounts(List<StorageMount> mounts, LibraryUpdateMode mode) => _updateMounts(mounts, mode);

  /// Triggers an incremental scan for a single supported mount (Quark PC).
  Future<({bool started, bool unsupported, bool needsBaseline, bool busy})> triggerMountIncrementalScan(
    StorageMount mount, {
    required bool Function() canRun,
  }) async {
    if (!supportsIncremental(mount)) {
      return (started: false, unsupported: true, needsBaseline: false, busy: false);
    }
    if (_incrementalBlocker(canRun) != null || _update != null || _running.isNotEmpty) {
      return (started: false, unsupported: false, needsBaseline: false, busy: true);
    }
    if (!await hasIncrementalBaseline(mount)) {
      return (started: false, unsupported: false, needsBaseline: true, busy: false);
    }
    unawaited(
      QuarkScanLog.manual(() {
        QuarkScanLog.event('${QuarkScanLog.source(mount.id)} 手动触发单源增量扫描');
        return checkIncrementalUpdates(canRun: canRun, force: true, allowedMountIds: {mount.id});
      }).onError((Object e, StackTrace _) {
        QuarkScanLog.warning('单源增量检查异常，类型=${e.runtimeType}');
        return automaticInterval;
      }),
    );
    return (started: true, unsupported: false, needsBaseline: false, busy: false);
  }

  /// Triggers a manual incremental check from the toolbar refresh button with
  /// a shared cross-screen [cooldown].
  Future<({bool triggered, bool onCooldown, Duration? remaining})> triggerManualIncrementalRefresh({
    required bool Function() canRun,
    Duration cooldown = manualIncrementalCooldown,
    String source = '工具栏',
  }) => QuarkScanLog.manual(() async {
    QuarkScanLog.event('$source刷新，检查夸克增量');
    final blocker = _incrementalBlocker(canRun);
    if (blocker != null) {
      QuarkScanLog.event('跳过增量检查，$blocker');
      return (triggered: false, onCooldown: false, remaining: null);
    }
    final now = clock.now();
    final last = _lastManualIncrementalAt;
    if (last != null) {
      final elapsed = now.difference(last);
      if (!elapsed.isNegative && elapsed < cooldown) {
        QuarkScanLog.event('跳过增量检查，手动刷新冷却剩余 ${((cooldown - elapsed).inMilliseconds / 1000).ceil()} 秒');
        return (triggered: false, onCooldown: true, remaining: cooldown - elapsed);
      }
    }
    _lastManualIncrementalAt = now;
    unawaited(
      checkIncrementalUpdates(canRun: canRun, force: true).onError((Object e, StackTrace stack) {
        QuarkScanLog.warning('手动增量检查异常，类型=${e.runtimeType}');
        return automaticInterval;
      }),
    );
    return (triggered: true, onCooldown: false, remaining: null);
  });

  /// Restarts traversal across all sources while retaining previously indexed media.
  Future<bool> rebuildAllMounts() async {
    if (_disposed || !_canWriteLocalLibrary || _update != null || _running.isNotEmpty) return false;
    _lastManualIncrementalAt = null;
    _libraryChanged();
    return scanAllMounts();
  }

  Future<bool> scanAllMounts() async {
    if (_disposed || !_canWriteLocalLibrary) return false;
    final mounts = (await _mountManager.registry.list())
        .where((m) => m.canScanOnDevice && !CloudMountMirror.isCloudMountId(m.id))
        .toList(growable: false);
    if (_disposed) return false;
    if (mounts.isEmpty) {
      _libraryChanged();
      return true;
    }
    final videoMounts = mounts.where((m) => m.hasVideoScope).toList(growable: false);
    final hasMusic = mounts.any((m) => m.hasMusicScope);
    if (videoMounts.isEmpty) {
      if (hasMusic && musicScanner != null) {
        return scanMusicMounts();
      }
      _libraryChanged();
      return true;
    }
    final ok = await _updateMounts(videoMounts, LibraryUpdateMode.full, refreshWhenFinished: true);
    if (ok && hasMusic && musicScanner != null && !_disposed) {
      unawaited(scanMusicMounts());
    }
    return ok;
  }

  Future<bool> _updateMounts(
    List<StorageMount> mounts,
    LibraryUpdateMode mode, {
    bool Function()? canRun,
    bool refreshWhenFinished = false,
  }) async {
    final running = _update;
    if (mode == LibraryUpdateMode.full && running != null && running.isBackground) {
      running.cancel.cancel();
      await running._finished.future;
    }
    if (_disposed || !_canWriteLocalLibrary || _update != null || _running.isNotEmpty || mounts.isEmpty) return false;
    final job = _update = LibraryUpdate(mode, mounts.map((mount) => mount.id).toSet())
      .._refreshWhenFinished = refreshWhenFinished
      ..scanning = true;
    _updateError = null;
    if (refreshWhenFinished) _lastLiveRefresh = clock.now();
    notifyListeners();

    final activeMounts = <String>{};
    Future<void>? streamingScrape;
    var pendingStreamingScrape = false;
    var retryUnmatchedNextWave = false;

    void triggerStreamingScrape() {
      if (mode != LibraryUpdateMode.full ||
          _disposed ||
          scrape == null ||
          job.cancel.isCancelled ||
          _scrapeAfterUpdate ||
          job._streamingScrapePaused) {
        return;
      }
      pendingStreamingScrape = true;
      streamingScrape ??= () async {
        try {
          while (pendingStreamingScrape &&
              !_disposed &&
              !job.cancel.isCancelled &&
              !_scrapeAfterUpdate &&
              !job._streamingScrapePaused) {
            pendingStreamingScrape = false;
            final retry = retryUnmatchedNextWave;
            retryUnmatchedNextWave = false;
            _scrapeCancelled = false;
            final targetMounts = Set.of(activeMounts);
            if (!retry && targetMounts.isEmpty) break;
            job.scraping = true;
            if (!_disposed) notifyListeners();
            final stopNote = await _runScrape(
              retryUnmatched: retry,
              mountIds: retry ? null : targetMounts,
              refreshMatched: false,
              allowKindChange: retry,
              cancel: job.cancel,
              silent: job.isBackground,
              streaming: true,
            );
            if (stopNote != null && !pendingStreamingScrape && !_scrapeCancelled) {
              // Pause streaming scrape on missing key / unreachable primary API;
              // the post-scan pass reports the final status once.
              job._streamingScrapePaused = true;
            }
          }
        } finally {
          job.scraping = false;
          streamingScrape = null;
          if (!_disposed) notifyListeners();
        }
      }();
    }

    if (mode == LibraryUpdateMode.full) {
      job._triggerManualScrape = ({required retryUnmatched, required restart}) {
        job._streamingScrapePaused = false;
        retryUnmatchedNextWave |= retryUnmatched;
        job._retryUnmatchedInFinalPass |= retryUnmatched;
        if (restart && job.scraping) _scrapeCancelled = true;
        triggerStreamingScrape();
        return streamingScrape ?? Future.value();
      };
    }

    var sharedStateAdvanced = false;
    final scanResults = <String, ({StorageMount mount, ScanResult result})>{};
    try {
      await _scrapeRun;
      final updateStartedAt = clock.now().millisecondsSinceEpoch;
      for (final mount in mounts) {
        if (job.cancel.isCancelled || canRun?.call() == false) {
          if (QuarkScanLog.isManual) QuarkScanLog.event('后续挂载未扫描，任务已取消或页面已离开');
          break;
        }
        final current = await _mountManager.registry.get(mount.id);
        if (job.cancel.isCancelled || canRun?.call() == false) {
          if (QuarkScanLog.isManual) QuarkScanLog.event('后续挂载未扫描，任务已取消或页面已离开');
          break;
        }
        if (current == null || !current.canScanOnDevice || !_mountManager.isMountOnline(current.id)) {
          if (QuarkScanLog.isManual) QuarkScanLog.event('${QuarkScanLog.source(mount.id)} 启动前跳过，挂载被移除、离线或不可扫描');
          continue;
        }
        if (mode == LibraryUpdateMode.incremental && !supportsIncremental(current) ||
            canRun != null && current.secret(MountKeys.secretCookie) != mount.secret(MountKeys.secretCookie)) {
          if (QuarkScanLog.isManual) QuarkScanLog.event('${QuarkScanLog.source(mount.id)} 启动前跳过，模式或登录凭据已变化');
          continue;
        }
        activeMounts.add(current.id);
        final result = await _scan(
          current,
          token: job.cancel,
          mode: mode,
          onPendingVideosAdded: mode == LibraryUpdateMode.full ? triggerStreamingScrape : null,
        );
        if (result != null && !result.cancelled) {
          job.scrapingMounts.add(current.id);
          scanResults[current.id] = (mount: current, result: result);
        }
      }
      job.scanning = false;
      await streamingScrape;
      if (!job.cancel.isCancelled && !_scrapeAfterUpdate && job.scrapingMounts.isNotEmpty && scrape != null) {
        job.scraping = true;
        _scrapeCancelled = false;
        if (!_disposed) notifyListeners();
        await _runScrape(
          retryUnmatched: job._retryUnmatchedInFinalPass,
          mountIds: job.scrapingMounts,
          refreshMatched: mode == LibraryUpdateMode.full,
          refreshBeforeMs: mode == LibraryUpdateMode.full ? updateStartedAt : null,
          allowKindChange: true,
          cancel: job.cancel,
          silent: job.isBackground,
        );
      }
      if (!job.cancel.isCancelled) {
        for (final entry in scanResults.values) {
          if (await _finalizeQuarkSharedState(entry.mount, entry.result, isFull: mode == LibraryUpdateMode.full)) {
            sharedStateAdvanced = true;
          }
        }
      }
      return true;
    } catch (error) {
      job._error ??= '$error';
      rethrow;
    } finally {
      job.scanning = false;
      await streamingScrape;
      if ((job._hasScrapeChanges || sharedStateAdvanced) && activeMounts.isNotEmpty) {
        _emitCatalogChanged(activeMounts);
      }
      job.scraping = false;
      _update = null;
      final error = job._error;
      if (error != null && !job.cancel.isCancelled) _updateError = (mode: mode, message: error);
      job._finished.complete();
      if (!_disposed) {
        if (job._refreshWhenFinished || job._pendingLibraryRefresh) _libraryChanged();
        if (_scrapeAfterUpdate) {
          final retry = _retryUnmatchedAfterUpdate;
          final allowKind = _allowKindChangeAfterUpdate;
          _scrapeAfterUpdate = false;
          _retryUnmatchedAfterUpdate = false;
          _allowKindChangeAfterUpdate = false;
          unawaited(scrapeLibrary(retryUnmatched: retry, allowKindChange: allowKind));
        }
        notifyListeners();
      }
    }
  }

  void cancelUpdate(LibraryUpdate job) {
    if (_update != job) return;
    _automaticPausedUntil = clock.now().add(automaticInterval);
    job.cancel.cancel();
    if (!_disposed) notifyListeners();
  }

  MountScanStatus statusOf(String mountId) => _status[mountId] ?? const MountScanStatus();

  LibraryScrapeStatus get scrapeStatus => _scrapeStatus;

  bool isScanning(String mountId) => _running.containsKey(mountId);

  /// Scans [mount], then looks up what it found. Returns the result, or null
  /// when a scan of this mount is already running or this one failed (the
  /// failure is in [statusOf]).
  Future<ScanResult?> scan(StorageMount mount) async {
    final running = _update;
    if (running != null && running.isBackground) {
      running.cancel.cancel();
      await running._finished.future;
    }
    if (_disposed || !_canWriteLocalLibrary) return null;
    if (!mount.canScanOnDevice || !canScan(mount.id)) return null;
    if (!_mountManager.isMountOnline(mount.id)) {
      final probed = await _mountManager.probeMount(mount);
      await _mountManager.applyProbeStatus(mount.id, probed, kind: mount.kind);
      if (probed == MountOnlineStatus.offline) {
        const message = 'Storage source is offline';
        _publish(mount.id, const MountScanStatus(error: message));
        return null;
      }
    }
    _updateError = null;
    var streamingPaused = false;
    final result = await _scan(
      mount,
      token: ScanCancelToken(),
      onPendingVideosAdded: () {
        if (streamingPaused) return;
        unawaited(
          scrapeLibrary(allowKindChange: false).then((_) {
            if (_scrapeStatus.note != null) streamingPaused = true;
          }),
        );
      },
    );
    if (result != null && !result.cancelled) {
      if (scrape != null) {
        unawaited(
          scrapeLibrary().whenComplete(() async {
            if (!_disposed && await _finalizeQuarkSharedState(mount, result, isFull: true)) {
              _emitCatalogChanged({mount.id});
            }
          }),
        );
      } else if (await _finalizeQuarkSharedState(mount, result, isFull: true)) {
        _emitCatalogChanged({mount.id});
      }
    }
    if (mount.hasMusicScope && musicScanner != null && !_disposed) {
      unawaited(scanMusicMounts(mountId: mount.id));
    }
    return result;
  }

  /// Scans music-scoped directories across mounted sources (full traversal,
  /// never incremental) and scrapes album/artist metadata afterward.
  /// When [directoryPath] is provided with [mountId], scans only that subtree.
  Future<bool> scanMusicMounts({
    String? mountId,
    String? directoryPath,
    StorageEntry? directoryEntry,
    bool scrapeAfter = true,
  }) async {
    final scanner = musicScanner;
    if (_disposed || !_canWriteLocalLibrary || scanner == null) return false;
    if (_scanningMusic || _scrapingMusic) return false;

    final allMounts = await _mountManager.registry.list();
    final targets = allMounts
        .where(
          (m) =>
              m.canScanOnDevice &&
              !CloudMountMirror.isCloudMountId(m.id) &&
              m.hasMusicScope &&
              (mountId == null || m.id == mountId),
        )
        .toList(growable: false);
    if (targets.isEmpty) {
      _libraryChanged();
      return true;
    }

    final cancel = _musicCancel = ScanCancelToken();
    _scanningMusic = true;
    _scanningMusicMountIds
      ..clear()
      ..addAll(targets.map((m) => m.id));
    _musicScanError = null;
    _lastMusicErrorIsScrape = false;
    _musicScanProgress = null;
    _musicScrapeProgress = (done: 0, total: 0);
    if (!_disposed) notifyListeners();

    final touched = <String>{};
    MusicCoverCache? coverCache;
    try {
      coverCache = await musicCoverCacheProvider?.call();
    } catch (_) {
      coverCache = null;
    }

    try {
      for (final mount in targets) {
        if (_disposed || cancel.isCancelled) break;
        if (!_mountManager.isMountOnline(mount.id)) {
          final probed = await _mountManager.probeMount(mount);
          await _mountManager.applyProbeStatus(mount.id, probed, kind: mount.kind);
          if (probed == MountOnlineStatus.offline) {
            continue;
          }
        }
        try {
          final driver = _mountManager.driverFor(mount);
          await scanner.scan(
            mount,
            driver,
            directoryPath: directoryPath,
            directoryEntry: directoryEntry,
            coverCache: coverCache,
            cancel: cancel,
            onProgress: (p) {
              _musicScanProgress = p;
              if (!_disposed) notifyListeners();
            },
          );
          touched.add(mount.id);
        } catch (e) {
          _musicScanError = e is StorageException ? e.message : '$e';
          _lastMusicErrorIsScrape = false;
          appLogger.w('Music scan failed for mount ${mount.id}: $_musicScanError');
        } finally {
          _scanningMusicMountIds.remove(mount.id);
          if (!_disposed) notifyListeners();
        }
      }
      _scanningMusic = false;
      _scanningMusicMountIds.clear();
      _musicScanProgress = null;
      if (!_disposed) {
        _libraryChanged();
        notifyListeners();
      }

      if (scrapeAfter && scrapeMusic != null && !cancel.isCancelled && !_disposed) {
        await _executeMusicScrape(cancel: cancel);
      }
      return true;
    } finally {
      _scanningMusic = false;
      _scrapingMusic = false;
      _scanningMusicMountIds.clear();
      _musicScanProgress = null;
      _musicScrapeProgress = (done: 0, total: 0);
      if (_musicCancel == cancel) _musicCancel = null;
      if (!_disposed) {
        _libraryChanged();
        if (touched.isNotEmpty) _emitCatalogChanged(touched);
        notifyListeners();
      }
    }
  }

  /// Scrapes pending music albums and artists without traversing mounts.
  /// When [retryUnmatched] is true, previously unmatched (and non-ignored)
  /// albums and artists are retried as well.
  Future<bool> scrapeMusicLibrary({bool retryUnmatched = false}) async {
    if (_disposed || !_canWriteLocalLibrary || scrapeMusic == null) return false;
    if (_scanningMusic || _scrapingMusic) return false;

    final pendingAlbums = await repository.countMusicAlbumsPendingScrape(retryUnmatched: retryUnmatched);
    final pendingArtists = await repository.countMusicArtistsPendingScrape(retryUnmatched: retryUnmatched);
    if (_disposed || _scanningMusic || _scrapingMusic || (pendingAlbums == 0 && pendingArtists == 0)) {
      return false;
    }

    final cancel = _musicCancel = ScanCancelToken();
    _musicScanError = null;
    _lastMusicErrorIsScrape = false;
    var updated = 0;
    try {
      updated = await _executeMusicScrape(
        cancel: cancel,
        retryUnmatched: retryUnmatched,
        initialTotal: pendingAlbums + pendingArtists,
      );
      return true;
    } finally {
      _scrapingMusic = false;
      _musicScrapeProgress = (done: 0, total: 0);
      if (_musicCancel == cancel) _musicCancel = null;
      if (!_disposed) {
        _libraryChanged();
        if (updated > 0) _emitCatalogChanged(null);
        notifyListeners();
      }
    }
  }

  Future<int> _executeMusicScrape({
    required ScanCancelToken cancel,
    bool retryUnmatched = false,
    int initialTotal = 0,
  }) async {
    _scrapingMusic = true;
    _musicScrapeProgress = (done: 0, total: initialTotal);
    if (!_disposed) notifyListeners();
    try {
      return await scrapeMusic!(
        retryUnmatched: retryUnmatched,
        cancel: cancel,
        onProgress: (done, total) {
          _musicScrapeProgress = (done: done, total: total);
          if (!_disposed) notifyListeners();
          final last = _lastLiveRefresh;
          final now = clock.now();
          if (done > 0 && (last == null || now.difference(last) >= _liveRefreshInterval)) {
            _libraryChanged();
          }
        },
      );
    } catch (e) {
      if (_musicScanError == null) {
        _musicScanError = '$e';
        _lastMusicErrorIsScrape = true;
      }
      appLogger.w('Music scrape failed: $e');
      return 0;
    }
  }

  void cancelMusicScan() {
    _musicCancel?.cancel();
  }

  /// Scans a specific video directory subtree under [mount] without touching
  /// full-scan queues or Quark checkpoints.
  Future<bool> scanVideoDirectory(
    StorageMount mount,
    String directoryPath, {
    StorageEntry? directoryEntry,
  }) async {
    if (_disposed || !_canWriteLocalLibrary || !mount.canScanOnDevice || !mount.hasVideoScope) {
      return false;
    }
    if (!canScan(mount.id)) return false;
    final normDir = StoragePath.normalize(directoryPath);
    if (!mount.canTraverseVideoDirectory(normDir)) return false;

    if (!_mountManager.isMountOnline(mount.id)) {
      final probed = await _mountManager.probeMount(mount);
      await _mountManager.applyProbeStatus(mount.id, probed, kind: mount.kind);
      if (probed == MountOnlineStatus.offline) {
        _publish(mount.id, const MountScanStatus(error: 'Storage source is offline'));
        return false;
      }
    }

    final token = _running[mount.id] = ScanCancelToken();
    _publish(
      mount.id,
      MountScanStatus(progress: ScanProgress(directoriesDone: 0, filesSeen: 0, currentPath: normDir)),
    );

    try {
      final driver = _mountManager.driverFor(mount);
      final result = await _libraryScanner.scanSubtree(
        mount,
        driver,
        normDir,
        directoryEntry: directoryEntry,
        cancel: token,
        onProgress: (p) => _publish(mount.id, MountScanStatus(progress: p)),
      );
      _publish(mount.id, MountScanStatus(lastResult: result));
      if (!result.cancelled && !_disposed) {
        _libraryChanged();
        if (scrape != null) {
          unawaited(
            scrapeLibrary().whenComplete(() {
              if (!_disposed) _emitCatalogChanged({mount.id}, directoryPrefixes: {normDir});
            }),
          );
        } else {
          _emitCatalogChanged({mount.id}, directoryPrefixes: {normDir});
        }
      }
      return true;
    } on Object catch (e) {
      _publish(mount.id, MountScanStatus(error: e is StorageException ? e.message : '$e'));
      return false;
    } finally {
      _running.remove(mount.id);
      if (!_disposed) notifyListeners();
    }
  }

  /// Scans a specific directory subtree [directoryPath] under [mount], routing
  /// to the music or video scanner based on [isMusic] or configured path scope.
  Future<({bool started, bool isMusic})> scanDirectory(
    StorageMount mount,
    String directoryPath, {
    StorageEntry? directoryEntry,
    bool? isMusic,
  }) async {
    final normDir = StoragePath.normalize(directoryPath);
    final probeFile = StoragePath.join(normDir, '__probe__');
    final inMusic =
        mount.hasMusicScope &&
        (mount.kind == StorageKind.local || mount.isMusicFileAllowed(probeFile));
    final inVideo =
        mount.hasVideoScope &&
        (mount.kind == StorageKind.local || mount.isVideoFileAllowed(probeFile));

    final targetMusic = isMusic ?? (inMusic && !inVideo ? true : (inVideo ? false : inMusic));
    if (targetMusic) {
      if (!inMusic) return (started: false, isMusic: true);
      final ok = await scanMusicMounts(
        mountId: mount.id,
        directoryPath: normDir,
        directoryEntry: directoryEntry,
      );
      return (started: ok, isMusic: true);
    }
    if (!inVideo) return (started: false, isMusic: false);
    final ok = await scanVideoDirectory(mount, normDir, directoryEntry: directoryEntry);
    return (started: ok, isMusic: false);
  }

  Future<bool> _finalizeQuarkSharedState(StorageMount mount, ScanResult result, {required bool isFull}) async {
    if (_disposed ||
        mount.kind != StorageKind.quark ||
        !supportsIncremental(mount) ||
        result.newWatermark == null ||
        result.rootFolderId == null) {
      return false;
    }
    final db = repository.database;
    final store = MemberScanStateStore(db);
    if (isFull) {
      final hasPending =
          (await db
                  .customSelect(
                    "SELECT 1 FROM library_files WHERE mount_id=? AND role='video' AND match_state='pending' LIMIT 1",
                    variables: [Variable.withString(mount.id)],
                  )
                  .get())
              .isNotEmpty;
      if (hasPending) return false;
      await store.recordFullScanBaseline(
        mountId: mount.id,
        rootFolderId: result.rootFolderId!,
        watermark: result.newWatermark!,
        autoIncremental: mount.configBool(MountKeys.autoIncrementalScan),
      );
      return true;
    }

    final recordedIds = result.recordedFileIds;
    int? unmatchedFloor;
    if (recordedIds.isNotEmpty) {
      for (var i = 0; i < recordedIds.length; i += 500) {
        final chunk = recordedIds.sublist(i, (i + 500).clamp(0, recordedIds.length));
        final rows = await (db.select(db.libraryFiles)..where((t) => t.id.isIn(chunk))).get();
        for (final row in rows) {
          if (row.matchState == LibraryMatchStates.pending) {
            return false;
          }
          if (row.matchState == LibraryMatchStates.unmatched) {
            final ts = row.modifiedAt;
            if (ts != null && ts > 0 && (unmatchedFloor == null || ts < unmatchedFloor)) {
              unmatchedFloor = ts;
            }
          }
        }
      }
    }
    var safeSharedWatermark = result.newWatermark!;
    if (unmatchedFloor != null && unmatchedFloor > 0) {
      final capped = unmatchedFloor - 1;
      if (capped < safeSharedWatermark) {
        safeSharedWatermark = capped;
      }
      final prev = result.previousWatermark;
      if (prev != null && safeSharedWatermark < prev) {
        safeSharedWatermark = prev;
      }
    }
    await store.recordIncrementalWatermark(
      mountId: mount.id,
      rootFolderId: result.rootFolderId!,
      localWatermark: result.newWatermark!,
      safeSharedWatermark: safeSharedWatermark,
    );
    return safeSharedWatermark > (result.previousWatermark ?? -1);
  }

  /// Refreshes the directories holding episodes of [itemId] (a show or season)
  /// on online mounts, scraping any newly discovered episodes immediately.
  Future<bool> refreshShowDirectories(int itemId, {Duration cooldown = const Duration(seconds: 15)}) async {
    if (_disposed || !_canWriteLocalLibrary || _update != null) return false;
    final now = clock.now();
    final previous = _lastShowJitRefresh[itemId];
    if (previous != null && now.difference(previous) < cooldown) return false;
    _lastShowJitRefresh[itemId] = now;

    final item = (await repository.getItem(itemId))?.item;
    if (item == null) return false;
    final showId = item.kind == LibraryKinds.season ? (item.showId ?? item.parentId) : item.id;
    if (showId == null) return false;

    final episodes = await repository.episodesOfShow(showId);
    final seenTargets = <(String, String)>{};
    for (final episode in episodes.reversed) {
      for (final file in await repository.versionsOf(episode.item.id)) {
        if (CloudMountMirror.isCloudMountId(file.mountId) ||
            !_mountManager.isMountOnline(file.mountId) ||
            _running.containsKey(file.mountId)) {
          continue;
        }
        seenTargets.add((file.mountId, StoragePath.parent(file.path)));
        if (seenTargets.length >= 4) break;
      }
      if (seenTargets.length >= 4) break;
    }
    if (seenTargets.isEmpty) return false;

    var anyChanged = false;
    final changedMounts = <String>{};
    final changedDirectories = <String>{};
    for (final (mountId, dir) in seenTargets) {
      if (_disposed) break;
      final mount = await _mountManager.registry.get(mountId);
      if (mount == null || !mount.canScanOnDevice || !_mountManager.isMountOnline(mount.id)) continue;
      try {
        await _mountManager.registry.registerScan(mount);
        final driver = _mountManager.driverFor(mount);
        final changed = await _libraryScanner
            .refreshSingleDirectory(mount, driver, dir)
            .timeout(const Duration(seconds: 5));
        if (changed) {
          anyChanged = true;
          changedMounts.add(mount.id);
          changedDirectories.add(dir);
        }
      } catch (e) {
        appLogger.d('JIT directory refresh failed for ${mount.displayName}:$dir', error: e);
      }
    }

    if (!anyChanged || _disposed) return false;
    if (scrape != null) {
      if (_scrapeRun == null) {
        await scrape!(mountIds: changedMounts, refreshMatched: false, isCancelled: () => _disposed);
      } else {
        await scrapeLibrary();
      }
    }
    if (!_disposed) {
      _libraryChanged();
      _emitCatalogChanged(changedMounts, directoryPrefixes: changedDirectories);
    }
    return true;
  }

  Future<ScanResult?> _scan(
    StorageMount mount, {
    required ScanCancelToken token,
    LibraryUpdateMode? mode,
    void Function()? onPendingVideosAdded,
  }) async {
    final silent = mode == LibraryUpdateMode.incremental;
    final job = _update;
    _running[mount.id] = token;
    final done = _scanCompleters[mount.id] = Completer<void>();
    if (job != null) {
      job.filesSeen = 0;
      if (silent && !_disposed) notifyListeners();
    }
    if (!silent) {
      _publish(
        mount.id,
        const MountScanStatus(progress: ScanProgress(directoriesDone: 0, filesSeen: 0, currentPath: '/')),
      );
    }

    try {
      await _mountManager.registry.registerScan(mount);
      final driver = _mountManager.driverFor(mount);
      void onProgress(ScanProgress progress) {
        final previous = job?.filesSeen;
        if (job != null) job.filesSeen = progress.filesSeen;
        if (!silent) {
          _publish(mount.id, MountScanStatus(progress: progress));
        } else if (!_disposed && previous != progress.filesSeen) {
          notifyListeners();
        }
      }

      final result = mode == LibraryUpdateMode.incremental
          ? await _libraryScanner.scanQuarkIncremental(
              mount,
              driver as QuarkStorageDriver,
              cancel: token,
              onProgress: onProgress,
            )
          : await _libraryScanner.scan(
              mount,
              driver,
              cancel: token,
              onProgress: onProgress,
              restart: mode == LibraryUpdateMode.full,
              onPendingVideosAdded: onPendingVideosAdded,
            );
      _running.remove(mount.id);
      if (result.cancelled) {
        if (silent) QuarkScanLog.event('${QuarkScanLog.source(mount.id)} 增量扫描已取消');
        if (!silent) _publish(mount.id, const MountScanStatus());
        return result;
      }
      _automaticFailures.remove(mount.id);
      if (!silent || result.hasChanges) _publish(mount.id, MountScanStatus(lastResult: result));
      if (job?._refreshWhenFinished != true && (!silent || result.hasChanges)) _libraryChanged();
      if (result.hasChanges) {
        _emitCatalogChanged({mount.id}, directoryPrefixes: result.touchedDirectories);
      }
      return result;
    } catch (e) {
      _running.remove(mount.id);
      if (token.isCancelled) {
        if (silent) QuarkScanLog.event('${QuarkScanLog.source(mount.id)} 增量扫描已取消');
        if (!silent) _publish(mount.id, const MountScanStatus());
        return null;
      }
      LibraryScanner.logFailure(mount, e);
      if (mount.kind == StorageKind.quark) {
        String? overflowCheckpoint;
        if (e is QuarkIncrementalOverflowException && mount.id.startsWith('member:')) {
          final state = await (repository.database.select(
            repository.database.libraryScanStates,
          )..where((t) => t.mountId.equals(mount.id))).getSingleOrNull();
          overflowCheckpoint = state?.quarkCheckpoint;
        }
        final attempts = ((_automaticFailures[mount.id]?.attempts ?? 0) + 1).clamp(1, 4);
        _automaticFailures[mount.id] = (
          attempts: attempts,
          retryAt: clock.now().add(automaticInterval * (1 << attempts)),
          rejectedCookie: e is StorageException && e.kind == StorageErrorKind.unauthorized
              ? mount.secret(MountKeys.secretCookie)
              : null,
          overflowCheckpoint: overflowCheckpoint,
        );
        if (silent) {
          final kind = e is StorageException ? e.kind.name : e.runtimeType.toString();
          QuarkScanLog.warning('${QuarkScanLog.source(mount.id)} 增量任务失败，错误=$kind');
        }
      }
      final message = e is StorageException ? e.message : '$e';
      if (job != null) {
        job._error ??= message;
      } else {
        _updateError = (mode: LibraryUpdateMode.full, message: message);
      }
      if (!silent) _publish(mount.id, MountScanStatus(error: message));
      return null;
    } finally {
      _running.remove(mount.id);
      if (identical(_scanCompleters[mount.id], done)) {
        _scanCompleters.remove(mount.id);
      }
      if (!done.isCompleted) done.complete();
    }
  }

  /// Re-files every mount's videos under the current naming rules from the
  /// names already stored, without listing any mount, then looks up what
  /// moved. Returns how many files moved.
  Future<int> refileAll() async {
    if (_disposed || !_canWriteLocalLibrary) return 0;
    var moved = 0;
    for (final mount in await _mountManager.registry.list()) {
      if (mount.id.startsWith('member:') || CloudMountMirror.isCloudMountId(mount.id)) continue;
      if (_running.containsKey(mount.id)) continue;
      moved += await _libraryScanner.refileFromNames(mount.id);
    }
    await repository.refreshAllLocalSourceAddedTimes();
    _libraryChanged();
    return moved;
  }

  /// Asks a running scan to stop after the directory it is on.
  void cancel(String mountId) => _running[mountId]?.cancel();

  /// Cancels any active scan on [mountId] and waits until its current
  /// directory step exits cleanly.
  Future<void> cancelAndAwaitMount(String mountId) async {
    _running[mountId]?.cancel();
    final job = _update;
    if (job != null && job.mountIds.contains(mountId)) {
      job.scrapingMounts.remove(mountId);
      if (job.mountIds.length == 1) {
        job.cancel.cancel();
      }
    }
    final done = _scanCompleters[mountId];
    if (done != null) {
      await done.future;
    }
  }

  /// Cancels every running update, per-mount scan, and background scrape and
  /// waits for active workers to unwind.
  Future<void> cancelAll() async {
    _update?.cancel.cancel();
    cancelScrape();
    for (final token in _running.values) {
      token.cancel();
    }
    for (final id in List<String>.of(_running.keys)) {
      final done = _scanCompleters[id];
      if (done != null) {
        await done.future;
      }
    }
    final job = _update;
    if (job != null && !job._finished.isCompleted) {
      await job._finished.future;
    }
  }

  /// Looks up every title waiting for metadata. Only the metadata sources
  /// are asked; no mount is read. A call while a run is going makes it run
  /// once more afterwards, so titles added meanwhile are not missed.
  /// [retryUnmatched] also retries titles earlier runs could not match.
  /// [restart] stops a run that is going after its current title and starts
  /// over at once, for when the settings it was started with changed.
  Future<void> scrapeLibrary({bool retryUnmatched = false, bool restart = false, bool allowKindChange = true}) {
    if (_disposed || !_canWriteLocalLibrary || scrape == null) return Future.value();
    final job = _update;
    if (job != null) {
      if (job.scanning && job._triggerManualScrape != null) {
        return job._triggerManualScrape!(retryUnmatched: retryUnmatched, restart: restart);
      }
      _scrapeAfterUpdate = true;
      _retryUnmatchedAfterUpdate |= retryUnmatched;
      _allowKindChangeAfterUpdate |= allowKindChange;
      if (restart) _scrapeCancelled = true;
      return Future.value();
    }
    final running = _scrapeRun;
    if (running != null) {
      _scrapeAgain = true;
      _retryUnmatchedAgain |= retryUnmatched;
      _allowKindChangeAgain |= allowKindChange;
      if (restart) _scrapeCancelled = true;
      return running;
    }
    return _scrapeRun = () async {
      var retry = retryUnmatched;
      var kindChange = allowKindChange;
      try {
        do {
          _scrapeAgain = false;
          _retryUnmatchedAgain = false;
          _allowKindChangeAgain = false;
          _scrapeCancelled = false;
          await _runScrape(retryUnmatched: retry, allowKindChange: kindChange);
          retry = _retryUnmatchedAgain;
          kindChange = _allowKindChangeAgain;
        } while (_scrapeAgain && !_disposed);
      } finally {
        _scrapeRun = null;
      }
    }();
  }

  Future<String?> _runScrape({
    bool retryUnmatched = false,
    Set<String>? mountIds,
    bool refreshMatched = false,
    bool allowKindChange = true,
    int? refreshBeforeMs,
    ScanCancelToken? cancel,
    bool silent = false,
    bool streaming = false,
  }) async {
    final job = cancel == null ? null : _update;
    if (job != null) {
      job.scraped = 0;
      job.scrapeTotal = 0;
    }
    bool isCancelled() => _disposed || _scrapeCancelled || cancel?.isCancelled == true;
    if (!silent) _publishScrape(LibraryScrapeStatus(running: true, runs: _scrapeStatus.runs));
    String? note;
    var hasChanges = false;
    try {
      final outcome = await scrape!(
        retryUnmatched: retryUnmatched,
        mountIds: mountIds,
        refreshMatched: refreshMatched,
        allowKindChange: allowKindChange,
        refreshBeforeMs: refreshBeforeMs,
        isCancelled: isCancelled,
        onProgress: (done, total) {
          final progressChanged = job != null && (job.scraped != done || job.scrapeTotal != total);
          if (progressChanged) {
            job.scraped = done;
            job.scrapeTotal = total;
          }
          if (silent) {
            if (progressChanged && !_disposed) notifyListeners();
            return;
          }
          _publishScrape(LibraryScrapeStatus(running: true, done: done, total: total, runs: _scrapeStatus.runs));
          final last = _lastLiveRefresh;
          final now = clock.now();
          if (done > 0 &&
              (streaming || done < total) &&
              (last == null || now.difference(last) >= _liveRefreshInterval)) {
            _libraryChanged();
          }
        },
      );
      note = outcome.note;
      hasChanges = outcome.hasChanges;
    } catch (e) {
      note = '$e';
    }
    if (streaming) {
      if (hasChanges && job != null) job._hasScrapeChanges = true;
      if (!silent) {
        _publishScrape(
          LibraryScrapeStatus(note: isCancelled() ? null : note, runs: _scrapeStatus.runs + (hasChanges ? 1 : 0)),
        );
      }
      if (hasChanges) {
        final last = _lastLiveRefresh;
        final now = clock.now();
        if (last == null || now.difference(last) >= _liveRefreshInterval) {
          _libraryChanged();
        } else {
          job?._pendingLibraryRefresh = true;
        }
      }
      return note;
    }
    if (job != null && !isCancelled()) job._error ??= note;
    if (!silent) {
      _publishScrape(LibraryScrapeStatus(note: isCancelled() ? null : note, runs: _scrapeStatus.runs + 1));
    }
    if (job?._refreshWhenFinished != true && hasChanges) _libraryChanged();
    if (job != null) {
      if (hasChanges) job._hasScrapeChanges = true;
    } else if (hasChanges) {
      _emitCatalogChanged(mountIds);
    }
    return note;
  }

  /// Stops a running lookup after the title it is on.
  void cancelScrape() {
    if (_update case final job? when job.scraping) {
      if (job.scanning) {
        job._streamingScrapePaused = true;
        _scrapeCancelled = true;
        return;
      }
      cancelUpdate(job);
      return;
    }
    _scrapeCancelled = true;
    _scrapeAgain = false;
  }

  void _publish(String mountId, MountScanStatus status) {
    if (_disposed) return;
    _status[mountId] = status;
    notifyListeners();
  }

  void _publishScrape(LibraryScrapeStatus status) {
    if (_disposed) return;
    _scrapeStatus = status;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _musicCancel?.cancel();
    _update?.cancel.cancel();
    for (final token in _running.values) {
      token.cancel();
    }
    super.dispose();
  }
}
