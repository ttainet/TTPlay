part of 'member_library_sync.dart';

extension MemberMusicDocuments on MemberLibrarySync {
  Future<void> _syncMusicDocuments({bool reconcileConfig = false}) async {
    await _applyRemoteMusicDocuments(reconcileAll: reconcileConfig);
    await _pushLocalMusicDocuments();
  }

  static ({String provider, String id})? _parseMusicWorkKey(String? workKey, String expectedKind) {
    if (workKey == null || workKey.isEmpty) return null;
    final parts = workKey.split(':');
    if (parts.length < 3) return null;
    final provider = parts[0];
    final kind = parts[1];
    final id = parts.sublist(2).join(':');
    if (kind != expectedKind || id.isEmpty) return null;
    if (provider != 'itunes' && provider != 'deezer' && provider != 'mb') return null;
    return (provider: provider, id: id);
  }

  Future<void> _applyRemoteMusicDocuments({bool reconcileAll = false}) async {
    final rows = await _rows(
      reconcileAll
          ? "SELECT * FROM member_sync_records WHERE scope=? AND kind='music'"
          : "SELECT * FROM member_sync_records WHERE scope=? AND kind='music' AND dirty=1",
      [scope],
    );
    if (rows.isEmpty) return;

    final docs = <({String key, Map<String, dynamic> body, bool dirty})>[];
    final missingArtists = <String, ({String provider, String id})>{};
    final missingAlbums = <String, ({String provider, String id})>{};

    for (final row in rows) {
      if (row.data['body'] == null) continue;
      _check();
      final body = await _open(row);
      final albumKey = (body['album_key'] as String?) ?? row.read<String>('k');
      final artistKey = body['artist_key'] as String?;
      docs.add((key: albumKey, body: body, dirty: row.read<int>('dirty') == 1));

      if (_parseMusicWorkKey(albumKey, 'album') case final parsed?) {
        final existing = await (db.select(db.libraryItems)
              ..where((t) => t.workKey.equals(albumKey))
              ..limit(1))
            .getSingleOrNull();
        if (existing == null || existing.posterSource == null || existing.posterSource!.isEmpty) {
          missingAlbums[albumKey] = parsed;
        }
      }
      if (artistKey != null && _parseMusicWorkKey(artistKey, 'artist') != null) {
        final parsed = _parseMusicWorkKey(artistKey, 'artist')!;
        final existing = await (db.select(db.libraryItems)
              ..where((t) => t.workKey.equals(artistKey))
              ..limit(1))
            .getSingleOrNull();
        if (existing == null || existing.posterSource == null || existing.posterSource!.isEmpty) {
          missingArtists[artistKey] = parsed;
        }
      }
    }

    var hydratedArtists = const <String, MusicArtistDetail>{};
    var hydratedAlbums = const <String, MusicAlbumDetail>{};
    if ((missingArtists.isNotEmpty || missingAlbums.isNotEmpty) && api.baseUrl.isNotEmpty) {
      final provider = ServerMusicMetadataProvider(
        serverUrl: api.baseUrl,
        accessToken: api.accessToken,
      );
      try {
        final res = await provider.batch(
          artists: missingArtists.values.take(50).toList(),
          albums: missingAlbums.values.take(50).toList(),
        );
        hydratedArtists = res.artists;
        hydratedAlbums = res.albums;
      } catch (e) {
        appLogger.d('MemberLibrarySync: music batch hydration deferred: $e');
      } finally {
        provider.close();
      }
    }

    final mountByRange = <String, String>{};
    for (final r in await _rows(
      'SELECT range_key, local_id FROM member_mount_owners WHERE scope=? AND range_key IS NOT NULL',
      [scope],
    )) {
      final rk = r.read<String>('range_key');
      final lid = r.read<String>('local_id');
      // Prefer physical non-member mounts over mirrored mounts.
      if (!mountByRange.containsKey(rk) || !lid.startsWith('member:')) {
        mountByRange[rk] = lid;
      }
    }
    for (final m in await _rows("SELECT id FROM mounts WHERE id GLOB 'member:*'")) {
      final id = m.read<String>('id');
      mountByRange.putIfAbsent(id.substring('member:'.length), () => id);
    }

    final repo = LibraryRepository(db);
    var mutated = false;
    final now = DateTime.now().millisecondsSinceEpoch;

    for (final doc in docs) {
      _check();
      final body = doc.body;
      final albumKey = doc.key;
      final artistKey = body['artist_key'] as String?;
      final hAlbum = hydratedAlbums[albumKey];
      final hArtist = artistKey == null ? null : hydratedArtists[artistKey];

      final artistTitle =
          (hArtist?.name.isNotEmpty == true ? hArtist!.name : null) ??
          (body['artist_name'] as String?) ??
          '未知歌手';
      final albumTitle =
          (hAlbum?.title.isNotEmpty == true ? hAlbum!.title : null) ??
          (body['album_title'] as String?) ??
          '未知专辑';

      await db.transaction(() async {
        // 1. Ensure artist
        final artistRow = artistKey == null || artistKey.isEmpty
            ? await repo.findMusicArtistByName(artistTitle)
            : await repo.findByWorkKey(artistKey);
        final int artistId;
        if (artistRow == null) {
          artistId = await repo.insertItem(
            LibraryItemsCompanion.insert(
              kind: LibraryKinds.artist,
              libraryType: LibraryTypes.music,
              workKey: Value(artistKey?.isEmpty == true ? null : artistKey),
              metadataSource: Value(hArtist?.provider),
              title: artistTitle,
              sortTitle: LibraryRepository.sortTitleFor(artistTitle),
              summary: Value(hArtist?.bio),
              posterSource: Value(hArtist?.imageUrl),
              backdropSource: Value(hArtist?.backdropUrl),
              logoSource: Value(hArtist?.logoUrl),
              scrapedAt: Value(now),
              addedAt: now,
              updatedAt: now,
            ),
          );
          mutated = true;
        } else {
          artistId = artistRow.id;
          if (hArtist != null && (artistRow.posterSource == null || artistRow.posterSource!.isEmpty)) {
            await repo.updateItem(
              artistId,
              LibraryItemsCompanion(
                posterSource: Value(hArtist.imageUrl),
                backdropSource: Value(hArtist.backdropUrl),
                logoSource: Value(hArtist.logoUrl),
                summary: Value(hArtist.bio),
              ),
            );
            mutated = true;
          }
        }

        // 2. Ensure album
        final albumRow = await repo.findByWorkKey(albumKey);
        final int albumId;
        if (albumRow == null) {
          albumId = await repo.insertItem(
            LibraryItemsCompanion.insert(
              kind: LibraryKinds.album,
              libraryType: LibraryTypes.music,
              parentId: Value(artistId),
              showId: Value(artistId),
              workKey: Value(albumKey),
              metadataSource: Value(hAlbum?.provider),
              title: albumTitle,
              sortTitle: LibraryRepository.sortTitleFor(albumTitle),
              year: Value(hAlbum?.year ?? (body['year'] as num?)?.toInt()),
              releaseDate: Value(hAlbum?.releaseDate),
              posterSource: Value(hAlbum?.coverUrl),
              locked: Value(body['locked'] == true),
              scrapedAt: Value(now),
              sourceAddedAt: Value(now),
              addedAt: now,
              updatedAt: now,
            ),
          );
          await repo.upsertMusicExtra(
            itemId: albumId,
            albumType: hAlbum?.albumType ?? body['album_type'] as String?,
            mbid: hAlbum?.mbid,
            itunesId: hAlbum?.itunesId,
            deezerId: hAlbum?.deezerId,
          );
          if (hAlbum != null && hAlbum.genres.isNotEmpty) {
            await repo.setGenres(albumId, hAlbum.genres);
          }
          mutated = true;
        } else {
          albumId = albumRow.id;
          if (hAlbum != null && (albumRow.posterSource == null || albumRow.posterSource!.isEmpty)) {
            await repo.updateItem(
              albumId,
              LibraryItemsCompanion(
                posterSource: Value(hAlbum.coverUrl),
                year: hAlbum.year != null ? Value(hAlbum.year) : const Value.absent(),
                releaseDate: hAlbum.releaseDate != null ? Value(hAlbum.releaseDate) : const Value.absent(),
              ),
            );
            mutated = true;
          }
        }

        // 3. Ensure tracks & mount source links for tracks whose mount is available locally
        final rawTracks = (body['tracks'] as List?)?.whereType<Map>() ?? const <Map>[];
        for (final t in rawTracks) {
          final rk = t['range_key'] as String?;
          final path = t['path'] as String?;
          final mountId = rk == null ? null : mountByRange[rk];
          if (mountId == null || path == null || path.isEmpty) continue;

          final trackTitle = (t['title'] as String?) ?? StoragePath.name(path);
          final discNum = (t['disc'] as num?)?.toInt() ?? 1;
          final trackNum = (t['track'] as num?)?.toInt();
          final durationMs = (t['duration_ms'] as num?)?.toInt();

          final trackRow = await repo.findMusicTrackInAlbum(
            albumId,
            title: trackTitle,
            discNumber: discNum,
            trackNumber: trackNum,
          );
          final int trackId;
          if (trackRow == null) {
            trackId = await repo.insertItem(
              LibraryItemsCompanion.insert(
                kind: LibraryKinds.track,
                libraryType: LibraryTypes.music,
                parentId: Value(albumId),
                showId: Value(artistId),
                seasonNumber: Value(discNum),
                episodeNumber: Value(trackNum),
                title: trackTitle,
                sortTitle: LibraryRepository.sortTitleFor(trackTitle),
                runtimeMs: Value(durationMs),
                posterSource: Value(hAlbum?.coverUrl ?? albumRow?.posterSource),
                addedAt: now,
                updatedAt: now,
              ),
            );
            await repo.upsertMusicExtra(
              itemId: trackId,
              trackArtist: t['track_artist'] as String?,
            );
            mutated = true;
          } else {
            trackId = trackRow.id;
          }

          final fileKey = DeterministicKeys.generateFileId(sourceId: mountId, mountRelativePath: path);
          final existingFile = await repo.findFileByKey(fileKey);
          if (existingFile == null) {
            final fid = await repo.upsertFile(
              mountId: mountId,
              path: path,
              role: LibraryFileRoles.audio,
              scanId: 0,
              remoteId: t['remote_id'] as String?,
              size: (t['size'] as num?)?.toInt(),
              modifiedAt: (t['mtime'] as num?)?.toInt(),
            );
            await repo.linkFile(fid, trackId);
            mutated = true;
          }
        }
      });

      if (doc.dirty) {
        await db.customStatement("UPDATE member_sync_records SET dirty=0 WHERE scope=? AND kind='music' AND k=?", [
          scope,
          albumKey,
        ]);
      }
    }

    if (mutated) {
      changed = true;
      db.markTablesUpdated([db.libraryItems, db.libraryFiles]);
    }
  }

  Future<void> _pushLocalMusicDocuments() async {
    final albums = await (db.select(
      db.libraryItems,
    )..where((t) => t.kind.equals(LibraryKinds.album) & t.workKey.isNotNull())).get();
    if (albums.isEmpty) return;

    final rangeByMount = <String, String>{};
    for (final r in await _rows(
      'SELECT local_id, range_key FROM member_mount_owners WHERE scope=? AND range_key IS NOT NULL',
      [scope],
    )) {
      rangeByMount[r.read<String>('local_id')] = r.read<String>('range_key');
    }

    final existingRecords = {
      for (final r in await _rows(
        "SELECT k,rev,local_digest FROM member_sync_records WHERE scope=? AND kind='music'",
        [scope],
      ))
        r.read<String>('k'): r,
    };

    final repo = LibraryRepository(db);
    final pending = <Map<String, dynamic>>[];

    for (final album in albums) {
      final albumKey = album.workKey;
      if (albumKey == null || albumKey.isEmpty) continue;
      final artist = album.parentId == null
          ? null
          : await (db.select(db.libraryItems)..where((t) => t.id.equals(album.parentId!))).getSingleOrNull();
      final tracks = await repo.tracksOfAlbum(album.id);
      if (tracks.isEmpty) continue;

      final extras = await repo.getMusicExtrasByIds([album.id, for (final tv in tracks) tv.item.id]);
      final trackEntries = <Map<String, dynamic>>[];
      for (final tv in tracks) {
        final audioFiles = await repo.audioFilesOfItem(tv.item.id);
        for (final f in audioFiles) {
          final rangeKey = rangeByMount[f.mountId] ??
              (f.mountId.startsWith('member:') ? f.mountId.substring('member:'.length) : null);
          if (rangeKey == null) continue;
          trackEntries.add({
            'range_key': rangeKey,
            'path': f.path,
            if (f.remoteId != null) 'remote_id': f.remoteId,
            if (f.size != null) 'size': f.size,
            if (f.modifiedAt != null) 'mtime': f.modifiedAt,
            'title': tv.item.title,
            if (extras[tv.item.id]?.trackArtist != null) 'track_artist': extras[tv.item.id]!.trackArtist,
            'disc': tv.item.seasonNumber ?? 1,
            if (tv.item.episodeNumber != null) 'track': tv.item.episodeNumber,
            if (tv.item.runtimeMs != null) 'duration_ms': tv.item.runtimeMs,
          });
        }
      }
      if (trackEntries.isEmpty) continue;

      final payload = <String, dynamic>{
        'album_key': albumKey,
        if (artist?.workKey != null) 'artist_key': artist!.workKey,
        if (artist != null) 'artist_name': artist.title,
        'album_title': album.title,
        if (album.year != null) 'year': album.year,
        if (extras[album.id]?.albumType != null) 'album_type': extras[album.id]!.albumType,
        'locked': album.locked,
        'tracks': trackEntries,
      };

      final digest = _hash(['music', albumKey, payload]);
      final cached = existingRecords[albumKey];
      if (cached?.data['local_digest'] == digest) continue;

      pending.add({
        'kind': 'music',
        'key': albumKey,
        'digest': digest,
        'revision': cached?.data['rev'] ?? 0,
        'ciphertext': await CloudKeyring.encryptCredentialJson(
          masterKey: key,
          payload: payload,
          aad: _aad('music', albumKey),
        ),
      });
    }

    for (var i = 0; i < pending.length; i += 50) {
      final batch = pending.sublist(i, math.min(i + 50, pending.length));
      _check();
      final Map<String, dynamic> reply;
      try {
        reply = await api.postJson(MemberLibrarySync.endpoint, body: {'items': batch});
      } on CloudApiException catch (e) {
        if (e.statusCode == 400) {
          appLogger.w('MemberLibrarySync: server rejected music record (${e.message}), skipping');
          return;
        }
        rethrow;
      }
      _check();
      final acks = reply['acks'] as List? ?? const [];
      await db.transaction(() async {
        for (var j = 0; j < batch.length && j < acks.length; j++) {
          final ack = acks[j] as Map;
          if (ack['applied'] != true) continue;
          final rev = ack['revision'] as int? ?? 0;
          final item = batch[j];
          await db.customStatement(
            '''INSERT INTO member_sync_records(scope,kind,k,rev,body,local_digest,dirty)
               VALUES(?,'music',?,?,?,?,0)
               ON CONFLICT(scope,kind,k) DO UPDATE SET
                 rev=excluded.rev,body=excluded.body,local_digest=excluded.local_digest,dirty=0''',
            [scope, item['key'], rev, item['ciphertext'], item['digest']],
          );
        }
      });
    }
  }
}
