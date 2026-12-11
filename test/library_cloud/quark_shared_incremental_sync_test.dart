import 'dart:convert';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ttplay/database/app_database.dart';
import 'package:ttplay/library/library_repository.dart';
import 'package:ttplay/library/library_scan_service.dart';
import 'package:ttplay/library/library_scanner.dart';
import 'package:ttplay/library_cloud/cloud_api_client.dart';
import 'package:ttplay/library_cloud/member_library_sync.dart';
import 'package:ttplay/services/credential_vault.dart';
import 'package:ttplay/storage/drivers/quark_pc_session.dart';
import 'package:ttplay/storage/drivers/quark_storage_driver.dart';
import 'package:ttplay/storage/mount_manager.dart';
import 'package:ttplay/storage/mount_registry.dart';
import 'package:ttplay/storage/storage_driver.dart';
import 'package:ttplay/storage/storage_mount.dart';
import 'package:ttplay/storage/stream_variant.dart';

import '../test_helpers/prefs.dart';

Map<String, Object> _qFile(String id, String name, int time, {String parent = 'root', int size = 1024}) => {
  'fid': id,
  'pdir_fid': parent,
  'file_name': name,
  'dir': false,
  'updated_at': time,
  'size': size,
};

class _QuarkTestMountManager extends MountManager {
  _QuarkTestMountManager(super.registry, this.apiBase);

  final Uri apiBase;

  @override
  StorageDriver createDriver(StorageMount mount, {bool? useFallback, int? endpointIndex}) {
    if (mount.kind == StorageKind.quark) {
      return QuarkStorageDriver(
        cookie: mount.secret(MountKeys.secretCookie)!,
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

Future<LibraryScrapeOutcome> _fakeScrape(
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
    if (lower.contains('s01e')) {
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
                  title: 'Test Show',
                  sortTitle: 'test show',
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

    // Movie
    final movieId = lower.contains('second') ? '202' : '201';
    final movieWk = 'tmdb:movie:$movieId';
    final movie =
        await repo.findByWorkKey(movieWk) ??
        await (db
            .into(db.libraryItems)
            .insertReturning(
              LibraryItemsCompanion.insert(
                workKey: Value(movieWk),
                kind: LibraryKinds.movie,
                libraryType: LibraryTypes.movie,
                tmdbId: Value(movieId),
                scrapedAt: const Value(100),
                title: 'Movie $movieId',
                sortTitle: 'movie $movieId',
                addedAt: 100,
                updatedAt: 100,
              ),
            ));
    await repo.assignFile(file.id, movie.id);
    changed = true;
  }
  return LibraryScrapeOutcome(hasChanges: changed);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late HttpOverrides? previousHttpOverrides;
  late HttpServer quarkServer;
  late List<Map<String, Object>> searchRows;
  late Map<String, List<Map<String, Object>>> folderContents;
  late Map<String, List<Map<String, Object>>> folderAncestries;
  late List<String> folderReads;
  late List<int> searchPages;
  late bool overflowSearch;

  late Map<String, Map<String, dynamic>> cloudServer;
  late int cloudRevision;
  late List<String> postedKinds;
  late bool rejectScanState;

  setUp(() async {
    previousHttpOverrides = HttpOverrides.current;
    HttpOverrides.global = null;
    resetSharedPreferencesForTest();
    CredentialVault.resetKeyForTesting();
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

    searchRows = [];
    folderContents = {};
    folderAncestries = {};
    folderReads = [];
    searchPages = [];
    overflowSearch = false;

    quarkServer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    quarkServer.listen((request) async {
      final response = request.response;
      final query = request.uri.queryParameters;
      final page = int.parse(query['_page'] ?? '1');
      final size = int.parse(query['_size'] ?? '100');
      final isSearch = request.uri.path.endsWith('/file/search');
      final folder = query['pdir_fid'] ?? '0';
      final isAncestry = query['_fetch_full_path'] == '1';

      List<Map<String, Object>> rows;
      if (isSearch) {
        searchPages.add(page);
        if (overflowSearch) {
          final ts = 9000000 - page;
          rows = [for (var i = 0; i < size; i++) _qFile('ov-$page-$i', 'Overflow $page-$i.mkv', ts, parent: 'movies')];
        } else {
          rows = searchRows.skip((page - 1) * size).take(size).toList();
        }
      } else if (isAncestry) {
        rows = const [];
      } else {
        folderReads.add(folder);
        final all = folderContents[folder] ?? const [];
        rows = all.skip((page - 1) * size).take(size).toList();
      }

      response.headers.contentType = ContentType.json;
      response.write(
        jsonEncode({
          'code': 0,
          'data': {
            'list': rows,
            if (isAncestry)
              'full_path':
                  folderAncestries[folder] ??
                  [
                    {'fid': '0', 'file_name': 'Root'},
                  ],
          },
        }),
      );
      await response.close();
    });

    cloudServer = {};
    cloudRevision = 0;
    postedKinds = [];
    rejectScanState = false;
  });

  tearDown(() async {
    await quarkServer.close(force: true);
    HttpOverrides.global = previousHttpOverrides;
  });

  Future<
    ({
      AppDatabase db,
      LibraryRepository repo,
      LibraryScanner scanner,
      _QuarkTestMountManager mounts,
      LibraryScanService scans,
      MemberLibrarySync sync,
    })
  >
  createDevice(String deviceId, {Duration Function()? intervalProvider}) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await db.customStatement("INSERT INTO member_sync_active VALUES(1,'alice')");
    final mounts = _QuarkTestMountManager(
      MountRegistry(db),
      Uri.parse('http://127.0.0.1:${quarkServer.port}/1/clouddrive'),
    );
    final repo = LibraryRepository(db);
    final scanner = LibraryScanner(db, repo);
    final scans = LibraryScanService(
      repository: repo,
      scanner: scanner,
      mounts: mounts,
      backgroundIntervalProvider: intervalProvider,
      scrape:
          ({
            retryUnmatched = false,
            mountIds,
            refreshMatched = false,
            allowKindChange = true,
            refreshBeforeMs,
            isCancelled,
            onProgress,
          }) => _fakeScrape(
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
    final transport = MockClient((req) async {
      if (req.method == 'GET') {
        final after = int.parse(req.url.queryParameters['after'] ?? '0');
        final scopeParam = req.url.queryParameters['scope'];
        final items =
            cloudServer.values
                .where((r) => (r['revision'] as int) > after && (scopeParam != 'config' || r['kind'] != 'media'))
                .toList()
              ..sort((a, b) => (a['revision'] as int).compareTo(b['revision'] as int));
        return http.Response(
          jsonEncode({'code': 0, if (scopeParam == 'config') 'scope': 'config', 'items': items}),
          200,
        );
      }
      final incoming = (jsonDecode(req.body)['items'] as List).cast<Map<String, dynamic>>();
      if (rejectScanState && incoming.any((r) => r['kind'] == 'scan_state')) {
        return http.Response(jsonEncode({'code': 400, 'error': 'invalid_input', 'message': 'invalid records'}), 400);
      }
      final acks = <Map<String, dynamic>>[];
      for (final record in incoming) {
        final kind = record['kind'] as String;
        postedKinds.add(kind);
        final id = '$kind:${record['key']}';
        final old = cloudServer[id];
        if (old?['digest'] != record['digest'] && (old?['revision'] ?? 0) == record['revision']) {
          cloudServer[id] = {...record, 'revision': ++cloudRevision};
        }
        acks.add({'revision': cloudServer[id]!['revision'], 'applied': cloudServer[id]!['digest'] == record['digest']});
      }
      return http.Response(jsonEncode({'code': 0, 'acks': acks}), 200);
    });
    final api = CloudApiClient(baseUrl: 'http://test.invalid', accessToken: 'token', httpClient: transport);
    final key = Uint8List.fromList(List.filled(32, 7));
    final sync = MemberLibrarySync(db, mounts, api, 'alice', deviceId, key);

    addTearDown(() async {
      scans.dispose();
      await sync.close();
      await mounts.dispose();
      await db.close();
    });

    return (db: db, repo: repo, scanner: scanner, mounts: mounts, scans: scans, sync: sync);
  }

  StorageMount pcQuarkMount({bool autoIncremental = true}) {
    final session = QuarkPcSession(
      ticket: 'ticket-pc',
      uid: 'uid-alice',
      nickname: 'Alice',
      device: const QuarkPcDevice(utdid: 'utdid-pc', machine: 'DESKTOP-ALICE'),
    ).serialize();
    return StorageMount(
      id: 'pc-quark',
      kind: StorageKind.quark,
      displayName: '我的夸克',
      config: {MountKeys.quarkMode: 'pc', MountKeys.rootFolderId: '0', MountKeys.autoIncrementalScan: autoIncremental},
      secrets: {MountKeys.secretCookie: session, 'verifiedAccountUid': 'uid-alice'},
    );
  }

  void setupInitialQuarkDrive({int t1 = 1000000}) {
    const moviesDir = {'fid': 'movies', 'pdir_fid': '0', 'file_name': 'Movies', 'dir': true};
    const showDir = {'fid': 'show-dir', 'pdir_fid': '0', 'file_name': 'TestShow', 'dir': true};
    final m1 = _qFile('q-m1', 'First Movie (2023).mkv', t1, parent: 'movies');
    final e1 = _qFile('q-e1', 'TestShow.S01E01.mkv', t1, parent: 'show-dir');
    searchRows = [m1, e1];
    folderContents = {
      '0': [moviesDir, showDir],
      'movies': [m1],
      'show-dir': [e1],
    };
    folderAncestries = {
      'movies': [
        {'fid': '0', 'file_name': 'Root'},
        moviesDir,
      ],
      'show-dir': [
        {'fid': '0', 'file_name': 'Root'},
        showDir,
      ],
    };
  }

  test(
    'Scenario 1: PC full scan syncs baseline to TV; TV runs auto incremental without rescanning old files and PC receives updates',
    () async {
      var now = DateTime(2026, 12, 11, 10, 0);
      await withClock(Clock(() => now), () async {
        const t1 = 1000000;
        const t2 = 2000000;
        setupInitialQuarkDrive(t1: t1);

        final pc = await createDevice('pc-1');
        final tv = await createDevice('tv-1');

        await pc.mounts.registry.upsert(pcQuarkMount(autoIncremental: true));
        expect(await pc.scans.scanAllMounts(), isTrue);

        await pc.sync.run();
        await tv.sync.run();

        final tvMounts = await tv.mounts.registry.list();
        expect(tvMounts, hasLength(1));
        final tvQuark = tvMounts.single;
        expect(tvQuark.id, startsWith('member:'));
        expect(tvQuark.configBool(MountKeys.autoIncrementalScan), isTrue);
        expect(await tv.scans.hasIncrementalBaseline(tvQuark), isTrue);
        expect(await tv.db.select(tv.db.libraryFiles).get(), isEmpty);

        // New movie + new episode of existing show appear on Quark while PC is off.
        const moviesDir = {'fid': 'movies', 'pdir_fid': '0', 'file_name': 'Movies', 'dir': true};
        const showDir = {'fid': 'show-dir', 'pdir_fid': '0', 'file_name': 'TestShow', 'dir': true};
        final m1 = _qFile('q-m1', 'First Movie (2023).mkv', t1, parent: 'movies');
        final e1 = _qFile('q-e1', 'TestShow.S01E01.mkv', t1, parent: 'show-dir');
        final m2 = _qFile('q-m2', 'Second Movie (2024).mkv', t2, parent: 'movies');
        final e2 = _qFile('q-e2', 'TestShow.S01E02.mkv', t2, parent: 'show-dir');
        searchRows = [m2, e2, m1, e1];
        folderContents = {
          '0': [moviesDir, showDir],
          'movies': [m1, m2],
          'show-dir': [e1, e2],
        };

        now = now.add(const Duration(minutes: 2));
        folderReads.clear();
        searchPages.clear();

        // TV runs automatic incremental check (force=false!)
        await tv.scans.checkIncrementalUpdates(canRun: () => true);

        // Old files (q-m1, q-e1) must NOT be written into TV's local library_files!
        final tvFiles = await tv.db.select(tv.db.libraryFiles).get();
        expect(tvFiles.map((f) => f.remoteId), unorderedEquals(['q-m2', 'q-e2']));

        // q-e2 inherited the existing show workKey directly without needing pending show search.
        final tvEp2File = tvFiles.singleWhere((f) => f.remoteId == 'q-e2');
        expect(tvEp2File.workKey, 'tmdb:show:500');
        expect(tvEp2File.syncSeasonNumber, 1);
        expect(tvEp2File.syncEpisodeNumber, 2);

        // TV syncs back to cloud: media records must be uploaded BEFORE scan_state!
        postedKinds.clear();
        await tv.sync.run();
        final lastMediaIdx = postedKinds.lastIndexOf('media');
        final scanStateIdx = postedKinds.indexOf('scan_state');
        expect(lastMediaIdx, greaterThanOrEqualTo(0));
        expect(scanStateIdx, greaterThan(lastMediaIdx));

        // PC receives TV's media + watermark.
        await pc.sync.run();
        expect(pc.sync.scanStateUpdatedFromRemote, isTrue);

        final pcMovie2 = await pc.repo.findByWorkKey('tmdb:movie:202');
        expect(pcMovie2, isNotNull);
        final pcMovie2Versions = await pc.repo.versionsOf(pcMovie2!.id);
        expect(pcMovie2Versions.single.mountId, 'pc-quark');

        final pcEp2 = await pc.repo.findByWorkKey('tmdb:show:500:s1:e2');
        expect(pcEp2, isNotNull);
        final pcEp2Versions = await pc.repo.versionsOf(pcEp2!.id);
        expect(pcEp2Versions.single.mountId, 'pc-quark');

        final pcState = await (pc.db.select(
          pc.db.libraryScanStates,
        )..where((t) => t.mountId.equals('pc-quark'))).getSingle();
        expect(pcState.quarkCheckpoint, '0:$t2');

        // Next PC incremental check skips both files already handled by TV (zero folderReads!).
        now = now.add(const Duration(minutes: 2));
        folderReads.clear();
        searchPages.clear();
        await pc.scans.checkIncrementalUpdates(canRun: () => true);
        expect(searchPages, [1]);
        expect(folderReads, isEmpty);
      });
    },
  );

  test('Scenario 2: Unmatched file on TV caps shared watermark below its mtime so PC can still discover it', () async {
    var now = DateTime(2026, 12, 11, 10, 0);
    await withClock(Clock(() => now), () async {
      const t1 = 1000000;
      const tMatched = 2000000;
      const tUnmatched = 3000000;
      setupInitialQuarkDrive(t1: t1);

      final pc = await createDevice('pc-1');
      final tv = await createDevice('tv-1');
      await pc.mounts.registry.upsert(pcQuarkMount(autoIncremental: true));
      await pc.scans.scanAllMounts();
      await pc.sync.run();
      await tv.sync.run();

      final m1 = _qFile('q-m1', 'First Movie (2023).mkv', t1, parent: 'movies');
      final e1 = _qFile('q-e1', 'TestShow.S01E01.mkv', t1, parent: 'show-dir');
      final mMatched = _qFile('q-m2', 'Second Movie (2024).mkv', tMatched, parent: 'movies');
      final mBad = _qFile('q-bad', 'Unmatched Weird File.mkv', tUnmatched, parent: 'movies');
      searchRows = [mBad, mMatched, m1, e1];
      folderContents['movies'] = [m1, mMatched, mBad];

      now = now.add(const Duration(minutes: 2));
      await tv.scans.checkIncrementalUpdates(canRun: () => true);
      await tv.sync.run();

      final tvScanState = await tv.db.select(tv.db.libraryScanStates).getSingle();
      expect(tvScanState.quarkCheckpoint, '0:$tUnmatched', reason: 'local TV checkpoint advances to avoid loops');

      // PC syncs and gets capped shared watermark = tUnmatched - 1.
      await pc.sync.run();
      final pcScanState = await (pc.db.select(
        pc.db.libraryScanStates,
      )..where((t) => t.mountId.equals('pc-quark'))).getSingle();
      expect(pcScanState.quarkCheckpoint, '0:${tUnmatched - 1}');

      // PC incremental check still finds q-bad!
      now = now.add(const Duration(minutes: 2));
      folderReads.clear();
      await pc.scans.checkIncrementalUpdates(canRun: () => true);
      expect(folderReads, contains('movies'));
      final pcFiles = await pc.db.select(pc.db.libraryFiles).get();
      expect(pcFiles.any((f) => f.remoteId == 'q-bad'), isTrue);
    });
  });

  test(
    'Scenario 3: Monotonic watermark merge, bidirectional autoIncremental toggle, and zero duplicate uploads',
    () async {
      var now = DateTime(2026, 12, 11, 10, 0);
      await withClock(Clock(() => now), () async {
        const t1 = 1000000;
        const t2 = 2000000;
        const t3 = 3000000;
        setupInitialQuarkDrive(t1: t1);

        final pc = await createDevice('pc-1');
        final tv = await createDevice('tv-1');
        await pc.mounts.registry.upsert(pcQuarkMount(autoIncremental: false));
        await pc.scans.scanAllMounts();
        await pc.sync.run();
        await tv.sync.run();

        final tvQuark = (await tv.mounts.registry.list()).single;
        expect(tvQuark.configBool(MountKeys.autoIncrementalScan), isFalse);

        // Toggle ON -> OFF -> ON on PC.
        now = now.add(const Duration(seconds: 10));
        await pc.mounts.saveQuarkOptions('pc-quark', autoIncrementalScan: true);
        await pc.sync.run();
        await tv.sync.run();
        expect((await tv.mounts.registry.get(tvQuark.id))!.configBool(MountKeys.autoIncrementalScan), isTrue);

        now = now.add(const Duration(seconds: 10));
        await pc.mounts.saveQuarkOptions('pc-quark', autoIncrementalScan: false);
        await pc.sync.run();
        await tv.sync.run();
        expect((await tv.mounts.registry.get(tvQuark.id))!.configBool(MountKeys.autoIncrementalScan), isFalse);

        now = now.add(const Duration(seconds: 10));
        await pc.mounts.saveQuarkOptions('pc-quark', autoIncrementalScan: true);
        await pc.sync.run();
        await tv.sync.run();
        expect((await tv.mounts.registry.get(tvQuark.id))!.configBool(MountKeys.autoIncrementalScan), isTrue);

        // Concurrent advances: PC advances to t2, TV advances to t3 without syncing in between.
        final m1 = _qFile('q-m1', 'First Movie (2023).mkv', t1, parent: 'movies');
        final e1 = _qFile('q-e1', 'TestShow.S01E01.mkv', t1, parent: 'show-dir');
        final m2 = _qFile('q-m2', 'Second Movie (2024).mkv', t2, parent: 'movies');
        searchRows = [m2, m1, e1];
        folderContents['movies'] = [m1, m2];
        now = now.add(const Duration(minutes: 2));
        await pc.scans.checkIncrementalUpdates(canRun: () => true);

        final e2 = _qFile('q-e2', 'TestShow.S01E02.mkv', t3, parent: 'show-dir');
        searchRows = [e2, m2, m1, e1];
        folderContents['show-dir'] = [e1, e2];
        await tv.scans.checkIncrementalUpdates(canRun: () => true);

        // TV pushes t3 first, then PC syncs (hits revision conflict on scan_state, pulls t3, merges monotonically to max=t3).
        await tv.sync.run();
        await pc.sync.run();

        final pcState = await (pc.db.select(
          pc.db.libraryScanStates,
        )..where((t) => t.mountId.equals('pc-quark'))).getSingle();
        expect(pcState.quarkCheckpoint, '0:$t3');

        // Idle syncs must produce zero POSTs.
        postedKinds.clear();
        await pc.sync.run();
        await tv.sync.run();
        expect(postedKinds, isEmpty);
      });
    },
  );

  test('Scenario 4: 50-page overflow locks TV background incremental until PC resets baseline', () async {
    var now = DateTime(2026, 12, 11, 10, 0);
    await withClock(Clock(() => now), () async {
      const t1 = 1000000;
      const tNewBase = 9500000;
      setupInitialQuarkDrive(t1: t1);

      final pc = await createDevice('pc-1');
      final tv = await createDevice('tv-1');
      await pc.mounts.registry.upsert(pcQuarkMount(autoIncremental: true));
      await pc.scans.scanAllMounts();
      await pc.sync.run();
      await tv.sync.run();

      // Trigger 50-page overflow on TV.
      overflowSearch = true;
      now = now.add(const Duration(minutes: 2));
      searchPages.clear();
      await tv.scans.checkIncrementalUpdates(canRun: () => true);
      expect(searchPages, hasLength(50));

      // Even hours later, TV skips automatic incremental while checkpoint is still 0:t1.
      overflowSearch = false;
      now = now.add(const Duration(hours: 2));
      searchPages.clear();
      await tv.scans.checkIncrementalUpdates(canRun: () => true);
      expect(searchPages, isEmpty);

      // PC performs a full scan establishing new baseline tNewBase and syncs to TV.
      final m1 = _qFile('q-m1', 'First Movie (2023).mkv', tNewBase, parent: 'movies');
      final e1 = _qFile('q-e1', 'TestShow.S01E01.mkv', t1, parent: 'show-dir');
      searchRows = [m1, e1];
      folderContents['movies'] = [m1];
      await pc.scans.scanAllMounts();
      await pc.sync.run();
      await tv.sync.run();

      // Now TV unlocks and checks incremental updates normally.
      now = now.add(const Duration(minutes: 2));
      searchPages.clear();
      await tv.scans.checkIncrementalUpdates(canRun: () => true);
      expect(searchPages, [1]);
    });
  });

  test('Scenario 5: Legacy server returning HTTP 400 on scan_state degrades gracefully without failing sync', () async {
    setupInitialQuarkDrive(t1: 1000000);
    final pc = await createDevice('pc-1');
    await pc.mounts.registry.upsert(pcQuarkMount(autoIncremental: true));
    await pc.scans.scanAllMounts();

    rejectScanState = true;
    await expectLater(pc.sync.run(), completes);

    // Media and mount records were still synced to cloudServer.
    expect(cloudServer.values.where((r) => r['kind'] == 'mount'), isNotEmpty);
    expect(cloudServer.values.where((r) => r['kind'] == 'media'), isNotEmpty);
    expect(cloudServer.values.where((r) => r['kind'] == 'scan_state'), isEmpty);
  });
}
