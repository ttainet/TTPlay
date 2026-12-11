import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ttplay/database/app_database.dart';
import 'package:ttplay/library/library_repository.dart';
import 'package:ttplay/library/library_scan_service.dart';
import 'package:ttplay/library/library_scanner.dart';
import 'package:ttplay/library/local_library_client.dart';
import 'package:ttplay/library/member_scan_state_store.dart';
import 'package:ttplay/media/library_query.dart' as media_query;
import 'package:ttplay/services/credential_vault.dart';
import 'package:ttplay/services/multi_server_manager.dart';
import 'package:ttplay/session/app_session_controller.dart';
import 'package:ttplay/session/app_session_models.dart';
import 'package:ttplay/storage/drivers/quark_pc_session.dart';
import 'package:ttplay/storage/drivers/quark_storage_driver.dart';
import 'package:ttplay/storage/mount_manager.dart';
import 'package:ttplay/storage/mount_registry.dart';
import 'package:ttplay/storage/storage_driver.dart';
import 'package:ttplay/storage/storage_mount.dart';
import 'package:ttplay/storage/stream_variant.dart';
import 'package:ttplay/ttplay/ttplay_session_binder.dart';

import '../test_helpers/prefs.dart';

class _AcceptanceQuarkMountManager extends MountManager {
  _AcceptanceQuarkMountManager(super.registry, this.apiBase);

  final Uri apiBase;

  @override
  StorageDriver createDriver(StorageMount mount, {bool? useFallback, int? endpointIndex}) {
    if (mount.kind == StorageKind.quark) {
      return QuarkStorageDriver(
        cookie: mount.secret(MountKeys.secretCookie) ?? '',
        mode: QuarkMode.pc,
        rootFolderId: mount.configString(MountKeys.rootFolderId) ?? QuarkStorageDriver.defaultRootFolderId,
        requestInterval: Duration.zero,
        apiBase: apiBase,
      );
    }
    return super.createDriver(mount, useFallback: useFallback, endpointIndex: endpointIndex);
  }

  @override
  Future<List<StreamVariant>> streamVariants(StorageMount mount, StorageEntry entry) async => const [];
}

class _SimulatedQuarkDrive {
  late HttpServer _server;
  Uri get apiBase => Uri.parse('http://127.0.0.1:${_server.port}/1/clouddrive');

  int searchCalls = 0;
  int folderReads = 0;

  final List<Map<String, Object>> _allFiles = [];
  final Map<String, List<Map<String, Object>>> _folders = {
    '0': [
      {'fid': 'dir-movies', 'pdir_fid': '0', 'file_name': 'Movies', 'dir': true, 'updated_at': 1000, 'size': 0},
      {'fid': 'dir-shows', 'pdir_fid': '0', 'file_name': 'Shows', 'dir': true, 'updated_at': 1000, 'size': 0},
    ],
    'dir-movies': [],
    'dir-shows': [
      {'fid': 'dir-orbit', 'pdir_fid': 'dir-shows', 'file_name': 'Orbit', 'dir': true, 'updated_at': 1000, 'size': 0},
    ],
    'dir-orbit': [],
  };

  final Map<String, List<Map<String, Object>>> _ancestries = {
    '0': [
      {'fid': '0', 'file_name': 'Root'},
    ],
    'dir-movies': [
      {'fid': 'dir-movies', 'file_name': 'Movies'},
    ],
    'dir-shows': [
      {'fid': 'dir-shows', 'file_name': 'Shows'},
    ],
    'dir-orbit': [
      {'fid': 'dir-shows', 'file_name': 'Shows'},
      {'fid': 'dir-orbit', 'file_name': 'Orbit'},
    ],
  };

  void addFile({
    required String fid,
    required String parentId,
    required String name,
    required int mtime,
    int size = 1048576,
  }) {
    final row = <String, Object>{
      'fid': fid,
      'pdir_fid': parentId,
      'file_name': name,
      'dir': false,
      'updated_at': mtime,
      'size': size,
    };
    _allFiles.add(row);
    (_folders[parentId] ??= []).add(row);
  }

  Future<void> start() async {
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server.listen((request) async {
      final response = request.response;
      final path = request.uri.path;
      final query = request.uri.queryParameters;

      response.headers.contentType = ContentType.json;
      if (path.endsWith('/member')) {
        response.write(
          jsonEncode({
            'code': 0,
            'data': {
              'uid': 'quark-real-uid-1',
              'nickname': 'AcceptanceUser',
              'member_type': 'SVIP',
              'use_capacity': 1024,
              'total_capacity': 1048576,
            },
          }),
        );
        await response.close();
        return;
      }

      final page = int.parse(query['_page'] ?? '1');
      final size = int.parse(query['_size'] ?? '100');
      final folder = query['pdir_fid'] ?? '0';
      final isAncestry = query['_fetch_full_path'] == '1';
      final isSearch = path.endsWith('/file/search');

      List<Map<String, Object>> rows;
      if (isSearch) {
        searchCalls++;
        final sorted = [..._allFiles]..sort((a, b) => (b['updated_at'] as int).compareTo(a['updated_at'] as int));
        rows = sorted.skip((page - 1) * size).take(size).toList();
      } else if (isAncestry) {
        rows = const [];
      } else {
        folderReads++;
        final all = _folders[folder] ?? const [];
        rows = all.skip((page - 1) * size).take(size).toList();
      }

      response.write(
        jsonEncode({
          'code': 0,
          'data': {
            'list': rows,
            if (isAncestry)
              'full_path':
                  _ancestries[folder] ??
                  [
                    {'fid': '0', 'file_name': 'Root'},
                  ],
          },
        }),
      );
      await response.close();
    });
  }

  Future<void> close() => _server.close(force: true);
}

Future<LibraryScrapeOutcome> _acceptanceScrape(
  AppDatabase db,
  LibraryRepository repo, {
  bool retryUnmatched = false,
  Set<String>? mountIds,
  bool refreshMatched = false,
  bool allowKindChange = true,
  int? refreshBeforeMs,
  bool Function()? isCancelled,
  void Function(int done, int total)? onProgress,
}) async {
  final pendingFiles = await (db.select(
    db.libraryFiles,
  )..where((t) => t.role.equals(LibraryFileRoles.video) & t.matchState.equals(LibraryMatchStates.pending))).get();
  var changed = false;
  for (final file in pendingFiles) {
    if (mountIds != null && !mountIds.contains(file.mountId)) continue;
    final lower = file.path.toLowerCase();
    if (lower.contains('unmatched')) {
      await repo.setFileMatchState(file.id, LibraryMatchStates.unmatched);
      changed = true;
      continue;
    }

    if (lower.contains('orbit') && lower.contains('s01e')) {
      final epMatch = RegExp(r's01e(\d+)', caseSensitive: false).firstMatch(file.path);
      final ep = int.tryParse(epMatch?.group(1) ?? '1') ?? 1;
      const showWk = 'tmdb:show:500';
      final show =
          await repo.findByWorkKey(showWk) ??
          await (db
              .into(db.libraryItems)
              .insertReturning(
                LibraryItemsCompanion.insert(
                  workKey: const Value(showWk),
                  kind: LibraryKinds.show,
                  libraryType: LibraryTypes.show,
                  tmdbId: const Value('500'),
                  scrapedAt: const Value(100),
                  title: 'Orbit',
                  sortTitle: 'orbit',
                  addedAt: 100,
                  updatedAt: 100,
                ),
              ));
      final seasonWk = '$showWk:s1';
      final season =
          await repo.findByWorkKey(seasonWk) ??
          await (db
              .into(db.libraryItems)
              .insertReturning(
                LibraryItemsCompanion.insert(
                  workKey: Value(seasonWk),
                  kind: LibraryKinds.season,
                  libraryType: LibraryTypes.show,
                  parentId: Value(show.id),
                  showId: Value(show.id),
                  seasonNumber: const Value(1),
                  title: 'Season 1',
                  sortTitle: 'season 1',
                  addedAt: 100,
                  updatedAt: 100,
                ),
              ));
      final epWk = '$showWk:s1:e$ep';
      final episode =
          await repo.findByWorkKey(epWk) ??
          await (db
              .into(db.libraryItems)
              .insertReturning(
                LibraryItemsCompanion.insert(
                  workKey: Value(epWk),
                  kind: LibraryKinds.episode,
                  libraryType: LibraryTypes.show,
                  parentId: Value(season.id),
                  showId: Value(show.id),
                  seasonNumber: const Value(1),
                  episodeNumber: Value(ep),
                  title: 'Episode $ep',
                  sortTitle: 'episode $ep',
                  addedAt: 100,
                  updatedAt: 100,
                ),
              ));
      await repo.assignFile(file.id, episode.id);
      changed = true;
      continue;
    }

    String? tmdbId;
    String? title;
    final oldMatch = RegExp(r'old(\d+)', caseSensitive: false).firstMatch(file.path);
    if (oldMatch != null) {
      final n = int.parse(oldMatch.group(1)!);
      tmdbId = '${100 + n}';
      title = 'Old $n';
    } else if (lower.contains('newfilm')) {
      tmdbId = '600';
      title = 'NewFilm';
    }
    if (tmdbId == null || title == null) {
      await repo.setFileMatchState(file.id, LibraryMatchStates.unmatched);
      changed = true;
      continue;
    }
    final movieWk = 'tmdb:movie:$tmdbId';
    final movie =
        await repo.findByWorkKey(movieWk) ??
        await (db
            .into(db.libraryItems)
            .insertReturning(
              LibraryItemsCompanion.insert(
                workKey: Value(movieWk),
                kind: LibraryKinds.movie,
                libraryType: LibraryTypes.movie,
                tmdbId: Value(tmdbId),
                scrapedAt: const Value(100),
                title: title,
                sortTitle: title.toLowerCase(),
                addedAt: 100,
                updatedAt: 100,
              ),
            ));
    await repo.assignFile(file.id, movie.id);
    changed = true;
  }
  return LibraryScrapeOutcome(hasChanges: changed);
}

class _RealDevice {
  _RealDevice._({
    required this.dir,
    required this.isTv,
    required this.quarkApiBase,
    required this.db,
    required this.repo,
    required this.mounts,
    required this.localClient,
    required this.serverManager,
    required this.session,
    required this.binder,
    required this.scans,
  });

  final Directory dir;
  final bool isTv;
  final Uri quarkApiBase;
  final AppDatabase db;
  final LibraryRepository repo;
  final _AcceptanceQuarkMountManager mounts;
  final LocalLibraryClient localClient;
  final MultiServerManager serverManager;
  final AppSessionController session;
  final TtplaySessionBinder binder;
  final LibraryScanService scans;
  bool _closed = false;

  static Future<_RealDevice> boot({required Directory dir, required bool isTv, required Uri quarkApiBase}) async {
    final dbFile = File('${dir.path}/ttplay_library.db');
    final bootstrap = await AppDatabase.open(
      isTvos: false,
      databaseFile: dbFile,
      executorFactory: (file) => NativeDatabase(file),
    );
    final db = bootstrap.database;
    final repo = LibraryRepository(db);
    final mounts = _AcceptanceQuarkMountManager(MountRegistry(db), quarkApiBase);
    final localClient = LocalLibraryClient(repository: repo, mounts: mounts);
    final serverManager = MultiServerManager();
    final session = AppSessionController(db: db, mountManager: mounts);
    final binder = TtplaySessionBinder(
      sessionController: session,
      serverManager: serverManager,
      localLibraryClient: localClient,
      isTv: () => isTv,
    );
    final scans = LibraryScanService(
      repository: repo,
      scanner: LibraryScanner(db, repo),
      mounts: mounts,
      backgroundIntervalProvider: () => const Duration(milliseconds: 50),
      scrape:
          ({
            bool retryUnmatched = false,
            Set<String>? mountIds,
            bool refreshMatched = false,
            bool allowKindChange = true,
            int? refreshBeforeMs,
            bool Function()? isCancelled,
            void Function(int done, int total)? onProgress,
          }) => _acceptanceScrape(
            db,
            repo,
            retryUnmatched: retryUnmatched,
            mountIds: mountIds,
            refreshMatched: refreshMatched,
            allowKindChange: allowKindChange,
            refreshBeforeMs: refreshBeforeMs,
            isCancelled: isCancelled,
            onProgress: onProgress,
          ),
    );
    scans.onCatalogChanged = (_) => binder.scheduleCatalogSync(delay: const Duration(milliseconds: 250));

    return _RealDevice._(
      dir: dir,
      isTv: isTv,
      quarkApiBase: quarkApiBase,
      db: db,
      repo: repo,
      mounts: mounts,
      localClient: localClient,
      serverManager: serverManager,
      session: session,
      binder: binder,
      scans: scans,
    );
  }

  Future<void> shutdown() async {
    if (_closed) return;
    _closed = true;
    scans.dispose();
    await binder.cloudProjectionEngine?.closeForSessionChange();
    binder.dispose();
    session.dispose();
    await mounts.dispose();
    serverManager.dispose();
    await db.close();
  }
}

Future<void> _waitUntil(
  Future<bool> Function() condition, {
  Duration timeout = const Duration(seconds: 15),
  required String reason,
}) async {
  final deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    if (await condition()) return;
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
  fail('Timed out after ${timeout.inSeconds}s waiting for: $reason');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final serverUrl = Platform.environment['TTPLAY_TEST_MEMBER_SERVER'];

  late HttpOverrides? previousHttpOverrides;
  late _SimulatedQuarkDrive quark;
  final tempDirs = <Directory>[];
  final activeDevices = <_RealDevice>[];

  setUp(() async {
    previousHttpOverrides = HttpOverrides.current;
    HttpOverrides.global = null;
    resetSharedPreferencesForTest();
    CredentialVault.resetKeyForTesting();
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    quark = _SimulatedQuarkDrive();
    await quark.start();
  });

  tearDown(() async {
    for (final dev in activeDevices.reversed) {
      await dev.shutdown();
    }
    activeDevices.clear();
    await quark.close();
    for (final dir in tempDirs) {
      try {
        if (await dir.exists()) await dir.delete(recursive: true);
      } catch (_) {}
    }
    tempDirs.clear();
    HttpOverrides.global = previousHttpOverrides;
  });

  test(
    'real-world acceptance: PC full scan -> SSE -> TV cold restart & backfill -> TV incremental -> PC reboot & catch unmatched -> SSE toggle off',
    () async {
      final url = serverUrl!;
      final pcDir = await Directory.systemTemp.createTemp('ttplay-accept-pc-');
      final tvDir = await Directory.systemTemp.createTemp('ttplay-accept-tv-');
      tempDirs.addAll([pcDir, tvDir]);

      // Seed Quark drive library before Phase 1.
      for (var i = 1; i <= 5; i++) {
        quark.addFile(
          fid: 'f-old-$i',
          parentId: 'dir-movies',
          name: 'Old$i (202$i).mkv',
          mtime: 1000 + i,
          size: 500000 + i * 1000,
        );
      }
      quark.addFile(fid: 'f-old-1-srt', parentId: 'dir-movies', name: 'Old1 (2021).srt', mtime: 1001, size: 1200);
      quark.addFile(fid: 'f-ep1', parentId: 'dir-orbit', name: 'Orbit.S01E01.mkv', mtime: 1010, size: 800000);

      // ── Phase 1: PC registers & scans; TV logs in & receives real SSE updates ──
      var pc = await _RealDevice.boot(dir: pcDir, isTv: false, quarkApiBase: quark.apiBase);
      activeDevices.add(pc);
      final pcSession = await pc.session.registerSelfHosted(
        serverUrl: url,
        username: 'accept_user',
        password: 'Accept-Pass-2026!',
      );
      await pc.binder.syncFromSession();

      var tv = await _RealDevice.boot(dir: tvDir, isTv: true, quarkApiBase: quark.apiBase);
      activeDevices.add(tv);
      final tvSession = await tv.session.loginSelfHosted(
        serverUrl: url,
        username: 'accept_user',
        password: 'Accept-Pass-2026!',
      );
      await tv.binder.syncFromSession();
      // Give TV's SSE stream a moment to attach cleanly on the Go hub before PC pushes.
      await Future<void>.delayed(const Duration(milliseconds: 250));

      final pcCookie = QuarkPcSession(
        ticket: 'ticket-pc',
        uid: 'quark-real-uid-1',
        nickname: 'AcceptanceUser',
        device: const QuarkPcDevice(utdid: 'utdid-pc', machine: 'DESKTOP-ACCEPT'),
      ).serialize();
      final pcMount = StorageMount(
        id: 'pc-quark',
        kind: StorageKind.quark,
        displayName: '我的夸克网盘',
        config: const {MountKeys.quarkMode: 'pc', MountKeys.rootFolderId: '0', MountKeys.autoIncrementalScan: true},
        secrets: {MountKeys.secretCookie: pcCookie, 'verifiedAccountUid': 'quark-real-uid-1'},
      );
      await pc.mounts.registry.upsert(pcMount);
      await pc.mounts.probeAll(force: true);
      expect(pc.mounts.isMountOnline('pc-quark'), isTrue);

      await pc.scans.scanAllMounts();
      final pcInitialScan = await (pc.db.select(
        pc.db.libraryScanStates,
      )..where((t) => t.mountId.equals('pc-quark'))).getSingle();
      expect(pcInitialScan.quarkCheckpoint, '0:1010');

      // Do NOT manually call tv.binder.syncCloudProjection() or pc.binder.syncCloudProjection()!
      // Rely purely on scans.onCatalogChanged -> scheduleCatalogSync -> Go API -> SSE -> TV sync.
      late StorageMount tvMount;
      await _waitUntil(() async {
        final all = await tv.mounts.registry.list();
        final mirrored = all.where((m) => m.id.startsWith('member:') && m.kind == StorageKind.quark).toList();
        if (mirrored.isEmpty) return false;
        final candidate = mirrored.first;
        if (!candidate.configBool(MountKeys.autoIncrementalScan)) return false;
        if (!await tv.scans.hasIncrementalBaseline(candidate)) return false;
        final movies = await tv.localClient.fetchLibraryPagedContent(
          'movie',
          query: const media_query.LibraryQuery(limit: 50),
        );
        final shows = await tv.localClient.fetchLibraryPagedContent(
          'show',
          query: const media_query.LibraryQuery(limit: 50),
        );
        if (movies.items.length != 5 || shows.items.length != 1) return false;
        tvMount = candidate;
        return true;
      }, reason: 'TV to auto-receive member Quark mount, watermark baseline, and catalog via real SSE');

      expect(tvMount.canScanOnDevice, isTrue);
      expect(tvMount.configBool(MountKeys.autoIncrementalScan), isTrue);
      expect(await tv.db.select(tv.db.libraryFiles).get(), isEmpty);

      final tvShowsPhase1 = await tv.localClient.fetchLibraryPagedContent(
        'show',
        query: const media_query.LibraryQuery(limit: 50),
      );
      final tvEpisodesPhase1 = await tv.localClient.fetchPlayableDescendants(tvShowsPhase1.items.single.id);
      expect(tvEpisodesPhase1.map((e) => e.index), [1]);
      final tvEp1Versions = await tv.repo.versionsOf(int.parse(tvEpisodesPhase1.single.id));
      expect(tvEp1Versions.single.mountId, tvMount.id);

      final tvHubsPhase1 = await tv.localClient.fetchGlobalHubs();
      expect(tvHubsPhase1, isNotEmpty);

      stdout.writeln('Phase 1 PASSED: PC full scan -> debounced push -> real Go SSE -> TV catalog ready');

      // ── Phase 2: PC shuts down; TV simulates legacy upgrade backfill + cold restart + TV incremental ──
      try {
        await _waitUntil(
          () async => await pc.binder.pendingMutationCount() == 0,
          reason: 'PC to finish pushing initial catalog before shutdown',
        );
      } catch (e) {
        final summary = await pc.binder.pendingSummary();
        final owners = await pc.db.customSelect('SELECT * FROM member_mount_owners').get();
        final items = await pc.db.customSelect('SELECT media_id, sync_mark FROM library_items').get();
        final creds = await pc.db.customSelect('SELECT scope, range_key, op FROM member_portable_credentials').get();
        final scanSt = await pc.db
            .customSelect(
              'SELECT scope, range_key, local_watermark, synced_watermark, needs_push FROM main.member_scan_states',
            )
            .get();
        fail(
          '$e\nsummary=$summary'
          '\nowners=${owners.map((r) => r.data).toList()}'
          '\nitems=${items.map((r) => r.data).toList()}'
          '\ncreds=${creds.map((r) => r.data).toList()}'
          '\nscanStates=${scanSt.map((r) => r.data).toList()}',
        );
      }
      await pc.shutdown();

      // Simulate upgrading an older TV database where member_known_files has not been backfilled yet.
      await tv.db.customStatement('DELETE FROM main.member_known_files');
      await tv.db.customStatement('DELETE FROM main.member_known_files_meta');
      await tv.shutdown();

      tv = await _RealDevice.boot(dir: tvDir, isTv: true, quarkApiBase: quark.apiBase);
      activeDevices.add(tv);
      tv.session.debugSetStateForTesting(mode: AppLoginMode.selfHosted, selfHostedSession: tvSession);
      await tv.binder.syncFromSession();

      // User authorizes Quark cookie on TV's synced member mount.
      final tvCookie = QuarkPcSession(
        ticket: 'ticket-tv',
        uid: 'quark-real-uid-1',
        nickname: 'AcceptanceUser',
        device: const QuarkPcDevice(utdid: 'utdid-tv', machine: 'TV-ACCEPT'),
      ).serialize();
      await tv.mounts.registry.updateSecret(tvMount.id, MountKeys.secretCookie, tvCookie);
      await tv.mounts.probeAll(force: true);
      expect(tv.mounts.isMountOnline(tvMount.id), isTrue);

      // Add new files to Quark while PC is shut down:
      // 1) S01E02 in known show dir /Shows/Orbit (tests same-dir episode inheritance + subtitle-free skip)
      // 2) NewFilm (2025) + paired .chs.srt in /Movies (tests folder listing with 5 known old movies skipped)
      // 3) Unmatched.Clip.mkv with highest mtime (tests watermark capping at 2199)
      quark.addFile(fid: 'f-ep2', parentId: 'dir-orbit', name: 'Orbit.S01E02.mkv', mtime: 2000, size: 820000);
      quark.addFile(fid: 'f-new', parentId: 'dir-movies', name: 'NewFilm (2025).mkv', mtime: 2100, size: 950000);
      quark.addFile(fid: 'f-new-srt', parentId: 'dir-movies', name: 'NewFilm (2025).chs.srt', mtime: 2101, size: 1800);
      quark.addFile(fid: 'f-unmatched', parentId: 'dir-movies', name: 'Unmatched.Clip.mkv', mtime: 2200, size: 400000);

      // Let test background interval (50ms) elapse naturally since last scan timestamp.
      await Future<void>.delayed(const Duration(milliseconds: 80));
      await tv.scans.checkIncrementalUpdates(canRun: () => true);

      // Verify legacy backfill ran.
      final backfillMeta = await tv.db.customSelect('SELECT backfill_version FROM main.member_known_files_meta').get();
      expect(backfillMeta.single.read<int>('backfill_version'), 1);

      // TV's library_files should have ONLY the 3 new videos + 1 new subtitle (NONE of the 5 old movies / S01E01!).
      final tvFilesAfterInc = await tv.db.select(tv.db.libraryFiles).get();
      expect(tvFilesAfterInc.map((f) => f.remoteId), unorderedEquals(['f-ep2', 'f-new', 'f-new-srt', 'f-unmatched']));
      final tvEp2File = tvFilesAfterInc.singleWhere((f) => f.remoteId == 'f-ep2');
      expect(tvEp2File.matchState, LibraryMatchStates.matched);
      expect(tvEp2File.workKey, 'tmdb:show:500');
      final tvUnmatchedFile = tvFilesAfterInc.singleWhere((f) => f.remoteId == 'f-unmatched');
      expect(tvUnmatchedFile.matchState, LibraryMatchStates.unmatched);

      // Verify TV LocalLibraryClient now exposes 6 movies + 2 episodes, plus NewFilm's subtitle.
      final tvMoviesPhase2 = await tv.localClient.fetchLibraryPagedContent(
        'movie',
        query: const media_query.LibraryQuery(limit: 50),
      );
      expect(tvMoviesPhase2.items, hasLength(6));
      final tvNewFilm = tvMoviesPhase2.items.singleWhere((m) => m.title == 'NewFilm');
      final tvNewFilmVersions = await tv.repo.versionsOf(int.parse(tvNewFilm.id));
      expect(tvNewFilmVersions.single.mountId, tvMount.id);
      final tvNewFilmSubs = await tv.repo.documents.subtitlesFor(tvNewFilmVersions.single);
      expect(tvNewFilmSubs?.map((s) => s.path), ['/Movies/NewFilm (2025).chs.srt']);

      final tvShowsPhase2 = await tv.localClient.fetchLibraryPagedContent(
        'show',
        query: const media_query.LibraryQuery(limit: 50),
      );
      final tvEpisodesPhase2 = await tv.localClient.fetchPlayableDescendants(tvShowsPhase2.items.single.id);
      expect(tvEpisodesPhase2.map((e) => e.index), [1, 2]);

      // TV local checkpoint is 0:2200, while shared synced_watermark is capped at 2199!
      final tvScanStatePhase2 = await (tv.db.select(
        tv.db.libraryScanStates,
      )..where((t) => t.mountId.equals(tvMount.id))).getSingle();
      expect(tvScanStatePhase2.quarkCheckpoint, '0:2200');

      final scope = tvSession.scopeKey;
      final rangeKey = await MemberScanStateStore(tv.db).rangeKeyForMount(tvMount.id, scope: scope);
      expect(rangeKey, isNotNull);
      final tvSharedState = await MemberScanStateStore(tv.db).getScanState(scope, rangeKey!);
      expect(tvSharedState?.localWatermark, 2200);
      expect(tvSharedState?.syncedWatermark, 2199);

      // Wait for TV's automatic onCatalogChanged -> scheduleCatalogSync -> real Go server push (NO manual push!).
      await _waitUntil(() async {
        if (await tv.binder.pendingMutationCount() != 0) return false;
        final st = await MemberScanStateStore(tv.db).getScanState(scope, rangeKey);
        return st != null && !st.needsPush && st.syncedWatermark == 2199;
      }, reason: 'TV to automatically upload new media and capped watermark 2199 to Go server');

      stdout.writeln('Phase 2 PASSED: TV cold restart + backfill + incremental skip + capped watermark push');

      // ── Phase 3: PC cold reboots -> receives TV updates on original mount -> skips TV's new films & catches unmatched ──
      pc = await _RealDevice.boot(dir: pcDir, isTv: false, quarkApiBase: quark.apiBase);
      activeDevices.add(pc);
      pc.session.debugSetStateForTesting(mode: AppLoginMode.selfHosted, selfHostedSession: pcSession);
      await pc.binder.syncFromSession();
      await pc.mounts.probeAll(force: true);
      expect(pc.mounts.isMountOnline('pc-quark'), isTrue);

      // Before PC runs any scan, PC already sees all 6 movies and both Orbit episodes on pc-quark!
      final pcMoviesBeforeScan = await pc.localClient.fetchLibraryPagedContent(
        'movie',
        query: const media_query.LibraryQuery(limit: 50),
      );
      expect(pcMoviesBeforeScan.items, hasLength(6));
      final pcNewFilm = pcMoviesBeforeScan.items.singleWhere(
        (m) => m.title == 'NewFilm' || m.title == '正在加载片名…' || m.title == 'tmdb:movie:600',
      );
      expect(await pc.repo.documents.byKey('tmdb:movie:600'), isNotNull);
      final pcNewFilmVersions = await pc.repo.versionsOf(int.parse(pcNewFilm.id));
      expect(pcNewFilmVersions.single.mountId, 'pc-quark');
      expect(pcNewFilmVersions.single.remoteId, 'f-new');
      expect(pcNewFilmVersions.single.path, '/Movies/NewFilm (2025).mkv');
      expect(pcNewFilmVersions.single.size, 950000);

      final pcShowsBeforeScan = await pc.localClient.fetchLibraryPagedContent(
        'show',
        query: const media_query.LibraryQuery(limit: 50),
      );
      final pcEpisodesBeforeScan = await pc.localClient.fetchPlayableDescendants(pcShowsBeforeScan.items.single.id);
      expect(pcEpisodesBeforeScan.map((e) => e.index), [1, 2]);
      final pcEp2Versions = await pc.repo.versionsOf(int.parse(pcEpisodesBeforeScan[1].id));
      expect(pcEp2Versions.single.mountId, 'pc-quark');

      // PC checkpoint synced from TV to capped watermark 2199, and PC did not insert f-ep2 or f-new into library_files.
      final pcScanStateBeforeInc = await (pc.db.select(
        pc.db.libraryScanStates,
      )..where((t) => t.mountId.equals('pc-quark'))).getSingle();
      expect(pcScanStateBeforeInc.quarkCheckpoint, '0:2199');
      var pcFiles = await pc.db.select(pc.db.libraryFiles).get();
      expect(pcFiles.where((f) => f.remoteId == 'f-ep2' || f.remoteId == 'f-new'), isEmpty);

      // Let PC cooldown pass and run PC's automatic incremental check.
      await Future<void>.delayed(const Duration(milliseconds: 80));
      await pc.scans.checkIncrementalUpdates(canRun: () => true);

      pcFiles = await pc.db.select(pc.db.libraryFiles).get();
      // PC discovered f-unmatched (mtime 2200 > 2199) and skipped TV's already-known f-ep2 & f-new!
      expect(pcFiles.where((f) => f.remoteId == 'f-ep2' || f.remoteId == 'f-new'), isEmpty);
      final pcUnmatched = pcFiles.singleWhere((f) => f.remoteId == 'f-unmatched');
      expect(pcUnmatched.mountId, 'pc-quark');
      expect(pcUnmatched.matchState, LibraryMatchStates.unmatched);

      final pcScanStateAfterInc = await (pc.db.select(
        pc.db.libraryScanStates,
      )..where((t) => t.mountId.equals('pc-quark'))).getSingle();
      expect(pcScanStateAfterInc.quarkCheckpoint, '0:2200');

      // Toggle autoIncrementalScan OFF on PC and push -> verify TV auto-receives via real SSE and stops scanning.
      await pc.mounts.registry.updateQuarkOptions('pc-quark', autoIncrementalScan: false);
      await pc.binder.syncCloudProjection();

      await _waitUntil(() async {
        final current = await tv.mounts.registry.get(tvMount.id);
        return current != null && !current.configBool(MountKeys.autoIncrementalScan);
      }, reason: 'TV member mount to receive autoIncrementalScan=false via real SSE');

      final searchCallsBefore = quark.searchCalls;
      await Future<void>.delayed(const Duration(milliseconds: 80));
      await tv.scans.checkIncrementalUpdates(canRun: () => true);
      expect(quark.searchCalls, searchCallsBefore);

      expect(await pc.binder.pendingMutationCount(), 0);
      expect(await tv.binder.pendingMutationCount(), 0);

      stdout.writeln('Phase 3 PASSED: PC reboot + TV media playable on pc-quark + unmatched caught + SSE toggle off');
    },
    skip: serverUrl == null || serverUrl.isEmpty ? 'Run through TestFlutterQuarkSharedIncrementalAcceptance' : false,
  );
}
