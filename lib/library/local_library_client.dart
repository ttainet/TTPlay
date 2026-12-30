import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' show Variable;
import '../database/app_database.dart';
import '../i18n/strings.g.dart';
import '../media/artist_discography.dart';
import '../media/download_resolution.dart';
import '../media/ids.dart';
import '../media/library_change_event.dart';
import '../media/library_filter_result.dart';
import '../media/library_genre.dart';
import '../media/library_query.dart';
import '../media/live_tv_support.dart';
import '../media/lyrics.dart';
import '../media/media_backend.dart';
import '../media/media_file_info.dart';
import '../media/media_filter.dart';
import '../media/media_hub.dart';
import '../media/media_item.dart';
import '../media/media_kind.dart';
import '../media/media_library.dart';
import '../media/media_part.dart';
import '../media/media_person.dart';
import '../media/media_playlist.dart';
import '../media/media_role.dart';
import '../media/media_server_client.dart';
import '../media/media_sort.dart';
import '../media/media_source_info.dart';
import '../media/media_version.dart';
import '../media/playback_report_metadata.dart';
import '../media/server_capabilities.dart';
import '../media/stream_quality.dart';
import '../mpv/mpv.dart';
import '../services/api_cache.dart';
import '../services/jellyfin_api_cache.dart';
import '../services/playback_initialization_types.dart';
import '../services/scrub_preview_source.dart';
import '../storage/mount_manager.dart';
import '../storage/drivers/quark_storage_driver.dart';
import '../storage/storage_driver.dart';
import '../storage/storage_mount.dart';
import '../storage/storage_path.dart';
import '../storage/stream_variant.dart';
import '../utils/app_logger.dart';
import '../utils/external_ids.dart';
import '../utils/global_key_utils.dart';
import '../utils/media_server_http_client.dart' show AbortController;
import 'deterministic_keys.dart';
import 'library_repository.dart' as lib;
import 'library_scanner.dart';
import 'library_scrape_runner.dart';
import 'media_probe.dart';
import 'music_cover_cache.dart';
import 'music_scraper.dart';
import 'scrapers/bangumi_provider.dart';
import 'scrapers/server_metadata_provider.dart';
import 'scrapers/server_music_metadata_provider.dart';
import 'scrapers/tmdb_image_url.dart';
import 'scrapers/tmdb_provider.dart';

/// Populates localized shelf and sort titles on [local] from `t.storage`.
void configureLocalLibraryClientLabels(LocalLibraryClient local) {
  local
    ..serverName = t.storage.localLibraryName
    ..shelfTitles = {
      'movie': t.storage.content.movie,
      'show': t.storage.content.show,
      'anime': t.storage.content.anime,
      'variety': t.storage.content.variety,
      'documentary': t.storage.content.documentary,
      'pending': t.storage.unmatchedTitles,
    }
    ..sortTitles = {
      'title': t.storage.sortTitle,
      'year': t.storage.sortYear,
      'releaseDate': t.storage.sortReleaseDate,
      'rating': t.storage.sortRating,
      'addedAt': t.storage.sortAddedAt,
      'lastPlayed': t.storage.sortLastPlayed,
    }
    ..recentlyAddedAllTitle = t.discover.recentlyAdded
    ..recentlyAddedTitle = t.storage.recentlyAdded(shelf: '{shelf}')
    ..continueWatchingTitle = t.storage.continueWatching
    ..offlineStatusLabel = t.storage.statusOffline;
}

/// The local media library, presented to the app as a media server.
///
/// Every screen talks to a [MediaServerClient]; this one answers from the
/// library database and the mounts instead of from HTTP. Items take the
/// neutral MediaBrowser item shape, with library row ids as their ids.
class LocalLibraryClient implements MediaServerClient, StreamQualityClient {
  LocalLibraryClient({
    required lib.LibraryRepository repository,
    required MountManager mounts,
    this.scrapeRunner,
    this.musicScraper,
    this.onPostersRestored,
    this.seekDebounceDuration = const Duration(seconds: 3),
  }) : _repo = repository,
       _mountManager = mounts;

  final void Function()? onPostersRestored;
  static const String localServerId = 'local-library';

  /// Global key for the local library's unmatched (`pending`) shelf.
  static String get pendingLibraryGlobalKey => buildGlobalKey(ServerId(localServerId), lib.LibraryTypes.pending);

  /// Whether [library] is the local library's unmatched (`pending`) shelf.
  static bool isPendingLibrary(MediaLibrary library) =>
      library.serverId == localServerId && library.id == lib.LibraryTypes.pending;

  /// Shelf ids double as the `libraryType` stored on titles.
  static const List<String> shelves = lib.LibraryTypes.shelves;

  static const String _hubContinue = 'local.continuewatching';
  static const String _hubRecentAll = 'local.recent';
  static const String _hubRecentPrefix = 'local.recent.';
  static const String _collectionPrefix = 'list-';
  static const int _pageSize = 50;

  final lib.LibraryRepository _repo;
  final MountManager _mountManager;
  LibraryScrapeRunner? scrapeRunner;
  MusicScraper? musicScraper;
  final Duration seekDebounceDuration;
  String tmdbImageBase = TmdbProvider.defaultImageBase;
  String offlineStatusLabel = '离线';

  /// Active `media_library` server URL used to proxy all remote/TMDB artwork
  /// so the client never connects directly to TMDB. Defaults to the official
  /// public metadata server in offline mode and switches to the logged-in
  /// self-hosted server in online mode.
  String metadataServerUrl = ServerMetadataProvider.defaultOfficialMetadataUrl;
  String? metadataAccessToken;

  lib.LibraryRepository get repository => _repo;
  MountManager get mountManager => _mountManager;

  /// Optional upstream sync bridge attached when logged into a `media_library`
  /// v1 server so local watch progress & favorites automatically push by
  /// `work_key` (never sending local file paths).
  LocalCloudUserDataBridge? cloudUserDataBridge;
  Map<String, StorageMount> _mountsById = const {};
  bool _closed = false;

  /// Shelf titles are shown by the UI; the owner sets them from localized
  /// strings so this class stays free of presentation.
  Map<String, String> shelfTitles = const {
    'movie': 'Movies',
    'show': 'TV Shows',
    'anime': 'Anime',
    'variety': 'Variety',
    'documentary': 'Documentaries',
    'pending': 'Unmatched',
  };

  @override
  ServerId get serverId => ServerId(localServerId);

  @override
  String? serverName;

  @override
  MediaBackend get backend => MediaBackend.jellyfin;

  @override
  final Object authenticationSessionId = Object();

  @override
  ServerCapabilities get capabilities => const ServerCapabilities(
    videoTranscoding: false,
    userFavorites: true,
    continueWatchingRemoval: true,
    folderGrouping: false,
    richHubs: true,
  );

  @override
  bool get isOfflineMode => false;

  @override
  void setOfflineMode(bool offline) {}

  @override
  ApiCache get cache => JellyfinApiCache.instance;

  @override
  LibraryEventChannel? createLibraryEventChannel() => null;

  @override
  Map<String, String> get streamHeaders => const {};

  @override
  double get watchedThreshold => lib.LibraryRepository.watchedThreshold;

  /// Local library only marks watched manually, never automatically on stop.
  @override
  bool get marksWatchedOnPlaybackStopped => false;

  @override
  LiveTvSupport get liveTv => const _NoLiveTv();

  /// Populates the cached mount table synchronously when mounts were already loaded at startup.
  void seedMounts(Iterable<StorageMount> mounts) {
    _mountsById = {for (final mount in mounts) mount.id: mount};
  }

  /// Starts the stream proxy and loads the mounts. Call before first use and
  /// again whenever the set of mounts changes.
  Future<void> refreshMounts() async {
    await _mountManager.proxy.start();
    _mountsById = {for (final mount in await _mountManager.registry.list()) mount.id: mount};
  }

  @override
  void close() {
    _closed = true;
  }

  @override
  Future<HealthStatus> checkHealth() async => HealthStatus.online;

  @override
  Future<String?> getMachineIdentifier() async => localServerId;

  // ─── Mapping ───────────────────────────────────────────────────────────

  static int? _id(String? raw) => raw == null ? null : int.tryParse(raw);

  static MediaKind _kindOf(String kind) => switch (kind) {
    lib.LibraryKinds.movie => MediaKind.movie,
    lib.LibraryKinds.show => MediaKind.show,
    lib.LibraryKinds.season => MediaKind.season,
    lib.LibraryKinds.episode => MediaKind.episode,
    lib.LibraryKinds.artist => MediaKind.artist,
    lib.LibraryKinds.album => MediaKind.album,
    lib.LibraryKinds.track => MediaKind.track,
    _ => MediaKind.unknown,
  };

  static int? _seconds(int? milliseconds) => milliseconds == null ? null : milliseconds ~/ 1000;

  /// Maps rows to items, loading each distinct parent and show once so
  /// seasons and episodes carry their ancestors' titles and artwork.
  Future<List<MediaItem>> _toItems(List<lib.LibraryItemView> views, {bool withDetails = false}) async {
    final ancestorIds = <int>{};
    for (final view in views) {
      final parentId = view.item.parentId;
      if (parentId != null) ancestorIds.add(parentId);
      final showId = view.item.showId;
      if (showId != null) ancestorIds.add(showId);
    }
    final ancestors = ancestorIds.isEmpty ? const <int, LibraryItemRow>{} : await _repo.getItemRowsByIds(ancestorIds);
    final runner = scrapeRunner;
    if (runner != null) {
      unawaited(
        runner
            .hydrateRestoredPosters([...views.map((v) => v.item), ...ancestors.values])
            .then((changed) {
              if (changed && !_closed) onPostersRestored?.call();
            })
            .catchError((Object e) {
              appLogger.d('Restored poster lookup deferred: $e');
            }),
      );
    }
    final musicIds = [
      for (final view in views)
        if (view.item.libraryType == lib.LibraryTypes.music && view.item.id > 0) view.item.id,
    ];
    final musicExtras = musicIds.isEmpty ? const <int, lib.LibraryMusicExtra>{} : await _repo.getMusicExtrasByIds(musicIds);
    return [
      for (final view in views)
        await _toItem(view, ancestors, musicExtras: musicExtras, withDetails: withDetails),
    ];
  }

  static ({String title, int? year}) _presentRowTitle(LibraryItemRow row) {
    if (row.workKey != null && row.title == row.workKey) {
      final nfo = DeterministicKeys.parseNfoWorkKey(row.workKey);
      if (nfo != null) return (title: nfo.title, year: row.year ?? nfo.year);
      if (DeterministicKeys.isRawProviderWorkKey(row.workKey)) {
        return (title: '正在加载片名…', year: row.year);
      }
    }
    return (title: row.title, year: row.year);
  }

  static String? _artworkPathFor(LibraryItemRow? target, String? workKey, String type) {
    final stored = switch (type) {
      'backdrop' => target?.backdropSource,
      'logo' => target?.logoSource,
      _ => target?.posterSource,
    };
    if (stored != null && stored.startsWith('mount:')) return stored;
    final dynamicPath = DeterministicKeys.workArtworkPath(workKey, type);
    if (dynamicPath != null) return dynamicPath;
    return stored;
  }

  Future<MediaItem> _toItem(
    lib.LibraryItemView view,
    Map<int, LibraryItemRow> ancestors, {
    Map<int, lib.LibraryMusicExtra> musicExtras = const {},
    bool withDetails = false,
  }) async {
    final row = view.item;
    final state = view.state;
    final parent = row.parentId == null ? null : ancestors[row.parentId];
    final show = row.showId == null ? null : ancestors[row.showId];
    final isEpisode = row.kind == lib.LibraryKinds.episode;
    final isSeason = row.kind == lib.LibraryKinds.season;
    final isTrack = row.kind == lib.LibraryKinds.track;
    final isAlbum = row.kind == lib.LibraryKinds.album;
    final showKey = show?.workKey;
    final parentKey =
        parent?.workKey ??
        (isEpisode && showKey != null && row.seasonNumber != null ? '$showKey:s${row.seasonNumber}' : null);
    final rowKey =
        row.workKey ??
        (isEpisode && showKey != null && row.seasonNumber != null && row.episodeNumber != null
            ? '$showKey:s${row.seasonNumber}:e${row.episodeNumber}'
            : isSeason && showKey != null && row.seasonNumber != null
            ? '$showKey:s${row.seasonNumber}'
            : null);
    final presentedRow = _presentRowTitle(row);
    final presentedParent = parent == null ? null : _presentRowTitle(parent);
    final presentedShow = show == null ? null : _presentRowTitle(show);
    final musicExtra = musicExtras[row.id];
    final work = isEpisode ? show : (row.kind == lib.LibraryKinds.movie ? row : null);

    List<String>? genres;
    List<MediaRole>? roles;
    List<String>? directors;
    List<String>? writers;
    List<MediaVersion>? versions;
    if (withDetails) {
      // Episodes and seasons show their series' genres and cast.
      final detailId = show?.id ?? row.id;
      // Titles scraped before Bangumi's tags were cleaned still carry air
      // dates and formats ("2023", "TV") as genres.
      genres = [
        for (final genre in await _repo.genresOf(detailId))
          if (!BangumiProvider.isNoiseTag(genre.name)) genre.name,
      ];
      final credits = await _repo.creditsOf(detailId);
      roles = [
        for (final credit in credits.where((c) => c.job == 'actor'))
          MediaRole(
            id: '${credit.person.id}',
            tag: credit.person.name,
            role: credit.character,
            thumbPath: credit.person.photoSource,
          ),
      ];
      directors = [for (final c in credits.where((c) => c.job == 'director')) c.person.name];
      writers = [for (final c in credits.where((c) => c.job == 'writer')) c.person.name];
      if (row.kind == lib.LibraryKinds.movie || isEpisode || isTrack) {
        versions = [for (final file in await _orderedVersions(row.id)) _toVersion(file)];
      }
    }

    final trackArtistName = (isTrack && (musicExtra?.trackArtist?.trim().isNotEmpty ?? false))
        ? musicExtra!.trackArtist!.trim()
        : null;

    return MediaItem.jellyfin(
      id: '${row.id}',
      kind: _kindOf(row.kind),
      title: presentedRow.title,
      titleSort: presentedRow.title.toLowerCase(),
      originalTitle: row.originalTitle,
      summary: row.summary,
      tagline: row.tagline,
      studio: row.studio,
      year: presentedRow.year,
      originallyAvailableAt: row.releaseDate,
      contentRating: row.contentRating,
      parentId: parent == null ? null : '${parent.id}',
      parentTitle: presentedParent?.title,
      parentThumbPath: _artworkPathFor(parent, parentKey, 'poster'),
      parentIndex: (isEpisode || isTrack) ? row.seasonNumber : null,
      index: (isEpisode || isTrack) ? row.episodeNumber : (isSeason ? row.seasonNumber : null),
      grandparentId: (isEpisode || isTrack) && show != null ? '${show.id}' : null,
      grandparentTitle: isTrack
          ? (trackArtistName ?? presentedShow?.title ?? presentedParent?.title)
          : (isEpisode ? presentedShow?.title : (isAlbum ? presentedParent?.title : null)),
      grandparentThumbPath: (isEpisode || isTrack) ? _artworkPathFor(show, showKey, 'poster') : null,
      grandparentArtPath: (isEpisode || isTrack) ? _artworkPathFor(show, showKey, 'backdrop') : null,
      thumbPath: isEpisode
          ? _artworkPathFor(row, rowKey, 'still')
          : (_artworkPathFor(row, rowKey, 'poster') ??
                ((isSeason || isTrack) ? _artworkPathFor(parent, parentKey, 'poster') : null)),
      artPath: isEpisode
          ? (_artworkPathFor(show, showKey, 'backdrop') ?? _artworkPathFor(parent, parentKey, 'backdrop'))
          : (_artworkPathFor(row, rowKey, 'backdrop') ??
                _artworkPathFor(show, showKey, 'backdrop') ??
                _artworkPathFor(parent, parentKey, 'backdrop')),
      clearLogoPath: isEpisode
          ? _artworkPathFor(show, showKey, 'logo')
          : (_artworkPathFor(row, rowKey, 'logo') ?? _artworkPathFor(show, showKey, 'logo')),
      durationMs: row.runtimeMs ?? state?.durationMs,
      viewOffsetMs: (state?.positionMs ?? 0) > 0 ? state!.positionMs : null,
      viewCount: view.isContainer
          ? null
          : (state?.watched ?? false ? (state!.playCount == 0 ? 1 : state.playCount) : 0),
      lastViewedAt: _seconds(view.continueRecencyMs ?? state?.lastPlayedAt),
      leafCount: view.isContainer ? view.episodeCount : null,
      viewedLeafCount: view.isContainer ? view.watchedEpisodeCount : null,
      totalEpisodes: view.isContainer ? row.totalEpisodes : null,
      addedAt: row.sourceAddedAt != null
          ? (row.sourceAddedAt! > 0 ? _seconds(row.sourceAddedAt) : null)
          : _seconds(row.addedAt),
      updatedAt: _seconds(row.updatedAt),
      rating: row.rating,
      isFavorite: state?.favorite ?? false,
      genres: genres,
      directors: directors,
      writers: writers,
      roles: roles,
      mediaVersions: versions,
      libraryId: row.libraryType,
      libraryTitle: shelfTitles[row.libraryType],
      serverId: localServerId,
      serverName: serverName,
      raw: work == null
          ? null
          : {
              'libraryWork': {
                'title': (isEpisode ? presentedShow : presentedRow)?.title,
                'original_title': work.originalTitle,
                'aliases': work.aliases?.split('\n'),
                'year': (isEpisode ? presentedShow : presentedRow)?.year,
                if (isEpisode && parent?.kind == lib.LibraryKinds.season) 'season_year': parent?.year,
                'tmdb_id': work.tmdbId,
                'genres': genres,
              },
            },
    );
  }

  String? _unavailableOnDevice(LibraryFileRow file, StorageMount? mount) {
    if (mount?.kind == StorageKind.quark &&
        !QuarkMode.supported.contains(QuarkMode.parse(mount!.configString(MountKeys.quarkMode)))) {
      return '网页版已停用，请使用 PC 客户端重新扫码登录';
    }
    if (!file.mountId.startsWith('member:')) return null;
    if (mount?.kind == StorageKind.local &&
        file.path.startsWith('/device-file-') &&
        file.fileKey?.startsWith('member:') == true) {
      return '文件位于其他设备';
    }
    if (mount?.kind == StorageKind.quark && (mount?.secret(MountKeys.secretCookie) ?? '').isEmpty) return '需在本机授权网盘';
    return null;
  }

  MediaVersion _toVersion(LibraryFileRow file) {
    final extension = StoragePath.extension(file.path);
    final baseName = [?_mountsById[file.mountId]?.displayName, ?file.versionLabel].join(' · ');
    final status =
        _unavailableOnDevice(file, _mountsById[file.mountId]) ??
        (_mountManager.statusOf(file.mountId) == MountOnlineStatus.offline ? offlineStatusLabel : null);
    final displayName = status == null ? baseName : (baseName.isEmpty ? status : '$baseName ($status)');
    return MediaVersion(
      id: '${file.id}',
      width: file.width,
      height: file.height,
      videoCodec: file.videoCodec,
      container: file.container ?? (extension.isEmpty ? null : extension),
      // The mount leads, so copies of one film on different sources read
      // apart at a glance; the path below says exactly which file it is.
      name: displayName,
      description: file.path,
      parts: [
        MediaPart(
          id: '${file.id}',
          file: file.path,
          sizeBytes: file.size,
          container: file.container ?? (extension.isEmpty ? null : extension),
          durationMs: file.durationMs,
          accessible: _mountManager.isMountOnline(file.mountId),
          exists: true,
        ),
      ],
    );
  }

  Future<MediaItem?> _itemById(String id, {bool withDetails = false}) async {
    final itemId = _id(id);
    if (itemId == null) return null;
    final view = await _repo.getItem(itemId);
    return view == null ? null : (await _toItems([view], withDetails: withDetails)).single;
  }

  LibraryPage<MediaItem> _page(List<MediaItem> all, int? start, int? size) {
    final offset = start ?? 0;
    final end = size == null ? all.length : (offset + size).clamp(0, all.length);
    return LibraryPage(
      items: offset >= all.length ? const [] : all.sublist(offset, end),
      totalCount: all.length,
      offset: offset,
    );
  }

  // ─── Libraries ─────────────────────────────────────────────────────────

  @override
  Future<List<MediaLibrary>> fetchLibraries() async {
    final nonEmpty = await _repo.nonEmptyLibraryTypes();
    final libraries = <MediaLibrary>[];
    // Titles no source recognised (or not looked up yet) get a shelf of
    // their own, last, so they can be watched before they are matched.
    for (final shelf in [...shelves, lib.LibraryTypes.pending]) {
      if (!nonEmpty.contains(shelf)) continue;
      libraries.add(
        MediaLibrary(
          id: shelf,
          backend: backend,
          title: shelfTitles[shelf] ?? shelf,
          kind: shelf == 'movie' ? MediaKind.movie : MediaKind.show,
          serverId: localServerId,
          serverName: serverName,
        ),
      );
    }
    return libraries;
  }

  static const Map<String, lib.LibrarySort> _sorts = {
    'title': lib.LibrarySort.title,
    'year': lib.LibrarySort.year,
    'releaseDate': lib.LibrarySort.releaseDate,
    'rating': lib.LibrarySort.rating,
    'addedAt': lib.LibrarySort.addedAt,
    'lastPlayed': lib.LibrarySort.lastPlayed,
  };

  /// Sort titles shown by the UI; set by the owner from localized strings.
  Map<String, String> sortTitles = const {
    'title': 'Title',
    'year': 'Year',
    'releaseDate': 'Release date',
    'rating': 'Rating',
    'addedAt': 'Date added',
    'lastPlayed': 'Last played',
  };

  @override
  Future<List<MediaSort>> fetchSortOptions(String libraryId, {String? libraryType}) async => [
    for (final key in _sorts.keys)
      MediaSort(
        key: key,
        descKey: '$key:desc',
        title: sortTitles[key] ?? key,
        defaultDirection: key == 'title' ? 'asc' : 'desc',
      ),
  ];

  String? _shelfKind(String libraryId, MediaKind? requested) {
    // Anime, variety and documentaries mix series and films unless a kind
    // is asked for.
    if (requested == MediaKind.movie) return lib.LibraryKinds.movie;
    if (requested == MediaKind.show) return libraryId == 'show' ? lib.LibraryKinds.show : null;
    return switch (libraryId) {
      'movie' => lib.LibraryKinds.movie,
      'show' => lib.LibraryKinds.show,
      _ => null,
    };
  }

  @override
  Future<LibraryPage<MediaItem>> fetchLibraryPagedContent(
    String libraryId, {
    required LibraryQuery query,
    MediaKind? libraryKind,
    AbortController? abort,
  }) async {
    final sortField = query.sort?.field.split(':').first ?? 'title';
    final descending = query.sort == null
        ? false
        : query.sort!.direction == LibrarySortDirection.descending || query.sort!.field.endsWith(':desc');

    int? genreId;
    int? year;
    bool? watched;
    var favoritesOnly = false;
    for (final filter in query.filters) {
      final value = filter.values.firstOrNull;
      final negated = filter.op.isNegated;
      switch (filter.field) {
        case MediaFilterField.genre:
          genreId = int.tryParse(value ?? '');
        case MediaFilterField.year:
          year = int.tryParse(value ?? '');
        case MediaFilterField.unwatched:
          // "unwatched is true" keeps the unwatched; negating it flips that.
          watched = (value == '1' || value == 'true') == negated;
        case MediaFilterField.favorite:
          favoritesOnly = (value == '1' || value == 'true') && !negated;
      }
    }

    final search = [query.search, query.nameStartsWith].whereType<String>().where((s) => s.isNotEmpty).firstOrNull;
    final page = await _repo.queryTitles(
      lib.LibraryQuery(
        libraryType: libraryId,
        kind: _shelfKind(libraryId, query.kind ?? libraryKind),
        sort: _sorts[sortField] ?? lib.LibrarySort.title,
        descending: descending,
        genreId: genreId,
        year: year,
        watched: watched,
        favoritesOnly: favoritesOnly,
        search: search,
        offset: query.offset,
        limit: query.limit,
      ),
    );
    return LibraryPage(items: await _toItems(page.items), totalCount: page.total, offset: query.offset);
  }

  @override
  Future<LibraryFilterResult> fetchLibraryFiltersWithValues(String libraryId, {MediaKind? libraryKind}) async =>
      LibraryFilterResult.empty;

  @override
  Future<List<LibraryGenre>> fetchLibraryGenres(String libraryId, {required MediaKind libraryKind}) async {
    final kind = _shelfKind(libraryId, libraryKind) ?? lib.LibraryKinds.show;
    return [
      for (final genre in await _repo.genresOnShelf(libraryType: libraryId, kind: kind))
        LibraryGenre(title: genre.name, filterValue: '${genre.id}'),
    ];
  }

  /// Rescans and re-scrapes are driven from the mount screens, not per shelf.
  @override
  Future<void> refreshLibraryMetadata(String libraryId) async {}

  @override
  Future<void> scanLibrary(String libraryId) async {}

  // ─── Items ─────────────────────────────────────────────────────────────

  Future<({bool isCloudOnly, int rootId, String workKey})?> _resolveCloudDetailTarget(int numericId) async {
    final initial = (await _repo.getItem(numericId))?.item;
    if (initial == null) return null;
    final rootId = (initial.kind == lib.LibraryKinds.season || initial.kind == lib.LibraryKinds.episode)
        ? (initial.showId ?? initial.parentId ?? initial.id)
        : initial.id;
    final root = rootId == initial.id ? initial : (await _repo.getItem(rootId))?.item;
    if (root == null) return null;

    final rows = await _repo.database
        .customSelect(
          "SELECT DISTINCT mount_id FROM library_files WHERE role = 'video' AND item_id IN "
          '(SELECT id FROM library_catalog_entries WHERE id = ? OR show_id = ?)',
          variables: [Variable.withInt(root.id), Variable.withInt(root.id)],
        )
        .get();
    var hasCloud = false;
    var hasNonCloud = false;
    for (final row in rows) {
      final mountId = row.read<String>('mount_id');
      if (mountId.startsWith('cloud:')) {
        hasCloud = true;
      } else {
        hasNonCloud = true;
      }
    }
    return (isCloudOnly: hasCloud && !hasNonCloud, rootId: root.id, workKey: root.workKey ?? '');
  }

  Future<bool> _hydrateDetailOnOpen(int numericId) async {
    final target = await _repo.documents.contains(numericId) ? null : await _resolveCloudDetailTarget(numericId);
    if (target != null && target.isCloudOnly) {
      final bridge = cloudUserDataBridge;
      if (bridge == null || target.workKey.isEmpty) return false;
      try {
        return await bridge
            .hydrateCloudItemDetail(target.rootId, target.workKey)
            .timeout(const Duration(seconds: 4), onTimeout: () => false);
      } catch (e) {
        appLogger.d('Cloud detail hydration error in item($numericId): $e');
        return false;
      }
    }
    final runner = scrapeRunner;
    if (runner == null) return false;
    try {
      return await runner
          .hydrateItemDetailsIfNeeded(numericId)
          .timeout(const Duration(seconds: 4), onTimeout: () => false);
    } catch (e) {
      appLogger.d('Lazy hydration error in item($numericId): $e');
      return false;
    }
  }

  @override
  Future<MediaItem?> fetchItem(String id) async {
    final item = await _itemById(id, withDetails: true);
    if (item == null) return null;
    final numericId = _id(id);
    if (numericId != null && await _hydrateDetailOnOpen(numericId)) {
      return (await _itemById(id, withDetails: true)) ?? item;
    }
    return item;
  }

  @override
  Future<({MediaItem? item, MediaItem? onDeckEpisode})> fetchItemWithOnDeck(
    String id, {
    void Function(MediaItem item)? onItemReady,
  }) async {
    final item = await _itemById(id, withDetails: true);
    if (item == null) return (item: null, onDeckEpisode: null);
    var current = item;
    onItemReady?.call(current);
    final numericId = _id(id);
    if (numericId != null && await _hydrateDetailOnOpen(numericId)) {
      final refreshed = await _itemById(id, withDetails: true);
      if (refreshed != null) {
        current = refreshed;
        onItemReady?.call(current);
      }
    }
    MediaItem? onDeck;
    if (current.kind == MediaKind.show) {
      final next = await _repo.nextUnwatchedEpisode(int.parse(id));
      if (next != null) onDeck = (await _toItems([next])).single;
    }
    return (item: current, onDeckEpisode: onDeck);
  }

  @override
  Future<List<MediaItem>> fetchChildren(String parentId) async {
    final id = _id(parentId);
    if (id == null) return const [];
    final children = await _repo.children(id);
    if (scrapeRunner != null &&
        children.any((episode) => episode.needsPublicEpisodeDetails) &&
        await _hydrateDetailOnOpen(id)) {
      return _toItems(await _repo.children(id));
    }
    return _toItems(children);
  }

  @override
  Future<LibraryPage<MediaItem>> fetchChildrenPage(
    String parentId, {
    int? start,
    int? size,
    AbortController? abort,
  }) async => _page(await fetchChildren(parentId), start, size);

  @override
  Future<List<MediaItem>> fetchPlayableDescendants(String parentId) async {
    final id = _id(parentId);
    if (id == null) return const [];
    final parent = await _repo.getItem(id);
    if (parent == null) return const [];
    return switch (parent.item.kind) {
      lib.LibraryKinds.show => _toItems(await _repo.episodesOfShow(id)),
      lib.LibraryKinds.season => _toItems(await _repo.children(id)),
      lib.LibraryKinds.artist => _toItems(await _repo.tracksOfArtist(id)),
      lib.LibraryKinds.album => _toItems(await _repo.tracksOfAlbum(id)),
      lib.LibraryKinds.track => _toItems([parent]),
      _ => _toItems([parent]),
    };
  }

  @override
  Future<LibraryPage<MediaItem>> fetchPlayableDescendantsPage(
    String parentId, {
    int? start,
    int? size,
    AbortController? abort,
  }) async => _page(await fetchPlayableDescendants(parentId), start, size);

  @override
  Future<List<MediaItem>?> fetchClientSideEpisodeQueue(String seriesId) => fetchPlayableDescendants(seriesId);

  @override
  Future<List<MediaItem>> fetchLibraryFolders(
    String libraryId, {
    void Function(List<MediaItem> itemsSoFar)? onPage,
  }) async => const [];

  @override
  Future<List<MediaItem>> fetchFolderChildren(
    MediaItem folder, {
    String? libraryId,
    String? libraryTitle,
    void Function(List<MediaItem> itemsSoFar)? onPage,
  }) async => const [];

  @override
  Future<List<MediaItem>> fetchExtras(String id) async => const [];

  @override
  Future<List<MediaHub>> fetchRelatedHubs(String id, {int count = 10}) async => const [];

  @override
  Future<MediaItem> stampLibrary(MediaItem item) async => item;

  @override
  Future<bool> deleteMediaItem(MediaItem item) async => false;

  // ─── Search, hubs, home ────────────────────────────────────────────────

  @override
  Future<List<MediaItem>> searchItems(
    String query, {
    int limit = 100,
    AbortController? abort,
    Set<String> excludedLibraryIds = const {},
  }) async {
    final hits = await _repo.search(query, limit: limit);
    final musicHits = excludedLibraryIds.contains(lib.LibraryTypes.music)
        ? const <lib.LibraryItemView>[]
        : await _repo.searchMusic(query, limit: limit);
    return _toItems([
      ...hits.where((v) => !excludedLibraryIds.contains(v.item.libraryType)),
      ...musicHits,
    ]);
  }

  @override
  Future<List<MediaPerson>> searchPeople(
    String query, {
    int limit = defaultPeopleSearchLimit,
    AbortController? abort,
    Set<String> excludedLibraryIds = const {},
  }) async => const [];

  @override
  Future<List<MediaItem>> fetchContinueWatching({int? count = 20, Set<String> excludedLibraryIds = const {}}) async {
    final totalSw = Stopwatch()..start();
    final querySw = Stopwatch()..start();
    final rows = await _repo.continueWatching(limit: count ?? 50, excludedLibraryTypes: excludedLibraryIds);
    final queryMs = querySw.elapsedMilliseconds;
    final toItemsSw = Stopwatch()..start();
    final items = await _toItems(rows);
    final toItemsMs = toItemsSw.elapsedMilliseconds;
    final runner = scrapeRunner;
    if (runner != null && rows.isNotEmpty) {
      unawaited(
        runner
            .hydrateContinueWatchingDetails(rows)
            .then((changed) {
              if (changed && !_closed) onPostersRestored?.call();
            })
            .catchError((Object e) {
              appLogger.d('Continue watching hydration deferred: $e');
            }),
      );
    }
    appLogger.d(
      'LocalLibrary timing (onDeck): total=${totalSw.elapsedMilliseconds}ms '
      'query=${queryMs}ms toItems=${toItemsMs}ms rows=${rows.length}',
    );
    return items;
  }

  /// Hub titles shown by the UI; `{shelf}` is replaced by the shelf's title.
  String recentlyAddedAllTitle = 'Recently Added';
  String recentlyAddedTitle = 'Recently added in {shelf}';
  String continueWatchingTitle = 'Continue watching';

  Future<MediaHub?> _recentHub(String shelf, int limit) async {
    final rows = await _repo.recentlyAdded(libraryType: shelf, limit: limit);
    if (rows.isEmpty) return null;
    return MediaHub(
      id: '$_hubRecentPrefix$shelf',
      title: recentlyAddedTitle.replaceAll('{shelf}', shelfTitles[shelf] ?? shelf),
      type: shelf == 'movie' ? 'movie' : 'show',
      items: await _toItems(rows),
      size: rows.length,
      more: rows.length >= limit,
      libraryId: shelf,
      serverId: localServerId,
      serverName: serverName,
    );
  }

  @override
  Future<List<MediaHub>> fetchGlobalHubs({
    int limit = defaultHubPreviewLimit,
    bool includePlaybackHubs = true,
    HubFetchDiagnostics? diagnostics,
  }) async {
    final totalSw = Stopwatch()..start();
    final hubs = <MediaHub>[];
    var continueMs = 0;
    if (includePlaybackHubs) {
      final sw = Stopwatch()..start();
      final resume = await fetchContinueWatching(count: limit);
      continueMs = sw.elapsedMilliseconds;
      if (resume.isNotEmpty) {
        hubs.add(
          MediaHub(
            id: _hubContinue,
            title: continueWatchingTitle,
            type: 'mixed',
            items: resume,
            size: resume.length,
            serverId: localServerId,
            serverName: serverName,
          ),
        );
      }
    }
    final recentSw = Stopwatch()..start();
    final allRecentRows = await _repo.recentlyAdded(limit: limit);
    if (allRecentRows.isNotEmpty) {
      hubs.add(
        MediaHub(
          id: _hubRecentAll,
          title: recentlyAddedAllTitle,
          type: 'mixed',
          items: await _toItems(allRecentRows),
          size: allRecentRows.length,
          more: allRecentRows.length >= limit,
          serverId: localServerId,
          serverName: serverName,
        ),
      );
    }
    final allRecentMs = recentSw.elapsedMilliseconds;
    final shelfTimings = <String>[];
    for (final shelf in shelves) {
      final shelfSw = Stopwatch()..start();
      final hub = await _recentHub(shelf, limit);
      if (debugLoggingEnabled) {
        shelfTimings.add('$shelf:${shelfSw.elapsedMilliseconds}ms(${hub?.items.length ?? 0})');
      }
      if (hub != null) hubs.add(hub);
    }
    if (debugLoggingEnabled) {
      appLogger.d(
        'LocalLibrary timing (globalHubs): total=${totalSw.elapsedMilliseconds}ms '
        'continue=${continueMs}ms allRecent=${allRecentMs}ms(${allRecentRows.length}) '
        'shelves=[${shelfTimings.join(', ')}] hubs=${hubs.length}',
      );
    }
    return hubs;
  }

  @override
  Future<List<MediaHub>> fetchLibraryHubs(
    String libraryId, {
    required String libraryName,
    int limit = defaultHubPreviewLimit,
    bool includePlaybackHubs = true,
    MediaKind? libraryKind,
    HubFetchDiagnostics? diagnostics,
  }) async {
    final hub = await _recentHub(libraryId, limit);
    return [?hub];
  }

  @override
  Future<List<MediaItem>> fetchMoreHubItems(String hubId, {int? limit}) async {
    if (hubId == _hubContinue) return fetchContinueWatching(count: limit ?? 100);
    if (hubId == _hubRecentAll) {
      return _toItems(await _repo.recentlyAdded(limit: limit ?? 200));
    }
    if (hubId.startsWith(_hubRecentPrefix)) {
      final shelf = hubId.substring(_hubRecentPrefix.length);
      return _toItems(await _repo.recentlyAdded(libraryType: shelf, limit: limit ?? 200));
    }
    return const [];
  }

  @override
  Future<LibraryPage<MediaItem>> fetchMoreHubItemsPage(
    String hubId, {
    int? start,
    int? size,
    AbortController? abort,
  }) async => _page(await fetchMoreHubItems(hubId), start, size);

  // ─── People ────────────────────────────────────────────────────────────

  @override
  Future<LibraryPage<MediaItem>> fetchPersonMediaPage(
    String personId, {
    int? start,
    int? size,
    AbortController? abort,
  }) async {
    final id = _id(personId);
    if (id == null) return const LibraryPage(items: [], totalCount: 0);
    return _page(await _toItems(await _repo.titlesWithPerson(id)), start, size);
  }

  @override
  Future<MediaPersonDetails> fetchPersonDetails(String personId, {AbortController? abort}) async =>
      MediaPersonDetails.empty;

  // ─── Watch state ───────────────────────────────────────────────────────

  @override
  Future<void> markWatched(MediaItem item) async {
    final id = _id(item.id);
    if (id == null) return;
    await _repo.markWatched(id, watched: true);
    unawaited(_pushCloudWatchMutation(id, watched: true));
  }

  @override
  Future<void> markUnwatched(MediaItem item) async {
    final id = _id(item.id);
    if (id == null) return;
    await _repo.markWatched(id, watched: false);
    unawaited(_pushCloudWatchMutation(id, watched: false, positionMs: 0));
  }

  @override
  Future<void> removeFromContinueWatching(MediaItem item) async {
    final id = _id(item.id);
    if (id == null) return;
    await _repo.hideFromContinueWatching(id);
    unawaited(_pushCloudHideContinue(id));
  }

  @override
  Future<void> rate(MediaItem item, double rating) async {}

  @override
  Future<void> setFavorite(MediaItem item, bool isFavorite) async {
    final id = _id(item.id);
    if (id == null) return;
    await _repo.setFavorite(id, favorite: isFavorite);
    unawaited(_pushCloudFavorite(id, isFavorite));
  }

  @override
  Future<void> reportPlaybackStarted({
    required String itemId,
    required Duration position,
    Duration? duration,
    String? playSessionId,
    String? playMethod,
    String? liveStreamId,
    String? mediaSourceId,
    int? audioStreamIndex,
    int? subtitleStreamIndex,
  }) => _saveProgress(itemId, position, duration);

  @override
  Future<void> reportPlaybackProgress({
    required String itemId,
    required Duration position,
    required Duration duration,
    bool isPaused = false,
    String? playSessionId,
    String? playMethod,
    String? liveStreamId,
    String? mediaSourceId,
    int? audioStreamIndex,
    int? subtitleStreamIndex,
  }) => _saveProgress(itemId, position, duration);

  @override
  Future<void> reportPlaybackStopped({
    required String itemId,
    required Duration position,
    Duration? duration,
    String? playSessionId,
    String? liveStreamId,
    String? mediaSourceId,
    int? audioStreamIndex,
    int? subtitleStreamIndex,
    PlaybackReportMetadata report = const PlaybackReportMetadata.live(),
  }) => _saveProgress(itemId, position, duration, awaitCloudPush: true);

  Future<void> _saveProgress(
    String itemId,
    Duration position,
    Duration? duration, {
    bool awaitCloudPush = false,
  }) async {
    if (_closed) return;
    final id = _id(itemId);
    if (id == null) return;
    final positionMs = position.inMilliseconds;
    final durationMs = duration?.inMilliseconds;
    await _repo.setProgress(id, positionMs: positionMs, durationMs: durationMs);
    final pushFuture = _pushCloudWatchMutation(id, positionMs: positionMs, durationMs: durationMs);
    if (awaitCloudPush) {
      try {
        await pushFuture.timeout(const Duration(seconds: 4));
      } catch (e) {
        appLogger.d('CloudUserDataBridge stopped progress sync timed out/skipped: $e');
      }
    } else {
      unawaited(pushFuture);
    }
  }

  Future<({String workKey, int seasonNumber, int episodeNumber})?> _resolveCloudWorkCoords(int itemId) async {
    final row = (await _repo.getItem(itemId))?.item;
    if (row == null) return null;
    if (row.kind == lib.LibraryKinds.episode && row.showId != null) {
      final show = (await _repo.getItem(row.showId!))?.item;
      final rootKey = show?.workKey;
      if (rootKey == null || rootKey.isEmpty) return null;
      return (workKey: rootKey, seasonNumber: row.seasonNumber ?? 0, episodeNumber: row.episodeNumber ?? 0);
    }
    final wk = row.workKey;
    if (wk == null || wk.isEmpty) return null;
    return (workKey: wk, seasonNumber: 0, episodeNumber: 0);
  }

  Future<void> _pushCloudWatchMutation(int itemId, {int? positionMs, int? durationMs, bool? watched}) async {
    final bridge = cloudUserDataBridge;
    if (bridge == null) return;
    try {
      final coords = await _resolveCloudWorkCoords(itemId);
      if (coords == null) return;
      await bridge.pushProgress(
        workKey: coords.workKey,
        seasonNumber: coords.seasonNumber,
        episodeNumber: coords.episodeNumber,
        positionMs: positionMs ?? 0,
        durationMs: durationMs,
        watched: watched,
      );
    } catch (e) {
      appLogger.d('CloudUserDataBridge progress sync skipped: $e');
    }
  }

  Future<void> _pushCloudFavorite(int itemId, bool isFavorite) async {
    final bridge = cloudUserDataBridge;
    if (bridge == null) return;
    try {
      final coords = await _resolveCloudWorkCoords(itemId);
      if (coords == null) return;
      await bridge.pushFavorite(workKey: coords.workKey, isFavorite: isFavorite);
    } catch (e) {
      appLogger.d('CloudUserDataBridge favorite sync skipped: $e');
    }
  }

  Future<void> _pushCloudHideContinue(int itemId) async {
    final bridge = cloudUserDataBridge;
    if (bridge == null) return;
    try {
      final coords = await _resolveCloudWorkCoords(itemId);
      if (coords == null) return;
      await bridge.pushHideContinue(
        workKey: coords.workKey,
        seasonNumber: coords.seasonNumber,
        episodeNumber: coords.episodeNumber,
      );
    } catch (e) {
      appLogger.d('CloudUserDataBridge hide-continue sync skipped: $e');
    }
  }

  // ─── Collections and playlists ─────────────────────────────────────────

  MediaItem _collectionItem(LibraryListRow list, int count) => MediaItem.jellyfin(
    id: '$_collectionPrefix${list.id}',
    kind: MediaKind.collection,
    title: list.title,
    summary: list.summary,
    thumbPath: list.posterSource,
    childCount: count,
    leafCount: count,
    serverId: localServerId,
    serverName: serverName,
  );

  static int? _listId(String id) =>
      id.startsWith(_collectionPrefix) ? int.tryParse(id.substring(_collectionPrefix.length)) : int.tryParse(id);

  @override
  Future<LibraryPage<MediaItem>> fetchCollectionsPage(
    String libraryId, {
    int? start,
    int? size,
    AbortController? abort,
  }) async {
    final collections = <MediaItem>[];
    for (final list in await _repo.lists(lib.LibraryListKinds.collection)) {
      final members = await _repo.listItems(list.id);
      final onShelf = members.where((m) => m.item.libraryType == libraryId).length;
      // A one-film "series" is not a collection worth browsing.
      if (onShelf >= 2) collections.add(_collectionItem(list, onShelf));
    }
    return _page(collections, start, size);
  }

  @override
  Future<LibraryPage<MediaItem>> fetchCollectionPage(
    String collectionId, {
    int? start,
    int? size,
    AbortController? abort,
    String? libraryId,
    String? libraryTitle,
  }) async {
    final id = _listId(collectionId);
    if (id == null) return const LibraryPage(items: [], totalCount: 0);
    return _page(await _toItems(await _repo.listItems(id)), start, size);
  }

  @override
  Future<List<CollectionMembership>> fetchCollectionMemberships(Set<String> itemIds, {AbortController? abort}) async =>
      const [];

  Future<String?> _cloudListIdForLocal(int localListId) async {
    final db = _repo.database;
    final row = await (db.select(
      db.librarySettings,
    )..where((t) => t.key.equals('cloud-list-id:$localListId'))).getSingleOrNull();
    final id = row?.value.trim();
    return id == null || id.isEmpty ? null : id;
  }

  Future<void> _bindCloudListMapping(int localListId, String cloudListId) async {
    final db = _repo.database;
    await db.transaction(() async {
      await db
          .into(db.librarySettings)
          .insertOnConflictUpdate(
            LibrarySettingsCompanion.insert(key: 'cloud-list-id:$localListId', value: cloudListId),
          );
      await db
          .into(db.librarySettings)
          .insertOnConflictUpdate(
            LibrarySettingsCompanion.insert(key: 'cloud-list-local:$cloudListId', value: '$localListId'),
          );
    });
  }

  Future<void> _deleteCloudListMapping(int localListId, String? cloudListId) async {
    final db = _repo.database;
    await (db.delete(db.librarySettings)..where((t) => t.key.equals('cloud-list-id:$localListId'))).go();
    if (cloudListId != null && cloudListId.isNotEmpty) {
      await (db.delete(db.librarySettings)..where((t) => t.key.equals('cloud-list-local:$cloudListId'))).go();
    }
  }

  Future<void> _pushCloudCreateList(
    int localListId, {
    required String kind,
    required String title,
    String? summary,
    String? tmdbId,
    required bool shared,
  }) async {
    final bridge = cloudUserDataBridge;
    if (bridge?.usesDurableOutbox == true) {
      try {
        await bridge!.flushOutbox();
      } catch (e) {
        appLogger.d('Member list queued: $e');
      }
      return;
    }
    if (bridge == null) return;
    try {
      final cloudId = await bridge
          .createCloudList(kind: kind, title: title, summary: summary, tmdbId: tmdbId, shared: shared)
          .timeout(const Duration(seconds: 6));
      if (cloudId != null && cloudId.isNotEmpty) {
        await _bindCloudListMapping(localListId, cloudId);
      }
    } catch (e) {
      appLogger.d('CloudUserDataBridge createList skipped: $e');
    }
  }

  Future<void> _pushCloudAddListEntry(int localListId, int itemId) async {
    final bridge = cloudUserDataBridge;
    if (bridge?.usesDurableOutbox == true) {
      try {
        await bridge!.flushOutbox();
      } catch (e) {
        appLogger.d('Member list queued: $e');
      }
      return;
    }
    if (bridge == null) return;
    try {
      final cloudListId = await _cloudListIdForLocal(localListId);
      if (cloudListId == null) return;
      final coords = await _resolveCloudWorkCoords(itemId);
      if (coords == null) return;
      final isEpisode = coords.seasonNumber > 0 || coords.episodeNumber > 0;
      await bridge
          .addCloudListEntry(
            cloudListId: cloudListId,
            workKey: coords.workKey,
            seasonNumber: isEpisode ? coords.seasonNumber : null,
            episodeNumber: isEpisode ? coords.episodeNumber : null,
          )
          .timeout(const Duration(seconds: 6));
    } catch (e) {
      appLogger.d('CloudUserDataBridge addListEntry skipped: $e');
    }
  }

  Future<void> _pushCloudRemoveListEntry(int localListId, int itemId) async {
    final bridge = cloudUserDataBridge;
    if (bridge?.usesDurableOutbox == true) {
      try {
        await bridge!.flushOutbox();
      } catch (e) {
        appLogger.d('Member list queued: $e');
      }
      return;
    }
    if (bridge == null) return;
    try {
      final cloudListId = await _cloudListIdForLocal(localListId);
      if (cloudListId == null) return;
      final coords = await _resolveCloudWorkCoords(itemId);
      if (coords == null) return;
      final isEpisode = coords.seasonNumber > 0 || coords.episodeNumber > 0;
      final entryKey = isEpisode
          ? '${coords.workKey}:s${coords.seasonNumber}:e${coords.episodeNumber}'
          : coords.workKey;
      await bridge
          .removeCloudListEntry(cloudListId: cloudListId, entryKey: entryKey)
          .timeout(const Duration(seconds: 6));
    } catch (e) {
      appLogger.d('CloudUserDataBridge removeListEntry skipped: $e');
    }
  }

  Future<void> _pushCloudDeleteList(String? cloudListId) async {
    final bridge = cloudUserDataBridge;
    if (bridge?.usesDurableOutbox == true) {
      try {
        await bridge!.flushOutbox();
      } catch (e) {
        appLogger.d('Member list queued: $e');
      }
      return;
    }
    if (bridge == null || cloudListId == null || cloudListId.isEmpty) return;
    try {
      await bridge.deleteCloudList(cloudListId).timeout(const Duration(seconds: 6));
    } catch (e) {
      appLogger.d('CloudUserDataBridge deleteList skipped: $e');
    }
  }

  @override
  Future<String?> createCollection({
    required String libraryId,
    required String title,
    required List<MediaItem> items,
    MediaKind? itemKind,
  }) async {
    final id = await _repo.createList(kind: lib.LibraryListKinds.collection, title: title);
    await _pushCloudCreateList(id, kind: lib.LibraryListKinds.collection, title: title, shared: false);
    await addToCollection(collectionId: '$id', items: items);
    return '$_collectionPrefix$id';
  }

  Future<bool> _addToList(String listId, List<MediaItem> items) async {
    final id = _listId(listId);
    if (id == null) return false;
    for (final item in items) {
      final itemId = _id(item.id);
      if (itemId != null) {
        await _repo.addToList(id, itemId);
        unawaited(_pushCloudAddListEntry(id, itemId));
      }
    }
    return true;
  }

  Future<bool> _removeFromList(String listId, MediaItem item) async {
    final id = _listId(listId);
    final itemId = _id(item.id);
    if (id == null || itemId == null) return false;
    await _repo.removeFromList(id, itemId);
    unawaited(_pushCloudRemoveListEntry(id, itemId));
    return true;
  }

  @override
  Future<bool> addToCollection({required String collectionId, required List<MediaItem> items}) =>
      _addToList(collectionId, items);

  @override
  Future<bool> removeFromCollection({required String collectionId, required MediaItem item}) =>
      _removeFromList(collectionId, item);

  @override
  Future<bool> deleteCollection(MediaItem collection) async {
    final id = _listId(collection.id);
    if (id == null) return false;
    final cloudId = await _cloudListIdForLocal(id);
    await _repo.deleteList(id);
    await _deleteCloudListMapping(id, cloudId);
    unawaited(_pushCloudDeleteList(cloudId));
    return true;
  }

  MediaPlaylist _playlist(LibraryListRow list, int count) => MediaPlaylist(
    id: '${list.id}',
    backend: backend,
    title: list.title,
    playlistType: 'video',
    summary: list.summary,
    leafCount: count,
    addedAt: _seconds(list.createdAt),
    updatedAt: _seconds(list.updatedAt),
    thumbPath: list.posterSource,
    serverId: localServerId,
    serverName: serverName,
  );

  @override
  Future<LibraryPage<MediaPlaylist>> fetchPlaylistsPage({
    String playlistType = 'video',
    bool? smart,
    int? start,
    int? size,
    AbortController? abort,
  }) async {
    if (playlistType != 'video' || smart == true) return const LibraryPage(items: [], totalCount: 0);
    final playlists = [
      for (final list in await _repo.lists(lib.LibraryListKinds.playlist))
        _playlist(list, (await _repo.listItems(list.id)).length),
    ];
    final offset = start ?? 0;
    final end = size == null ? playlists.length : (offset + size).clamp(0, playlists.length);
    return LibraryPage(
      items: offset >= playlists.length ? const [] : playlists.sublist(offset, end),
      totalCount: playlists.length,
      offset: offset,
    );
  }

  @override
  Future<MediaPlaylist?> fetchPlaylistMetadata(String id) async {
    final listId = _listId(id);
    final list = (await _repo.lists(lib.LibraryListKinds.playlist)).where((l) => l.id == listId).firstOrNull;
    return list == null ? null : _playlist(list, (await _repo.listItems(list.id)).length);
  }

  @override
  Future<LibraryPage<MediaItem>> fetchPlaylistPage(String id, {int? start, int? size, AbortController? abort}) async {
    final listId = _listId(id);
    if (listId == null) return const LibraryPage(items: [], totalCount: 0);
    return _page(await _toItems(await _repo.listItems(listId)), start, size);
  }

  @override
  Future<MediaPlaylist?> createPlaylist({required String title, required List<MediaItem> items}) async {
    final id = await _repo.createList(kind: lib.LibraryListKinds.playlist, title: title);
    await _pushCloudCreateList(id, kind: lib.LibraryListKinds.playlist, title: title, shared: false);
    await _addToList('$id', items);
    return fetchPlaylistMetadata('$id');
  }

  @override
  Future<bool> addToPlaylist({required String playlistId, required List<MediaItem> items}) =>
      _addToList(playlistId, items);

  @override
  Future<bool> deletePlaylist(MediaPlaylist playlist) async {
    final id = _listId(playlist.id);
    if (id == null) return false;
    final cloudId = await _cloudListIdForLocal(id);
    await _repo.deleteList(id);
    await _deleteCloudListMapping(id, cloudId);
    unawaited(_pushCloudDeleteList(cloudId));
    return true;
  }

  /// Reordering is not stored yet; playlists keep insertion order.
  @override
  Future<bool> movePlaylistItem({
    required String playlistId,
    required MediaItem item,
    required int newIndex,
    required MediaItem? afterItem,
  }) async => false;

  @override
  Future<bool> removeFromPlaylist({required String playlistId, required MediaItem item}) =>
      _removeFromList(playlistId, item);

  // ─── Artwork ───────────────────────────────────────────────────────────

  static bool _isArtworkProxyUrl(String value) =>
      value.contains('/api/v1/metadata/artwork') || value.contains('/api/v1/public/metadata/artwork');

  String _rewriteMetadataArtworkUrl(
    String resolvedUrl, {
    required String serverBase,
    required String? token,
    int? width,
    bool cover = true,
  }) {
    final sizedUrl = TmdbImageUrl.rewriteProxyArtworkSize(resolvedUrl, width: width, cover: cover);
    final uri = Uri.tryParse(sizedUrl);
    if (uri == null) return sizedUrl;
    const privatePath = '/api/v1/metadata/artwork';
    const publicPath = ServerMetadataProvider.defaultArtworkProxyPath;
    if (uri.path != privatePath && uri.path != publicPath) return sizedUrl;
    final base = Uri.tryParse(serverBase);
    if (base == null || !base.hasAuthority) return sizedUrl;
    final params = Map<String, String>.from(uri.queryParameters)..remove('token');
    final authenticated = uri.path == privatePath && token != null && token.isNotEmpty;
    if (authenticated) params['token'] = token;
    return base.replace(path: authenticated ? privatePath : publicPath, queryParameters: params).toString();
  }

  /// Resolves an artwork source to something an image widget can load:
  /// - `mount:<mountId>:<path>` -> local StreamProxy URL
  /// - Server artwork paths (`/api/v1/...`) -> active `media_library` server
  /// - Relative TMDB paths (`/abc.jpg`) or remote image URLs -> proxied through
  ///   our `media_library` server artwork endpoint (never direct to TMDB).
  @override
  String thumbnailUrl(String? path, {int? width, int? height, bool cover = true}) {
    final trimmed = path?.trim();
    if (trimmed == null || trimmed.isEmpty) return '';
    if (MusicCoverCache.isLocalCover(trimmed)) {
      final filePath = MusicCoverCache.filePathOf(trimmed);
      return (filePath == null || filePath.isEmpty) ? '' : Uri.file(filePath).toString();
    }
    if (!trimmed.startsWith('mount:')) {
      final serverBase = metadataServerUrl.trim().replaceAll(RegExp(r'/+$'), '');
      final token = metadataAccessToken?.trim();
      final hasToken = token != null && token.isNotEmpty;

      // Already pointing at our server's artwork endpoint (relative or full).
      if (trimmed.startsWith('/api/v1/')) {
        final resolved = serverBase.isEmpty ? trimmed : '$serverBase$trimmed';
        return _rewriteMetadataArtworkUrl(resolved, serverBase: serverBase, token: token, width: width, cover: cover);
      }
      if (serverBase.isNotEmpty && trimmed.startsWith('$serverBase/api/v1/')) {
        return _rewriteMetadataArtworkUrl(trimmed, serverBase: serverBase, token: token, width: width, cover: cover);
      }

      // Proxy relative TMDB paths and remote artwork through our media_library server.
      if (trimmed.startsWith('/') || trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
        if (_isArtworkProxyUrl(trimmed)) {
          return _rewriteMetadataArtworkUrl(trimmed, serverBase: serverBase, token: token, width: width, cover: cover);
        }
        final sizedSource = width != null
            ? TmdbImageUrl.replaceSize(trimmed, TmdbImageUrl.sizeForWidth(width, path: trimmed, cover: cover))
            : trimmed;
        if (serverBase.isNotEmpty) {
          final proxyPath = hasToken ? '/api/v1/metadata/artwork' : ServerMetadataProvider.defaultArtworkProxyPath;
          final sizePart = TmdbImageUrl.isRelativePath(sizedSource)
              ? '&size=${Uri.encodeQueryComponent(TmdbImageUrl.sizeForWidth(width, path: sizedSource, cover: cover))}'
              : '';
          final tokenPart = hasToken ? '&token=${Uri.encodeQueryComponent(token)}' : '';
          return '$serverBase$proxyPath?src=${Uri.encodeQueryComponent(sizedSource)}$sizePart$tokenPart';
        }
        return sizedSource;
      }

      return trimmed;
    }
    final rest = trimmed.substring('mount:'.length);
    final separator = rest.indexOf(':');
    if (separator <= 0) return '';
    final mountId = rest.substring(0, separator);
    if (!_mountManager.isMountOnline(mountId)) return '';
    final mount = _mountsById[mountId];
    if (mount == null) return '';
    final url = _mountManager.proxy.urlForPath(
      mountId: mount.id,
      driver: _mountManager.driverFor(mount),
      path: rest.substring(separator + 1),
    );
    return url?.toString() ?? '';
  }

  @override
  String externalImageUrl(String url, {int? width, int? height, bool cover = true}) {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return '';
    if (_isArtworkProxyUrl(trimmed)) {
      final serverBase = metadataServerUrl.trim().replaceAll(RegExp(r'/+$'), '');
      final token = metadataAccessToken?.trim();
      return _rewriteMetadataArtworkUrl(trimmed, serverBase: serverBase, token: token, width: width, cover: cover);
    }
    if (width != null && TmdbImageUrl.toRelativePath(trimmed) != trimmed) {
      return TmdbImageUrl.replaceSize(trimmed, TmdbImageUrl.sizeForWidth(width, path: trimmed, cover: cover));
    }
    return url;
  }

  // ─── Playback ──────────────────────────────────────────────────────────

  Future<StorageMount> _mountOf(LibraryFileRow file) async {
    final mount = await _mountManager.registry.get(file.mountId) ?? _mountsById[file.mountId];
    if (mount == null) {
      throw const PlaybackException(
        'The mount this file is on was removed',
        reason: PlaybackFailureReason.localFileUnavailable,
      );
    }
    final reason = _unavailableOnDevice(file, mount);
    if (reason != null) throw PlaybackException(reason);
    return mount;
  }

  static StorageEntry _entryOf(LibraryFileRow file) => StorageEntry(
    path: file.path,
    name: StoragePath.name(file.path),
    isDirectory: false,
    size: file.size,
    id: file.remoteId,
  );

  Future<Uri> _streamUrl(LibraryFileRow file) async => _mountManager.streamUrl(await _mountOf(file), _entryOf(file));

  /// How long playback waits for the backend's rendition list. Playing the
  /// original goes ahead without the list rather than wait longer.
  static const Duration _variantsTimeout = Duration(seconds: 8);

  /// The renditions the backend serves for [file], best first; empty when it
  /// serves none or cannot be asked right now.
  Future<List<StreamVariant>> _streamVariants(StorageMount mount, LibraryFileRow file) async {
    try {
      return await _mountManager.streamVariants(mount, _entryOf(file)).timeout(_variantsTimeout);
    } on StorageException catch (e) {
      appLogger.w('No renditions for ${file.path}: ${e.message}');
    } on TimeoutException {
      appLogger.w('Timed out listing renditions for ${file.path}');
    }
    return const [];
  }

  /// Whether the selected file sits on a source that offers renditions
  /// of its own (a Quark mount). Local only: reads the library and the mount,
  /// never the network.
  @override
  Future<bool> offersStreamQualities(MediaItem item, {String? mediaSourceId}) async {
    final picked = _pickVersion(await _versions(item.id), 0, mediaSourceId);
    if (picked == null) return false;
    final mount = await _mountManager.registry.get(picked.file.mountId) ?? _mountsById[picked.file.mountId];
    return mount != null &&
        _unavailableOnDevice(picked.file, mount) == null &&
        _mountManager.variantOrder(mount).isNotEmpty;
  }

  /// The renditions the selected file can play in, best first, asked of
  /// its source. Empty when the source serves none or cannot be reached.
  @override
  Future<List<StreamQuality>> streamQualitiesOf(MediaItem item, {String? mediaSourceId}) async {
    final picked = _pickVersion(await _versions(item.id), 0, mediaSourceId);
    if (picked == null) return const [];
    try {
      final variants = await _streamVariants(await _mountOf(picked.file), picked.file);
      return [for (final v in variants) StreamQuality(id: v.id, width: v.width, height: v.height)];
    } on PlaybackException {
      return const [];
    }
  }

  Future<List<LibraryFileRow>> _versions(String itemId) async {
    final id = _id(itemId);
    return id == null ? const [] : _orderedVersions(id);
  }

  Future<List<LibraryFileRow>> _orderedVersions(int itemId) async {
    final files = await _repo.versionsOf(itemId);
    if (files.isEmpty) return files;
    if (_mountsById.isEmpty) {
      _mountsById = {for (final mount in await _mountManager.registry.list()) mount.id: mount};
    }
    if (files.length == 1) return files;
    final sorted = List<LibraryFileRow>.from(files)
      ..sort((a, b) {
        final priority = _mountPriority(a).compareTo(_mountPriority(b));
        if (priority != 0) return priority;
        return (b.size ?? 0).compareTo(a.size ?? 0);
      });
    return sorted;
  }

  int _mountPriority(LibraryFileRow file) {
    final mountId = file.mountId;
    if (_unavailableOnDevice(file, _mountsById[mountId]) != null) return 100;
    final status = _mountManager.statusOf(mountId);
    if (status == MountOnlineStatus.offline || status == MountOnlineStatus.authExpired) return 99;
    if (status == MountOnlineStatus.unknown || status == MountOnlineStatus.probing) return 40;
    final mount = _mountsById[mountId];
    if (mount == null) return 50;
    return switch (mount.kind) {
      StorageKind.local => 0,
      StorageKind.smb || StorageKind.webdav => status == MountOnlineStatus.onlineFallback ? 2 : 1,
      StorageKind.quark || StorageKind.oauthDrive => 3,
    };
  }

  ({LibraryFileRow file, int index})? _pickVersion(
    List<LibraryFileRow> files,
    int mediaIndex,
    String? sourceId, {
    bool requireSourceId = false,
  }) {
    if (files.isEmpty) return null;
    if (sourceId != null) {
      final byId = files.indexWhere((f) => '${f.id}' == sourceId);
      if (byId >= 0) return (file: files[byId], index: byId);
      if (requireSourceId) return null;
    }
    final index = mediaIndex >= 0 && mediaIndex < files.length ? mediaIndex : 0;
    return (file: files[index], index: index);
  }

  Future<List<LibraryFileRow>> _subtitlesOf(LibraryFileRow file) async =>
      await _repo.documents.subtitlesFor(file) ?? await _repo.subtitlesOf(file.id);

  Future<List<SubtitleTrack>> _externalSubtitles(LibraryFileRow video) async {
    final mount = await _mountOf(video);
    final tracks = <SubtitleTrack>[];
    for (final row in await _subtitlesOf(video)) {
      final entry = _entryOf(row);
      try {
        final url = await _mountManager.streamUrl(mount, entry);
        tracks.add(
          SubtitleTrack.uri(
            url.toString(),
            title: row.language ?? entry.name,
            language: row.language,
            codec: StoragePath.extension(entry.name),
          ),
        );
      } catch (error) {
        appLogger.d('Could not prepare a media library subtitle', error: error);
      }
    }
    return tracks;
  }

  static const Duration _subtitleRefreshTimeout = Duration(seconds: 8);

  /// Lists the parent directory of [itemId]'s active video version once on
  /// explicit user demand, matches co-located external subtitles, persists them
  /// into `library_files`, and returns how many new subtitle files were added.
  Future<int> refreshDirectorySubtitles(String itemId, {String? mediaSourceId}) async {
    final picked = _pickVersion(await _versions(itemId), 0, mediaSourceId);
    if (picked == null) return 0;
    final mount = await _mountOf(picked.file);
    final driver = _mountManager.driverFor(mount);
    final directory = StoragePath.parent(picked.file.path);
    final entries = await driver.list(directory).timeout(_subtitleRefreshTimeout);
    final existing = await _subtitlesOf(picked.file);
    final existingPaths = {for (final row in existing) row.path};
    var added = 0;
    for (final match in LibraryScanner.matchSubtitles(entries)) {
      if (match.owner.path != picked.file.path) continue;
      if (!existingPaths.contains(match.subtitle.path)) {
        added++;
      }
      if (picked.file.id < 0) continue;
      await _repo.upsertFile(
        mountId: mount.id,
        path: match.subtitle.path,
        role: lib.LibraryFileRoles.subtitle,
        scanId: picked.file.seenInScan,
        remoteId: match.subtitle.id,
        size: match.subtitle.size,
        modifiedAt: match.subtitle.modifiedAt?.millisecondsSinceEpoch,
        ownerFileId: picked.file.id,
        language: match.language,
      );
    }
    if (picked.file.id < 0) {
      await _repo.documents.setLocalDetail(picked.file, 'subtitles', [
        for (final m in LibraryScanner.matchSubtitles(entries))
          if (m.owner.path == picked.file.path)
            {'path': m.subtitle.path, 'remote': m.subtitle.id, 'size': m.subtitle.size, 'language': m.language},
      ]);
    }
    return added;
  }

  Future<bool> _ensureMountReachable(
    StorageMount mount, {
    required bool probeIfOffline,
    required bool probeUnknownQuark,
  }) async {
    final status = _mountManager.statusOf(mount.id);
    if (status == MountOnlineStatus.onlinePrimary || status == MountOnlineStatus.onlineFallback) {
      return true;
    }
    if (status == MountOnlineStatus.offline || status == MountOnlineStatus.authExpired) {
      if (!probeIfOffline) return false;
      final probed = await _mountManager.probeMount(mount);
      await _mountManager.applyProbeStatus(mount.id, probed, kind: mount.kind);
      return probed == MountOnlineStatus.onlinePrimary || probed == MountOnlineStatus.onlineFallback;
    }
    final shouldProbe =
        mount.kind != StorageKind.quark || probeUnknownQuark || mount.configString(MountKeys.fallbackUrl) != null;
    if (!shouldProbe) return true;
    final probed = await _mountManager.probeMount(mount);
    await _mountManager.applyProbeStatus(mount.id, probed, kind: mount.kind);
    return probed == MountOnlineStatus.onlinePrimary || probed == MountOnlineStatus.onlineFallback;
  }

  Future<PlaybackInitializationResult> _openCandidate(
    StorageMount mount,
    ({int index, LibraryFileRow file}) candidate,
    List<LibraryFileRow> files,
    PlaybackInitializationOptions options,
  ) async {
    final isAudio = candidate.file.role == lib.LibraryFileRoles.audio;
    final variants = isAudio ? const <StreamVariant>[] : await _streamVariants(mount, candidate.file);
    final variant = isAudio ? null : StreamVariant.pick(variants, options.streamQuality, _mountManager.variantOrder(mount));
    final url =
        (variant == null
                ? await _mountManager.streamUrl(mount, _entryOf(candidate.file))
                : await _mountManager.variantUrl(mount, _entryOf(candidate.file), variant))
            .toString();
    final subtitles = isAudio ? const <SubtitleTrack>[] : await _externalSubtitles(candidate.file);

    return PlaybackInitializationResult(
      availableVersions: [for (final file in files) _toVersion(file)],
      videoUrl: url,
      // Audio and embedded subtitle tracks are read from the file by the player.
      mediaInfo: MediaSourceInfo(
        videoUrl: url,
        audioTracks: const [],
        subtitleTracks: const [],
        chapters: const [],
        mediaSourceId: '${candidate.file.id}',
        mediaIndex: candidate.index,
      ),
      subtitleSidecars: [
        for (final track in subtitles) PlaybackSubtitleSidecar(sourceStreamId: null, track: track, preload: true),
      ],
      playMethod: variant == null ? 'DirectPlay' : 'DirectStream',
      selectedMediaIndex: candidate.index,
      selectedMediaSourceId: '${candidate.file.id}',
      streamQualities: [for (final v in variants) StreamQuality(id: v.id, width: v.width, height: v.height)],
      streamQuality: variant?.id ?? StreamQuality.original,
    );
  }

  @override
  Future<PlaybackInitializationResult> getPlaybackInitialization(PlaybackInitializationOptions options) async {
    final files = await _versions(options.metadata.id);
    final sourceId = options.selectedMediaSourceId;
    final picked = _pickVersion(files, options.selectedMediaIndex, sourceId, requireSourceId: true);
    if (picked == null) {
      if (sourceId != null) {
        throw const PlaybackException(
          'The selected file was removed',
          reason: PlaybackFailureReason.localFileUnavailable,
        );
      }
      throw const PlaybackException(
        'No file is available for this title',
        reason: PlaybackFailureReason.noPlayableSource,
      );
    }

    // Build candidate list starting with picked version, then remaining versions
    // in mount priority order so unreachable LAN sources transparently fall back
    // to remote-accessible mounts (e.g. WebDAV or Quark) when resuming away from home.
    final candidates = <({int index, LibraryFileRow file})>[
      picked,
      for (var i = 0; i < files.length; i++)
        if (i != picked.index) (index: i, file: files[i]),
    ];

    PlaybackException? lastError;
    final offlineCandidates = <({StorageMount mount, ({int index, LibraryFileRow file}) candidate})>[];

    for (final candidate in candidates) {
      final StorageMount mount;
      try {
        mount = await _mountOf(candidate.file);
      } on PlaybackException catch (e) {
        lastError ??= e;
        continue;
      }

      if (_mountManager.statusOf(mount.id) == MountOnlineStatus.offline) {
        offlineCandidates.add((mount: mount, candidate: candidate));
        lastError ??= const PlaybackException(
          'Storage source is currently offline',
          reason: PlaybackFailureReason.localFileUnavailable,
        );
        continue;
      }

      final reachable = await _ensureMountReachable(
        mount,
        probeIfOffline: false,
        probeUnknownQuark: candidates.length > 1,
      );
      if (!reachable) {
        lastError ??= const PlaybackException(
          'Storage source is currently offline',
          reason: PlaybackFailureReason.localFileUnavailable,
        );
        continue;
      }

      try {
        return await _openCandidate(mount, candidate, files, options);
      } on StorageException catch (e) {
        final reason = e.kind == StorageErrorKind.network || e.kind == StorageErrorKind.notFound
            ? PlaybackFailureReason.localFileUnavailable
            : PlaybackFailureReason.serverUnavailable;
        lastError = PlaybackException(e.message, reason: reason);
        if (e.kind == StorageErrorKind.network || e.kind == StorageErrorKind.notFound) {
          await _mountManager.applyProbeStatus(mount.id, MountOnlineStatus.offline, kind: mount.kind);
          continue;
        }
        throw lastError;
      }
    }

    if (offlineCandidates.isNotEmpty) {
      final reprobed = await Future.wait([
        for (final entry in offlineCandidates)
          () async {
            final status = await _mountManager.probeMount(entry.mount);
            await _mountManager.applyProbeStatus(entry.mount.id, status, kind: entry.mount.kind);
            return (entry: entry, status: status);
          }(),
      ]);
      for (final result in reprobed) {
        if (result.status != MountOnlineStatus.onlinePrimary && result.status != MountOnlineStatus.onlineFallback) {
          continue;
        }
        try {
          return await _openCandidate(result.entry.mount, result.entry.candidate, files, options);
        } on StorageException catch (e) {
          final reason = e.kind == StorageErrorKind.network || e.kind == StorageErrorKind.notFound
              ? PlaybackFailureReason.localFileUnavailable
              : PlaybackFailureReason.serverUnavailable;
          lastError = PlaybackException(e.message, reason: reason);
          if (e.kind == StorageErrorKind.network || e.kind == StorageErrorKind.notFound) {
            await _mountManager.applyProbeStatus(
              result.entry.mount.id,
              MountOnlineStatus.offline,
              kind: result.entry.mount.kind,
            );
            continue;
          }
          throw lastError;
        }
      }
    }

    throw lastError ??
        const PlaybackException(
          'Storage source is currently offline',
          reason: PlaybackFailureReason.localFileUnavailable,
        );
  }

  @override
  Future<ExternalPlaybackTarget?> resolveExternalPlayback(
    MediaItem item, {
    int mediaIndex = 0,
    String? mediaSourceId,
    Duration? position,
  }) async {
    final picked = _pickVersion(await _versions(item.id), mediaIndex, mediaSourceId);
    if (picked == null) return null;
    final mount = await _mountOf(picked.file);
    if (!await _ensureMountReachable(mount, probeIfOffline: true, probeUnknownQuark: false)) {
      throw const PlaybackException(
        'Storage source is currently offline',
        reason: PlaybackFailureReason.localFileUnavailable,
      );
    }
    return ExternalPlaybackTarget(
      url: (await _mountManager.streamUrl(mount, _entryOf(picked.file))).toString(),
      subtitles: await _externalSubtitles(picked.file),
    );
  }

  @override
  Future<DownloadResolution> resolveDownload(MediaItem item, {int mediaIndex = 0, String? mediaSourceId}) async {
    final picked = _pickVersion(await _versions(item.id), mediaIndex, mediaSourceId, requireSourceId: true);
    if (picked == null) return const DownloadResolution(videoUrl: null);
    final subtitles = await _subtitlesOf(picked.file);
    final mount = await _mountOf(picked.file);
    if (!await _ensureMountReachable(mount, probeIfOffline: true, probeUnknownQuark: false)) {
      throw const PlaybackException(
        'Storage source is currently offline',
        reason: PlaybackFailureReason.localFileUnavailable,
      );
    }
    var entry = _entryOf(picked.file);
    String? resumeETag;
    final Uri videoUrl;
    if (Platform.isWindows && mount.kind == StorageKind.quark) {
      final driver = _mountManager.driverFor(mount);
      // Re-read Quark's file record rather than trusting the scan snapshot or
      // a previously cached signed link. A replacement can keep the path.
      entry = driver is QuarkStorageDriver
          ? await driver.refreshDownloadEntry(entry.path)
          : await driver.stat(entry.path);
      if (entry.id != null && entry.size != null && (entry.contentHash != null || entry.modifiedAt != null)) {
        final identity = jsonEncode([
          mount.id,
          entry.id,
          entry.size,
          entry.contentHash,
          entry.modifiedAt?.millisecondsSinceEpoch,
        ]);
        resumeETag = '"plezy-quark-${sha256.convert(utf8.encode(identity))}"';
      }
      videoUrl = await _mountManager.proxy.register(
        mountId: mount.id,
        driver: driver,
        entry: entry,
        bulk: true,
        downloadETag: resumeETag,
      );
    } else {
      videoUrl = await _mountManager.streamUrl(mount, entry, bulk: true);
    }
    return DownloadResolution(
      // Bulk: cloud drives cap each connection, so the downloader's URL is
      // fetched over several at once.
      videoUrl: videoUrl.toString(),
      mediaSourceId: '${picked.file.id}',
      resumeETag: resumeETag,
      externalSubtitles: [
        for (final subtitle in subtitles)
          DownloadSubtitleSpec(
            id: subtitle.id,
            url: (await _streamUrl(subtitle)).toString(),
            codec: StoragePath.extension(subtitle.path),
            languageCode: subtitle.language,
            displayTitle: subtitle.language ?? StoragePath.name(subtitle.path),
          ),
      ],
    );
  }

  @override
  List<DownloadArtworkSpec> resolveDownloadArtwork(MediaItem item) => [
    for (final (key, path) in [('thumb', item.thumbPath), ('art', item.artPath)])
      if (thumbnailUrl(path) case final String url when url.isNotEmpty) DownloadArtworkSpec(localKey: key, url: url),
  ];

  /// How long looking at file info waits for one file's header.
  static const Duration _probeTimeout = Duration(seconds: 20);

  /// Every version of [item], each probed once on first look: the header is
  /// read over ranged requests (a few kilobytes, plus an MP4's index), and the
  /// result is kept until a rescan sees the file change.
  @override
  Future<MediaFileInfo?> getFileInfo(MediaItem item) async {
    final files = await _versions(item.id);
    if (files.isEmpty) return null;
    return MediaFileInfo(versions: [for (final file in files) await _fileVersion(await _probedOnce(file))]);
  }

  Future<LibraryFileRow> _probedOnce(LibraryFileRow file) async {
    if (file.probedAt != null || file.role == lib.LibraryFileRoles.audio) return file;
    if (!_mountManager.isMountOnline(file.mountId)) return file;
    try {
      final mount = await _mountOf(file);
      final driver = _mountManager.driverFor(mount);
      final entry = _entryOf(file);
      final size = file.size ?? (await driver.stat(file.path)).size;
      if (size == null) return file;
      final media = await MediaProbe.probe(
        extension: StoragePath.extension(file.path),
        size: size,
        read: (start, length) async {
          final bytes = BytesBuilder(copy: false);
          await for (final chunk in driver.openRead(entry, start: start, end: start + length - 1)) {
            bytes.add(chunk);
          }
          return bytes.takeBytes();
        },
      ).timeout(_probeTimeout);
      if (file.workKey != null && await _repo.documents.byKey(file.workKey!) != null) {
        return await _repo.documents.saveProbe(file, media);
      }
      await _repo.saveProbe(file.id, media);
      return await _repo.getFile(file.id) ?? file;
    } catch (e) {
      // Shown without the probe's details; the next look tries again.
      appLogger.w('Could not probe ${file.path}: $e');
      return file;
    }
  }

  Future<MediaFileVersion> _fileVersion(LibraryFileRow file) async {
    final extension = StoragePath.extension(file.path);
    final container = file.container ?? (extension.isEmpty ? null : extension);
    final probed = ProbedMedia.decodeStreams(file.streams);
    final video = probed.streams.where((s) => s.kind == 'video').firstOrNull;
    final audio = probed.streams.where((s) => s.kind == 'audio').firstOrNull;
    final mountName = _mountsById[file.mountId]?.displayName;

    final ordinals = <MediaStreamKind, int>{};
    MediaStreamDetails details(MediaStreamKind kind, MediaStreamDetails Function(int ordinal) build) {
      final ordinal = (ordinals[kind] ?? 0) + 1;
      ordinals[kind] = ordinal;
      return build(ordinal);
    }

    final streams = [
      for (final s in probed.streams)
        if (_streamKind(s.kind) case final kind?)
          details(
            kind,
            (ordinal) => MediaStreamDetails(
              kind: kind,
              ordinal: ordinal,
              index: s.index,
              codec: s.codec,
              title: s.title,
              language: s.language,
              languageCode: s.language,
              isDefault: s.isDefault,
              isForced: s.isForced,
              isExternal: false,
              width: s.width,
              height: s.height,
              frameRate: s.frameRate,
              videoRange: switch (s.hdr) {
                'hdr10' => MediaVideoRange.hdr10,
                'hlg' => MediaVideoRange.hlg,
                'dolbyVision' => MediaVideoRange.dolbyVision,
                _ => kind == MediaStreamKind.video ? MediaVideoRange.sdr : MediaVideoRange.unknown,
              },
              channels: s.channels,
              sampleRate: s.sampleRate,
              bitDepth: s.bitDepth,
              isTextSubtitle: kind == MediaStreamKind.subtitle ? _isTextSubtitle(s.codec) : null,
            ),
          ),
      for (final subtitle in await _subtitlesOf(file))
        details(
          MediaStreamKind.subtitle,
          (ordinal) => MediaStreamDetails(
            kind: MediaStreamKind.subtitle,
            ordinal: ordinal,
            title: StoragePath.name(subtitle.path),
            codec: StoragePath.extension(subtitle.path),
            language: subtitle.language,
            languageCode: subtitle.language,
            isExternal: true,
            isTextSubtitle: _isTextSubtitle(StoragePath.extension(subtitle.path)),
            filePath: subtitle.path,
          ),
        ),
    ];

    return MediaFileVersion(
      id: '${file.id}',
      title: [?mountName, ?file.versionLabel].join(' · '),
      container: container,
      bitrateKbps: probed.bitrateKbps,
      durationMs: file.durationMs,
      width: file.width,
      height: file.height,
      videoCodec: file.videoCodec,
      audioCodec: audio?.codec,
      audioChannels: audio?.channels,
      videoFrameRateLabel: video?.frameRate == null ? null : '${video!.frameRate} fps',
      parts: [
        MediaFilePart(
          id: '${file.id}',
          filePath: mountName == null ? file.path : '$mountName:${file.path}',
          fileSize: file.size,
          container: container,
          durationMs: file.durationMs,
          exists: true,
          accessible: true,
          streams: streams,
        ),
      ],
    );
  }

  static MediaStreamKind? _streamKind(String kind) => switch (kind) {
    'video' => MediaStreamKind.video,
    'audio' => MediaStreamKind.audio,
    'subtitle' => MediaStreamKind.subtitle,
    _ => null,
  };

  static bool _isTextSubtitle(String? codec) =>
      const {'subrip', 'srt', 'ass', 'ssa', 'webvtt', 'vtt', 'mov_text', 'txt'}.contains(codec);

  @override
  Future<PlaybackExtras> fetchPlaybackExtras(
    String itemId, {
    String? introPattern,
    String? creditsPattern,
    bool forceChapterFallback = false,
    bool forceRefresh = false,
  }) async => PlaybackExtras(chapters: const [], markers: const []);

  @override
  Future<PlaybackExtras?> fetchPlaybackExtrasFromCacheOnly(
    String itemId, {
    String? introPattern,
    String? creditsPattern,
    bool forceChapterFallback = false,
  }) async => null;

  @override
  Future<MediaSourceInfo?> fetchCachedMediaSourceInfo(
    String itemId, {
    int mediaIndex = 0,
    String? mediaSourceId,
    String? preferredVersionSignature,
  }) async => null;

  @override
  Future<ScrubPreviewSource?> createScrubPreviewSource({
    required MediaItem item,
    required MediaSourceInfo mediaSource,
  }) async => null;

  // ─── External ids ──────────────────────────────────────────────────────

  @override
  Future<ExternalIds> fetchExternalIds(String itemId) async {
    final id = _id(itemId);
    final row = id == null ? null : (await _repo.getItem(id))?.item;
    if (row == null) return const ExternalIds();
    return ExternalIds(imdb: row.imdbId, tmdb: int.tryParse(row.tmdbId ?? ''), tvdb: int.tryParse(row.tvdbId ?? ''));
  }

  @override
  Future<List<MediaItem>?> findByExternalIds(
    ExternalIds ids, {
    required MediaKind kind,
    List<String> titles = const [],
    int? year,
    String? plexGuid,
    ExternalSeasonRef? season,
  }) async {
    final libraryKind = kind == MediaKind.movie ? lib.LibraryKinds.movie : lib.LibraryKinds.show;
    final row = await _repo.findByExternalId(
      kind: libraryKind,
      tmdbId: ids.tmdb == null ? null : '${ids.tmdb}',
      imdbId: ids.tmdb == null ? ids.imdb : null,
    );
    final view = row == null ? null : await _repo.getItem(row.id);
    return _toItems([?view]);
  }

  // ─── Music library ─────────────────────────────────────────────────────

  static const Duration _lyricsCacheTtl = Duration(days: 30);

  @override
  Future<List<MediaItem>> fetchArtistAlbums(MediaItem artist) async {
    final id = _id(artist.id);
    if (id == null) return const [];
    return _toItems(await _repo.albumsOfArtist(id));
  }

  @override
  Future<List<ArtistDiscographyGroup>> fetchArtistDiscography(MediaItem artist) async {
    final albums = await fetchArtistAlbums(artist);
    if (albums.isEmpty) return const [];
    final extras = await _repo.getMusicExtrasByIds([
      for (final a in albums) ?_id(a.id),
    ]);
    return buildArtistDiscographyGroups(albums, (album) {
      final aid = _id(album.id);
      final type = aid == null ? null : extras[aid]?.albumType?.toLowerCase();
      return switch (type) {
        'single' || 'ep' => DiscographyGroupKind.singlesAndEps,
        'live' => DiscographyGroupKind.live,
        'compilation' => DiscographyGroupKind.compilations,
        _ => DiscographyGroupKind.albums,
      };
    });
  }

  @override
  Future<List<MediaItem>> fetchAlbumTracks(String albumId) async {
    final id = _id(albumId);
    if (id == null) return const [];
    return _toItems(await _repo.tracksOfAlbum(id), withDetails: true);
  }

  @override
  Future<List<MediaItem>> fetchInstantMix(String itemId, {int limit = 100}) async {
    final id = _id(itemId);
    if (id == null) return const [];
    final item = (await _repo.getItem(id))?.item;
    if (item == null) return const [];
    final pool = <lib.LibraryItemView>[];
    if (item.kind == lib.LibraryKinds.artist) {
      pool.addAll(await _repo.tracksOfArtist(item.id));
    } else if (item.kind == lib.LibraryKinds.album) {
      pool.addAll(await _repo.tracksOfAlbum(item.id));
      if (item.parentId != null) {
        pool.addAll(await _repo.tracksOfArtist(item.parentId!));
      }
    } else if (item.kind == lib.LibraryKinds.track && item.showId != null) {
      pool.addAll(await _repo.tracksOfArtist(item.showId!));
    }
    if (pool.length < limit) {
      pool.addAll(await _repo.queryMusicTracks(limit: limit));
    }
    final seen = <int>{};
    final deduped = <lib.LibraryItemView>[];
    for (final v in pool) {
      if (v.item.id == id && item.kind == lib.LibraryKinds.track) continue;
      if (seen.add(v.item.id)) deduped.add(v);
    }
    deduped.shuffle();
    return _toItems(deduped.take(limit).toList());
  }

  @override
  Future<Lyrics?> fetchLyrics(MediaItem track) async {
    final id = _id(track.id);
    if (id == null) return null;

    // 1. Co-located .lrc / .ttml sidecar file in library_files
    final audioFiles = await _repo.audioFilesOfItem(id);
    if (audioFiles.isNotEmpty) {
      final audioFile = audioFiles.first;
      final lyricFile = await _repo.lyricFileOf(audioFile.id);
      if (lyricFile != null && _mountManager.isMountOnline(lyricFile.mountId)) {
        try {
          final mount = await _mountOf(lyricFile);
          final driver = _mountManager.driverFor(mount);
          final builder = BytesBuilder(copy: false);
          await for (final chunk in driver.openRead(_entryOf(lyricFile))) {
            builder.add(chunk);
            if (builder.length > 512 * 1024) break;
          }
          final text = utf8.decode(builder.takeBytes(), allowMalformed: true).trim();
          final parsed = parseLyricsText(text);
          if (parsed != null) return parsed;
        } catch (e) {
          appLogger.d('Sidecar lyric load failed for ${lyricFile.path}: $e');
        }
      }
    }

    // 2. Embedded lyrics or cached online lyrics in library_music_extras
    final extra = await _repo.getMusicExtra(id);
    if (extra?.lyricsJson case final raw? when raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          final source = decoded['source'] as String?;
          final lrcText = (decoded['lrc_text'] ?? decoded['text']) as String?;
          final plainText = decoded['plain_text'] as String?;
          final cachedAgeOk =
              source == 'embedded' ||
              (extra?.lyricsFetchedAt != null &&
                  DateTime.now().millisecondsSinceEpoch - extra!.lyricsFetchedAt! < _lyricsCacheTtl.inMilliseconds);
          if (cachedAgeOk) {
            if (lrcText != null && lrcText.trim().isNotEmpty) {
              final parsed = parseLyricsText(lrcText);
              if (parsed != null) return parsed;
            }
            if (plainText != null && plainText.trim().isNotEmpty) {
              return parseLyricsText(plainText);
            }
          }
        }
      } catch (_) {
        // Ignore corrupt cache and fall through to online lookup.
      }
    }

    // 3. Online LRCLIB proxy via media_library server
    final baseUrl = metadataServerUrl.trim();
    if (baseUrl.isEmpty) return null;
    final artist = (extra?.trackArtist ?? track.grandparentTitle ?? '').trim();
    if (artist.isEmpty || artist == '未知歌手' || artist == 'Various Artists') return null;

    final provider = ServerMusicMetadataProvider(
      serverUrl: baseUrl,
      accessToken: metadataAccessToken,
    );
    try {
      final durationSec = track.durationMs != null ? (track.durationMs! / 1000).round() : null;
      final res = await provider.getLyrics(
        artist: artist,
        title: track.title ?? '',
        album: track.parentTitle,
        durationSec: durationSec,
      );
      if (!res.found) return null;
      final chosen = (res.lrcText != null && res.lrcText!.trim().isNotEmpty) ? res.lrcText! : (res.plainText ?? '');
      final parsed = parseLyricsText(chosen);
      if (parsed == null) return null;
      await _repo.setMusicLyricsCache(
        id,
        jsonEncode({
          'source': res.provider ?? 'lrclib',
          'synced': res.synced,
          if (res.lrcText != null) 'lrc_text': res.lrcText,
          if (res.plainText != null) 'plain_text': res.plainText,
        }),
        DateTime.now().millisecondsSinceEpoch,
      );
      return parsed;
    } catch (e) {
      appLogger.d('Online lyrics lookup failed for "${track.title}": $e');
      return null;
    } finally {
      provider.close();
    }
  }

  static Lyrics? parseLyricsText(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final tagRe = RegExp(r'\[(\d{1,3}):(\d{2})(?:\.(\d{1,3}))?\]');
    final syncedLines = <LyricLine>[];
    final plainLines = <LyricLine>[];

    for (final rawLine in trimmed.split(RegExp(r'\r?\n'))) {
      final matches = tagRe.allMatches(rawLine).toList();
      if (matches.isEmpty) {
        final plain = rawLine.trim();
        if (plain.isNotEmpty && !plain.startsWith('[')) {
          plainLines.add(LyricLine(text: plain));
        }
        continue;
      }
      final text = rawLine.replaceAll(tagRe, '').trim();
      for (final m in matches) {
        final min = int.parse(m.group(1)!);
        final sec = int.parse(m.group(2)!);
        final fracRaw = m.group(3);
        var msPart = 0;
        if (fracRaw != null) {
          msPart = switch (fracRaw.length) {
            1 => int.parse(fracRaw) * 100,
            2 => int.parse(fracRaw) * 10,
            _ => int.parse(fracRaw.substring(0, 3)),
          };
        }
        final startMs = (min * 60 + sec) * 1000 + msPart;
        syncedLines.add(LyricLine(text: text, startMs: startMs));
      }
    }

    if (syncedLines.isNotEmpty) {
      syncedLines.sort((a, b) => (a.startMs ?? 0).compareTo(b.startMs ?? 0));
      return Lyrics(synced: true, lines: syncedLines);
    }
    if (plainLines.isNotEmpty) {
      return Lyrics(synced: false, lines: plainLines);
    }
    return null;
  }

  // ─── Music Hub queries (used by MusicScreen) ───────────────────────────

  Future<({
    List<MediaItem> recentAlbums,
    List<MediaItem> artists,
    List<MediaItem> recentTracks,
    ({int artists, int albums, int tracks}) counts,
  })> fetchMusicOverview() async {
    final counts = await _repo.musicCounts();
    final recentAlbums = await _toItems(await _repo.recentMusicAlbums(limit: 20));
    final artists = await _toItems(await _repo.queryMusicArtists(limit: 20));
    final recentTracks = await _toItems(await _repo.recentMusicTracks(limit: 30));
    return (recentAlbums: recentAlbums, artists: artists, recentTracks: recentTracks, counts: counts);
  }

  Future<List<MediaItem>> fetchMusicAlbums({
    String? search,
    int? year,
    lib.LibrarySort sort = lib.LibrarySort.title,
    bool descending = false,
    int offset = 0,
    int limit = 200,
  }) async {
    return _toItems(
      await _repo.queryMusicAlbums(
        search: search,
        year: year,
        sort: sort,
        descending: descending,
        offset: offset,
        limit: limit,
      ),
    );
  }

  Future<List<MediaItem>> fetchMusicArtists({String? search, int offset = 0, int limit = 200}) async =>
      _toItems(await _repo.queryMusicArtists(search: search, offset: offset, limit: limit));

  Future<List<MediaItem>> fetchMusicTracks({
    String? search,
    lib.LibrarySort sort = lib.LibrarySort.addedAt,
    bool descending = true,
    int offset = 0,
    int limit = 300,
  }) async => _toItems(
    await _repo.queryMusicTracks(
      search: search,
      sort: sort,
      descending: descending,
      offset: offset,
      limit: limit,
    ),
  );

  Future<List<MediaItem>> fetchMusicPlaylists() async {
    final lists = await _repo.lists(lib.LibraryListKinds.playlist);
    final items = <MediaItem>[];
    for (final list in lists) {
      final members = await _repo.listItems(list.id);
      if (members.isEmpty || members.every((m) => m.item.libraryType == lib.LibraryTypes.music)) {
        items.add(
          MediaItem.jellyfin(
            id: '$_collectionPrefix${list.id}',
            kind: MediaKind.playlist,
            title: list.title,
            summary: list.summary,
            leafCount: members.length,
            serverId: localServerId,
            serverName: serverName,
          ),
        );
      }
    }
    return items;
  }

  Future<List<({String mountId, String mountName, String directoryPath, List<MediaItem> tracks})>>
  fetchMusicFolderGroups() async {
    if (_mountsById.isEmpty) {
      _mountsById = {for (final mount in await _mountManager.registry.list()) mount.id: mount};
    }
    final files = await _repo.allMusicAudioFiles();
    if (files.isEmpty) return const [];

    final itemIds = <int>{for (final f in files) if (f.itemId != null) f.itemId!};
    final trackViews = <int, lib.LibraryItemView>{};
    for (final id in itemIds) {
      final view = await _repo.getItem(id);
      if (view != null) trackViews[id] = view;
    }

    final grouped = <String, List<MediaItem>>{};
    final meta = <String, ({String mountId, String mountName, String directoryPath})>{};
    final mediaByItemId = <int, MediaItem>{
      for (final item in await _toItems(trackViews.values.toList()))
        ?_id(item.id): item,
    };

    for (final file in files) {
      final dir = StoragePath.parent(file.path);
      final key = '${file.mountId}::$dir';
      meta.putIfAbsent(
        key,
        () => (
          mountId: file.mountId,
          mountName: _mountsById[file.mountId]?.displayName ?? file.mountId,
          directoryPath: dir,
        ),
      );
      final item = file.itemId == null ? null : mediaByItemId[file.itemId!];
      if (item != null) {
        (grouped[key] ??= <MediaItem>[]).add(item);
      }
    }

    return [
      for (final entry in meta.entries)
        if ((grouped[entry.key]?.isNotEmpty ?? false))
          (
            mountId: entry.value.mountId,
            mountName: entry.value.mountName,
            directoryPath: entry.value.directoryPath,
            tracks: grouped[entry.key]!,
          ),
    ];
  }

  Future<List<MusicSearchCandidate>> searchMusicAlbumCandidates(String query, {String? artist}) async {
    final scraper = musicScraper;
    if (scraper == null) return const [];
    return scraper.searchAlbums(query, artist: artist);
  }

  Future<void> applyManualMusicAlbumMatch(String albumId, MusicSearchCandidate candidate) async {
    final scraper = musicScraper;
    final id = _id(albumId);
    if (scraper == null || id == null) return;
    final detail = await scraper.fetchAlbumDetail(candidate.source, candidate.id);
    if (detail == null) return;
    await scraper.applyManualAlbumMatch(id, detail);
  }

  Future<
    ({
      List<UnmatchedMusicAlbum> albums,
      List<UnmatchedMusicArtist> artists,
      int pendingAlbums,
      int unmatchedAlbums,
      int unmatchedArtists,
    })
  >
  fetchMusicUnmatchedData() async {
    final counts = await _repo.musicUnmatchedCounts();
    final albumViews = await _repo.queryUnmatchedMusicAlbums(limit: 500);
    final artistViews = await _repo.queryUnmatchedMusicArtists(limit: 300);
    final summaries = await _repo.musicAlbumTrackSummaries(albumViews.map((v) => v.item.id));
    final albumItems = await _toItems(albumViews);
    final artistItems = await _toItems(artistViews);

    final albums = <UnmatchedMusicAlbum>[
      for (var i = 0; i < albumViews.length; i++)
        () {
          final view = albumViews[i];
          final summary = summaries[view.item.id];
          final samplePath = summary?.samplePath;
          return UnmatchedMusicAlbum(
            album: albumItems[i],
            isPending: view.item.scrapedAt == null,
            trackCount: summary?.trackCount ?? 0,
            directoryPath: samplePath == null ? null : StoragePath.parent(samplePath),
          );
        }(),
    ];
    final artists = <UnmatchedMusicArtist>[
      for (var i = 0; i < artistViews.length; i++)
        UnmatchedMusicArtist(
          artist: artistItems[i],
          isPending: artistViews[i].item.scrapedAt == null,
        ),
    ];

    return (
      albums: albums,
      artists: artists,
      pendingAlbums: counts.pendingAlbums,
      unmatchedAlbums: counts.unmatchedAlbums,
      unmatchedArtists: counts.unmatchedArtists,
    );
  }

  Future<void> ignoreUnmatchedMusicItem(String itemId) async {
    final id = _id(itemId);
    if (id == null) return;
    await _repo.ignoreUnmatchedMusicItem(id);
  }

  static const int pageSize = _pageSize;
}

class UnmatchedMusicAlbum {
  const UnmatchedMusicAlbum({
    required this.album,
    required this.isPending,
    required this.trackCount,
    this.directoryPath,
  });

  final MediaItem album;
  final bool isPending;
  final int trackCount;
  final String? directoryPath;
}

class UnmatchedMusicArtist {
  const UnmatchedMusicArtist({
    required this.artist,
    required this.isPending,
  });

  final MediaItem artist;
  final bool isPending;
}

/// The local library has no live TV; the capability flag keeps the UI from
/// ever asking.
class _NoLiveTv implements LiveTvSupport {
  const _NoLiveTv();

  @override
  Future<bool> isAvailable() async => false;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Live TV is not available in the local library');
}

/// Callback bridge used by [LocalLibraryClient] to mirror playback progress and
/// favorites upstream to a `media_library` v1 server by `work_key`.
abstract class LocalCloudUserDataBridge {
  bool get usesDurableOutbox => false;
  Future<void> flushOutbox() async {}
  Future<void> pushProgress({
    required String workKey,
    int seasonNumber = 0,
    int episodeNumber = 0,
    required int positionMs,
    int? durationMs,
    bool? watched,
  });

  Future<void> pushFavorite({required String workKey, required bool isFavorite});

  Future<void> pushHideContinue({required String workKey, int seasonNumber = 0, int episodeNumber = 0});

  Future<void> putCloudKv({
    required String scope,
    required String namespace,
    required String key,
    required Map<String, dynamic> value,
    String? workKey,
  }) async {}

  Future<void> deleteCloudKv({required String scope, required String namespace, required String key}) async {}

  Future<String?> createCloudList({
    required String kind,
    required String title,
    String? summary,
    String? tmdbId,
    bool shared = false,
  }) async => null;

  Future<void> deleteCloudList(String cloudListId) async {}

  Future<void> addCloudListEntry({
    required String cloudListId,
    required String workKey,
    int? seasonNumber,
    int? episodeNumber,
    int? sortOrder,
  }) async {}

  Future<void> removeCloudListEntry({required String cloudListId, required String entryKey}) async {}

  Future<bool> hydrateCloudItemDetail(int localItemId, String workKey) async => false;
}
