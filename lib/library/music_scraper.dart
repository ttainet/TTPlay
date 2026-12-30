import 'package:clock/clock.dart';
import 'package:drift/drift.dart';

import '../database/app_database.dart';
import '../utils/app_logger.dart';
import 'library_repository.dart';
import 'library_scanner.dart';
import 'music_cover_cache.dart';
import 'scrapers/scraped_metadata.dart';
import 'scrapers/server_music_metadata_provider.dart';

typedef MusicEndpointResolver =
    Future<({String serverUrl, String? accessToken, bool isOfficial})> Function();

class MusicScraper {
  MusicScraper({
    required LibraryRepository repository,
    required this.resolveEndpoint,
    this.language = 'zh-CN',
  }) : _repo = repository;

  final LibraryRepository _repo;
  final MusicEndpointResolver resolveEndpoint;
  final String language;

  Future<ServerMusicMetadataProvider> _openProvider() async {
    final ep = await resolveEndpoint();
    return ServerMusicMetadataProvider(
      serverUrl: ep.serverUrl,
      accessToken: ep.accessToken,
      language: language,
    );
  }

  /// Scrapes pending (or all unmatched when [retryUnmatched]) music albums and artists.
  /// Returns the count of albums/artists updated, or throws configuration/network
  /// errors only when fatal.
  Future<int> scrapePending({
    bool retryUnmatched = false,
    ScanCancelToken? cancel,
    void Function(int done, int total)? onProgress,
  }) async {
    final albumTotal = await _repo.countMusicAlbumsPendingScrape(retryUnmatched: retryUnmatched);
    final artistTotal = await _repo.countMusicArtistsPendingScrape(retryUnmatched: retryUnmatched);
    var total = albumTotal + artistTotal;
    if (total == 0) return 0;

    final provider = await _openProvider();
    var updatedCount = 0;
    var done = 0;
    try {
      var afterAlbumId = 0;
      while (cancel?.isCancelled != true) {
        final batch = await _repo.musicAlbumsPendingScrape(
          limit: 200,
          afterId: afterAlbumId,
          retryUnmatched: retryUnmatched,
        );
        if (batch.isEmpty) break;
        for (final album in batch) {
          if (cancel?.isCancelled == true) break;
          afterAlbumId = album.id;
          try {
            final ok = await _scrapeAlbum(provider, album);
            if (ok) updatedCount++;
          } on ScrapeException catch (e) {
            appLogger.w('Music scrape stopped for album "${album.title}": ${e.message}');
            if (e.isConfiguration) rethrow;
          } catch (e) {
            appLogger.w('Music scrape error for album "${album.title}": $e');
          } finally {
            done++;
            if (done > total) total = done;
            onProgress?.call(done, total);
          }
        }
        if (batch.length < 200) break;
      }

      if (cancel?.isCancelled != true) {
        // Album matches often enrich their linked artists too; refresh remaining artist count.
        final remainingArtists = await _repo.countMusicArtistsPendingScrape(retryUnmatched: retryUnmatched);
        total = done + remainingArtists;
        if (remainingArtists == 0 && done > 0) {
          onProgress?.call(done, total);
        }

        var afterArtistId = 0;
        while (cancel?.isCancelled != true && remainingArtists > 0) {
          final batch = await _repo.musicArtistsPendingScrape(
            limit: 200,
            afterId: afterArtistId,
            retryUnmatched: retryUnmatched,
          );
          if (batch.isEmpty) break;
          for (final artist in batch) {
            if (cancel?.isCancelled == true) break;
            afterArtistId = artist.id;
            try {
              final ok = await _scrapeArtist(provider, artist);
              if (ok) updatedCount++;
            } on ScrapeException catch (e) {
              appLogger.w('Music artist enrich stopped for "${artist.title}": ${e.message}');
              if (e.isConfiguration) rethrow;
            } catch (e) {
              appLogger.d('Music artist enrich failed for "${artist.title}": $e');
            } finally {
              done++;
              if (done > total) total = done;
              onProgress?.call(done, total);
            }
          }
          if (batch.length < 200) break;
        }
      }
      return updatedCount;
    } finally {
      provider.close();
    }
  }

  Future<List<MusicSearchCandidate>> searchAlbums(String query, {String? artist}) async {
    final provider = await _openProvider();
    try {
      return await provider.search(query: query, kind: 'album', artist: artist);
    } finally {
      provider.close();
    }
  }

  Future<MusicAlbumDetail?> fetchAlbumDetail(String providerName, String id) async {
    final provider = await _openProvider();
    try {
      return await provider.getAlbum(providerName, id);
    } finally {
      provider.close();
    }
  }

  Future<void> applyManualAlbumMatch(int albumId, MusicAlbumDetail detail) async {
    final albumRow = (await _repo.getItem(albumId))?.item;
    if (albumRow == null || albumRow.kind != LibraryKinds.album) return;
    final provider = await _openProvider();
    MusicArtistDetail? artistDetail;
    try {
      if (detail.artistId != null && detail.artistId!.isNotEmpty) {
        artistDetail = await provider.getArtist(detail.provider, detail.artistId!);
      }
    } catch (_) {
      // Artist enrichment is optional for manual album match.
    } finally {
      provider.close();
    }
    await _applyAlbumAndArtistMatch(
      album: albumRow,
      albumDetail: detail,
      artistDetail: artistDetail,
      lockMatch: true,
    );
  }

  Future<bool> _scrapeAlbum(ServerMusicMetadataProvider provider, LibraryItemRow album) async {
    final now = clock.now().millisecondsSinceEpoch;
    final artistRow = album.parentId != null ? (await _repo.getItem(album.parentId!))?.item : null;
    final tracks = await _repo.tracksOfAlbum(album.id);
    if (tracks.isEmpty) {
      await _repo.updateItem(album.id, LibraryItemsCompanion(scrapedAt: Value(now)));
      return false;
    }
    final extras = await _repo.getMusicExtrasByIds([album.id, for (final t in tracks) t.item.id]);
    final albumExtra = extras[album.id];

    // If tracks belong to a generic "单曲" placeholder album, identify individually.
    if (album.title.trim() == '单曲' && tracks.length <= 3) {
      var anyTrackMatched = false;
      for (final trackView in tracks) {
        final tExtra = extras[trackView.item.id];
        final res = await provider.identifyTrack(
          title: trackView.item.title,
          artist: tExtra?.trackArtist ?? artistRow?.title,
          durationMs: trackView.item.runtimeMs,
          isrc: tExtra?.isrc,
          mbid: tExtra?.mbid,
        );
        if (res.matched && res.album != null) {
          await _applyAlbumAndArtistMatch(
            album: album,
            albumDetail: res.album!,
            artistDetail: res.artist,
            lockMatch: false,
          );
          anyTrackMatched = true;
          break;
        }
      }
      if (!anyTrackMatched) {
        await _repo.updateItem(album.id, LibraryItemsCompanion(scrapedAt: Value(now)));
      }
      return anyTrackMatched;
    }

    final artistQuery = (artistRow?.title == '未知歌手' || artistRow?.title == 'Various Artists')
        ? null
        : artistRow?.title;

    final identify = await provider.identifyAlbum(
      album: album.title,
      artist: artistQuery,
      year: album.year,
      trackCount: tracks.length,
      mbid: albumExtra?.mbid,
      tracks: [
        for (final tv in tracks)
          (
            title: tv.item.title,
            discNumber: tv.item.seasonNumber ?? 1,
            trackNumber: tv.item.episodeNumber ?? 0,
            durationMs: tv.item.runtimeMs,
            isrc: extras[tv.item.id]?.isrc,
            mbid: extras[tv.item.id]?.mbid,
          ),
      ],
    );

    if (!identify.matched || identify.album == null) {
      await _repo.updateItem(album.id, LibraryItemsCompanion(scrapedAt: Value(now)));
      return false;
    }

    await _applyAlbumAndArtistMatch(
      album: album,
      albumDetail: identify.album!,
      artistDetail: identify.artist,
      lockMatch: false,
    );
    return true;
  }

  Future<bool> _scrapeArtist(ServerMusicMetadataProvider provider, LibraryItemRow artist) async {
    final now = clock.now().millisecondsSinceEpoch;
    final clean = artist.title.trim();
    if (clean.isEmpty || clean == '未知歌手' || clean == 'Various Artists') {
      await _repo.updateItem(artist.id, LibraryItemsCompanion(scrapedAt: Value(now)));
      return false;
    }
    final candidates = await provider.search(query: clean, kind: 'artist');
    if (candidates.isEmpty) {
      await _repo.updateItem(artist.id, LibraryItemsCompanion(scrapedAt: Value(now)));
      return false;
    }
    final first = candidates.first;
    final detail = await provider.getArtist(first.source, first.id);
    if (detail == null) {
      await _repo.updateItem(artist.id, LibraryItemsCompanion(scrapedAt: Value(now)));
      return false;
    }
    await _applyArtistDetail(artist, detail);
    return true;
  }

  Future<void> _applyAlbumAndArtistMatch({
    required LibraryItemRow album,
    required MusicAlbumDetail albumDetail,
    MusicArtistDetail? artistDetail,
    required bool lockMatch,
  }) async {
    final now = clock.now().millisecondsSinceEpoch;

    // 1. Update or merge artist
    var targetArtistId = album.parentId;
    if (artistDetail != null && artistDetail.artistKey.isNotEmpty) {
      final existingArtistByKey = await _repo.findByWorkKey(artistDetail.artistKey);
      if (existingArtistByKey != null && existingArtistByKey.id != targetArtistId) {
        if (targetArtistId != null) {
          // Move album from provisional artist to canonical artist if empty after
          targetArtistId = existingArtistByKey.id;
        }
      } else if (targetArtistId != null) {
        final currentArtist = (await _repo.getItem(targetArtistId))?.item;
        if (currentArtist != null && !currentArtist.locked) {
          await _applyArtistDetail(currentArtist, artistDetail);
        }
      }
    }

    // 2. Check for duplicate album sharing the same canonical workKey
    var targetAlbumId = album.id;
    final albumKey = albumDetail.albumKey;
    if (albumKey.isNotEmpty) {
      final dupAlbum = await _repo.findByWorkKey(albumKey);
      if (dupAlbum != null && dupAlbum.id != album.id && dupAlbum.kind == LibraryKinds.album) {
        await _repo.database.transaction(() async {
          await (_repo.database.update(_repo.database.libraryItems)
                ..where((t) => t.parentId.equals(album.id) & t.kind.equals(LibraryKinds.track)))
              .write(LibraryItemsCompanion(parentId: Value(dupAlbum.id), showId: Value(dupAlbum.parentId)));
          await _repo.deleteItem(album.id);
        });
        targetAlbumId = dupAlbum.id;
        targetArtistId = dupAlbum.parentId ?? targetArtistId;
      }
    }

    final currentAlbum = (await _repo.getItem(targetAlbumId))?.item;
    final currentPoster = currentAlbum?.posterSource;
    final onlineCover = albumDetail.coverUrl?.trim();
    // Prefer online album art when available; retain embedded/folder cover if absent.
    final chosenPoster = (onlineCover != null && onlineCover.isNotEmpty)
        ? onlineCover
        : (MusicCoverCache.isLocalCover(currentPoster) || (currentPoster?.isNotEmpty ?? false)
            ? currentPoster
            : null);

    await _repo.updateItem(
      targetAlbumId,
      LibraryItemsCompanion(
        workKey: Value(albumKey.isNotEmpty ? albumKey : null),
        metadataSource: Value(albumDetail.provider.isNotEmpty ? albumDetail.provider : null),
        title: albumDetail.title.isNotEmpty ? Value(albumDetail.title) : const Value.absent(),
        sortTitle: albumDetail.title.isNotEmpty
            ? Value(LibraryRepository.sortTitleFor(albumDetail.title))
            : const Value.absent(),
        parentId: targetArtistId != null ? Value(targetArtistId) : const Value.absent(),
        showId: targetArtistId != null ? Value(targetArtistId) : const Value.absent(),
        year: albumDetail.year != null ? Value(albumDetail.year) : const Value.absent(),
        releaseDate: albumDetail.releaseDate != null ? Value(albumDetail.releaseDate) : const Value.absent(),
        posterSource: chosenPoster != null ? Value(chosenPoster) : const Value.absent(),
        locked: lockMatch ? const Value(true) : const Value.absent(),
        scrapedAt: Value(now),
      ),
    );
    if (albumDetail.genres.isNotEmpty) {
      await _repo.setGenres(targetAlbumId, albumDetail.genres);
    }
    await _repo.upsertMusicExtra(
      itemId: targetAlbumId,
      albumType: albumDetail.albumType,
      mbid: albumDetail.mbid,
      itunesId: albumDetail.itunesId,
      deezerId: albumDetail.deezerId,
    );

    // Sync track posters/artist parent if tracks lacked cover art
    final albumTracks = await _repo.tracksOfAlbum(targetAlbumId);
    for (final tv in albumTracks) {
      final tPoster = tv.item.posterSource;
      final shouldUpdateCover = chosenPoster != null && (tPoster == null || tPoster.isEmpty || lockMatch);
      if (shouldUpdateCover || (targetArtistId != null && tv.item.showId != targetArtistId)) {
        await _repo.updateItem(
          tv.item.id,
          LibraryItemsCompanion(
            showId: targetArtistId != null ? Value(targetArtistId) : const Value.absent(),
            posterSource: shouldUpdateCover ? Value(chosenPoster) : const Value.absent(),
            metadataSource: Value(albumDetail.provider.isNotEmpty ? albumDetail.provider : null),
            scrapedAt: Value(now),
          ),
        );
      }
    }

    if (album.parentId != null && targetArtistId != album.parentId) {
      final oldArtist = album.parentId!;
      final remainingAlbums = await _repo.albumsOfArtist(oldArtist);
      final remainingTracks = await _repo.tracksOfArtist(oldArtist);
      if (remainingAlbums.isEmpty && remainingTracks.isEmpty) {
        await _repo.deleteItem(oldArtist);
      }
    }
  }

  Future<void> _applyArtistDetail(LibraryItemRow artist, MusicArtistDetail detail) async {
    final now = clock.now().millisecondsSinceEpoch;
    final key = detail.artistKey;
    var targetId = artist.id;
    if (key.isNotEmpty) {
      final dup = await _repo.findByWorkKey(key);
      if (dup != null && dup.id != artist.id && dup.kind == LibraryKinds.artist) {
        await _repo.database.transaction(() async {
          await (_repo.database.update(_repo.database.libraryItems)
                ..where((t) => t.parentId.equals(artist.id) & t.kind.equals(LibraryKinds.album)))
              .write(LibraryItemsCompanion(parentId: Value(dup.id), showId: Value(dup.id)));
          await (_repo.database.update(_repo.database.libraryItems)
                ..where((t) => t.showId.equals(artist.id) & t.kind.equals(LibraryKinds.track)))
              .write(LibraryItemsCompanion(showId: Value(dup.id)));
          await _repo.deleteItem(artist.id);
        });
        targetId = dup.id;
      }
    }
    await _repo.updateItem(
      targetId,
      LibraryItemsCompanion(
        workKey: Value(key.isNotEmpty ? key : null),
        metadataSource: Value(detail.provider.isNotEmpty ? detail.provider : null),
        title: detail.name.isNotEmpty ? Value(detail.name) : const Value.absent(),
        sortTitle: detail.name.isNotEmpty ? Value(LibraryRepository.sortTitleFor(detail.name)) : const Value.absent(),
        summary: detail.bio != null && detail.bio!.isNotEmpty ? Value(detail.bio) : const Value.absent(),
        posterSource: detail.imageUrl != null && detail.imageUrl!.isNotEmpty ? Value(detail.imageUrl) : const Value.absent(),
        backdropSource:
            detail.backdropUrl != null && detail.backdropUrl!.isNotEmpty ? Value(detail.backdropUrl) : const Value.absent(),
        logoSource: detail.logoUrl != null && detail.logoUrl!.isNotEmpty ? Value(detail.logoUrl) : const Value.absent(),
        scrapedAt: Value(now),
      ),
    );
    if (detail.genres.isNotEmpty) {
      await _repo.setGenres(targetId, detail.genres);
    }
    await _repo.upsertMusicExtra(
      itemId: targetId,
      mbid: detail.mbid,
      itunesId: detail.itunesId,
      deezerId: detail.deezerId,
    );
  }
}
