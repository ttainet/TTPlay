import 'dart:convert';
import 'dart:typed_data';

import 'package:clock/clock.dart';
import 'package:drift/drift.dart';

import '../database/app_database.dart';
import '../storage/storage_driver.dart';
import '../storage/storage_mount.dart';
import '../storage/storage_path.dart';
import '../utils/app_logger.dart';
import 'audio_tag_probe.dart';
import 'library_repository.dart';
import 'library_scanner.dart';
import 'media_probe.dart';
import 'music_cover_cache.dart';
import 'music_name_parser.dart';

class MusicScanProgress {
  const MusicScanProgress({
    required this.directoriesDone,
    required this.filesSeen,
    required this.tracksAdded,
    required this.tracksSkipped,
    required this.currentPath,
  });

  final int directoriesDone;
  final int filesSeen;
  final int tracksAdded;
  final int tracksSkipped;
  final String currentPath;
}

class MusicScanResult {
  const MusicScanResult({
    required this.tracks,
    required this.skipped,
    required this.cancelled,
    this.scanId,
  });

  final int tracks;
  final int skipped;
  final bool cancelled;
  final int? scanId;
}

/// Full-traversal music scanner.
///
/// Always performs directory-tree traversal under [StorageMount.musicIncludePaths]
/// (or `/` when [StorageMount.localContentType] is `music`) without participating
/// in video incremental scanning or Quark checkpoints. Unchanged files
/// `(size, modifiedAt, remoteId)` skip expensive remote Range tag probing.
class MusicScanner {
  MusicScanner(this._repo);

  final LibraryRepository _repo;

  static const Set<String> audioExtensions = {
    'flac',
    'mp3',
    'm4a',
    'aac',
    'alac',
    'ogg',
    'opus',
    'wav',
    'aiff',
    'aif',
    'wma',
    'ape',
    'wv',
    'dsf',
    'dff',
    'mka',
    'm4b',
  };

  static const Set<String> lyricExtensions = {'lrc', 'ttml'};
  static const Set<String> _imageExtensions = {'jpg', 'jpeg', 'png', 'webp'};
  static const Set<String> _albumCoverNames = {'cover', 'folder', 'front', 'album'};
  static const Set<String> _artistImageNames = {'artist', 'fanart'};

  static bool isAudioFile(String name) => audioExtensions.contains(StoragePath.extension(name));

  static bool isLyricFile(String name) => lyricExtensions.contains(StoragePath.extension(name));

  static bool _isSkippedFolder(String name) {
    final lower = name.trim().toLowerCase();
    return lower.startsWith('.') ||
        lower == '@eadir' ||
        lower == '#recycle' ||
        lower == 'lost+found' ||
        lower == r'$recycle.bin';
  }

  Future<MusicScanResult> scan(
    StorageMount mount,
    StorageDriver driver, {
    String? directoryPath,
    StorageEntry? directoryEntry,
    MusicCoverCache? coverCache,
    ScanCancelToken? cancel,
    void Function(MusicScanProgress progress)? onProgress,
  }) async {
    if (!mount.hasMusicScope) {
      return const MusicScanResult(tracks: 0, skipped: 0, cancelled: false);
    }

    final normalizedTarget = (directoryPath == null || directoryPath.trim().isEmpty)
        ? null
        : StoragePath.normalize(directoryPath);
    if (normalizedTarget != null && !mount.canTraverseMusicDirectory(normalizedTarget)) {
      return const MusicScanResult(tracks: 0, skipped: 0, cancelled: false);
    }

    final scanId = await _repo.beginMusicScan(mount.id);
    final existingAudio = await _repo.audioFilesMapForMount(mount.id);

    // Seed directly at the configured music directories for cloud/remote mounts
    // (or the requested subtree when scanning a specific folder) so unrelated
    // folders don't waste list() calls.
    final queue = <StorageEntry>[
      if (normalizedTarget != null &&
          (normalizedTarget != StoragePath.root || mount.kind == StorageKind.local))
        directoryEntry ??
            StorageEntry(
              path: normalizedTarget,
              name: StoragePath.name(normalizedTarget),
              isDirectory: true,
            )
      else
        for (final r in (mount.kind == StorageKind.local
            ? const [StoragePath.root]
            : (mount.musicIncludePaths.isEmpty ? const [StoragePath.root] : mount.musicIncludePaths)))
          StorageEntry(
            path: StoragePath.normalize(r),
            name: StoragePath.name(r),
            isDirectory: true,
          ),
    ];

    final seenFileIds = <int>[];
    var directoriesDone = 0;
    var filesSeen = 0;
    var tracksAdded = 0;
    var tracksSkipped = 0;

    try {
      while (queue.isNotEmpty) {
        if (cancel?.isCancelled == true) {
          await _repo.finishMusicScan(mount.id, error: 'cancelled');
          return MusicScanResult(tracks: tracksAdded, skipped: tracksSkipped, cancelled: true, scanId: scanId);
        }

        final dir = queue.removeLast();
        onProgress?.call(
          MusicScanProgress(
            directoriesDone: directoriesDone,
            filesSeen: filesSeen,
            tracksAdded: tracksAdded,
            tracksSkipped: tracksSkipped,
            currentPath: dir.path,
          ),
        );

        final List<StorageEntry> entries;
        try {
          entries = await driver.list(dir.path, parent: dir.id == null ? null : dir);
        } on StorageException catch (e) {
          if (e.kind == StorageErrorKind.notFound && dir.path != StoragePath.root) {
            continue;
          }
          rethrow;
        }

        for (final entry in entries) {
          if (entry.isDirectory && !_isSkippedFolder(entry.name) && mount.canTraverseMusicDirectory(entry.path)) {
            queue.add(entry);
          }
        }

        final allowedFiles = entries.where((e) => !e.isDirectory && mount.isMusicFileAllowed(e.path)).toList();
        filesSeen += allowedFiles.length;

        final audioFiles = allowedFiles.where((e) => isAudioFile(e.name)).toList();
        if (audioFiles.isNotEmpty) {
          final result = await _processDirectoryAudio(
            mount: mount,
            driver: driver,
            dirFiles: allowedFiles,
            audioFiles: audioFiles,
            existingAudio: existingAudio,
            scanId: scanId,
            coverCache: coverCache,
            cancel: cancel,
          );
          seenFileIds.addAll(result.seenIds);
          tracksAdded += result.added;
          tracksSkipped += result.skipped;
        }

        directoriesDone++;
      }

      if (seenFileIds.isNotEmpty) {
        await _repo.markMusicFilesSeen(mount.id, scanId, seenFileIds);
      }
      final scopedPrefixes = (normalizedTarget != null && normalizedTarget != StoragePath.root)
          ? <String>[normalizedTarget]
          : (mount.kind == StorageKind.local ? const <String>[] : mount.musicIncludePaths);
      await _repo.removeUnseenMusicFiles(mount.id, scanId, scopedPrefixes: scopedPrefixes);
      await _repo.pruneEmptyMusicItems();
      await _repo.finishMusicScan(mount.id);

      return MusicScanResult(tracks: tracksAdded, skipped: tracksSkipped, cancelled: false, scanId: scanId);
    } on Object catch (e) {
      await _repo.finishMusicScan(mount.id, error: e is StorageException ? e.message : '$e');
      rethrow;
    }
  }

  Future<({List<int> seenIds, int added, int skipped})> _processDirectoryAudio({
    required StorageMount mount,
    required StorageDriver driver,
    required List<StorageEntry> dirFiles,
    required List<StorageEntry> audioFiles,
    required Map<String, LibraryFileRow> existingAudio,
    required int scanId,
    MusicCoverCache? coverCache,
    ScanCancelToken? cancel,
  }) async {
    final seenIds = <int>[];
    var added = 0;
    var skipped = 0;

    // Index sidecar lyrics and folder artwork in the same directory.
    final lyricByStem = <String, StorageEntry>{};
    String? folderCoverMountUri;
    String? folderArtistMountUri;

    for (final f in dirFiles) {
      final ext = StoragePath.extension(f.name);
      final stem = _stemOf(f.name).toLowerCase();
      if (lyricExtensions.contains(ext)) {
        lyricByStem.putIfAbsent(stem, () => f);
      } else if (_imageExtensions.contains(ext)) {
        if (_albumCoverNames.contains(stem) && folderCoverMountUri == null) {
          folderCoverMountUri = 'mount:${mount.id}:${f.path}';
        } else if (_artistImageNames.contains(stem) && folderArtistMountUri == null) {
          folderArtistMountUri = 'mount:${mount.id}:${f.path}';
        }
      }
    }

    // Separate unchanged files from new/modified files needing header probing.
    final toProbe = <StorageEntry>[];
    final unchangedAudio = <(StorageEntry entry, LibraryFileRow row)>[];
    for (final audio in audioFiles) {
      final prev = existingAudio[audio.path];
      final mtime = audio.modifiedAt?.millisecondsSinceEpoch;
      final unchanged = prev != null &&
          prev.itemId != null &&
          prev.probedAt != null &&
          prev.size == audio.size &&
          prev.modifiedAt == mtime &&
          (audio.id == null || prev.remoteId == audio.id);
      if (unchanged) {
        seenIds.add(prev.id);
        skipped++;
        unchangedAudio.add((audio, prev));
      } else {
        toProbe.add(audio);
      }
    }

    // Also keep any existing sidecar lyric attached to unchanged audio files seen.
    for (final (audio, row) in unchangedAudio) {
      final sidecar = lyricByStem[_stemOf(audio.name).toLowerCase()];
      if (sidecar != null) {
        final lyricId = await _repo.upsertFile(
          mountId: mount.id,
          path: sidecar.path,
          role: LibraryFileRoles.lyric,
          scanId: scanId,
          remoteId: sidecar.id,
          size: sidecar.size,
          modifiedAt: sidecar.modifiedAt?.millisecondsSinceEpoch,
          ownerFileId: row.id,
        );
        seenIds.add(lyricId);
      }
    }

    if (toProbe.isEmpty) {
      return (seenIds: seenIds, added: added, skipped: skipped);
    }

    // Probe tags for all new/modified tracks in this directory first so we can
    // perform directory-level Various Artists compilation grouping.
    final probed = <({
      StorageEntry entry,
      AudioTagInfo? tag,
      ParsedMusicPath parsed,
      String? embeddedCoverUri,
    })>[];

    for (final audio in toProbe) {
      if (cancel?.isCancelled == true) break;
      AudioTagInfo? tag;
      try {
        tag = await AudioTagProbe.probe(
          _rangeReaderFor(driver, audio),
          audio.size,
          audio.name,
          extractCover: coverCache != null,
        );
      } catch (e) {
        appLogger.d('AudioTagProbe failed for ${audio.path}: $e');
      }
      String? embeddedCoverUri;
      if (coverCache != null && tag?.coverBytes != null && tag!.coverBytes!.isNotEmpty) {
        embeddedCoverUri = await coverCache.put(tag.coverBytes!, mime: tag.coverMime);
      }
      final parsed = MusicNameParser.parse(audio.path, scopedPrefixes: mount.musicIncludePaths);
      probed.add((entry: audio, tag: tag, parsed: parsed, embeddedCoverUri: embeddedCoverUri));
    }

    // Detect Various Artists if tracks in this directory lack explicit albumArtist
    // and span >= 3 distinct track artists sharing the same parsed/tagged album.
    final distinctTrackArtists = <String>{};
    var hasExplicitAlbumArtist = false;
    for (final item in probed) {
      final aa = item.tag?.albumArtist?.trim();
      if (aa != null && aa.isNotEmpty) hasExplicitAlbumArtist = true;
      final ta = (item.tag?.artist ?? item.parsed.artist)?.trim();
      if (ta != null && ta.isNotEmpty) distinctTrackArtists.add(ta.toLowerCase());
    }
    final isDirectoryVariousArtists = !hasExplicitAlbumArtist && distinctTrackArtists.length >= 3;

    for (final item in probed) {
      final audio = item.entry;
      final tag = item.tag;
      final parsed = item.parsed;

      final trackTitle = _firstNonEmpty([tag?.title, parsed.title]) ?? _stemOf(audio.name);
      final trackArtist = _firstNonEmpty([tag?.artist, parsed.artist]) ?? '未知歌手';
      final albumArtist = _firstNonEmpty([
        tag?.albumArtist,
        if (isDirectoryVariousArtists) 'Various Artists',
        trackArtist,
        parsed.albumArtist,
      ])!;
      final albumTitle = _firstNonEmpty([tag?.album, parsed.album]) ?? '单曲';
      final year = tag?.parsedYear ?? parsed.year;
      final discNumber = tag?.discNumber ?? parsed.discNumber ?? 1;
      final trackNumber = tag?.trackNumber ?? parsed.trackNumber;
      final albumCover = item.embeddedCoverUri ?? folderCoverMountUri;
      final now = clock.now().millisecondsSinceEpoch;
      final mtime = audio.modifiedAt?.millisecondsSinceEpoch;

      final trackId = await _repo.database.transaction(() async {
        // 1. Artist row
        final artistRow = await _repo.findMusicArtistByName(albumArtist);
        final int artistId;
        if (artistRow == null) {
          artistId = await _repo.insertItem(
            LibraryItemsCompanion.insert(
              kind: LibraryKinds.artist,
              libraryType: LibraryTypes.music,
              title: albumArtist,
              sortTitle: LibraryRepository.sortTitleFor(albumArtist),
              posterSource: Value(folderArtistMountUri),
              addedAt: now,
              updatedAt: now,
            ),
          );
        } else {
          artistId = artistRow.id;
          if ((artistRow.posterSource == null || artistRow.posterSource!.isEmpty) && folderArtistMountUri != null) {
            await _repo.updateItem(artistId, LibraryItemsCompanion(posterSource: Value(folderArtistMountUri)));
          }
        }

        // 2. Album row
        final albumRow = await _repo.findMusicAlbumByName(albumTitle, artistId: artistId);
        final int albumId;
        if (albumRow == null) {
          albumId = await _repo.insertItem(
            LibraryItemsCompanion.insert(
              kind: LibraryKinds.album,
              libraryType: LibraryTypes.music,
              parentId: Value(artistId),
              showId: Value(artistId),
              title: albumTitle,
              sortTitle: LibraryRepository.sortTitleFor(albumTitle),
              year: Value(year),
              posterSource: Value(albumCover),
              sourceAddedAt: Value(mtime ?? now),
              addedAt: now,
              updatedAt: now,
            ),
          );
        } else {
          albumId = albumRow.id;
          final patch = LibraryItemsCompanion(
            posterSource: (albumRow.posterSource == null || albumRow.posterSource!.isEmpty) && albumCover != null
                ? Value(albumCover)
                : const Value.absent(),
            year: albumRow.year == null && year != null ? Value(year) : const Value.absent(),
            sourceAddedAt: (mtime != null && (albumRow.sourceAddedAt ?? 0) < mtime)
                ? Value(mtime)
                : const Value.absent(),
          );
          if (patch.posterSource.present || patch.year.present || patch.sourceAddedAt.present) {
            await _repo.updateItem(albumId, patch);
          }
        }

        // 3. Track row (reuse existing linked track if replacing bytes at same path)
        final existingFile = existingAudio[audio.path];
        int? targetTrackId = existingFile?.itemId;
        if (targetTrackId == null) {
          final matchedTrack = await _repo.findMusicTrackInAlbum(
            albumId,
            title: trackTitle,
            discNumber: discNumber,
            trackNumber: trackNumber,
          );
          targetTrackId = matchedTrack?.id;
        }
        if (targetTrackId == null) {
          targetTrackId = await _repo.insertItem(
            LibraryItemsCompanion.insert(
              kind: LibraryKinds.track,
              libraryType: LibraryTypes.music,
              parentId: Value(albumId),
              showId: Value(artistId),
              seasonNumber: Value(discNumber),
              episodeNumber: Value(trackNumber),
              title: trackTitle,
              sortTitle: LibraryRepository.sortTitleFor(trackTitle),
              year: Value(year),
              runtimeMs: Value(tag?.durationMs),
              posterSource: Value(albumCover),
              addedAt: now,
              updatedAt: now,
            ),
          );
        } else {
          await _repo.updateItem(
            targetTrackId,
            LibraryItemsCompanion(
              parentId: Value(albumId),
              showId: Value(artistId),
              seasonNumber: Value(discNumber),
              episodeNumber: Value(trackNumber),
              title: Value(trackTitle),
              sortTitle: Value(LibraryRepository.sortTitleFor(trackTitle)),
              year: Value(year),
              runtimeMs: Value(tag?.durationMs),
              posterSource: albumCover != null ? Value(albumCover) : const Value.absent(),
            ),
          );
        }

        // 4. Audio file row + probe stream details
        final audioFileId = await _repo.upsertFile(
          mountId: mount.id,
          path: audio.path,
          role: LibraryFileRoles.audio,
          scanId: scanId,
          remoteId: audio.id,
          size: audio.size,
          modifiedAt: mtime,
          sourceCreatedAt: audio.createdAt?.millisecondsSinceEpoch,
          parsed: jsonEncode({
            'artist': trackArtist,
            'albumArtist': albumArtist,
            'album': albumTitle,
            'title': trackTitle,
            'disc': discNumber,
            'track': ?trackNumber,
          }),
        );
        await _repo.linkFile(audioFileId, targetTrackId);

        final probedMedia = ProbedMedia(
          container: tag?.codec ?? StoragePath.extension(audio.name),
          durationMs: tag?.durationMs,
          bitrateKbps: tag?.bitrateKbps,
          streams: [
            ProbedStream(
              index: 0,
              kind: 'audio',
              codec: tag?.codec ?? StoragePath.extension(audio.name),
              channels: tag?.channels,
              sampleRate: tag?.sampleRate,
              bitDepth: tag?.bitsPerSample,
            ),
          ],
        );
        await _repo.saveProbe(audioFileId, probedMedia);
        seenIds.add(audioFileId);

        // 5. Music extra metadata (trackArtist, isrc, embedded cover, inline lyrics)
        await _repo.upsertMusicExtra(
          itemId: targetTrackId,
          trackArtist: trackArtist,
          isrc: tag?.isrc,
          mbid: tag?.mbid,
          embeddedCoverPath: item.embeddedCoverUri,
          lyricsJson: tag?.lyrics != null && tag!.lyrics!.isNotEmpty
              ? jsonEncode({'source': 'embedded', 'text': tag.lyrics})
              : null,
          lyricsFetchedAt: tag?.lyrics != null && tag!.lyrics!.isNotEmpty ? now : null,
          extraJson: jsonEncode({
            if (tag?.sampleRate != null) 'sampleRate': tag!.sampleRate,
            if (tag?.bitsPerSample != null) 'bitsPerSample': tag!.bitsPerSample,
          }),
        );
        if (item.embeddedCoverUri != null || tag?.albumMbid != null) {
          await _repo.upsertMusicExtra(
            itemId: albumId,
            mbid: tag?.albumMbid,
            embeddedCoverPath: item.embeddedCoverUri,
          );
        }

        // 6. Sidecar .lrc / .ttml lyric file
        final sidecar = lyricByStem[_stemOf(audio.name).toLowerCase()];
        if (sidecar != null) {
          final lyricId = await _repo.upsertFile(
            mountId: mount.id,
            path: sidecar.path,
            role: LibraryFileRoles.lyric,
            scanId: scanId,
            remoteId: sidecar.id,
            size: sidecar.size,
            modifiedAt: sidecar.modifiedAt?.millisecondsSinceEpoch,
            ownerFileId: audioFileId,
          );
          seenIds.add(lyricId);
        }

        return targetTrackId;
      });

      if (trackId > 0) added++;
    }

    return (seenIds: seenIds, added: added, skipped: skipped);
  }

  static ProbeRangeReader _rangeReaderFor(StorageDriver driver, StorageEntry entry) {
    return (int start, int length) async {
      if (length <= 0) return Uint8List(0);
      int? end = start + length - 1;
      if (entry.size != null && entry.size! > 0) {
        if (start >= entry.size!) return Uint8List(0);
        if (end >= entry.size!) end = entry.size! - 1;
      }
      final builder = BytesBuilder(copy: false);
      await for (final chunk in driver.openRead(entry, start: start, end: end)) {
        builder.add(chunk);
        if (builder.length >= length) break;
      }
      final all = builder.takeBytes();
      return all.length > length ? Uint8List.sublistView(all, 0, length) : all;
    };
  }

  static String _stemOf(String name) {
    final dot = name.lastIndexOf('.');
    return dot <= 0 ? name : name.substring(0, dot);
  }

  static String? _firstNonEmpty(List<String?> values) {
    for (final v in values) {
      final t = v?.trim();
      if (t != null && t.isNotEmpty) return t;
    }
    return null;
  }
}
