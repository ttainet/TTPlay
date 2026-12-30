import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ttplay/database/app_database.dart';
import 'package:ttplay/library/library_repository.dart';
import 'package:ttplay/library/library_scan_service.dart';
import 'package:ttplay/library/library_scanner.dart';
import 'package:ttplay/library/music_scraper.dart';
import 'package:ttplay/library/scrapers/server_music_metadata_provider.dart';
import 'package:ttplay/storage/mount_manager.dart';
import 'package:ttplay/storage/mount_registry.dart';
import 'package:ttplay/storage/storage_mount.dart';

void main() {
  late AppDatabase db;
  late LibraryRepository repo;
  late HttpServer server;
  late String serverUrl;
  var identifyAlbumCalls = <String>[];
  var failIdentifyAlbums = <String>{};
  var serverErrorIdentifyAlbums = <String>{};

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    repo = LibraryRepository(db);
    identifyAlbumCalls = <String>[];
    failIdentifyAlbums = <String>{};
    serverErrorIdentifyAlbums = <String>{};
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    serverUrl = 'http://${server.address.address}:${server.port}';
    server.listen((req) async {
      final path = req.uri.path;
      req.response.headers.contentType = ContentType.json;
      if (path == '/api/v1/public/music/identify-album') {
        final rawBody = await utf8.decoder.bind(req).join();
        final payload = jsonDecode(rawBody) as Map<String, dynamic>;
        final albumQuery = '${payload['album'] ?? ''}';
        identifyAlbumCalls.add(albumQuery);
        if (serverErrorIdentifyAlbums.contains(albumQuery)) {
          req.response.statusCode = 500;
          req.response.write(jsonEncode({'code': 500, 'error': 'server error'}));
        } else if (failIdentifyAlbums.contains(albumQuery)) {
          req.response.write(jsonEncode({'code': 0, 'matched': false}));
        } else {
          req.response.write(
            jsonEncode({
              'code': 0,
              'matched': true,
              'confidence': 0.96,
              'source': 'itunes',
              'album_key': 'itunes:album:1001',
              'artist_key': 'itunes:artist:2001',
              'album': {
                'provider': 'itunes',
                'external_id': '1001',
                'album_key': 'itunes:album:1001',
                'title': 'Fantasy',
                'artist_name': 'Jay Chou',
                'artist_id': '2001',
                'artist_key': 'itunes:artist:2001',
                'album_type': 'album',
                'year': 2001,
                'release_date': '2001-09-14',
                'genres': ['Mandopop', 'R&B'],
                'cover_url': 'https://is1-ssl.mzstatic.com/image/thumb/cover.jpg',
                'itunes_id': '1001',
              },
              'artist': {
                'provider': 'itunes',
                'external_id': '2001',
                'artist_key': 'itunes:artist:2001',
                'name': 'Jay Chou',
                'image_url': 'https://is1-ssl.mzstatic.com/image/thumb/artist.jpg',
                'genres': ['Mandopop'],
                'itunes_id': '2001',
              },
            }),
          );
        }
      } else if (path == '/api/v1/public/music/artist/deezer/99') {
        req.response.write(
          jsonEncode({
            'code': 0,
            'artist': {
              'provider': 'deezer',
              'external_id': '99',
              'artist_key': 'deezer:artist:99',
              'name': 'Manual Artist',
              'image_url': 'https://cdn-images.dzcdn.net/images/artist/99.jpg',
            },
          }),
        );
      } else {
        req.response.statusCode = 404;
        req.response.write(jsonEncode({'code': 404, 'error': 'not found'}));
      }
      await req.response.close();
    });
  });

  tearDown(() async {
    await server.close(force: true);
    await db.close();
  });

  test('scrapePending identifies album/artist and applyManualAlbumMatch locks album', () async {
    final artistId = await repo.insertItem(
      LibraryItemsCompanion.insert(
        kind: LibraryKinds.artist,
        libraryType: LibraryTypes.music,
        title: 'Jay Chou',
        sortTitle: 'jay chou',
        addedAt: 1,
        updatedAt: 1,
      ),
    );
    final albumId = await repo.insertItem(
      LibraryItemsCompanion.insert(
        kind: LibraryKinds.album,
        libraryType: LibraryTypes.music,
        parentId: Value(artistId),
        showId: Value(artistId),
        title: '范特西',
        sortTitle: '范特西',
        addedAt: 1,
        updatedAt: 1,
      ),
    );
    await repo.insertItem(
      LibraryItemsCompanion.insert(
        kind: LibraryKinds.track,
        libraryType: LibraryTypes.music,
        parentId: Value(albumId),
        showId: Value(artistId),
        seasonNumber: const Value(1),
        episodeNumber: const Value(1),
        title: '爱在西元前',
        sortTitle: '爱在西元前',
        addedAt: 1,
        updatedAt: 1,
      ),
    );

    final scraper = MusicScraper(
      repository: repo,
      resolveEndpoint: () async => (serverUrl: serverUrl, accessToken: null, isOfficial: false),
    );

    final updated = await scraper.scrapePending();
    expect(updated, 1);

    final scrapedAlbum = (await repo.getItem(albumId))!;
    expect(scrapedAlbum.item.workKey, 'itunes:album:1001');
    expect(scrapedAlbum.item.title, 'Fantasy');
    expect(scrapedAlbum.item.year, 2001);
    expect(scrapedAlbum.item.posterSource, 'https://is1-ssl.mzstatic.com/image/thumb/cover.jpg');
    expect(scrapedAlbum.item.locked, isFalse);

    final albumExtra = await repo.getMusicExtra(albumId);
    expect(albumExtra?.albumType, 'album');
    expect(albumExtra?.itunesId, '1001');

    final scrapedArtist = (await repo.getItem(artistId))!;
    expect(scrapedArtist.item.workKey, 'itunes:artist:2001');
    expect(scrapedArtist.item.posterSource, 'https://is1-ssl.mzstatic.com/image/thumb/artist.jpg');

    await scraper.applyManualAlbumMatch(
      albumId,
      const MusicAlbumDetail(
        provider: 'deezer',
        externalId: '888',
        albumKey: 'deezer:album:888',
        title: 'Fantasy (Deluxe)',
        artistId: '99',
        artistKey: 'deezer:artist:99',
        artistName: 'Manual Artist',
        albumType: 'album',
        year: 2002,
        coverUrl: 'https://cdn-images.dzcdn.net/images/cover/888.jpg',
        deezerId: '888',
      ),
    );

    final lockedAlbum = (await repo.getItem(albumId))!;
    expect(lockedAlbum.item.locked, isTrue);
    expect(lockedAlbum.item.workKey, 'deezer:album:888');
    expect(lockedAlbum.item.title, 'Fantasy (Deluxe)');
  });

  test('scrapePending respects retryUnmatched, locked items, placeholders, and never loops on failures', () async {
    Future<int> insertAlbumWithTrack({
      required int artistId,
      required String albumTitle,
      int? scrapedAt,
      bool locked = false,
    }) async {
      final aId = await repo.insertItem(
        LibraryItemsCompanion.insert(
          kind: LibraryKinds.album,
          libraryType: LibraryTypes.music,
          parentId: Value(artistId),
          showId: Value(artistId),
          title: albumTitle,
          sortTitle: albumTitle.toLowerCase(),
          scrapedAt: Value(scrapedAt),
          locked: Value(locked),
          addedAt: 1,
          updatedAt: 1,
        ),
      );
      await repo.insertItem(
        LibraryItemsCompanion.insert(
          kind: LibraryKinds.track,
          libraryType: LibraryTypes.music,
          parentId: Value(aId),
          showId: Value(artistId),
          seasonNumber: const Value(1),
          episodeNumber: const Value(1),
          title: '$albumTitle Track',
          sortTitle: '$albumTitle track'.toLowerCase(),
          addedAt: 1,
          updatedAt: 1,
        ),
      );
      return aId;
    }

    final placeholderArtistId = await repo.insertItem(
      LibraryItemsCompanion.insert(
        kind: LibraryKinds.artist,
        libraryType: LibraryTypes.music,
        title: '未知歌手',
        sortTitle: '未知歌手',
        scrapedAt: const Value(100),
        addedAt: 1,
        updatedAt: 1,
      ),
    );
    final normalArtistId = await repo.insertItem(
      LibraryItemsCompanion.insert(
        kind: LibraryKinds.artist,
        libraryType: LibraryTypes.music,
        title: 'Unmatched Singer',
        sortTitle: 'unmatched singer',
        scrapedAt: const Value(100),
        addedAt: 1,
        updatedAt: 1,
      ),
    );
    final lockedArtistId = await repo.insertItem(
      LibraryItemsCompanion.insert(
        kind: LibraryKinds.artist,
        libraryType: LibraryTypes.music,
        title: 'Ignored Singer',
        sortTitle: 'ignored singer',
        scrapedAt: const Value(100),
        locked: const Value(true),
        addedAt: 1,
        updatedAt: 1,
      ),
    );

    await insertAlbumWithTrack(artistId: normalArtistId, albumTitle: 'Pending Album', scrapedAt: null);
    await insertAlbumWithTrack(artistId: placeholderArtistId, albumTitle: 'Unmatched NoHit', scrapedAt: 100);
    await insertAlbumWithTrack(artistId: normalArtistId, albumTitle: 'Unmatched Error500', scrapedAt: 100);
    await insertAlbumWithTrack(artistId: lockedArtistId, albumTitle: 'Ignored Album', scrapedAt: 100, locked: true);

    failIdentifyAlbums.addAll({'Pending Album', 'Unmatched NoHit'});
    serverErrorIdentifyAlbums.add('Unmatched Error500');

    final scraper = MusicScraper(
      repository: repo,
      resolveEndpoint: () async => (serverUrl: serverUrl, accessToken: null, isOfficial: false),
    );

    // 1. retryUnmatched=false only queries Pending Album and skips previously unmatched & locked items.
    await scraper.scrapePending(retryUnmatched: false);
    expect(identifyAlbumCalls, ['Pending Album']);

    // 2. retryUnmatched=true retries previously unmatched items once per run without looping on 404/500/matched=false,
    // and skips locked items and placeholder artists.
    identifyAlbumCalls.clear();
    final retryPendingArtists = await repo.musicArtistsPendingScrape(retryUnmatched: true);
    expect(retryPendingArtists.map((a) => a.title).toList(), ['Unmatched Singer']);

    await scraper.scrapePending(retryUnmatched: true);
    expect(
      identifyAlbumCalls,
      unorderedEquals(['Pending Album', 'Unmatched NoHit', 'Unmatched Error500']),
    );
  });

  test('unmatched repository queries, track summaries, ignore, and LibraryScanService.scrapeMusicLibrary', () async {
    final artistId = await repo.insertItem(
      LibraryItemsCompanion.insert(
        kind: LibraryKinds.artist,
        libraryType: LibraryTypes.music,
        title: 'Test Singer',
        sortTitle: 'test singer',
        scrapedAt: const Value(50),
        addedAt: 1,
        updatedAt: 1,
      ),
    );
    await repo.insertItem(
      LibraryItemsCompanion.insert(
        kind: LibraryKinds.artist,
        libraryType: LibraryTypes.music,
        title: 'Various Artists',
        sortTitle: 'various artists',
        scrapedAt: const Value(50),
        addedAt: 1,
        updatedAt: 1,
      ),
    );
    final pendingAlbumId = await repo.insertItem(
      LibraryItemsCompanion.insert(
        kind: LibraryKinds.album,
        libraryType: LibraryTypes.music,
        parentId: Value(artistId),
        showId: Value(artistId),
        title: 'Album Pending',
        sortTitle: 'album pending',
        addedAt: 1,
        updatedAt: 1,
      ),
    );
    final unmatchedAlbumId = await repo.insertItem(
      LibraryItemsCompanion.insert(
        kind: LibraryKinds.album,
        libraryType: LibraryTypes.music,
        parentId: Value(artistId),
        showId: Value(artistId),
        title: 'Album Unmatched',
        sortTitle: 'album unmatched',
        scrapedAt: const Value(99),
        addedAt: 1,
        updatedAt: 1,
      ),
    );
    final trackId = await repo.insertItem(
      LibraryItemsCompanion.insert(
        kind: LibraryKinds.track,
        libraryType: LibraryTypes.music,
        parentId: Value(unmatchedAlbumId),
        showId: Value(artistId),
        title: 'Song A',
        sortTitle: 'song a',
        addedAt: 1,
        updatedAt: 1,
      ),
    );
    final mounts = MountManager(MountRegistry(db));
    addTearDown(mounts.dispose);
    await mounts.registry.upsert(
      const StorageMount(
        id: 'local_1',
        kind: StorageKind.local,
        displayName: 'Local Music',
        config: {MountKeys.localContentType: 'music'},
      ),
    );
    await db.into(db.libraryFiles).insert(
          LibraryFilesCompanion.insert(
            mountId: 'local_1',
            path: '/Music/Test Singer/Album Unmatched/01 - Song A.flac',
            role: LibraryFileRoles.audio,
            itemId: Value(trackId),
            addedAt: 1,
          ),
        );

    var counts = await repo.musicUnmatchedCounts();
    expect(counts.pendingAlbums, 1);
    expect(counts.unmatchedAlbums, 1);
    expect(counts.unmatchedArtists, 1);

    final unmatchedAlbums = await repo.queryUnmatchedMusicAlbums();
    expect(unmatchedAlbums.map((e) => e.item.id).toSet(), {pendingAlbumId, unmatchedAlbumId});

    final unmatchedArtists = await repo.queryUnmatchedMusicArtists();
    expect(unmatchedArtists.map((e) => e.item.title).toList(), ['Test Singer']);

    final summaries = await repo.musicAlbumTrackSummaries([pendingAlbumId, unmatchedAlbumId]);
    expect(summaries[unmatchedAlbumId]?.trackCount, 1);
    expect(summaries[unmatchedAlbumId]?.samplePath, '/Music/Test Singer/Album Unmatched/01 - Song A.flac');
    expect(summaries[pendingAlbumId], isNull);

    await repo.ignoreUnmatchedMusicItem(unmatchedAlbumId);
    counts = await repo.musicUnmatchedCounts();
    expect(counts.pendingAlbums, 1);
    expect(counts.unmatchedAlbums, 0);

    // LibraryScanService.scrapeMusicLibrary: runs when pending exists, skips when empty.
    var scrapeCalls = 0;
    var lastRetryFlag = false;
    var libraryNotifications = 0;

    final scanService = LibraryScanService(
      repository: repo,
      scanner: LibraryScanner(db, repo),
      mounts: mounts,
      onLibraryChanged: () => libraryNotifications++,
      scrapeMusic: ({bool retryUnmatched = false, cancel, onProgress}) async {
        scrapeCalls++;
        lastRetryFlag = retryUnmatched;
        onProgress?.call(1, 1);
        return 1;
      },
    );
    addTearDown(scanService.dispose);

    final ranPending = await scanService.scrapeMusicLibrary(retryUnmatched: false);
    expect(ranPending, isTrue);
    expect(scrapeCalls, 1);
    expect(lastRetryFlag, isFalse);
    expect(scanService.isScrapingMusic, isFalse);
    expect(libraryNotifications, greaterThan(0));

    // Mark pendingAlbumId & artistId scraped with metadata so nothing remains unmatched.
    await repo.updateItem(
      pendingAlbumId,
      const LibraryItemsCompanion(scrapedAt: Value(123), metadataSource: Value('itunes')),
    );
    await repo.updateItem(
      artistId,
      const LibraryItemsCompanion(scrapedAt: Value(123), metadataSource: Value('itunes')),
    );

    final skippedWhenEmpty = await scanService.scrapeMusicLibrary(retryUnmatched: true);
    expect(skippedWhenEmpty, isFalse);
    expect(scrapeCalls, 1);
  });
}
