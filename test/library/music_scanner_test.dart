import 'dart:convert';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ttplay/database/app_database.dart';
import 'package:ttplay/library/library_repository.dart';
import 'package:ttplay/library/music_scanner.dart';
import 'package:ttplay/storage/storage_driver.dart';
import 'package:ttplay/storage/storage_mount.dart';
import 'package:ttplay/storage/storage_path.dart';

Uint8List _minimalFlac({
  required String title,
  required String artist,
  String? albumArtist,
  required String album,
  required int trackNumber,
}) {
  final out = BytesBuilder();
  out.add(ascii.encode('fLaC'));
  // STREAMINFO
  out.add([0x00, 0x00, 0x00, 34]);
  final si = Uint8List(34);
  const sr = 44100;
  si[10] = (sr >> 12) & 0xFF;
  si[11] = (sr >> 4) & 0xFF;
  si[12] = ((sr & 0x0F) << 4) | (1 << 1);
  si[13] = (15 << 4);
  si[15] = 0x50;
  out.add(si);

  // VORBIS_COMMENT (last block)
  void writeLe(BytesBuilder b, int v) => b.add([v & 0xFF, (v >> 8) & 0xFF, (v >> 16) & 0xFF, (v >> 24) & 0xFF]);
  final comments = BytesBuilder();
  writeLe(comments, 2);
  comments.add(ascii.encode('TT'));
  final tags = [
    'TITLE=$title',
    'ARTIST=$artist',
    if (albumArtist != null) 'ALBUMARTIST=$albumArtist',
    'ALBUM=$album',
    'TRACKNUMBER=$trackNumber',
  ];
  writeLe(comments, tags.length);
  for (final t in tags) {
    final b = utf8.encode(t);
    writeLe(comments, b.length);
    comments.add(b);
  }
  final vc = comments.takeBytes();
  out.add([0x84, (vc.length >> 16) & 0xFF, (vc.length >> 8) & 0xFF, vc.length & 0xFF]);
  out.add(vc);
  return out.takeBytes();
}

class _MemoryMusicDriver implements StorageDriver {
  final Map<String, ({Uint8List bytes, int modifiedAt, String id})> files = {};
  final List<String> listedDirs = [];
  int openReadCount = 0;

  void put(String path, Uint8List bytes, {int modifiedAt = 100, String? id}) {
    final p = StoragePath.normalize(path);
    files[p] = (bytes: bytes, modifiedAt: modifiedAt, id: id ?? p);
  }

  @override
  StorageKind get kind => StorageKind.webdav;

  @override
  Future<void> check() async {}

  @override
  Future<void> close() async {}

  @override
  Future<List<StorageEntry>> list(String path, {StorageEntry? parent}) async {
    final dir = StoragePath.normalize(path);
    listedDirs.add(dir);
    final depth = StoragePath.segments(dir).length;
    final seen = <String, StorageEntry>{};
    for (final entry in files.entries) {
      final segs = StoragePath.segments(entry.key);
      if (segs.length <= depth) continue;
      final prefix = depth == 0 ? '/' : '/${segs.sublist(0, depth).join('/')}';
      if (dir != '/' && prefix != dir) continue;
      final name = segs[depth];
      final childPath = dir == '/' ? '/$name' : '$dir/$name';
      if (segs.length > depth + 1) {
        seen.putIfAbsent(childPath, () => StorageEntry(path: childPath, name: name, isDirectory: true));
      } else {
        seen[childPath] = StorageEntry(
          path: childPath,
          name: name,
          isDirectory: false,
          size: entry.value.bytes.length,
          modifiedAt: DateTime.fromMillisecondsSinceEpoch(entry.value.modifiedAt),
          id: entry.value.id,
        );
      }
    }
    return seen.values.toList();
  }

  @override
  Stream<List<int>> openRead(StorageEntry entry, {int start = 0, int? end}) async* {
    openReadCount++;
    final rec = files[entry.path]!;
    final effectiveEnd = end == null ? rec.bytes.length : (end + 1).clamp(0, rec.bytes.length);
    yield Uint8List.sublistView(rec.bytes, start.clamp(0, rec.bytes.length), effectiveEnd);
  }

  @override
  Future<StorageEntry> stat(String path) => throw UnimplementedError();
}

void main() {
  late AppDatabase db;
  late LibraryRepository repo;
  late MusicScanner scanner;
  late _MemoryMusicDriver driver;

  const mount = StorageMount(
    id: 'm_music',
    kind: StorageKind.webdav,
    displayName: 'Music NAS',
    config: {
      MountKeys.includePaths: ['/Movies'],
      MountKeys.musicIncludePaths: ['/Music'],
    },
  );

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    repo = LibraryRepository(db);
    scanner = MusicScanner(repo);
    driver = _MemoryMusicDriver();
    await db
        .into(db.mounts)
        .insert(MountsCompanion.insert(id: 'm_music', kind: 'webdav', displayName: 'Music NAS', configJson: '{}', createdAt: 0));
  });

  tearDown(() async {
    await db.close();
  });

  test('full scan skips video dirs, skips probe on unchanged rescan, handles VA and lyrics, prunes removed tracks without touching video items', () async {
    // Seed an unrelated video movie item to guarantee music pruning never removes video items.
    await repo.insertItem(
      LibraryItemsCompanion.insert(
        kind: LibraryKinds.movie,
        libraryType: LibraryTypes.movie,
        title: 'Inception',
        sortTitle: 'inception',
        addedAt: 1,
        updatedAt: 1,
      ),
    );

    driver.put('/Movies/Avatar.mkv', Uint8List(100));
    driver.put(
      '/Music/Compilation/01.flac',
      _minimalFlac(title: 'Song A', artist: 'Singer 1', album: 'Summer Hits', trackNumber: 1),
    );
    driver.put('/Music/Compilation/01.lrc', Uint8List.fromList(utf8.encode('[00:01.00]Hello')));
    driver.put(
      '/Music/Compilation/02.flac',
      _minimalFlac(title: 'Song B', artist: 'Singer 2', album: 'Summer Hits', trackNumber: 2),
    );
    driver.put(
      '/Music/Compilation/03.flac',
      _minimalFlac(title: 'Song C', artist: 'Singer 3', album: 'Summer Hits', trackNumber: 3),
    );

    final first = await scanner.scan(mount, driver);
    expect(first.cancelled, isFalse);
    expect(first.tracks, 3);
    expect(first.skipped, 0);
    expect(driver.listedDirs.any((d) => d.startsWith('/Movies')), isFalse);
    final openReadAfterFirst = driver.openReadCount;
    expect(openReadAfterFirst, greaterThan(0));

    final counts = await repo.musicCounts();
    expect(counts.artists, 1);
    expect(counts.albums, 1);
    expect(counts.tracks, 3);

    final artists = await repo.queryMusicArtists();
    expect(artists.single.item.title, 'Various Artists');

    final tracks = await repo.tracksOfAlbum((await repo.queryMusicAlbums()).single.item.id);
    final firstAudio = (await repo.audioFilesOfItem(tracks.first.item.id)).single;
    final lyric = await repo.lyricFileOf(firstAudio.id);
    expect(lyric, isNotNull);
    expect(lyric!.path, '/Music/Compilation/01.lrc');

    final extra = await repo.getMusicExtra(tracks.first.item.id);
    expect(extra?.trackArtist, 'Singer 1');

    // Second scan: files unchanged -> skips AudioTagProbe (openReadCount unchanged)
    final second = await scanner.scan(mount, driver);
    expect(second.tracks, 0);
    expect(second.skipped, 3);
    expect(driver.openReadCount, openReadAfterFirst);

    // Delete all music files -> third scan prunes tracks/albums/artists while preserving video movie
    driver.files.clear();
    await scanner.scan(mount, driver);
    expect((await repo.musicCounts()).tracks, 0);
    expect((await repo.musicCounts()).albums, 0);
    expect((await repo.musicCounts()).artists, 0);
    final movies = (await db.select(db.libraryItems).get()).where((e) => e.kind == LibraryKinds.movie);
    expect(movies.length, 1);
    expect(movies.single.title, 'Inception');
  });

  test('single-directory scan only traverses target subtree and preserves other music folders', () async {
    driver.put(
      '/Music/ArtistA/Album1/01.flac',
      _minimalFlac(title: 'Track A1', artist: 'Artist A', albumArtist: 'Artist A', album: 'Album 1', trackNumber: 1),
    );
    driver.put(
      '/Music/ArtistB/Album2/01.flac',
      _minimalFlac(title: 'Track B1', artist: 'Artist B', albumArtist: 'Artist B', album: 'Album 2', trackNumber: 1),
    );

    final full = await scanner.scan(mount, driver);
    expect(full.tracks, 2);

    // Update ArtistA: delete Track A1 and add Track A2; ArtistB stays untouched.
    driver.files.remove('/Music/ArtistA/Album1/01.flac');
    driver.put(
      '/Music/ArtistA/Album1/02.flac',
      _minimalFlac(title: 'Track A2', artist: 'Artist A', albumArtist: 'Artist A', album: 'Album 1', trackNumber: 2),
    );
    driver.listedDirs.clear();

    final sub = await scanner.scan(mount, driver, directoryPath: '/Music/ArtistA');
    expect(sub.tracks, 1);
    expect(driver.listedDirs, ['/Music/ArtistA', '/Music/ArtistA/Album1']);
    expect(driver.listedDirs.any((d) => d.contains('ArtistB')), isFalse);

    final tracks = await repo.queryMusicTracks(limit: 10);
    expect(tracks.map((t) => t.item.title).toSet(), {'Track A2', 'Track B1'});
  });
}
