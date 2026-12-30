import 'dart:convert';
import 'dart:io' show zlib;
import 'package:crypto/crypto.dart';
import '../library_cloud/member_sync_outbox.dart';
import 'package:uuid/uuid.dart';

import 'dart:math' as math;

import 'package:clock/clock.dart';
import 'package:collection/collection.dart';
import 'package:drift/drift.dart';

import '../database/app_database.dart';
import '../utils/chinese_pinyin.dart';
import '../utils/search_relevance.dart';
import 'media_probe.dart';
import 'library_watch_state_store.dart';
import 'deterministic_keys.dart';

part 'document_catalog.dart';
part 'season_episode_details.dart';
part 'music_library_repository.dart';

/// String ids persisted in the library tables.
abstract final class LibraryKinds {
  static const String movie = 'movie';
  static const String show = 'show';
  static const String season = 'season';
  static const String episode = 'episode';
  static const String artist = 'artist';
  static const String album = 'album';
  static const String track = 'track';
}

/// The shelves of the library, persisted as a title's `libraryType`.
///
/// A title starts as [pending] when the scanner creates it from a file name
/// and gets its shelf from what the scraper finds out about it. Pending
/// titles are on no shelf.
abstract final class LibraryTypes {
  static const String movie = 'movie';
  static const String show = 'show';
  static const String anime = 'anime';
  static const String variety = 'variety';
  static const String documentary = 'documentary';
  static const String music = 'music';
  static const String pending = 'pending';

  /// In the order the UI lists them.
  static const List<String> shelves = [movie, show, anime, variety, documentary];
}

abstract final class LibraryFileRoles {
  static const String video = 'video';
  static const String subtitle = 'subtitle';
  static const String artwork = 'artwork';
  static const String nfo = 'nfo';
  static const String audio = 'audio';
  static const String lyric = 'lyric';
}

abstract final class LibraryMatchStates {
  static const String pending = 'pending';
  static const String matched = 'matched';
  static const String unmatched = 'unmatched';
  static const String ignored = 'ignored';
}

abstract final class LibraryListKinds {
  static const String collection = 'collection';
  static const String playlist = 'playlist';
}

enum LibrarySort { title, year, releaseDate, rating, addedAt, lastPlayed }

/// What a library grid asks for: one shelf, optionally narrowed and ordered.
class LibraryQuery {
  const LibraryQuery({
    required this.libraryType,
    this.kind,
    this.sort = LibrarySort.title,
    this.descending = false,
    this.genreId,
    this.year,
    this.watched,
    this.favoritesOnly = false,
    this.search,
    this.offset = 0,
    this.limit = 60,
  });

  /// One of [LibraryTypes].
  final String libraryType;

  /// [LibraryKinds.movie] or [LibraryKinds.show]; null lists both together,
  /// as the shelves that mix series and films do.
  final String? kind;
  final LibrarySort sort;
  final bool descending;
  final int? genreId;
  final int? year;

  /// True keeps only watched titles, false only unwatched, null both.
  final bool? watched;
  final bool favoritesOnly;
  final String? search;
  final int offset;
  final int limit;
}

/// A title with the user's state for it. For shows and seasons the episode
/// counts say how much has been watched; for movies and episodes they are 0.
class LibraryItemView {
  const LibraryItemView({
    required this.item,
    this.state,
    this.episodeCount = 0,
    this.watchedEpisodeCount = 0,
    this.continueRecencyMs,
  });

  final LibraryItemRow item;
  final LibraryUserStateRow? state;
  final int episodeCount;
  final int watchedEpisodeCount;

  /// Effective recency timestamp (ms) used to rank Continue Watching rows,
  /// including Next Up episodes that have no playback state of their own.
  final int? continueRecencyMs;

  LibraryItemView withContinueRecency(int recencyMs) => LibraryItemView(
    item: item,
    state: state,
    episodeCount: episodeCount,
    watchedEpisodeCount: watchedEpisodeCount,
    continueRecencyMs: recencyMs,
  );

  bool get isContainer => item.kind == LibraryKinds.show || item.kind == LibraryKinds.season;

  bool get isWatched =>
      isContainer ? episodeCount > 0 && watchedEpisodeCount >= episodeCount : (state?.watched ?? false);

  bool get isFavorite => state?.favorite ?? false;

  bool get needsPublicEpisodeDetails =>
      item.kind == LibraryKinds.episode &&
      !item.locked &&
      item.metadataSource != 'nfo' &&
      (item.summary == null ||
          item.summary!.isEmpty ||
          item.metadataSource == null ||
          item.title == 'Episode ${item.episodeNumber}');
}

class LibraryPage {
  const LibraryPage({required this.items, required this.total});

  final List<LibraryItemView> items;
  final int total;
}

class LibraryCredit {
  const LibraryCredit({required this.person, required this.job, this.character});

  final LibraryPersonRow person;
  final String job;
  final String? character;
}

/// Reads and writes the local media library. The scanner and scrapers write
/// through it; the local backend answers the UI's queries from it.
class LibraryRepository {
  LibraryRepository(this._db);

  final AppDatabase _db;
  late final documents = LibraryDocumentCatalog(_db);
  late final _details = _SeasonEpisodeDetails(_db);

  AppDatabase get database => _db;

  /// Mount IDs hidden from browsing while offline. Empty by default.
  Set<String> Function() hiddenMountIds = () => const {};

  late final LibraryWatchStateStore _watchStates = LibraryWatchStateStore(_db);

  /// Automatic watched detection is disabled for the local library (`<= 0`);
  /// watched state is set only by explicit manual actions ([markWatched]).
  static const double watchedThreshold = 0.0;

  static int _now() => clock.now().millisecondsSinceEpoch;

  /// Ordering key for a title: lower-cased, without a leading English article.
  static String sortTitleFor(String title) {
    final lower = title.trim().toLowerCase();
    for (final article in const ['the ', 'a ', 'an ']) {
      if (lower.startsWith(article) && lower.length > article.length) return lower.substring(article.length);
    }
    return lower;
  }

  // ─── Episode-count expressions ─────────────────────────────────────────

  // Split by kind so movie/episode rows short-circuit to 0 and show/season
  // queries hit their dedicated index (`idx_library_items_show` / `parent`) without OR.
  static const String _showEpisodeCountSql =
      "(SELECT COUNT(*) FROM library_catalog_entries e WHERE e.show_id = library_catalog_entries.id AND e.kind = 'episode')";
  static const String _seasonEpisodeCountSql =
      "(SELECT COUNT(*) FROM library_catalog_entries e WHERE e.parent_id = library_catalog_entries.id AND e.kind = 'episode')";
  static const String _showWatchedEpisodeCountSql =
      "(SELECT COUNT(*) FROM library_catalog_entries e "
      "JOIN library_user_states us ON us.item_id = e.id AND us.watched = 1 "
      "WHERE e.show_id = library_catalog_entries.id AND e.kind = 'episode')";
  static const String _seasonWatchedEpisodeCountSql =
      "(SELECT COUNT(*) FROM library_catalog_entries e "
      "JOIN library_user_states us ON us.item_id = e.id AND us.watched = 1 "
      "WHERE e.parent_id = library_catalog_entries.id AND e.kind = 'episode')";

  static const CustomExpression<int> _episodeCount = CustomExpression<int>(
    "(CASE library_catalog_entries.kind "
    "WHEN 'show' THEN $_showEpisodeCountSql "
    "WHEN 'season' THEN $_seasonEpisodeCountSql "
    "ELSE 0 END)",
  );

  static const CustomExpression<int> _watchedEpisodeCount = CustomExpression<int>(
    "(CASE library_catalog_entries.kind "
    "WHEN 'show' THEN $_showWatchedEpisodeCountSql "
    "WHEN 'season' THEN $_seasonWatchedEpisodeCountSql "
    "ELSE 0 END)",
  );

  JoinedSelectStatement<HasResultSet, dynamic> _viewSelect() {
    final items = _db.libraryItems;
    final states = _db.libraryUserStates;
    return _db.select(items).join([leftOuterJoin(states, states.itemId.equalsExp(items.id))])
      ..addColumns([_episodeCount, _watchedEpisodeCount]);
  }

  LibraryItemView _toView(TypedResult row) {
    return LibraryItemView(
      item: row.readTable(_db.libraryItems),
      state: row.readTableOrNull(_db.libraryUserStates),
      episodeCount: row.read(_episodeCount) ?? 0,
      watchedEpisodeCount: row.read(_watchedEpisodeCount) ?? 0,
    );
  }

  JoinedSelectStatement<HasResultSet, dynamic> _leafViewSelect() {
    final items = _db.libraryItems;
    final states = _db.libraryUserStates;
    return _db.select(items).join([leftOuterJoin(states, states.itemId.equalsExp(items.id))]);
  }

  LibraryItemView _toLeafView(TypedResult row) {
    return LibraryItemView(
      item: row.readTable(_db.libraryItems),
      state: row.readTableOrNull(_db.libraryUserStates),
      episodeCount: 0,
      watchedEpisodeCount: 0,
    );
  }

  static String _likePattern(String text) {
    final escaped = text.replaceAll(r'\', r'\\').replaceAll('%', r'\%').replaceAll('_', r'\_');
    return '%$escaped%';
  }

  // ─── Titles ────────────────────────────────────────────────────────────

  Future<String?> _computeWorkKeyForCompanion(LibraryItemsCompanion item) async {
    if (item.workKey.present) {
      final raw = item.workKey.value;
      if (raw == null || raw.isEmpty) return null;
      return DeterministicKeys.canonicalizeWorkKey(raw);
    }
    final kind = item.kind.present ? item.kind.value : '';
    final libraryType = item.libraryType.present ? item.libraryType.value : LibraryTypes.pending;
    if (kind == LibraryKinds.movie || kind == LibraryKinds.show) {
      return DeterministicKeys.workKeyForMatchedItem(
        kind: kind,
        tmdbId: item.tmdbId.present ? item.tmdbId.value : null,
        bangumiId: item.bangumiId.present ? item.bangumiId.value : null,
        doubanId: item.doubanId.present ? item.doubanId.value : null,
        imdbId: item.imdbId.present ? item.imdbId.value : null,
        tvdbId: item.tvdbId.present ? item.tvdbId.value : null,
        metadataSource: item.metadataSource.present ? item.metadataSource.value : null,
        libraryType: libraryType,
        sortTitle: item.sortTitle.present ? item.sortTitle.value : '',
        year: item.year.present ? item.year.value : null,
      );
    }
    if (kind == LibraryKinds.season || kind == LibraryKinds.episode) {
      var showId = item.showId.present ? item.showId.value : null;
      if (showId == null && kind == LibraryKinds.season) {
        showId = item.parentId.present ? item.parentId.value : null;
      } else if (showId == null && item.parentId.present && item.parentId.value != null) {
        final parent = await (_db.select(
          _db.libraryItems,
        )..where((t) => t.id.equals(item.parentId.value!))).getSingleOrNull();
        showId = parent?.showId ?? parent?.id;
      }
      final resolvedShowId = showId;
      if (resolvedShowId == null) return null;
      final show = await (_db.select(_db.libraryItems)..where((t) => t.id.equals(resolvedShowId))).getSingleOrNull();
      final rootKey = show?.workKey;
      if (rootKey == null || rootKey.isEmpty) return null;
      final seasonNum = item.seasonNumber.present ? item.seasonNumber.value : null;
      if (seasonNum == null) return null;
      if (kind == LibraryKinds.season) return '$rootKey:s$seasonNum';
      final epNum = item.episodeNumber.present ? item.episodeNumber.value : null;
      if (epNum == null) return null;
      return '$rootKey:s$seasonNum:e$epNum';
    }
    return null;
  }

  Future<int> _refreshHierarchyWorkKeys(int itemId) async {
    final row = await (_db.select(_db.libraryItems)..where((t) => t.id.equals(itemId))).getSingleOrNull();
    if (row == null) return itemId;
    if (row.kind == LibraryKinds.artist || row.kind == LibraryKinds.album || row.kind == LibraryKinds.track) {
      return row.id;
    }

    if (row.kind == LibraryKinds.season || row.kind == LibraryKinds.episode) {
      final parentShowId = row.showId ?? row.parentId;
      if (parentShowId != null && parentShowId != row.id) {
        await _refreshHierarchyWorkKeys(parentShowId);
        return row.id;
      }
      return row.id;
    }

    final newRootKey = DeterministicKeys.workKeyForMatchedItem(
      kind: row.kind,
      tmdbId: row.tmdbId,
      bangumiId: row.bangumiId,
      doubanId: row.doubanId,
      imdbId: row.imdbId,
      tvdbId: row.tvdbId,
      metadataSource: row.metadataSource,
      libraryType: row.libraryType,
      sortTitle: row.sortTitle,
      year: row.year,
    );

    var targetId = row.id;
    if (newRootKey != null) {
      final conflict = await (_db.select(
        _db.libraryItems,
      )..where((t) => t.workKey.equals(newRootKey) & t.id.isNotValue(row.id))).getSingleOrNull();
      if (conflict != null) {
        if (row.kind == LibraryKinds.movie) {
          await (_db.update(
            _db.libraryFiles,
          )..where((t) => t.itemId.equals(row.id))).write(LibraryFilesCompanion(itemId: Value(conflict.id)));
        } else {
          await _mergeDuplicateShowInto(row.id, conflict.id);
        }
        await (_db.delete(_db.libraryItems)..where((t) => t.id.equals(row.id))).go();
        targetId = conflict.id;
      }
    }

    final targetRow = await (_db.select(_db.libraryItems)..where((t) => t.id.equals(targetId))).getSingleOrNull();
    if (targetRow == null) return targetId;
    if (targetRow.workKey != newRootKey) {
      await (_db.update(
        _db.libraryItems,
      )..where((t) => t.id.equals(targetId))).write(LibraryItemsCompanion(workKey: Value(newRootKey)));
    }

    if (targetRow.kind == LibraryKinds.movie) {
      await (_db.update(
        _db.libraryFiles,
      )..where((t) => t.itemId.equals(targetId) & t.role.equals(LibraryFileRoles.video))).write(
        LibraryFilesCompanion(
          workKey: Value(newRootKey),
          syncSeasonNumber: const Value(null),
          syncEpisodeNumber: const Value(null),
        ),
      );
      return targetId;
    }

    // Show: sync season keys, episode keys, and child video file bindings.
    final seasons =
        await (_db.select(_db.libraryItems)..where(
              (t) => (t.parentId.equals(targetId) | t.showId.equals(targetId)) & t.kind.equals(LibraryKinds.season),
            ))
            .get();
    for (final s in seasons) {
      final sKey = (newRootKey != null && s.seasonNumber != null) ? '$newRootKey:s${s.seasonNumber}' : null;
      if (sKey != null) {
        final dupSeason = await (_db.select(
          _db.libraryItems,
        )..where((t) => t.workKey.equals(sKey) & t.id.isNotValue(s.id))).getSingleOrNull();
        if (dupSeason != null) {
          await (_db.update(_db.libraryItems)..where((t) => t.parentId.equals(s.id))).write(
            LibraryItemsCompanion(parentId: Value(dupSeason.id), showId: Value(targetId)),
          );
          await (_db.delete(_db.libraryItems)..where((t) => t.id.equals(s.id))).go();
          continue;
        }
      }
      if (s.workKey != sKey) {
        await (_db.update(
          _db.libraryItems,
        )..where((t) => t.id.equals(s.id))).write(LibraryItemsCompanion(workKey: Value(sKey)));
      }
    }

    final episodes = await (_db.select(
      _db.libraryItems,
    )..where((t) => t.showId.equals(targetId) & t.kind.equals(LibraryKinds.episode))).get();
    for (final ep in episodes) {
      final epKey = (newRootKey != null && ep.seasonNumber != null && ep.episodeNumber != null)
          ? '$newRootKey:s${ep.seasonNumber}:e${ep.episodeNumber}'
          : null;
      var effectiveEpId = ep.id;
      if (epKey != null) {
        final dupEp = await (_db.select(
          _db.libraryItems,
        )..where((t) => t.workKey.equals(epKey) & t.id.isNotValue(ep.id))).getSingleOrNull();
        if (dupEp != null) {
          await (_db.update(
            _db.libraryFiles,
          )..where((t) => t.itemId.equals(ep.id))).write(LibraryFilesCompanion(itemId: Value(dupEp.id)));
          await (_db.delete(_db.libraryItems)..where((t) => t.id.equals(ep.id))).go();
          effectiveEpId = dupEp.id;
        }
      }
      if (effectiveEpId == ep.id && ep.workKey != epKey) {
        await (_db.update(
          _db.libraryItems,
        )..where((t) => t.id.equals(ep.id))).write(LibraryItemsCompanion(workKey: Value(epKey)));
      }
      await (_db.update(
        _db.libraryFiles,
      )..where((t) => t.itemId.equals(effectiveEpId) & t.role.equals(LibraryFileRoles.video))).write(
        LibraryFilesCompanion(
          workKey: Value(newRootKey),
          syncSeasonNumber: Value(newRootKey != null ? ep.seasonNumber : null),
          syncEpisodeNumber: Value(newRootKey != null ? ep.episodeNumber : null),
        ),
      );
    }

    return targetId;
  }

  Future<void> _mergeDuplicateShowInto(int fromShowId, int toShowId) async {
    final seasons = await (_db.select(
      _db.libraryItems,
    )..where((t) => t.parentId.equals(fromShowId) & t.kind.equals(LibraryKinds.season))).get();
    for (final s in seasons) {
      final targetSeason = s.seasonNumber == null ? null : await findChild(toShowId, seasonNumber: s.seasonNumber);
      if (targetSeason == null) {
        await (_db.update(_db.libraryItems)..where((t) => t.id.equals(s.id))).write(
          LibraryItemsCompanion(parentId: Value(toShowId), showId: Value(toShowId)),
        );
        await (_db.update(
          _db.libraryItems,
        )..where((t) => t.parentId.equals(s.id))).write(LibraryItemsCompanion(showId: Value(toShowId)));
      } else {
        final eps = await (_db.select(
          _db.libraryItems,
        )..where((t) => t.parentId.equals(s.id) & t.kind.equals(LibraryKinds.episode))).get();
        for (final ep in eps) {
          final targetEp = ep.episodeNumber == null
              ? null
              : await findChild(targetSeason.id, episodeNumber: ep.episodeNumber);
          if (targetEp == null) {
            await (_db.update(_db.libraryItems)..where((t) => t.id.equals(ep.id))).write(
              LibraryItemsCompanion(parentId: Value(targetSeason.id), showId: Value(toShowId)),
            );
          } else {
            await (_db.update(
              _db.libraryFiles,
            )..where((t) => t.itemId.equals(ep.id))).write(LibraryFilesCompanion(itemId: Value(targetEp.id)));
          }
        }
      }
    }
  }

  Future<void> _syncFileWorkBinding(int fileId, int? itemId) async {
    if (itemId == null) {
      await (_db.update(_db.libraryFiles)..where((t) => t.id.equals(fileId))).write(
        const LibraryFilesCompanion(
          workKey: Value(null),
          syncSeasonNumber: Value(null),
          syncEpisodeNumber: Value(null),
        ),
      );
      return;
    }
    final item = await (_db.select(_db.libraryItems)..where((t) => t.id.equals(itemId))).getSingleOrNull();
    if (item == null) return;
    if (item.kind == LibraryKinds.movie) {
      await (_db.update(_db.libraryFiles)..where((t) => t.id.equals(fileId))).write(
        LibraryFilesCompanion(
          workKey: Value(item.workKey),
          syncSeasonNumber: const Value(null),
          syncEpisodeNumber: const Value(null),
        ),
      );
      return;
    }
    if (item.kind == LibraryKinds.episode) {
      final showId = item.showId ?? item.parentId;
      final show = showId == null
          ? null
          : await (_db.select(_db.libraryItems)..where((t) => t.id.equals(showId))).getSingleOrNull();
      final rootKey = show?.workKey;
      await (_db.update(_db.libraryFiles)..where((t) => t.id.equals(fileId))).write(
        LibraryFilesCompanion(
          workKey: Value(rootKey),
          syncSeasonNumber: Value(rootKey != null ? item.seasonNumber : null),
          syncEpisodeNumber: Value(rootKey != null ? item.episodeNumber : null),
        ),
      );
      return;
    }
    if (item.kind == LibraryKinds.track) {
      final albumId = item.parentId;
      final album = albumId == null
          ? null
          : await (_db.select(_db.libraryItems)..where((t) => t.id.equals(albumId))).getSingleOrNull();
      await (_db.update(_db.libraryFiles)..where((t) => t.id.equals(fileId))).write(
        LibraryFilesCompanion(
          workKey: Value(album?.workKey ?? item.workKey),
          syncSeasonNumber: const Value(null),
          syncEpisodeNumber: const Value(null),
        ),
      );
    }
  }

  Future<int> insertItem(LibraryItemsCompanion item) => _db.transaction(() async {
    final workKey = await _computeWorkKeyForCompanion(item);
    if (workKey != null) {
      final existing = await findByWorkKey(workKey);
      if (existing != null) {
        await documents.anchor(existing.id);
        final changes = await _details.detach(existing, item.copyWith(workKey: Value(workKey)));
        await (_db.update(_db.libraryItems)..where((t) => t.id.equals(existing.id))).write(changes);
        await _watchStates.restoreItemAndChildren(existing.id);
        return existing.id;
      }
    }
    final companion = workKey == null ? item : item.copyWith(workKey: Value(workKey));
    final id = await _db.into(_db.libraryItems).insert(companion);
    await _watchStates.restoreItemAndChildren(id);
    return id;
  });

  Future<void> updateItem(int id, LibraryItemsCompanion changes, {bool preserveUpdatedAt = false}) async {
    await _db.transaction(() async {
      await documents.anchor(id);
      final previous = await (_db.select(_db.libraryItems)..where((t) => t.id.equals(id))).getSingleOrNull();
      final effective = (preserveUpdatedAt && changes.updatedAt.present)
          ? changes
          : changes.copyWith(updatedAt: Value(_now()));
      await (_db.update(_db.libraryItems)..where((t) => t.id.equals(id))).write(
        previous == null ? effective : await _details.detach(previous, effective),
      );
      if (previous != null &&
          (previous.kind == LibraryKinds.season || previous.kind == LibraryKinds.episode) &&
          !changes.kind.present &&
          !changes.parentId.present &&
          !changes.showId.present &&
          !changes.workKey.present &&
          !changes.seasonNumber.present &&
          !changes.episodeNumber.present &&
          !changes.tmdbId.present) {
        return;
      }
      final effectiveId = await _refreshHierarchyWorkKeys(id);
      final current = await (_db.select(_db.libraryItems)..where((t) => t.id.equals(effectiveId))).getSingleOrNull();
      if (previous != null && current != null) await _watchStates.addTmdbIdentity(previous, current);
      await _watchStates.restoreItemAndChildren(effectiveId);
    });
  }

  /// Rebinds the surviving index item after a scraper merge. The work key
  /// already owns the state; merging two index rows must not count plays twice.
  Future<void> mergeUserState(int fromId, int toId) async {
    if (fromId == toId) return;
    await _watchStates.restoreItemAndChildren(toId);
  }

  /// One provider response describes a whole season. The per-episode anchors
  /// keep their ids, search titles, watch history and file relationships.
  Future<int> updateSeasonEpisodes(int seasonId, Map<int, LibraryItemsCompanion> changes) async {
    if (changes.isEmpty) return 0;
    return _db.transaction(() async {
      // A restored document can have virtual leaves until its first hydration.
      for (final id in changes.keys.where((id) => id < 0)) {
        await documents.anchor(id);
      }
      final rows = <LibraryItemRow>[];
      for (final chunk in changes.keys.toList().slices(500)) {
        rows.addAll(await (_db.select(_db.libraryItems)..where((t) => t.id.isIn(chunk))).get());
      }
      final data = await _details.pages({seasonId, ...rows.map((r) => r.seasonDetailsId).whereType<int>()});
      final page = data[seasonId] ?? <String, dynamic>{};
      final writes = <int, LibraryItemsCompanion>{};
      var pageChanged = false;
      for (final row in rows) {
        if (row.kind != LibraryKinds.episode || row.parentId != seasonId || row.locked || row.metadataSource == 'nfo') {
          continue;
        }
        final update = changes[row.id]!;
        final value = _details._expand(row, data).copyWithCompanion(update);
        final stamp = update.updatedAt.present ? update.updatedAt : Value(_now());
        const providers = {'tmdb', 'bangumi', 'anilist', 'imdb', 'douban', 'tvdb'};
        if (value.workKey == null || value.workKey!.isEmpty || !providers.contains(value.metadataSource)) {
          writes[row.id] = (await _details.detach(row, update)).copyWith(updatedAt: stamp);
          continue;
        }
        final fields = [value.summary, value.posterSource, value.releaseDate, value.runtimeMs, value.rating];
        final hasDetails = fields.any((v) => v != null);
        if (hasDetails) {
          page['${row.id}'] = fields;
          pageChanged = true;
        } else if (page.remove('${row.id}') != null) {
          pageChanged = true;
        }
        writes[row.id] = update.copyWith(
          updatedAt: stamp,
          seasonDetailsId: Value(hasDetails ? seasonId : null),
          summary: const Value(null),
          posterSource: const Value(null),
          releaseDate: const Value(null),
          runtimeMs: const Value(null),
          rating: const Value(null),
        );
      }
      if (pageChanged) await _details.put(seasonId, page);
      await _db.batch((batch) {
        for (final entry in writes.entries) {
          batch.update(_db.libraryItems, entry.value, where: (t) => t.id.equals(entry.key));
        }
      });
      return writes.length;
    });
  }

  /// How many videos are filed under [itemId].
  Future<int> videoCount(int itemId) async {
    final files = _db.libraryFiles;
    final count = files.id.count();
    return (_db.selectOnly(files)
          ..addColumns([count])
          ..where(files.itemId.equals(itemId) & files.role.equals(LibraryFileRoles.video)))
        .map((row) => row.read(count) ?? 0)
        .getSingle();
  }

  Future<void> deleteItem(int id) async {
    await (_db.delete(_db.libraryItems)..where((t) => t.id.equals(id))).go();
  }

  /// Clears all scanned local library entries, files, metadata relations, and
  /// incremental scan cursors while preserving mounts, settings, lists, and
  /// cross-scan watch history (`work_watch_states`).
  Future<void> clearScannedCatalog() async {
    await _db.transaction(() async {
      await _db.customStatement('PRAGMA defer_foreign_keys = ON');
      for (final table in const [
        'library_list_items',
        'library_credits',
        'library_people',
        'library_item_genres',
        'library_genres',
        'library_work_bindings',
        'library_user_states',
        'library_files',
        'library_catalog_entries',
        'library_season_details',
        'library_scan_states',
      ]) {
        await _db.customStatement('DELETE FROM $table');
      }
      for (final table in const ['library_music_extras', 'music_scan_states']) {
        final exists = await _db
            .customSelect("SELECT 1 FROM main.sqlite_master WHERE type='table' AND name=?", variables: [Variable(table)])
            .getSingleOrNull();
        if (exists != null) {
          await _db.customStatement('DELETE FROM $table');
        }
      }
    });
  }

  Future<LibraryItemView?> getItem(int id) async {
    final document = await documents.view(id);
    if (document != null) return document;
    final row = await (_viewSelect()..where(_db.libraryItems.id.equals(id))).getSingleOrNull();
    return row == null ? null : (await _details.views([_toView(row)])).single;
  }

  Future<Map<int, LibraryItemRow>> getItemRowsByIds(Iterable<int> ids) async {
    final unique = ids.toSet().toList(growable: false);
    if (unique.isEmpty) return const {};
    final map = <int, LibraryItemRow>{};
    for (final batch in unique.slices(500)) {
      final rows = await (_db.select(_db.libraryItems)..where((t) => t.id.isIn(batch))).get();
      for (final row in await _details.expand(rows)) {
        map[row.id] = row;
      }
    }
    for (final id in unique.where((id) => id < 0 && !map.containsKey(id))) {
      final view = await documents.view(id);
      if (view != null) map[id] = view.item;
    }
    return map;
  }

  Future<LibraryItemRow?> findByWorkKey(String workKey) async {
    final canonical = DeterministicKeys.canonicalizeWorkKey(workKey);
    if (canonical.isEmpty) return Future.value(null);
    final local =
        await (_db.select(_db.libraryItems)
              ..where((t) => t.workKey.equals(canonical))
              ..limit(1))
            .getSingleOrNull();
    return local == null ? (await documents.byKey(canonical))?.item : (await _details.expand([local])).single;
  }

  /// Finds a title a scraper already created, so a second file for the same
  /// film becomes another version instead of a duplicate entry.
  Future<LibraryItemRow?> findByExternalId({
    required String kind,
    String? tmdbId,
    String? bangumiId,
    String? imdbId,
    String? doubanId,
  }) async {
    final items = _db.libraryItems;
    final Expression<bool> idMatch;
    if (tmdbId != null) {
      idMatch = items.tmdbId.equals(tmdbId);
    } else if (bangumiId != null) {
      idMatch = items.bangumiId.equals(bangumiId);
    } else if (doubanId != null) {
      idMatch = items.doubanId.equals(doubanId);
    } else if (imdbId != null) {
      idMatch = items.imdbId.equals(imdbId);
    } else {
      return null;
    }
    final query = _db.select(items)
      ..where((t) => t.kind.equals(kind) & idMatch)
      ..limit(1);
    final local = await query.getSingleOrNull();
    if (local != null) return (await _details.expand([local])).single;
    final provider = tmdbId != null
        ? 'tmdb'
        : bangumiId != null
        ? 'bangumi'
        : doubanId != null
        ? 'douban'
        : 'imdb';
    return (await documents.byKey('$provider:$kind:${tmdbId ?? bangumiId ?? doubanId ?? imdbId}'))?.item;
  }

  /// Finds a movie or show by the name a file gave it: its sort title or one
  /// of its aliases, on whichever shelf it ended up. A [year] only rules a
  /// candidate out when both sides have one and they differ beyond scraped
  /// one-year regional release drift.
  Future<LibraryItemRow?> findTitleByName({
    required String kind,
    required String name,
    int? year,
    bool pendingOnly = false,
  }) async {
    final items = _db.libraryItems;
    final key = sortTitleFor(name);
    final wanted = name.trim().toLowerCase();
    Expression<bool> filter =
        items.kind.equals(kind) &
        (items.sortTitle.equals(key) | items.aliases.like(_likePattern(name.trim()), escapeChar: r'\'));
    if (pendingOnly) {
      filter = filter & items.libraryType.equals(LibraryTypes.pending) & items.workKey.isNull();
    }
    if (year != null) {
      filter =
          filter &
          (items.year.isNull() |
              items.year.equals(year) |
              (items.metadataSource.isNotNull() & items.year.isBetweenValues(year - 1, year + 1)));
    }
    final candidates =
        await (_db.select(items)
              ..where((_) => filter)
              // An exact-year candidate beats a ±1 scraped drift, which beats no year.
              ..orderBy([
                if (year != null)
                  (_) => OrderingTerm.asc(
                    CustomExpression<int>(
                      'CASE WHEN library_catalog_entries.year = $year THEN 0 '
                      'WHEN library_catalog_entries.year IS NOT NULL THEN 1 ELSE 2 END',
                    ),
                  ),
                (t) => OrderingTerm(expression: t.year, mode: OrderingMode.desc, nulls: NullsOrder.last),
              ]))
            .get();
    for (final candidate in candidates) {
      if (candidate.sortTitle == key) return candidate;
      // LIKE finds the name anywhere in the alias list; it has to be a whole line.
      final aliases = (candidate.aliases ?? '').toLowerCase().split('\n').map((a) => a.trim());
      if (aliases.contains(wanted)) return candidate;
    }
    return null;
  }

  /// The season of [showId] numbered [seasonNumber], or the episode of a
  /// season numbered [episodeNumber].
  Future<LibraryItemRow?> findChild(
    int parentId, {
    int? seasonNumber,
    int? episodeNumber,
    bool withDetails = true,
  }) async {
    final query = _db.select(_db.libraryItems)
      ..where((t) {
        Expression<bool> filter = t.parentId.equals(parentId);
        if (episodeNumber != null) {
          filter = filter & t.kind.equals(LibraryKinds.episode) & t.episodeNumber.equals(episodeNumber);
        } else if (seasonNumber != null) {
          filter = filter & t.kind.equals(LibraryKinds.season) & t.seasonNumber.equals(seasonNumber);
        }
        return filter;
      })
      ..limit(1);
    final row = await query.getSingleOrNull();
    return row == null || !withDetails ? row : (await _details.expand([row])).single;
  }

  static String _leafVisibleSql(String alias, String quotedHidden) =>
      "(EXISTS (SELECT 1 FROM library_files f WHERE f.item_id = $alias.id AND f.role = 'video' "
      'AND f.mount_id NOT IN ($quotedHidden)) '
      "OR EXISTS (SELECT 1 FROM downloaded_media d WHERE d.server_id = 'local-library' "
      'AND d.rating_key = CAST($alias.id AS TEXT) AND d.video_file_path IS NOT NULL))';

  static String _leafAudioVisibleSql(String alias, String quotedHidden) =>
      "(EXISTS (SELECT 1 FROM library_files f WHERE f.item_id = $alias.id AND f.role = 'audio' "
      'AND f.mount_id NOT IN ($quotedHidden)))';

  Expression<bool> _visibilityFilter() {
    final hidden = hiddenMountIds();
    if (hidden.isEmpty) return const Constant(true);
    final quoted = hidden.map((id) => "'${id.replaceAll("'", "''")}'").join(', ');
    final selfLeaf = _leafVisibleSql('library_catalog_entries', quoted);
    final childLeaf = _leafVisibleSql('ep', quoted);
    final selfAudioLeaf = _leafAudioVisibleSql('library_catalog_entries', quoted);
    final childAudioLeaf = _leafAudioVisibleSql('tr', quoted);
    return CustomExpression<bool>(
      '(CASE '
      "WHEN library_catalog_entries.kind IN ('movie', 'episode') THEN $selfLeaf "
      "WHEN library_catalog_entries.kind = 'show' THEN EXISTS ("
      "SELECT 1 FROM library_catalog_entries ep WHERE ep.kind = 'episode' AND ep.show_id = library_catalog_entries.id AND $childLeaf"
      ') '
      "WHEN library_catalog_entries.kind = 'season' THEN EXISTS ("
      "SELECT 1 FROM library_catalog_entries ep WHERE ep.kind = 'episode' AND ep.parent_id = library_catalog_entries.id AND $childLeaf"
      ') '
      "WHEN library_catalog_entries.kind = 'track' THEN $selfAudioLeaf "
      "WHEN library_catalog_entries.kind = 'album' THEN EXISTS ("
      "SELECT 1 FROM library_catalog_entries tr WHERE tr.kind = 'track' AND tr.parent_id = library_catalog_entries.id AND $childAudioLeaf"
      ') '
      "WHEN library_catalog_entries.kind = 'artist' THEN EXISTS ("
      "SELECT 1 FROM library_catalog_entries tr WHERE tr.kind = 'track' AND tr.show_id = library_catalog_entries.id AND $childAudioLeaf"
      ') '
      'ELSE 1 END)',
    );
  }

  /// Library shelves that currently hold at least one visible movie or show.
  Future<Set<String>> nonEmptyLibraryTypes() async {
    return documents.shelves(hiddenMountIds());
  }

  /// One page of a library shelf, with the total for the same filters.
  Future<LibraryPage> queryTitles(LibraryQuery query) async {
    return documents.titles(query, hiddenMountIds());
  }

  /// Seasons of a show or episodes of a season, in broadcast order.
  Future<List<LibraryItemView>> children(int parentId) async {
    final result = await documents.children(parentId, episodesOnly: false, hidden: hiddenMountIds());
    if (result != null) return result;
    return scannedChildren(parentId);
  }

  Future<List<LibraryItemView>> scannedChildren(int parentId, {bool withDetails = true}) async {
    final items = _db.libraryItems;
    final rows =
        await (_viewSelect()
              ..where(items.parentId.equals(parentId) & _visibilityFilter())
              ..orderBy([
                OrderingTerm.asc(items.seasonNumber),
                OrderingTerm.asc(items.episodeNumber),
                OrderingTerm.asc(items.id),
              ]))
            .get();
    final views = rows.map(_toView);
    return withDetails ? _details.views(views) : views.toList();
  }

  /// Every episode of a show in watch order: numbered seasons first, then
  /// specials.
  Future<List<LibraryItemView>> episodesOfShow(int showId) async {
    final result = await documents.children(showId, episodesOnly: true, hidden: hiddenMountIds());
    if (result != null) return result;
    return scannedEpisodes(showId);
  }

  Future<List<LibraryItemView>> scannedEpisodes(int showId, {bool withDetails = true}) async {
    final items = _db.libraryItems;
    final rows =
        await (_leafViewSelect()
              ..where(items.showId.equals(showId) & items.kind.equals(LibraryKinds.episode) & _visibilityFilter())
              ..orderBy([
                OrderingTerm.asc(CustomExpression<int>('(COALESCE(library_catalog_entries.season_number, 0) = 0)')),
                OrderingTerm.asc(items.seasonNumber),
                OrderingTerm.asc(items.episodeNumber),
                OrderingTerm.asc(items.id),
              ]))
            .get();
    final views = rows.map(_toLeafView);
    return withDetails ? _details.views(views) : views.toList();
  }

  Future<Map<int, List<LibraryItemView>>> _episodesOfShows(List<int> showIds) async {
    final unique = showIds.toSet().toList(growable: false);
    if (unique.isEmpty) return const {};
    final items = _db.libraryItems;
    final visibility = _visibilityFilter();
    final byShow = <int, List<LibraryItemView>>{};
    for (final batch in unique.slices(500)) {
      final rows =
          await (_leafViewSelect()
                ..where(items.showId.isIn(batch) & items.kind.equals(LibraryKinds.episode) & visibility)
                ..orderBy([
                  OrderingTerm.asc(items.showId),
                  OrderingTerm.asc(CustomExpression<int>('(COALESCE(library_catalog_entries.season_number, 0) = 0)')),
                  OrderingTerm.asc(items.seasonNumber),
                  OrderingTerm.asc(items.episodeNumber),
                  OrderingTerm.asc(items.id),
                ]))
              .get();
      for (final row in rows) {
        final view = _toLeafView(row);
        final sid = view.item.showId;
        if (sid != null) {
          (byShow[sid] ??= <LibraryItemView>[]).add(view);
        }
      }
    }
    return byShow;
  }

  /// The episode to play next for a show:
  /// 1. The most recently played in-progress episode (`positionMs > 0 && !isWatched`).
  /// 2. The first unwatched episode after the most recently watched/played episode.
  /// 3. The first unwatched episode from the beginning of the show.
  Future<LibraryItemView?> nextUnwatchedEpisode(int showId) async {
    final episodes =
        await documents.children(showId, episodesOnly: true, hidden: hiddenMountIds(), withDetails: false) ??
        await scannedEpisodes(showId, withDetails: false);
    final selected = _nextUnwatched(episodes);
    return selected == null ? null : (await _details.views([selected])).single;
  }

  LibraryItemView? _nextUnwatched(List<LibraryItemView> episodes) {
    if (episodes.isEmpty) return null;

    // 1. Prefer an in-progress episode (most recently played wins).
    LibraryItemView? latestInProgress;
    for (final episode in episodes) {
      if (!episode.isWatched && (episode.state?.positionMs ?? 0) > 0) {
        if (latestInProgress == null || _isMoreRecentState(episode.state!, latestInProgress.state!)) {
          latestInProgress = episode;
        }
      }
    }
    if (latestInProgress != null) return latestInProgress;

    // 2. If any episode has been watched/played, anchor on the most recently
    // played watched episode (breaking ties by later position in watch order)
    // and return the first unwatched episode after it.
    int? anchorIndex;
    LibraryUserStateRow? anchorState;
    for (var i = 0; i < episodes.length; i++) {
      final ep = episodes[i];
      final st = ep.state;
      if (ep.isWatched || (st?.playCount ?? 0) > 0 || (st?.lastPlayedAt ?? 0) > 0) {
        if (anchorIndex == null || (st != null && (anchorState == null || _isMoreRecentState(st, anchorState)))) {
          anchorIndex = i;
          anchorState = st;
        }
      }
    }
    if (anchorIndex != null) {
      for (var i = anchorIndex + 1; i < episodes.length; i++) {
        if (!episodes[i].isWatched) return episodes[i];
      }
    }

    // 3. Fallback: first unwatched episode from the start, or null if all watched.
    for (final episode in episodes) {
      if (!episode.isWatched) return episode;
    }
    return null;
  }

  static bool _isMoreRecentState(LibraryUserStateRow candidate, LibraryUserStateRow current) {
    final candPlayed = candidate.lastPlayedAt ?? 0;
    final currPlayed = current.lastPlayedAt ?? 0;
    if (candPlayed != currPlayed) return candPlayed > currPlayed;
    return candidate.updatedAt >= current.updatedAt;
  }

  /// Titles still waiting for the scraper to place them are on no shelf.

  /// Movies and shows waiting to be placed on a shelf: not looked up yet, or
  /// looked up without a match.
  Future<List<LibraryItemView>> pendingTitles({int limit = 500}) async {
    final items = _db.libraryItems;
    final rows =
        await (_viewSelect()
              ..where(
                items.kind.isIn([LibraryKinds.movie, LibraryKinds.show]) &
                    items.libraryType.equals(LibraryTypes.pending) &
                    _visibilityFilter(),
              )
              ..orderBy([OrderingTerm.asc(items.sortTitle)])
              ..limit(limit))
            .get();
    return _details.views(rows.map(_toView));
  }

  /// Movies and shows off every shelf: [queued] not looked up yet, and
  /// [unmatched] looked up without a match.
  Future<({int queued, int unmatched})> pendingCounts() async {
    final items = _db.libraryItems;
    final count = items.id.count();
    Future<int> countWhere(Expression<bool> filter) =>
        (_db.selectOnly(items)
              ..addColumns([count])
              ..where(
                items.kind.isIn([LibraryKinds.movie, LibraryKinds.show]) &
                    items.libraryType.equals(LibraryTypes.pending) &
                    _visibilityFilter() &
                    filter,
              ))
            .map((row) => row.read(count) ?? 0)
            .getSingle();
    return (
      queued: await countWhere(items.scrapedAt.isNull()),
      unmatched: await countWhere(items.scrapedAt.isNotNull()),
    );
  }

  /// Moves a movie or show, with its seasons and episodes, to [libraryType].
  Future<void> setLibraryType(int itemId, String libraryType) async {
    await _db.transaction(() async {
      await documents.anchor(itemId);
      await (_db.update(_db.libraryItems)..where((t) => t.id.equals(itemId) | t.showId.equals(itemId))).write(
        LibraryItemsCompanion(libraryType: Value(libraryType)),
      );
      final effectiveId = await _refreshHierarchyWorkKeys(itemId);
      await _watchStates.restoreItemAndChildren(effectiveId);
    });
  }

  /// Movies and shows whose names contain [text], unmatched ones included:
  /// their file name is the only thing to find them by.
  Future<List<LibraryItemView>> search(String text, {int limit = 50}) async {
    if (text.trim().isEmpty) return const [];
    return (await documents.titles(
      LibraryQuery(libraryType: '', search: text, limit: limit),
      hiddenMountIds(),
      includePending: true,
    )).items;
  }

  static const String _fileSourceTimeExpr =
      'CASE WHEN f.modified_at > 0 THEN f.modified_at WHEN f.source_created_at > 0 THEN f.source_created_at END';

  Future<List<LibraryItemView>> recentlyAdded({String? libraryType, int limit = 20}) async {
    return (await documents.titles(
      LibraryQuery(libraryType: libraryType ?? '', sort: LibrarySort.addedAt, descending: true, limit: limit),
      hiddenMountIds(),
    )).items;
  }

  Future<void> _updateSourceAddedTimes(
    String touchedTitlesSql,
    List<Variable<Object>> variables, {
    bool recomputeFromFilesOnly = false,
  }) async {
    final valueExpr = recomputeFromFilesOnly
        ? 'source_times.source_time'
        : 'CASE WHEN source_times.source_time > 0 THEN source_times.source_time '
              'ELSE COALESCE(library_catalog_entries.source_added_at, 0) END';
    await _db.customUpdate(
      '''
      WITH touched_titles AS (
        $touchedTitlesSql
      ),
      source_times AS (
        SELECT tt.id, COALESCE(MAX($_fileSourceTimeExpr), 0) AS source_time
        FROM touched_titles tt
        JOIN library_catalog_entries leaf ON leaf.id = tt.id OR leaf.show_id = tt.id
        JOIN library_files f ON f.item_id = leaf.id AND f.role = 'video'
        GROUP BY tt.id
      )
      UPDATE library_catalog_entries
      SET source_added_at = $valueExpr
      FROM source_times
      WHERE library_catalog_entries.id = source_times.id
        AND library_catalog_entries.kind IN ('movie', 'show')
      ''',
      variables: variables,
      updates: {_db.libraryItems},
      updateKind: UpdateKind.update,
    );
  }

  /// Updates each movie or show's `source_added_at` to the latest file
  /// modification time (falling back to creation time) across all of its videos.
  Future<void> initializeSourceAddedTimes(String mountId, {int? scanId, bool recomputeFromFilesOnly = false}) async {
    await _updateSourceAddedTimes(
      '''
      SELECT DISTINCT COALESCE(leaf.show_id, leaf.id) AS id
      FROM library_files f
      JOIN library_catalog_entries leaf ON leaf.id = f.item_id
      WHERE f.mount_id = ? AND f.role = 'video'
        ${scanId == null ? '' : 'AND f.seen_in_scan = ?'}
      ''',
      [Variable.withString(mountId), if (scanId != null) Variable.withInt(scanId)],
      recomputeFromFilesOnly: recomputeFromFilesOnly,
    );
  }

  /// Recomputes `source_added_at` for titles owning any of [leafIds].
  Future<void> refreshSourceAddedTimesForLeaves(Iterable<int> leafIds, {bool recomputeFromFilesOnly = false}) async {
    final unique = leafIds.toSet().toList();
    if (unique.isEmpty) return;
    for (final batch in unique.slices(500)) {
      final placeholders = List.filled(batch.length, '?').join(', ');
      await _updateSourceAddedTimes(
        'SELECT DISTINCT COALESCE(show_id, id) AS id FROM library_catalog_entries WHERE id IN ($placeholders)',
        [for (final id in batch) Variable.withInt(id)],
        recomputeFromFilesOnly: recomputeFromFilesOnly,
      );
    }
  }

  /// Recomputes `source_added_at` directly for the movie or show rows in [itemIds].
  Future<void> refreshSourceAddedTimesForItems(Iterable<int> itemIds, {bool recomputeFromFilesOnly = false}) async {
    final unique = itemIds.toSet().toList();
    if (unique.isEmpty) return;
    for (final batch in unique.slices(500)) {
      final placeholders = List.filled(batch.length, '?').join(', ');
      await _updateSourceAddedTimes(
        "SELECT id FROM library_catalog_entries WHERE id IN ($placeholders) AND kind IN ('movie', 'show')",
        [for (final id in batch) Variable.withInt(id)],
        recomputeFromFilesOnly: recomputeFromFilesOnly,
      );
    }
  }

  /// Recomputes `source_added_at` across all local titles that currently have videos.
  Future<void> refreshAllLocalSourceAddedTimes({bool recomputeFromFilesOnly = false}) {
    return _updateSourceAddedTimes(
      '''
      SELECT DISTINCT COALESCE(leaf.show_id, leaf.id) AS id
      FROM library_files f
      JOIN library_catalog_entries leaf ON leaf.id = f.item_id
      WHERE f.role = 'video'
      ''',
      const [],
      recomputeFromFilesOnly: recomputeFromFilesOnly,
    );
  }

  static int _activityMs(LibraryUserStateRow state) => state.lastPlayedAt ?? state.updatedAt;

  static bool _isMoreRecentActivity(LibraryUserStateRow candidate, LibraryUserStateRow current) {
    final candActivity = _activityMs(candidate);
    final currActivity = _activityMs(current);
    if (candActivity != currActivity) return candActivity > currActivity;
    return candidate.updatedAt >= current.updatedAt;
  }

  /// Movies and episodes to surface in Continue Watching (resumable items plus
  /// Next Up episodes after a finished episode), deduplicated to at most one
  /// entry per show and ordered most recent first.
  Future<List<LibraryItemView>> continueWatching({int limit = 20, Set<String> excludedLibraryTypes = const {}}) async {
    if (limit <= 0) return const [];
    final items = _db.libraryItems;
    final states = _db.libraryUserStates;
    final effectiveRecency = coalesce([states.lastPlayedAt, states.updatedAt]);

    var movieFilter =
        items.kind.equals(LibraryKinds.movie) &
        states.positionMs.isBiggerThanValue(0) &
        states.watched.equals(false) &
        states.hiddenFromContinue.equals(false) &
        _visibilityFilter();
    if (excludedLibraryTypes.isNotEmpty) {
      movieFilter = movieFilter & items.libraryType.isNotIn(excludedLibraryTypes);
    }

    final movieRows =
        await (_leafViewSelect()
              ..where(movieFilter)
              ..orderBy([OrderingTerm.desc(effectiveRecency), OrderingTerm.desc(items.id)])
              ..limit(limit))
            .get();

    final candidates = <LibraryItemView>[
      for (final row in movieRows)
        () {
          final view = _toLeafView(row);
          return view.withContinueRecency(_activityMs(view.state!));
        }(),
    ];

    final excludedList = excludedLibraryTypes.toList(growable: false);
    final excludeClause = excludedList.isEmpty
        ? ''
        : ' AND e.library_type NOT IN (${List.filled(excludedList.length, '?').join(', ')})';
    final showRows = await _db
        .customSelect(
          'SELECT e.show_id AS show_id, '
          'MAX(COALESCE(us.last_played_at, us.updated_at)) AS max_recency_ms '
          'FROM library_catalog_entries e '
          'JOIN library_user_states us ON us.item_id = e.id '
          "WHERE e.kind = 'episode' "
          'AND e.show_id IS NOT NULL '
          'AND (us.position_ms > 0 OR us.watched = 1)'
          '$excludeClause '
          'GROUP BY e.show_id '
          'ORDER BY max_recency_ms DESC, e.show_id DESC',
          variables: [for (final t in excludedList) Variable.withString(t)],
        )
        .get();

    final showBatchSize = math.max(limit, 24);
    for (var offset = 0; offset < showRows.length; offset += showBatchSize) {
      if (candidates.length >= limit) {
        candidates.sort((a, b) => (b.continueRecencyMs ?? 0).compareTo(a.continueRecencyMs ?? 0));
        final cutoff = candidates[limit - 1].continueRecencyMs ?? 0;
        if (showRows[offset].read<int>('max_recency_ms') < cutoff) break;
      }
      final end = math.min(offset + showBatchSize, showRows.length);
      final batchShowIds = <int>[for (var i = offset; i < end; i++) showRows[i].read<int>('show_id')];
      final episodesByShow = await _episodesOfShows(batchShowIds);
      var hitCutoff = false;
      for (var i = offset; i < end; i++) {
        final showId = showRows[i].read<int>('show_id');
        final maxRecencyMs = showRows[i].read<int>('max_recency_ms');
        if (candidates.length >= limit) {
          candidates.sort((a, b) => (b.continueRecencyMs ?? 0).compareTo(a.continueRecencyMs ?? 0));
          final cutoff = candidates[limit - 1].continueRecencyMs ?? 0;
          if (maxRecencyMs < cutoff) {
            hitCutoff = true;
            break;
          }
        }
        final entry = _pickContinueWatchingEpisode(episodesByShow[showId] ?? const [], excludedLibraryTypes);
        if (entry != null) {
          candidates.add(entry);
        }
      }
      if (hitCutoff) break;
    }

    candidates.sort((a, b) {
      final byRecency = (b.continueRecencyMs ?? 0).compareTo(a.continueRecencyMs ?? 0);
      if (byRecency != 0) return byRecency;
      return b.item.id.compareTo(a.item.id);
    });
    return _details.views(candidates.length > limit ? candidates.sublist(0, limit) : candidates);
  }

  LibraryItemView? _pickContinueWatchingEpisode(List<LibraryItemView> episodes, Set<String> excludedLibraryTypes) {
    if (episodes.isEmpty) return null;
    if (excludedLibraryTypes.isNotEmpty && excludedLibraryTypes.contains(episodes.first.item.libraryType)) {
      return null;
    }

    LibraryItemView? latestInProgress;
    LibraryItemView? latestWatched;
    var latestWatchedIndex = -1;

    for (var i = 0; i < episodes.length; i++) {
      final ep = episodes[i];
      final st = ep.state;
      if (st == null) continue;
      if (!ep.isWatched && st.positionMs > 0) {
        if (latestInProgress == null || _isMoreRecentActivity(st, latestInProgress.state!)) {
          latestInProgress = ep;
        }
      }
      if (ep.isWatched) {
        if (latestWatched == null || _isMoreRecentActivity(st, latestWatched.state!)) {
          latestWatched = ep;
          latestWatchedIndex = i;
        }
      }
    }

    if (latestInProgress != null &&
        (latestWatched == null || _activityMs(latestInProgress.state!) >= _activityMs(latestWatched.state!))) {
      if (latestInProgress.state!.hiddenFromContinue) return null;
      return latestInProgress.withContinueRecency(_activityMs(latestInProgress.state!));
    }

    if (latestWatched != null) {
      final anchorTime = _activityMs(latestWatched.state!);
      final anchorIsRegular = (latestWatched.item.seasonNumber ?? 0) > 0;
      for (var j = latestWatchedIndex + 1; j < episodes.length; j++) {
        final candidate = episodes[j];
        if (anchorIsRegular && (candidate.item.seasonNumber ?? 0) <= 0) {
          continue;
        }
        if (!candidate.isWatched) {
          final candState = candidate.state;
          if (candState != null && candState.hiddenFromContinue && candState.updatedAt >= anchorTime) {
            return null;
          }
          return candidate.withContinueRecency(anchorTime);
        }
      }
    }

    return null;
  }

  /// Release years present on a shelf, newest first.
  Future<List<int>> years({required String libraryType, required String kind}) async {
    final items = _db.libraryItems;
    final query = _db.selectOnly(items, distinct: true)
      ..addColumns([items.year])
      ..where(items.libraryType.equals(libraryType) & items.kind.equals(kind) & items.year.isNotNull())
      ..orderBy([OrderingTerm.desc(items.year)]);
    return (await query.map((row) => row.read(items.year)).get()).whereType<int>().toList();
  }

  // ─── User state ────────────────────────────────────────────────────────

  Future<void> _writeState(int itemId, LibraryUserStatesCompanion changes) async {
    await _db.transaction(() async {
      await documents.anchor(itemId);
      if (!await _watchStates.prepareWrite(itemId)) return;
      final existing = await (_db.select(
        _db.libraryUserStates,
      )..where((t) => t.itemId.equals(itemId))).getSingleOrNull();
      final now = existing != null ? math.max(_now(), existing.updatedAt + 1) : _now();
      final updated = await (_db.update(
        _db.libraryUserStates,
      )..where((t) => t.itemId.equals(itemId))).write(changes.copyWith(updatedAt: Value(now)));
      if (updated == 0) {
        await _db.into(_db.libraryUserStates).insert(changes.copyWith(itemId: Value(itemId), updatedAt: Value(now)));
      }
      await _watchStates.saveProjectedState(itemId);
      await MemberSyncOutbox.stage(_db, itemId, changes.favorite.present);
    });
  }

  /// Records where playback of a movie or episode is without automatically
  /// flipping watched state (watched is marked manually via [markWatched]).
  Future<void> setProgress(int itemId, {required int positionMs, int? durationMs}) async {
    await _writeState(
      itemId,
      LibraryUserStatesCompanion(
        positionMs: Value(positionMs),
        durationMs: Value(durationMs),
        lastPlayedAt: Value(_now()),
        hiddenFromContinue: const Value(false),
      ),
    );
  }

  /// Marks a title watched or unwatched. A show or season applies to every
  /// episode under it.
  Future<void> markWatched(int itemId, {required bool watched}) async {
    final item = (await getItem(itemId))?.item;
    if (item == null) return;
    final targets = switch (item.kind) {
      LibraryKinds.show => (await episodesOfShow(itemId)).map((v) => v.item.id).toList(),
      LibraryKinds.season => (await children(itemId)).map((v) => v.item.id).toList(),
      _ => [itemId],
    };
    await _db.transaction(() async {
      final now = _now();
      for (final target in targets) {
        final existing = await (_db.select(
          _db.libraryUserStates,
        )..where((t) => t.itemId.equals(target))).getSingleOrNull();
        final becameWatched = watched && !(existing?.watched ?? false);
        await _writeState(
          target,
          LibraryUserStatesCompanion(
            watched: Value(watched),
            positionMs: const Value(0),
            playCount: Value(watched ? (existing?.playCount ?? 0) + (becameWatched ? 1 : 0) : 0),
            lastPlayedAt: watched ? Value(now) : Value(existing?.lastPlayedAt),
            hiddenFromContinue: watched ? const Value(false) : const Value.absent(),
          ),
        );
      }
    });
  }

  Future<void> setFavorite(int itemId, {required bool favorite}) {
    return _writeState(itemId, LibraryUserStatesCompanion(favorite: Value(favorite)));
  }

  /// Drops a title from Continue Watching while keeping its resume point.
  Future<void> hideFromContinueWatching(int itemId) {
    return _writeState(itemId, const LibraryUserStatesCompanion(hiddenFromContinue: Value(true)));
  }

  // ─── Genres ────────────────────────────────────────────────────────────

  /// Replaces the genres of [itemId] with [names], creating any that are new.
  Future<void> setGenres(int itemId, Iterable<String> names) async {
    final wanted = {
      for (final name in names)
        if (name.trim().isNotEmpty) name.trim(),
    };
    await _db.transaction(() async {
      await (_db.delete(_db.libraryItemGenres)..where((t) => t.itemId.equals(itemId))).go();
      for (final name in wanted) {
        await _db
            .into(_db.libraryGenres)
            .insert(LibraryGenresCompanion.insert(name: name), mode: InsertMode.insertOrIgnore);
        final genre = await (_db.select(_db.libraryGenres)..where((t) => t.name.equals(name))).getSingle();
        await _db
            .into(_db.libraryItemGenres)
            .insert(LibraryItemGenresCompanion.insert(itemId: itemId, genreId: genre.id));
      }
    });
  }

  Future<List<LibraryGenreRow>> genresOf(int itemId) {
    final genres = _db.libraryGenres;
    final links = _db.libraryItemGenres;
    final query = _db.select(genres).join([innerJoin(links, links.genreId.equalsExp(genres.id))])
      ..where(links.itemId.equals(itemId))
      ..orderBy([OrderingTerm.asc(genres.name)]);
    return query.map((row) => row.readTable(genres)).get();
  }

  /// Genres that at least one title on the shelf has.
  Future<List<LibraryGenreRow>> genresOnShelf({required String libraryType, required String kind}) {
    final genres = _db.libraryGenres;
    final links = _db.libraryItemGenres;
    final items = _db.libraryItems;
    // An EXISTS rather than a join: a join yields one row per tagged title.
    final onShelf = existsQuery(
      _db.selectOnly(links).join([innerJoin(items, items.id.equalsExp(links.itemId))])
        ..addColumns([links.itemId])
        ..where(links.genreId.equalsExp(genres.id) & items.libraryType.equals(libraryType) & items.kind.equals(kind)),
    );
    final query = _db.select(genres)
      ..where((_) => onShelf)
      ..orderBy([(t) => OrderingTerm.asc(t.name)]);
    return query.get();
  }

  // ─── Cast and crew ─────────────────────────────────────────────────────

  /// Replaces the credits of [itemId]. People are matched by TMDB id when
  /// they have one, otherwise by name.
  Future<void> setCredits(
    int itemId,
    List<({String name, String job, String? character, String? tmdbId, String? photoSource})> credits,
  ) async {
    await _db.transaction(() async {
      await (_db.delete(_db.libraryCredits)..where((t) => t.itemId.equals(itemId))).go();
      for (final (index, credit) in credits.indexed) {
        final people = _db.libraryPeople;
        final existing =
            await (_db.select(people)
                  ..where((t) => credit.tmdbId != null ? t.tmdbId.equals(credit.tmdbId!) : t.name.equals(credit.name))
                  ..limit(1))
                .getSingleOrNull();
        final personId =
            existing?.id ??
            await _db
                .into(people)
                .insert(
                  LibraryPeopleCompanion.insert(
                    name: credit.name,
                    tmdbId: Value(credit.tmdbId),
                    photoSource: Value(credit.photoSource),
                  ),
                );
        if (existing != null && existing.photoSource == null && credit.photoSource != null) {
          await (_db.update(
            people,
          )..where((t) => t.id.equals(personId))).write(LibraryPeopleCompanion(photoSource: Value(credit.photoSource)));
        }
        await _db
            .into(_db.libraryCredits)
            .insert(
              LibraryCreditsCompanion.insert(
                itemId: itemId,
                personId: personId,
                job: credit.job,
                character: Value(credit.character),
                sortOrder: Value(index),
              ),
              // The same person listed twice in one job keeps the first entry.
              mode: InsertMode.insertOrIgnore,
            );
      }
    });
  }

  Future<List<LibraryCredit>> creditsOf(int itemId) {
    final credits = _db.libraryCredits;
    final people = _db.libraryPeople;
    final query = _db.select(credits).join([innerJoin(people, people.id.equalsExp(credits.personId))])
      ..where(credits.itemId.equals(itemId))
      ..orderBy([OrderingTerm.asc(credits.sortOrder)]);
    return query.map((row) {
      final credit = row.readTable(credits);
      return LibraryCredit(person: row.readTable(people), job: credit.job, character: credit.character);
    }).get();
  }

  Future<List<LibraryItemView>> titlesWithPerson(int personId) async {
    final items = _db.libraryItems;
    final rows =
        await (_viewSelect()
              ..where(
                _visibilityFilter() &
                    existsQuery(
                      _db.selectOnly(_db.libraryCredits)
                        ..addColumns([_db.libraryCredits.itemId])
                        ..where(
                          _db.libraryCredits.itemId.equalsExp(items.id) & _db.libraryCredits.personId.equals(personId),
                        ),
                    ),
              )
              ..orderBy([OrderingTerm.desc(items.year), OrderingTerm.asc(items.sortTitle)]))
            .get();
    return _details.views(rows.map(_toView));
  }

  // ─── Files ─────────────────────────────────────────────────────────────

  /// Records a file the scanner saw. A file already known at the same path
  /// keeps its id, its match and its probed media info; only what the scan
  /// can observe is refreshed. Returns the row id.
  Future<int> upsertFile({
    required String mountId,
    required String path,
    required String role,
    required int scanId,
    String? remoteId,
    int? size,
    int? modifiedAt,
    int? sourceCreatedAt,
    String? parsed,
    String? versionLabel,
    String? language,
    int? ownerFileId,
  }) async {
    final files = _db.libraryFiles;
    final fileKey = DeterministicKeys.generateFileId(sourceId: mountId, mountRelativePath: path);
    final existingByKey = await (_db.select(files)..where((t) => t.fileKey.equals(fileKey))).getSingleOrNull();
    final existing =
        existingByKey ??
        await (_db.select(files)..where((t) => t.mountId.equals(mountId) & t.path.equals(path))).getSingleOrNull();
    if (existing == null) {
      // Reuse a document's source handle only after identifying the physical
      // file. Quark ids survive moves and distinguish replacements at a path.
      final binding = role != LibraryFileRoles.video
          ? null
          : await _db
                .customSelect(
                  '''SELECT b.file_id,b.item_id,b.locked,i.season_number,i.episode_number,
          CASE WHEN i.kind='episode' THEN s.work_key ELSE i.work_key END AS work_key
          FROM library_source_bindings b
          JOIN library_catalog_entries i ON i.id=b.item_id
          LEFT JOIN library_catalog_entries p ON p.id=i.parent_id
          LEFT JOIN library_catalog_entries s ON s.id=COALESCE(i.show_id,p.show_id,p.parent_id)
          WHERE b.file_id IN (
            SELECT file_id FROM library_source_bindings WHERE mount_id=?1 AND path=?2
              AND (remote_id IS NULL OR ?3 IS NULL OR (SELECT kind FROM mounts WHERE id=?1)<>'quark')
            UNION ALL SELECT file_id FROM library_source_bindings WHERE mount_id=?1 AND remote_id=?3
              AND (SELECT kind FROM mounts WHERE id=?1)='quark')
          AND NOT EXISTS(SELECT 1 FROM library_files f WHERE f.id=b.file_id)
          ORDER BY (b.remote_id=?3) DESC,b.file_id DESC LIMIT 1''',
                  variables: [Variable(mountId), Variable(path), Variable<String>(remoteId)],
                )
                .getSingleOrNull();
      return _db
          .into(files)
          .insert(
            LibraryFilesCompanion.insert(
              id: binding == null ? const Value.absent() : Value(binding.read<int>('file_id')),
              itemId: Value(binding?.read<int>('item_id')),
              matchLocked: Value(binding?.read<int>('locked') == 1),
              matchState: binding == null ? const Value.absent() : const Value(LibraryMatchStates.matched),
              workKey: Value(binding?.readNullable<String>('work_key')),
              syncSeasonNumber: Value(binding?.readNullable<int>('season_number')),
              syncEpisodeNumber: Value(binding?.readNullable<int>('episode_number')),
              fileKey: Value(fileKey),
              mountId: mountId,
              path: path,
              role: role,
              remoteId: Value(remoteId),
              size: Value(size),
              modifiedAt: Value(modifiedAt),
              sourceCreatedAt: Value(sourceCreatedAt),
              parsed: Value(parsed),
              versionLabel: Value(versionLabel),
              language: Value(language),
              ownerFileId: Value(ownerFileId),
              seenInScan: Value(scanId),
              addedAt: _now(),
            ),
          );
    }
    // A different size or timestamp means different content: what was probed
    // from the old bytes no longer applies.
    final replaced = existing.size != size || existing.modifiedAt != modifiedAt;
    await (_db.update(files)..where((t) => t.id.equals(existing.id))).write(
      LibraryFilesCompanion(
        fileKey: Value(fileKey),
        mountId: Value(mountId),
        path: Value(path),
        role: Value(role),
        remoteId: Value(remoteId),
        size: Value(size),
        modifiedAt: Value(modifiedAt),
        sourceCreatedAt: sourceCreatedAt == null && existing.remoteId == remoteId
            ? const Value.absent()
            : Value(sourceCreatedAt),
        parsed: Value(parsed),
        versionLabel: Value(versionLabel),
        language: Value(language),
        ownerFileId: Value(ownerFileId),
        seenInScan: Value(scanId),
        durationMs: replaced ? const Value(null) : const Value.absent(),
        container: replaced ? const Value(null) : const Value.absent(),
        videoCodec: replaced ? const Value(null) : const Value.absent(),
        width: replaced ? const Value(null) : const Value.absent(),
        height: replaced ? const Value(null) : const Value.absent(),
        hdrFormat: replaced ? const Value(null) : const Value.absent(),
        streams: replaced ? const Value(null) : const Value.absent(),
        probedAt: replaced ? const Value(null) : const Value.absent(),
      ),
    );
    return existing.id;
  }

  Future<LibraryFileRow?> getFile(int id) {
    return (_db.select(_db.libraryFiles)..where((t) => t.id.equals(id))).getSingleOrNull();
  }

  Future<LibraryFileRow?> findFileByKey(String fileKey) {
    return (_db.select(_db.libraryFiles)
          ..where((t) => t.fileKey.equals(fileKey))
          ..limit(1))
        .getSingleOrNull();
  }

  Future<void> updateFile(int id, LibraryFilesCompanion changes) async {
    var effective = changes;
    if ((changes.mountId.present || changes.path.present) && !changes.fileKey.present) {
      final current = await getFile(id);
      if (current != null) {
        final mountId = changes.mountId.present ? changes.mountId.value : current.mountId;
        final path = changes.path.present ? changes.path.value : current.path;
        effective = effective.copyWith(
          fileKey: Value(DeterministicKeys.generateFileId(sourceId: mountId, mountRelativePath: path)),
        );
      }
    }
    await (_db.update(_db.libraryFiles)..where((t) => t.id.equals(id))).write(effective);
    if (changes.itemId.present && !changes.workKey.present) {
      await _syncFileWorkBinding(id, changes.itemId.value);
    }
  }

  /// The playable versions of a movie or episode, largest first.
  Future<List<LibraryFileRow>> versionsOf(int itemId) async {
    final sources = await documents.versions(itemId);
    if (sources != null) return sources;
    return scannedVersions(itemId);
  }

  Future<List<LibraryFileRow>> scannedVersions(int itemId) async {
    final files = _db.libraryFiles;
    final query = _db.select(files)
      ..where((t) => t.itemId.equals(itemId) & t.role.isIn([LibraryFileRoles.video, LibraryFileRoles.audio]))
      ..orderBy([(t) => OrderingTerm(expression: t.size, mode: OrderingMode.desc, nulls: NullsOrder.last)]);
    return query.get();
  }

  Future<List<LibraryFileRow>> subtitlesOf(int videoFileId) {
    final files = _db.libraryFiles;
    final query = _db.select(files)
      ..where((t) => t.ownerFileId.equals(videoFileId) & t.role.equals(LibraryFileRoles.subtitle))
      ..orderBy([(t) => OrderingTerm.asc(t.path)]);
    return query.get();
  }

  /// Videos in [state], oldest first — the scraper's queue for `pending`, the
  /// Unmatched shelf for `unmatched`.
  Future<List<LibraryFileRow>> videosInState(String state, {String? mountId, int limit = 100, int offset = 0}) {
    final files = _db.libraryFiles;
    final query = _db.select(files)
      ..where((t) {
        final base = t.role.equals(LibraryFileRoles.video) & t.matchState.equals(state);
        return mountId == null ? base : base & t.mountId.equals(mountId);
      })
      ..orderBy([(t) => OrderingTerm.asc(t.path)])
      ..limit(limit, offset: offset);
    return query.get();
  }

  Future<int> countVideosInState(String state) async {
    final files = _db.libraryFiles;
    final count = files.id.count();
    final query = _db.selectOnly(files)
      ..addColumns([count])
      ..where(files.role.equals(LibraryFileRoles.video) & files.matchState.equals(state));
    return await query.map((row) => row.read(count) ?? 0).getSingle();
  }

  /// Attaches a video to a title. [locked] records that the user chose it,
  /// so later scans and scrapes keep the link.
  Future<void> assignFile(int fileId, int itemId, {bool locked = false}) async {
    await documents.anchor(itemId);
    await (_db.update(_db.libraryFiles)..where((t) => t.id.equals(fileId))).write(
      LibraryFilesCompanion(
        itemId: Value(itemId),
        matchState: const Value(LibraryMatchStates.matched),
        matchLocked: locked ? const Value(true) : const Value.absent(),
      ),
    );
    await _syncFileWorkBinding(fileId, itemId);
  }

  /// Records what probing [fileId]'s header found. A file the probe cannot
  /// read still gets its container and a timestamp, so it is not re-probed
  /// on every look; a rescan that sees the file change clears it all.
  Future<void> saveProbe(int fileId, ProbedMedia media) async {
    final video = media.firstVideo;
    await (_db.update(_db.libraryFiles)..where((t) => t.id.equals(fileId))).write(
      LibraryFilesCompanion(
        durationMs: Value(media.durationMs),
        container: Value(media.container),
        videoCodec: Value(video?.codec),
        width: Value(video?.width),
        height: Value(video?.height),
        hdrFormat: Value(video?.hdr),
        streams: Value(media.encodeStreams()),
        probedAt: Value(clock.now().millisecondsSinceEpoch),
      ),
    );
  }

  /// Points a video at a title without recording a match: the scanner files
  /// it under the name it parsed, and the scraper confirms or corrects that.
  Future<void> linkFile(int fileId, int? itemId) async {
    await (_db.update(
      _db.libraryFiles,
    )..where((t) => t.id.equals(fileId))).write(LibraryFilesCompanion(itemId: Value(itemId)));
    await _syncFileWorkBinding(fileId, itemId);
  }

  /// How many videos a mount holds, and how many of them no title claims.
  Future<({int videos, int unidentified})> mountSummary(String mountId) async {
    final files = _db.libraryFiles;
    final total = files.id.count();
    final loose = files.id.count(filter: files.itemId.isNull());
    final query = _db.selectOnly(files)
      ..addColumns([total, loose])
      ..where(files.mountId.equals(mountId) & files.role.equals(LibraryFileRoles.video));
    final row = await query.getSingle();
    return (videos: row.read(total) ?? 0, unidentified: row.read(loose) ?? 0);
  }

  Future<void> setFileMatchState(int fileId, String state) async {
    await (_db.update(
      _db.libraryFiles,
    )..where((t) => t.id.equals(fileId))).write(LibraryFilesCompanion(matchState: Value(state)));
  }

  /// Deletes movies and episodes that no video points at any more, then the
  /// seasons and shows left without children. A lock only keeps a re-scrape
  /// from overwriting the user's match; a locked title whose files are all
  /// gone has nothing left to play and goes too.
  Future<void> pruneEmptyTitles() async {
    await _db.customUpdate(
      "DELETE FROM library_catalog_entries WHERE kind IN ('movie', 'episode') AND NOT EXISTS "
      "(SELECT 1 FROM library_files f WHERE f.item_id = library_catalog_entries.id AND f.role = 'video') "
      "AND NOT EXISTS (SELECT 1 FROM library_source_bindings b WHERE b.item_id=library_catalog_entries.id)",
      updates: {_db.libraryItems},
      updateKind: UpdateKind.delete,
    );
    // Seasons first, so a show whose last season just went is caught too.
    for (final kind in const ['season', 'show']) {
      await _db.customUpdate(
        'DELETE FROM library_catalog_entries WHERE kind = ? AND NOT EXISTS '
        '(SELECT 1 FROM library_catalog_entries c WHERE c.parent_id = library_catalog_entries.id)',
        variables: [Variable.withString(kind)],
        updates: {_db.libraryItems},
        updateKind: UpdateKind.delete,
      );
    }
    await _db.customUpdate(
      'DELETE FROM library_people WHERE NOT EXISTS '
      '(SELECT 1 FROM library_credits c WHERE c.person_id = library_people.id)',
      updates: {_db.libraryPeople},
      updateKind: UpdateKind.delete,
    );
    await _db.customStatement(
      'DELETE FROM library_season_details WHERE id NOT IN (SELECT season_details_id '
      'FROM library_catalog_entries WHERE season_details_id IS NOT NULL)',
    );
  }

  // ─── Collections and playlists ─────────────────────────────────────────

  Future<int> createList({required String kind, required String title, String? summary, String? tmdbId}) =>
      _db.transaction(() async {
        final now = _now();
        final id = await _db
            .into(_db.libraryLists)
            .insert(
              LibraryListsCompanion.insert(
                kind: kind,
                title: title,
                summary: Value(summary),
                tmdbId: Value(tmdbId),
                createdAt: now,
                updatedAt: now,
              ),
            );
        if (tmdbId == null) {
          final cloud = const Uuid().v4();
          await _db.customStatement('INSERT INTO library_settings(key,value) VALUES(?,?),(?,?)', [
            'cloud-list-id:$id',
            cloud,
            'cloud-list-local:$cloud',
            '$id',
          ]);
          await MemberSyncOutbox.put(_db, 'list', cloud, {
            'client_id': cloud,
            'kind': kind,
            'title': title,
            'summary': ?summary,
            'shared': false,
          });
        }
        return id;
      });

  Future<List<LibraryListRow>> lists(String kind) {
    final query = _db.select(_db.libraryLists)
      ..where((t) => t.kind.equals(kind))
      ..orderBy([(t) => OrderingTerm.asc(t.title)]);
    return query.get();
  }

  Future<void> deleteList(int listId) => _db.transaction(() async {
    final cloud = await MemberSyncOutbox.listKey(_db, listId);
    if (cloud != null) {
      await _db.customStatement(
        "DELETE FROM member_sync_outbox WHERE scope=COALESCE((SELECT scope FROM member_sync_active),'guest') AND kind='entry' AND json_extract(body,'\$.list')=?",
        [cloud],
      );
      await MemberSyncOutbox.put(_db, 'list', cloud, {'client_id': cloud, 'remove': true});
      await _db.customStatement('DELETE FROM library_settings WHERE key IN (?,?)', [
        'cloud-list-id:$listId',
        'cloud-list-local:$cloud',
      ]);
    }
    await (_db.delete(_db.libraryLists)..where((t) => t.id.equals(listId))).go();
  });

  /// Appends [itemId] to the list; a title already in it stays where it is.
  Future<void> addToList(int listId, int itemId) => _db.transaction(() async {
    await documents.anchor(itemId);
    final links = _db.libraryListItems;
    final max = links.sortOrder.max();
    final last =
        await (_db.selectOnly(links)
              ..addColumns([max])
              ..where(links.listId.equals(listId)))
            .map((row) => row.read(max))
            .getSingle();
    await _db
        .into(links)
        .insert(
          LibraryListItemsCompanion.insert(listId: listId, itemId: itemId, sortOrder: Value((last ?? -1) + 1)),
          mode: InsertMode.insertOrIgnore,
        );
    await (_db.update(
      _db.libraryLists,
    )..where((t) => t.id.equals(listId))).write(LibraryListsCompanion(updatedAt: Value(_now())));
    await MemberSyncOutbox.stageEntry(_db, listId, itemId, remove: false);
  });

  Future<void> removeFromList(int listId, int itemId) => _db.transaction(() async {
    await (_db.delete(_db.libraryListItems)..where((t) => t.listId.equals(listId) & t.itemId.equals(itemId))).go();
    await (_db.update(
      _db.libraryLists,
    )..where((t) => t.id.equals(listId))).write(LibraryListsCompanion(updatedAt: Value(_now())));
    await MemberSyncOutbox.stageEntry(_db, listId, itemId, remove: true);
  });

  Future<List<LibraryItemView>> listItems(int listId) async {
    final items = _db.libraryItems;
    final links = _db.libraryListItems;
    final states = _db.libraryUserStates;
    final query =
        _db.select(items).join([
            innerJoin(links, links.itemId.equalsExp(items.id)),
            leftOuterJoin(states, states.itemId.equalsExp(items.id)),
          ])
          ..addColumns([_episodeCount, _watchedEpisodeCount])
          ..where(links.listId.equals(listId) & _visibilityFilter())
          ..orderBy([OrderingTerm.asc(links.sortOrder)]);
    return _details.views((await query.get()).map(_toView));
  }
}
