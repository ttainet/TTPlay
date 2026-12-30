part of 'library_repository.dart';

class LibraryMusicExtra {
  const LibraryMusicExtra({
    required this.itemId,
    this.albumType,
    this.trackArtist,
    this.isrc,
    this.mbid,
    this.itunesId,
    this.deezerId,
    this.embeddedCoverPath,
    this.lyricsJson,
    this.lyricsFetchedAt,
    this.extraJson,
  });

  final int itemId;
  final String? albumType;
  final String? trackArtist;
  final String? isrc;
  final String? mbid;
  final String? itunesId;
  final String? deezerId;
  final String? embeddedCoverPath;
  final String? lyricsJson;
  final int? lyricsFetchedAt;
  final String? extraJson;

  Map<String, dynamic> get extraMap {
    final raw = extraJson;
    if (raw == null || raw.isEmpty) return const {};
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : const {};
    } catch (_) {
      return const {};
    }
  }
}

class MusicFolderEntry {
  const MusicFolderEntry({
    required this.mountId,
    required this.directoryPath,
    required this.trackCount,
  });

  final String mountId;
  final String directoryPath;
  final int trackCount;
}

const _musicPlaceholderArtistNames = ['未知歌手', 'Various Artists'];

extension LibraryMusicRepository on LibraryRepository {
  Expression<bool> _unmatchedAlbumFilter($LibraryItemsTable t, {required bool retryUnmatched}) {
    final base = t.kind.equals(LibraryKinds.album) & t.locked.equals(false);
    return retryUnmatched ? base & (t.metadataSource.isNull() | t.metadataSource.equals('')) : base & t.scrapedAt.isNull();
  }

  Expression<bool> _unmatchedArtistFilter($LibraryItemsTable t, {required bool retryUnmatched}) {
    final base = t.kind.equals(LibraryKinds.artist) & t.locked.equals(false);
    return retryUnmatched
        ? base &
              (t.metadataSource.isNull() | t.metadataSource.equals('')) &
              t.title.isNotIn(_musicPlaceholderArtistNames)
        : base & t.scrapedAt.isNull();
  }

  // ─── Music extras (`main.library_music_extras`) ───────────────────────

  Future<void> upsertMusicExtra({
    required int itemId,
    String? albumType,
    String? trackArtist,
    String? isrc,
    String? mbid,
    String? itunesId,
    String? deezerId,
    String? embeddedCoverPath,
    String? lyricsJson,
    int? lyricsFetchedAt,
    String? extraJson,
  }) async {
    await _db.customStatement(
      '''INSERT INTO library_music_extras(
           item_id, album_type, track_artist, isrc, mbid, itunes_id, deezer_id,
           embedded_cover_path, lyrics_json, lyrics_fetched_at, extra_json
         ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
         ON CONFLICT(item_id) DO UPDATE SET
           album_type = COALESCE(excluded.album_type, library_music_extras.album_type),
           track_artist = COALESCE(excluded.track_artist, library_music_extras.track_artist),
           isrc = COALESCE(excluded.isrc, library_music_extras.isrc),
           mbid = COALESCE(excluded.mbid, library_music_extras.mbid),
           itunes_id = COALESCE(excluded.itunes_id, library_music_extras.itunes_id),
           deezer_id = COALESCE(excluded.deezer_id, library_music_extras.deezer_id),
           embedded_cover_path = COALESCE(excluded.embedded_cover_path, library_music_extras.embedded_cover_path),
           lyrics_json = COALESCE(excluded.lyrics_json, library_music_extras.lyrics_json),
           lyrics_fetched_at = COALESCE(excluded.lyrics_fetched_at, library_music_extras.lyrics_fetched_at),
           extra_json = COALESCE(excluded.extra_json, library_music_extras.extra_json)''',
      [
        itemId,
        albumType,
        trackArtist,
        isrc,
        mbid,
        itunesId,
        deezerId,
        embeddedCoverPath,
        lyricsJson,
        lyricsFetchedAt,
        extraJson,
      ],
    );
  }

  Future<void> setMusicLyricsCache(int itemId, String lyricsJson, int fetchedAtMs) async {
    await _db.customStatement(
      '''INSERT INTO library_music_extras(item_id, lyrics_json, lyrics_fetched_at)
         VALUES (?, ?, ?)
         ON CONFLICT(item_id) DO UPDATE SET
           lyrics_json = excluded.lyrics_json,
           lyrics_fetched_at = excluded.lyrics_fetched_at''',
      [itemId, lyricsJson, fetchedAtMs],
    );
  }

  Future<LibraryMusicExtra?> getMusicExtra(int itemId) async {
    final map = await getMusicExtrasByIds([itemId]);
    return map[itemId];
  }

  Future<Map<int, LibraryMusicExtra>> getMusicExtrasByIds(Iterable<int> itemIds) async {
    final unique = itemIds.where((id) => id > 0).toSet().toList(growable: false);
    if (unique.isEmpty) return const {};
    final out = <int, LibraryMusicExtra>{};
    for (final batch in unique.slices(500)) {
      final placeholders = List.filled(batch.length, '?').join(', ');
      final rows = await _db
          .customSelect(
            'SELECT item_id, album_type, track_artist, isrc, mbid, itunes_id, deezer_id, '
            'embedded_cover_path, lyrics_json, lyrics_fetched_at, extra_json '
            'FROM library_music_extras WHERE item_id IN ($placeholders)',
            variables: [for (final id in batch) Variable.withInt(id)],
          )
          .get();
      for (final row in rows) {
        final id = row.read<int>('item_id');
        out[id] = LibraryMusicExtra(
          itemId: id,
          albumType: row.readNullable<String>('album_type'),
          trackArtist: row.readNullable<String>('track_artist'),
          isrc: row.readNullable<String>('isrc'),
          mbid: row.readNullable<String>('mbid'),
          itunesId: row.readNullable<String>('itunes_id'),
          deezerId: row.readNullable<String>('deezer_id'),
          embeddedCoverPath: row.readNullable<String>('embedded_cover_path'),
          lyricsJson: row.readNullable<String>('lyrics_json'),
          lyricsFetchedAt: row.readNullable<int>('lyrics_fetched_at'),
          extraJson: row.readNullable<String>('extra_json'),
        );
      }
    }
    return out;
  }

  // ─── Music scan state (`main.music_scan_states`) ──────────────────────

  Future<int> beginMusicScan(String mountId) async {
    final now = LibraryRepository._now();
    await _db.customStatement(
      '''INSERT INTO music_scan_states(mount_id, scan_id, status, started_at, last_error)
         VALUES (?, 1, 'scanning', ?, NULL)
         ON CONFLICT(mount_id) DO UPDATE SET
           scan_id = music_scan_states.scan_id + 1,
           status = 'scanning',
           started_at = excluded.started_at,
           last_error = NULL''',
      [mountId, now],
    );
    final row = await _db
        .customSelect(
          'SELECT scan_id FROM music_scan_states WHERE mount_id = ?',
          variables: [Variable.withString(mountId)],
        )
        .getSingle();
    return row.read<int>('scan_id');
  }

  Future<void> finishMusicScan(String mountId, {String? error}) async {
    final now = LibraryRepository._now();
    await _db.customStatement(
      '''INSERT INTO music_scan_states(mount_id, scan_id, status, finished_at, last_error)
         VALUES (?, 0, ?, ?, ?)
         ON CONFLICT(mount_id) DO UPDATE SET
           status = excluded.status,
           finished_at = excluded.finished_at,
           last_error = excluded.last_error''',
      [mountId, error == null ? 'idle' : 'error', now, error],
    );
  }

  // ─── Music file queries & pruning ─────────────────────────────────────

  Future<Map<String, LibraryFileRow>> audioFilesMapForMount(String mountId) async {
    final files = _db.libraryFiles;
    final rows = await (_db.select(
      files,
    )..where((t) => t.mountId.equals(mountId) & t.role.equals(LibraryFileRoles.audio))).get();
    return {for (final row in rows) row.path: row};
  }

  Future<void> markMusicFilesSeen(String mountId, int scanId, Iterable<int> fileIds) async {
    final ids = fileIds.toSet().toList(growable: false);
    if (ids.isEmpty) return;
    for (final batch in ids.slices(500)) {
      await (_db.update(_db.libraryFiles)..where((t) => t.id.isIn(batch))).write(
        LibraryFilesCompanion(seenInScan: Value(scanId)),
      );
    }
  }

  /// Removes unseen audio and sidecar lyric files under [mountId] for [scanId].
  /// Never touches video/subtitle/NFO files.
  Future<void> removeUnseenMusicFiles(
    String mountId,
    int scanId, {
    List<String> scopedPrefixes = const [],
  }) async {
    await _db.transaction(() async {
      final scopeParts = <String>[];
      final vars = <Variable<Object>>[
        Variable.withString(mountId),
        Variable.withInt(scanId),
      ];
      for (final prefix in scopedPrefixes) {
        final norm = prefix == '/' ? '/' : (prefix.endsWith('/') ? prefix : '$prefix/');
        if (norm == '/') {
          scopeParts.clear();
          break;
        }
        scopeParts.add('(path = ? OR path LIKE ?)');
        vars.add(Variable.withString(norm.substring(0, norm.length - 1)));
        vars.add(Variable.withString('$norm%'));
      }
      final scopeSql = scopeParts.isEmpty ? '' : ' AND (${scopeParts.join(' OR ')})';
      await _db.customUpdate(
        "DELETE FROM library_files WHERE mount_id = ? AND role IN ('audio', 'lyric') "
        'AND (seen_in_scan IS NULL OR seen_in_scan <> ?)$scopeSql',
        variables: vars,
        updates: {_db.libraryFiles},
        updateKind: UpdateKind.delete,
      );
      await _db.customUpdate(
        "DELETE FROM library_files WHERE mount_id = ? AND role = 'lyric' AND owner_file_id IS NOT NULL "
        'AND NOT EXISTS (SELECT 1 FROM library_files a WHERE a.id = library_files.owner_file_id)',
        variables: [Variable.withString(mountId)],
        updates: {_db.libraryFiles},
        updateKind: UpdateKind.delete,
      );
    });
  }

  /// Deletes music tracks without audio files, then albums without tracks,
  /// then artists without albums or tracks. Never touches video entries.
  Future<void> pruneEmptyMusicItems() async {
    await _db.customUpdate(
      "DELETE FROM library_catalog_entries WHERE kind = 'track' AND NOT EXISTS "
      "(SELECT 1 FROM library_files f WHERE f.item_id = library_catalog_entries.id AND f.role = 'audio')",
      updates: {_db.libraryItems},
      updateKind: UpdateKind.delete,
    );
    await _db.customUpdate(
      "DELETE FROM library_catalog_entries WHERE kind = 'album' AND NOT EXISTS "
      "(SELECT 1 FROM library_catalog_entries c WHERE c.parent_id = library_catalog_entries.id AND c.kind = 'track')",
      updates: {_db.libraryItems},
      updateKind: UpdateKind.delete,
    );
    await _db.customUpdate(
      "DELETE FROM library_catalog_entries WHERE kind = 'artist' AND NOT EXISTS "
      "(SELECT 1 FROM library_catalog_entries c WHERE (c.parent_id = library_catalog_entries.id OR c.show_id = library_catalog_entries.id) "
      "AND c.kind IN ('album', 'track'))",
      updates: {_db.libraryItems},
      updateKind: UpdateKind.delete,
    );
  }

  Future<List<LibraryFileRow>> audioFilesOfItem(int itemId) async {
    final files = _db.libraryFiles;
    final rows = await (_db.select(files)
          ..where((t) => t.itemId.equals(itemId) & t.role.equals(LibraryFileRoles.audio))
          ..orderBy([(t) => OrderingTerm.asc(t.path)]))
        .get();
    if (rows.isNotEmpty) return rows;

    final item = await (_db.select(_db.libraryItems)..where((t) => t.id.equals(itemId))).getSingleOrNull();
    if (item == null) return const [];
    if (item.kind == LibraryKinds.album) {
      final trackIds = await (_db.selectOnly(_db.libraryItems)
            ..addColumns([_db.libraryItems.id])
            ..where(_db.libraryItems.parentId.equals(itemId) & _db.libraryItems.kind.equals(LibraryKinds.track)))
          .map((r) => r.read(_db.libraryItems.id)!)
          .get();
      if (trackIds.isEmpty) return const [];
      return (_db.select(files)
            ..where((t) => t.itemId.isIn(trackIds) & t.role.equals(LibraryFileRoles.audio))
            ..orderBy([(t) => OrderingTerm.asc(t.path)]))
          .get();
    }
    return const [];
  }

  Future<LibraryFileRow?> lyricFileOf(int audioFileId) async {
    final files = _db.libraryFiles;
    return (_db.select(files)
          ..where((t) => t.ownerFileId.equals(audioFileId) & t.role.equals(LibraryFileRoles.lyric))
          ..limit(1))
        .getSingleOrNull();
  }

  Future<List<LibraryFileRow>> allMusicAudioFiles({String? mountId, String? directoryPrefix}) async {
    final files = _db.libraryFiles;
    final hidden = hiddenMountIds();
    final rows = await (_db.select(files)
          ..where((t) {
            Expression<bool> filter = t.role.equals(LibraryFileRoles.audio);
            if (hidden.isNotEmpty) filter = filter & t.mountId.isNotIn(hidden);
            if (mountId != null) filter = filter & t.mountId.equals(mountId);
            if (directoryPrefix != null && directoryPrefix.isNotEmpty && directoryPrefix != '/') {
              final norm = directoryPrefix.endsWith('/') ? directoryPrefix : '$directoryPrefix/';
              filter = filter & t.path.like(LibraryRepository._likePattern(norm).substring(1), escapeChar: r'\');
            }
            return filter;
          })
          ..orderBy([(t) => OrderingTerm.asc(t.path)]))
        .get();
    return rows;
  }

  // ─── Music catalog queries ────────────────────────────────────────────

  Future<LibraryItemRow?> findMusicArtistByName(String name) async {
    final items = _db.libraryItems;
    final key = LibraryRepository.sortTitleFor(name);
    if (key.isEmpty) return null;
    final rows = await (_db.select(items)
          ..where((t) => t.kind.equals(LibraryKinds.artist) & t.sortTitle.equals(key))
          ..limit(1))
        .get();
    return rows.isEmpty ? null : rows.first;
  }

  Future<LibraryItemRow?> findMusicAlbumByName(String title, {int? artistId}) async {
    final items = _db.libraryItems;
    final key = LibraryRepository.sortTitleFor(title);
    if (key.isEmpty) return null;
    final rows = await (_db.select(items)
          ..where((t) {
            var expr = t.kind.equals(LibraryKinds.album) & t.sortTitle.equals(key);
            if (artistId != null) expr = expr & t.parentId.equals(artistId);
            return expr;
          })
          ..limit(1))
        .get();
    return rows.isEmpty ? null : rows.first;
  }

  Future<LibraryItemRow?> findMusicTrackInAlbum(
    int albumId, {
    required String title,
    int? discNumber,
    int? trackNumber,
  }) async {
    final items = _db.libraryItems;
    final rows = await (_db.select(
      items,
    )..where((t) => t.kind.equals(LibraryKinds.track) & t.parentId.equals(albumId))).get();
    final key = LibraryRepository.sortTitleFor(title);
    for (final row in rows) {
      if (trackNumber != null && row.episodeNumber == trackNumber && (discNumber == null || row.seasonNumber == discNumber)) {
        return row;
      }
      if (row.sortTitle == key && (discNumber == null || row.seasonNumber == discNumber)) {
        return row;
      }
    }
    return null;
  }

  Future<List<LibraryItemView>> queryMusicArtists({
    String? search,
    bool favoritesOnly = false,
    int offset = 0,
    int limit = 200,
  }) async {
    final items = _db.libraryItems;
    final states = _db.libraryUserStates;
    final rows = await (_viewSelect()
          ..where((() {
            Expression<bool> filter = items.kind.equals(LibraryKinds.artist) & _visibilityFilter();
            if (favoritesOnly) filter = filter & states.favorite.equals(true);
            if (search != null && search.trim().isNotEmpty) {
              final q = LibraryRepository._likePattern(search.trim());
              filter = filter & (items.title.like(q, escapeChar: r'\') | items.sortTitle.like(q, escapeChar: r'\'));
            }
            return filter;
          })())
          ..orderBy([OrderingTerm.asc(items.sortTitle)])
          ..limit(limit, offset: offset))
        .get();
    return rows.map(_toView).toList();
  }

  Future<List<LibraryItemView>> queryMusicAlbums({
    String? search,
    int? artistId,
    int? year,
    bool favoritesOnly = false,
    LibrarySort sort = LibrarySort.title,
    bool descending = false,
    int offset = 0,
    int limit = 200,
  }) async {
    final items = _db.libraryItems;
    final states = _db.libraryUserStates;
    final mode = descending ? OrderingMode.desc : OrderingMode.asc;
    final order = switch (sort) {
      LibrarySort.year => OrderingTerm(expression: items.year, mode: mode, nulls: NullsOrder.last),
      LibrarySort.addedAt => OrderingTerm(expression: items.sourceAddedAt, mode: mode, nulls: NullsOrder.last),
      LibrarySort.lastPlayed => OrderingTerm(expression: states.lastPlayedAt, mode: mode, nulls: NullsOrder.last),
      _ => OrderingTerm(expression: items.sortTitle, mode: mode),
    };
    final rows = await (_viewSelect()
          ..where((() {
            Expression<bool> filter = items.kind.equals(LibraryKinds.album) & _visibilityFilter();
            if (artistId != null) filter = filter & (items.parentId.equals(artistId) | items.showId.equals(artistId));
            if (year != null) filter = filter & items.year.equals(year);
            if (favoritesOnly) filter = filter & states.favorite.equals(true);
            if (search != null && search.trim().isNotEmpty) {
              final q = LibraryRepository._likePattern(search.trim());
              filter = filter &
                  (items.title.like(q, escapeChar: r'\') |
                      items.sortTitle.like(q, escapeChar: r'\') |
                      items.aliases.like(q, escapeChar: r'\'));
            }
            return filter;
          })())
          ..orderBy([order, OrderingTerm.asc(items.id)])
          ..limit(limit, offset: offset))
        .get();
    return rows.map(_toView).toList();
  }

  Future<List<LibraryItemView>> queryMusicTracks({
    String? search,
    int? albumId,
    int? artistId,
    bool favoritesOnly = false,
    LibrarySort sort = LibrarySort.title,
    bool descending = false,
    int offset = 0,
    int limit = 200,
  }) async {
    final items = _db.libraryItems;
    final states = _db.libraryUserStates;
    final mode = descending ? OrderingMode.desc : OrderingMode.asc;
    final order = switch (sort) {
      LibrarySort.addedAt => OrderingTerm(expression: items.addedAt, mode: mode),
      LibrarySort.lastPlayed => OrderingTerm(expression: states.lastPlayedAt, mode: mode, nulls: NullsOrder.last),
      _ => OrderingTerm(expression: items.sortTitle, mode: mode),
    };
    final orderBy = albumId != null
        ? [
            OrderingTerm.asc(items.seasonNumber),
            OrderingTerm.asc(items.episodeNumber),
            OrderingTerm.asc(items.id),
          ]
        : [order, OrderingTerm.asc(items.id)];
    final rows = await (_leafViewSelect()
          ..where((() {
            Expression<bool> filter = items.kind.equals(LibraryKinds.track) & _visibilityFilter();
            if (albumId != null) filter = filter & items.parentId.equals(albumId);
            if (artistId != null) filter = filter & items.showId.equals(artistId);
            if (favoritesOnly) filter = filter & states.favorite.equals(true);
            if (search != null && search.trim().isNotEmpty) {
              final q = LibraryRepository._likePattern(search.trim());
              filter = filter & (items.title.like(q, escapeChar: r'\') | items.sortTitle.like(q, escapeChar: r'\'));
            }
            return filter;
          })())
          ..orderBy(orderBy)
          ..limit(limit, offset: offset))
        .get();
    return rows.map(_toLeafView).toList();
  }

  Future<List<LibraryItemView>> albumsOfArtist(int artistId) =>
      queryMusicAlbums(artistId: artistId, sort: LibrarySort.year, descending: true, limit: 500);

  Future<List<LibraryItemView>> tracksOfAlbum(int albumId) => queryMusicTracks(albumId: albumId, limit: 500);

  Future<List<LibraryItemView>> tracksOfArtist(int artistId) => queryMusicTracks(artistId: artistId, limit: 500);

  Future<List<LibraryItemView>> recentMusicAlbums({int limit = 20}) =>
      queryMusicAlbums(sort: LibrarySort.addedAt, descending: true, limit: limit);

  Future<List<LibraryItemView>> recentMusicTracks({int limit = 20}) =>
      queryMusicTracks(sort: LibrarySort.addedAt, descending: true, limit: limit);

  Future<({int artists, int albums, int tracks})> musicCounts() async {
    final items = _db.libraryItems;
    Future<int> countKind(String kind) async {
      final count = items.id.count();
      return (_db.selectOnly(items)
            ..addColumns([count])
            ..where(items.kind.equals(kind) & _visibilityFilter()))
          .map((row) => row.read(count) ?? 0)
          .getSingle();
    }

    return (
      artists: await countKind(LibraryKinds.artist),
      albums: await countKind(LibraryKinds.album),
      tracks: await countKind(LibraryKinds.track),
    );
  }

  Future<bool> hasAnyMusic() async {
    final items = _db.libraryItems;
    final row = await (_db.select(items)
          ..where((t) => t.kind.isIn([LibraryKinds.album, LibraryKinds.track]) & _visibilityFilter())
          ..limit(1))
        .getSingleOrNull();
    return row != null;
  }

  Future<List<LibraryItemView>> searchMusic(String text, {int limit = 30}) async {
    if (text.trim().isEmpty) return const [];
    final artists = await queryMusicArtists(search: text, limit: limit);
    final albums = await queryMusicAlbums(search: text, limit: limit);
    final tracks = await queryMusicTracks(search: text, limit: limit);
    return [...artists, ...albums, ...tracks];
  }

  /// Music albums needing scrape: queued (`scrapedAt == null`) or all unmatched when [retryUnmatched].
  Future<List<LibraryItemRow>> musicAlbumsPendingScrape({
    int limit = 200,
    int afterId = 0,
    bool retryUnmatched = false,
  }) {
    final items = _db.libraryItems;
    return (_db.select(items)
          ..where((t) => _unmatchedAlbumFilter(t, retryUnmatched: retryUnmatched) & t.id.isBiggerThanValue(afterId))
          ..orderBy([(t) => OrderingTerm.asc(t.id)])
          ..limit(limit))
        .get();
  }

  /// Music artists needing enrichment: queued (`scrapedAt == null`) or all unmatched when [retryUnmatched].
  Future<List<LibraryItemRow>> musicArtistsPendingScrape({
    int limit = 200,
    int afterId = 0,
    bool retryUnmatched = false,
  }) {
    final items = _db.libraryItems;
    return (_db.select(items)
          ..where((t) => _unmatchedArtistFilter(t, retryUnmatched: retryUnmatched) & t.id.isBiggerThanValue(afterId))
          ..orderBy([(t) => OrderingTerm.asc(t.id)])
          ..limit(limit))
        .get();
  }

  Future<int> countMusicAlbumsPendingScrape({bool retryUnmatched = false}) {
    final items = _db.libraryItems;
    final count = items.id.count();
    return (_db.selectOnly(items)
          ..addColumns([count])
          ..where(_unmatchedAlbumFilter(items, retryUnmatched: retryUnmatched)))
        .map((row) => row.read(count) ?? 0)
        .getSingle();
  }

  Future<int> countMusicArtistsPendingScrape({bool retryUnmatched = false}) {
    final items = _db.libraryItems;
    final count = items.id.count();
    return (_db.selectOnly(items)
          ..addColumns([count])
          ..where(_unmatchedArtistFilter(items, retryUnmatched: retryUnmatched)))
        .map((row) => row.read(count) ?? 0)
        .getSingle();
  }

  Future<List<LibraryItemView>> queryUnmatchedMusicAlbums({int limit = 500}) async {
    final items = _db.libraryItems;
    final rows = await (_viewSelect()
          ..where(
            (() =>
                items.kind.equals(LibraryKinds.album) &
                (items.metadataSource.isNull() | items.metadataSource.equals('')) &
                items.locked.equals(false) &
                _visibilityFilter())(),
          )
          ..orderBy([OrderingTerm.asc(items.sortTitle), OrderingTerm.asc(items.id)])
          ..limit(limit))
        .get();
    return rows.map(_toView).toList();
  }

  Future<List<LibraryItemView>> queryUnmatchedMusicArtists({int limit = 300}) async {
    final items = _db.libraryItems;
    final rows = await (_viewSelect()
          ..where(
            (() =>
                items.kind.equals(LibraryKinds.artist) &
                (items.metadataSource.isNull() | items.metadataSource.equals('')) &
                items.locked.equals(false) &
                items.title.isNotIn(_musicPlaceholderArtistNames) &
                _visibilityFilter())(),
          )
          ..orderBy([OrderingTerm.asc(items.sortTitle), OrderingTerm.asc(items.id)])
          ..limit(limit))
        .get();
    return rows.map(_toView).toList();
  }

  Future<({int pendingAlbums, int unmatchedAlbums, int unmatchedArtists})> musicUnmatchedCounts() async {
    final items = _db.libraryItems;
    final count = items.id.count();
    Future<int> countWhere(Expression<bool> filter) =>
        (_db.selectOnly(items)
              ..addColumns([count])
              ..where(
                items.locked.equals(false) &
                    (items.metadataSource.isNull() | items.metadataSource.equals('')) &
                    _visibilityFilter() &
                    filter,
              ))
            .map((row) => row.read(count) ?? 0)
            .getSingle();

    return (
      pendingAlbums: await countWhere(items.kind.equals(LibraryKinds.album) & items.scrapedAt.isNull()),
      unmatchedAlbums: await countWhere(items.kind.equals(LibraryKinds.album) & items.scrapedAt.isNotNull()),
      unmatchedArtists: await countWhere(
        items.kind.equals(LibraryKinds.artist) & items.title.isNotIn(_musicPlaceholderArtistNames),
      ),
    );
  }

  Future<Map<int, ({int trackCount, String? samplePath})>> musicAlbumTrackSummaries(Iterable<int> albumIds) async {
    final unique = albumIds.where((id) => id > 0).toSet().toList(growable: false);
    if (unique.isEmpty) return const {};
    final hidden = hiddenMountIds();
    final out = <int, ({int trackCount, String? samplePath})>{};
    for (final batch in unique.slices(500)) {
      final albumPlaceholders = List.filled(batch.length, '?').join(', ');
      final hiddenSql = hidden.isEmpty ? '' : ' AND f.mount_id NOT IN (${List.filled(hidden.length, '?').join(', ')})';
      final vars = <Variable<Object>>[
        for (final mountId in hidden) Variable.withString(mountId),
        for (final id in batch) Variable.withInt(id),
      ];
      final rows = await _db
          .customSelect(
            "SELECT t.parent_id AS album_id, COUNT(DISTINCT t.id) AS track_count, MIN(f.path) AS sample_path "
            "FROM library_catalog_entries t "
            "LEFT JOIN library_files f ON f.item_id = t.id AND f.role = 'audio'$hiddenSql "
            "WHERE t.kind = 'track' AND t.parent_id IN ($albumPlaceholders) "
            "GROUP BY t.parent_id",
            variables: vars,
          )
          .get();
      for (final row in rows) {
        final albumId = row.readNullable<int>('album_id');
        if (albumId == null) continue;
        out[albumId] = (
          trackCount: row.read<int>('track_count'),
          samplePath: row.readNullable<String>('sample_path'),
        );
      }
    }
    return out;
  }

  /// Marks an unmatched music album or artist as ignored (keeps local tags).
  Future<void> ignoreUnmatchedMusicItem(int itemId) =>
      updateItem(itemId, const LibraryItemsCompanion(locked: Value(true)));
}
