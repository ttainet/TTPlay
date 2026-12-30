import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io' show Directory, File, Platform;

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../library/library_settings.dart';
import '../library/scrapers/scraped_metadata.dart';
import '../library/scrapers/server_metadata_provider.dart';
import '../library/scrapers/tmdb_provider.dart';
import '../session/app_session_models.dart';
import '../utils/app_logger.dart';
import 'aggregator_models.dart';

/// Parsed query hints extracted from a dirty CMS VOD title.
class CleanedVodQuery {
  const CleanedVodQuery({
    required this.title,
    this.year,
    this.season,
    required this.kind,
    required this.isAnime,
    this.strictKind = false,
  });

  final String title;
  final int? year;
  final int? season;

  /// `'movie'` or `'show'`.
  final String kind;
  final bool isAnime;
  final bool strictKind;

  String get cacheKey => '${title.trim().toLowerCase()}|${year ?? ''}|$kind';
}

/// Lightweight cached scraped metadata entry stored independently of the media library.
class AggregatorScrapedMeta {
  const AggregatorScrapedMeta({
    required this.cacheKey,
    required this.matched,
    this.source,
    this.externalId,
    this.kind,
    this.title,
    this.originalTitle,
    this.year,
    this.rating,
    this.summary,
    this.posterUrl,
    this.backdropUrl,
    this.genres = const [],
    this.credits = const [],
    this.manualOverride = false,
    required this.updatedAt,
  });

  final String cacheKey;
  final bool matched;
  final String? source;
  final String? externalId;
  final String? kind;
  final String? title;
  final String? originalTitle;
  final int? year;
  final double? rating;
  final String? summary;
  final String? posterUrl;
  final String? backdropUrl;
  final List<String> genres;
  final List<ScrapedCredit> credits;
  final bool manualOverride;
  final int updatedAt;

  factory AggregatorScrapedMeta.fromScrapedTitle(
    String cacheKey,
    ScrapedTitle work, {
    required String kind,
    bool manualOverride = false,
  }) {
    return AggregatorScrapedMeta(
      cacheKey: cacheKey,
      matched: true,
      source: work.source,
      externalId: work.primaryId,
      kind: kind,
      title: work.title,
      originalTitle: work.originalTitle,
      year: work.year,
      rating: work.rating,
      summary: work.summary,
      posterUrl: AggregatorScraperService.normalizePublicArtworkUrl(work.posterSource),
      backdropUrl: AggregatorScraperService.normalizePublicArtworkUrl(work.backdropSource),
      genres: work.genres,
      credits: [
        for (final cr in work.credits.take(16))
          ScrapedCredit(
            name: cr.name,
            job: cr.job,
            character: cr.character,
            tmdbId: cr.tmdbId,
            photoUrl: AggregatorScraperService.normalizePublicArtworkUrl(cr.photoUrl),
          ),
      ],
      manualOverride: manualOverride,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
  }

  factory AggregatorScrapedMeta.miss(String cacheKey) => AggregatorScrapedMeta(
    cacheKey: cacheKey,
    matched: false,
    updatedAt: DateTime.now().millisecondsSinceEpoch,
  );

  Map<String, dynamic> toJson() => {
    'k': cacheKey,
    'm': matched,
    if (source != null) 'src': source,
    if (externalId != null) 'eid': externalId,
    if (kind != null) 'kind': kind,
    if (title != null) 't': title,
    if (originalTitle != null) 'ot': originalTitle,
    if (year != null) 'y': year,
    if (rating != null) 'r': rating,
    if (summary != null) 's': summary,
    if (posterUrl != null) 'p': posterUrl,
    if (backdropUrl != null) 'b': backdropUrl,
    if (genres.isNotEmpty) 'g': genres,
    if (credits.isNotEmpty)
      'c': [
        for (final cr in credits)
          {
            'n': cr.name,
            'j': cr.job,
            if (cr.character != null && cr.character!.isNotEmpty) 'ch': cr.character,
            if (cr.photoUrl != null && cr.photoUrl!.isNotEmpty) 'ph': cr.photoUrl,
          },
      ],
    if (manualOverride) 'mo': true,
    'u': updatedAt,
  };

  factory AggregatorScrapedMeta.fromJson(Map<String, dynamic> json) {
    final rawGenres = json['g'];
    final rawCredits = json['c'];
    return AggregatorScrapedMeta(
      cacheKey: (json['k'] as String? ?? '').trim(),
      matched: json['m'] == true,
      source: (json['src'] as String?)?.trim(),
      externalId: (json['eid'] as String?)?.trim(),
      kind: (json['kind'] as String?)?.trim(),
      title: (json['t'] as String?)?.trim(),
      originalTitle: (json['ot'] as String?)?.trim(),
      year: (json['y'] as num?)?.toInt(),
      rating: (json['r'] as num?)?.toDouble(),
      summary: (json['s'] as String?)?.trim(),
      posterUrl: AggregatorScraperService.normalizePublicArtworkUrl((json['p'] as String?)?.trim()),
      backdropUrl: AggregatorScraperService.normalizePublicArtworkUrl((json['b'] as String?)?.trim()),
      genres: [
        if (rawGenres is List)
          for (final g in rawGenres)
            if ('$g'.trim().isNotEmpty) '$g'.trim(),
      ],
      credits: [
        if (rawCredits is List)
          for (final c in rawCredits)
            if (c is Map && (c['n'] as String?)?.trim().isNotEmpty == true)
              ScrapedCredit(
                name: (c['n'] as String).trim(),
                job: (c['j'] as String? ?? 'actor').trim(),
                character: (c['ch'] as String?)?.trim(),
                photoUrl: AggregatorScraperService.normalizePublicArtworkUrl((c['ph'] as String?)?.trim()),
              ),
      ],
      manualOverride: json['mo'] == true,
      updatedAt: (json['u'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Independent on-demand metadata scraper for aggregator VOD cards & details.
///
/// Uses TTPlay's public metadata server (TMDB / Douban / Bangumi / AniList with
/// artwork proxy) plus optional local TMDB key fallback, and persists only to a
/// dedicated JSON LRU cache file — never touching the Media Library database.
class AggregatorScraperService extends ChangeNotifier {
  AggregatorScraperService({
    this._sessionProvider,
    this._librarySettingsStore,
    this._cacheDirectoryProvider,
    bool? disableDiskCache,
    this._customIdentify,
  }) : _disableDiskCache = disableDiskCache ?? (kIsWeb || Platform.environment.containsKey('FLUTTER_TEST'));

  final SelfHostedSession? Function()? _sessionProvider;
  final LibrarySettingsStore? _librarySettingsStore;
  final Future<Directory> Function()? _cacheDirectoryProvider;
  final bool _disableDiskCache;
  final Future<AggregatorScrapedMeta?> Function(CleanedVodQuery query)? _customIdentify;

  static const int _maxCacheEntries = 1000;
  static const int _maxConcurrentBackgroundScrapes = 2;
  static const Duration _missRetryTtl = Duration(hours: 6);
  static const Duration _hitTtl = Duration(days: 14);

  final LinkedHashMap<String, AggregatorScrapedMeta> _cache = LinkedHashMap<String, AggregatorScrapedMeta>();
  final Map<String, Future<AggregatorScrapedMeta?>> _inFlight = {};
  final Queue<CleanedVodQuery> _bgQueue = Queue<CleanedVodQuery>();
  final Set<String> _bgQueuedKeys = {};
  int _activeBgWorkers = 0;
  bool _cacheLoaded = false;
  bool _disposed = false;
  Timer? _saveTimer;

  static const Map<String, int> _cnNumMap = {
    '一': 1,
    '二': 2,
    '三': 3,
    '四': 4,
    '五': 5,
    '六': 6,
    '七': 7,
    '八': 8,
    '九': 9,
    '十': 10,
    '十一': 11,
    '十二': 12,
  };

  /// Rewrites authenticated `/api/v1/metadata/artwork` proxy URLs to the public
  /// `/api/v1/public/metadata/artwork` endpoint (stripping any ephemeral `token`)
  /// so `CachedNetworkImage` can fetch artwork directly without auth headers and
  /// cached entries never expire across sessions.
  static String? normalizePublicArtworkUrl(String? rawUrl) {
    final trimmed = rawUrl?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    final uri = Uri.tryParse(trimmed);
    if (uri == null || uri.path != '/api/v1/metadata/artwork') return trimmed;
    final params = Map<String, String>.from(uri.queryParameters)..remove('token');
    return uri
        .replace(
          path: ServerMetadataProvider.defaultArtworkProxyPath,
          queryParameters: params.isEmpty ? null : params,
        )
        .toString();
  }

  /// Cleans noisy MacCMS titles (`双城记 2026`, `暴雪2026`, `野兽游戏第三季[HD中字]`, etc.) into a clean metadata query.
  static CleanedVodQuery cleanVodTitle(String rawName, {String? rawYear, String? typeName, String? remarks}) {
    var title = rawName.trim();
    int? year = _extractYear(rawYear);
    int? season;

    final typeLower = (typeName ?? '').trim().toLowerCase();
    final remarksLower = (remarks ?? '').trim().toLowerCase();
    final isVariety = typeLower.contains('综艺') || typeLower.contains('晚会') || typeLower.contains('真人秀');

    // Strip bracketed edition/quality suffixes: [HD中字], 【抢先版】, (国语), （2026）
    title = title.replaceAllMapped(RegExp(r'[\(\[【（]([^)\]】）]{1,24})[\)\]】）]'), (m) {
      final inner = m.group(1) ?? '';
      year ??= _extractYear(inner);
      final lower = inner.toLowerCase();
      if (RegExp(r'^(19|20)\d{2}$').hasMatch(inner.trim()) ||
          RegExp(
            r'hd|tc|ts|cam|bd|4k|1080|720|国语|粤语|中字|双语|原声|枪版|抢先|未删减|导演剪辑|修复|更新|全\d+集|蓝光|高清',
            caseSensitive: false,
          ).hasMatch(lower)) {
        return ' ';
      }
      return m.group(0)!;
    });

    // Extract season markers: 第三季 / 第2季 / Season 2 / S02
    final cnSeason = RegExp(r'第([一二三四五六七八九十]{1,2}|\d{1,2})[季部]').firstMatch(title);
    if (cnSeason != null) {
      final token = cnSeason.group(1)!;
      season = int.tryParse(token) ?? _cnNumMap[token];
      title = title.replaceRange(cnSeason.start, cnSeason.end, ' ');
    } else {
      final enSeason = RegExp(r'\b(?:season\s*|s)(\d{1,2})\b', caseSensitive: false).firstMatch(title);
      if (enSeason != null) {
        season = int.tryParse(enSeason.group(1)!);
        title = title.replaceRange(enSeason.start, enSeason.end, ' ');
      }
    }

    // Trailing quality/subtitle tokens before year extraction
    title = title.replaceAll(
      RegExp(
        r'[\s._-]+(?:HD|TC|TS|BD|CAM|4K|1080P|720P|国语|粤语|中字|中英双字|HD中字|TC中字|高清版|抢先版|蓝光版)+$',
        caseSensitive: false,
      ),
      '',
    );

    // Trailing year token: separated (`双城记 2026`) or glued (`暴雪2026` for non-variety titles).
    final trailingYear = RegExp(r'[\s._-]+(19\d{2}|20[0-3]\d)$').firstMatch(title);
    if (trailingYear != null) {
      year ??= int.tryParse(trailingYear.group(1)!);
      title = title.substring(0, trailingYear.start);
    } else if (!isVariety) {
      final gluedYear = RegExp(r'^(.+?[\u4e00-\u9fffA-Za-z])(19[5-9]\d|20[0-3]\d)$').firstMatch(title);
      if (gluedYear != null) {
        final prefix = gluedYear.group(1)!.trim();
        final suffixYear = int.tryParse(gluedYear.group(2)!);
        if (prefix.isNotEmpty && suffixYear != null && (year == null || year == suffixYear)) {
          year ??= suffixYear;
          title = prefix;
        }
      }
    }

    title = title.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (title.isEmpty) title = rawName.trim();

    final isAnime = typeLower.contains('动漫') || typeLower.contains('动画') || typeLower.contains('番剧');
    // Strip movie genre words containing '剧' (剧情片 / 喜剧片 / 歌剧 / 戏剧) before checking episodic '剧'.
    final seriesTypeHint = typeLower
        .replaceAll('剧情', '')
        .replaceAll('喜剧', '')
        .replaceAll('歌剧', '')
        .replaceAll('戏剧', '')
        .replaceAll('京剧', '')
        .replaceAll('越剧', '')
        .replaceAll('粤剧', '');
    final hasEpisodeRemark = RegExp(r'更新至|全\s*\d+\s*[集期]|第\s*\d+\s*[集期]|连载|\d+\s*集全').hasMatch(remarksLower);
    final isMovieHint =
        (typeLower.contains('电影') || typeLower.endsWith('片')) &&
        !seriesTypeHint.contains('剧') &&
        !isVariety &&
        season == null &&
        !hasEpisodeRemark;
    final isEpisodicHint =
        season != null ||
        seriesTypeHint.contains('剧') ||
        isVariety ||
        typeLower.contains('动漫') ||
        typeLower.contains('番剧') ||
        hasEpisodeRemark;

    final kind = isMovieHint ? 'movie' : (isEpisodicHint ? 'show' : 'movie');
    return CleanedVodQuery(
      title: title,
      year: year,
      season: season,
      kind: kind,
      isAnime: isAnime,
      strictKind: isMovieHint || isEpisodicHint,
    );
  }

  /// Validates that an automatic metadata match plausibly corresponds to [query],
  /// rejecting unrelated fuzzy hits (e.g. matching only a shared year like "2026")
  /// and distant-year homonym collisions.
  static bool isPlausibleAutoMatch(CleanedVodQuery query, ScrapedTitle work) {
    final qNorm = _normalizeForTitleCompare(query.title);
    if (qNorm.isEmpty) return false;

    final candidates = <String>[
      for (final raw in [work.title, ?work.originalTitle, ...work.aliases])
        if (_normalizeForTitleCompare(raw) case final norm when norm.isNotEmpty) norm,
    ];
    if (candidates.isEmpty) return false;

    var exactMatch = false;
    var titleMatched = false;
    for (final cand in candidates) {
      if (cand == qNorm) {
        exactMatch = true;
        titleMatched = true;
        break;
      }
      if (cand.contains(qNorm) || qNorm.contains(cand)) {
        final shorterLen = cand.length < qNorm.length ? cand.length : qNorm.length;
        final longerLen = cand.length > qNorm.length ? cand.length : qNorm.length;
        if (shorterLen >= 2 && shorterLen * 2 >= longerLen) {
          titleMatched = true;
        }
      }
      if (!titleMatched && qNorm.length >= 3 && cand.length >= 3) {
        final qChars = qNorm.runes.toSet();
        final cChars = cand.runes.toSet();
        final overlap = qChars.intersection(cChars).length;
        final dice = (2.0 * overlap) / (qChars.length + cChars.length);
        if (dice >= 0.65) {
          titleMatched = true;
        }
      }
    }
    if (!titleMatched) return false;

    if (query.year != null && work.year != null) {
      final diff = (query.year! - work.year!).abs();
      if (diff > 1) {
        if (!(exactMatch && qNorm.length >= 4 && diff <= 2)) {
          return false;
        }
      }
    }
    return true;
  }

  static String _normalizeForTitleCompare(String raw) {
    var s = raw.trim().toLowerCase();
    if (s.isEmpty) return '';
    s = s.replaceAll(RegExp(r'[\(\[【（][^)\]】）]{1,24}[\)\]】）]'), '');
    s = s.replaceAll(RegExp(r'第(?:[一二三四五六七八九十]{1,2}|\d{1,2})[季部]'), '');
    s = s.replaceAll(RegExp(r'\b(?:season\s*|s)\d{1,2}\b', caseSensitive: false), '');
    final trailingYear = RegExp(r'^(.+?[\u4e00-\u9fffA-Za-z])[\s._-]*(19[5-9]\d|20[0-3]\d)$').firstMatch(s);
    if (trailingYear != null) {
      s = trailingYear.group(1)!;
    }
    return s.replaceAll(RegExp(r'[^\u4e00-\u9fff\u3040-\u30ff\uac00-\ud7afa-z0-9]'), '');
  }

  static int? _extractYear(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final m = RegExp(r'(19\d{2}|20\d{2})').firstMatch(raw);
    return m == null ? null : int.tryParse(m.group(1)!);
  }

  Future<void> warmCache() async {
    if (_cacheLoaded || _disableDiskCache) {
      _cacheLoaded = true;
      return;
    }
    _cacheLoaded = true;
    final file = await _cacheFile();
    if (file == null) return;
    // Best-effort cleanup of legacy v1 cache that could contain unvalidated matches
    // or authenticated `/api/v1/metadata/artwork` URLs.
    try {
      final legacy = File(p.join(file.parent.path, 'scrape_cache_v1.json'));
      if (await legacy.exists()) {
        await legacy.delete();
      }
    } catch (_) {}
    if (!await file.exists()) return;
    try {
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! List) return;
      for (final raw in decoded) {
        if (raw is! Map) continue;
        final meta = AggregatorScrapedMeta.fromJson(Map<String, dynamic>.from(raw));
        if (meta.cacheKey.isNotEmpty) {
          _cache[meta.cacheKey] = meta;
        }
      }
      _trimCache();
      if (!_disposed && _cache.isNotEmpty) notifyListeners();
    } catch (e) {
      appLogger.d('AggregatorScraperService: cache warm failed: $e');
    }
  }

  AggregatorScrapedMeta? peekForItem(AggregatorVodItem item) {
    final query = cleanVodTitle(item.vodName, rawYear: item.vodYear, typeName: item.typeName, remarks: item.vodRemarks);
    final exactKey = _itemOverrideKey(item);
    final override = _cache[exactKey];
    if (override != null && override.matched) return override;
    final hit = _cache[query.cacheKey];
    if (hit == null || !hit.matched) return null;
    return hit;
  }

  String _itemOverrideKey(AggregatorVodItem item) => 'item:${item.uniqueKey}';

  bool _isFresh(AggregatorScrapedMeta meta) {
    if (meta.manualOverride) return true;
    final age = DateTime.now().millisecondsSinceEpoch - meta.updatedAt;
    return meta.matched ? age < _hitTtl.inMilliseconds : age < _missRetryTtl.inMilliseconds;
  }

  /// Queues a concurrency-limited background scrape for a grid card (broken poster fallback or prefer-scraped mode).
  void enqueueCardScrape(AggregatorVodItem item) {
    if (_disposed) return;
    final query = cleanVodTitle(item.vodName, rawYear: item.vodYear, typeName: item.typeName, remarks: item.vodRemarks);
    final existing = _cache[_itemOverrideKey(item)] ?? _cache[query.cacheKey];
    if (existing != null && _isFresh(existing)) return;
    if (_inFlight.containsKey(query.cacheKey) || !_bgQueuedKeys.add(query.cacheKey)) return;
    if (_bgQueue.length >= 40) {
      final dropped = _bgQueue.removeFirst();
      _bgQueuedKeys.remove(dropped.cacheKey);
    }
    _bgQueue.add(query);
    _pumpBackgroundQueue();
  }

  void _pumpBackgroundQueue() {
    while (!_disposed && _activeBgWorkers < _maxConcurrentBackgroundScrapes && _bgQueue.isNotEmpty) {
      final query = _bgQueue.removeFirst();
      _bgQueuedKeys.remove(query.cacheKey);
      _activeBgWorkers++;
      unawaited(
        _identifyQuery(query).whenComplete(() {
          _activeBgWorkers--;
          if (!_disposed) _pumpBackgroundQueue();
        }),
      );
    }
  }

  /// Runs an immediate on-demand metadata lookup for the VOD detail screen.
  Future<AggregatorScrapedMeta?> scrapeForDetail(AggregatorVodItem item, {bool forceRefresh = false}) async {
    await warmCache();
    final overrideKey = _itemOverrideKey(item);
    if (!forceRefresh) {
      final override = _cache[overrideKey];
      if (override != null && override.matched) return override;
    }
    final query = cleanVodTitle(item.vodName, rawYear: item.vodYear, typeName: item.typeName, remarks: item.vodRemarks);
    if (!forceRefresh) {
      final cached = _cache[query.cacheKey];
      if (cached != null && _isFresh(cached)) return cached.matched ? cached : null;
    }
    final result = await _identifyQuery(query, forceRefresh: forceRefresh);
    return (result != null && result.matched) ? result : null;
  }

  /// Searches candidates across TMDB/Douban/Bangumi for manual match correction.
  Future<List<ScrapedCandidate>> searchCandidates(String queryText, {required String kind, int? year}) async {
    final trimmed = queryText.trim();
    if (trimmed.isEmpty) return const [];

    final endpoint = ServerMetadataProvider.officialEndpoint(_sessionProvider?.call());
    final serverProvider = ServerMetadataProvider(
      serverUrl: endpoint.serverUrl,
      accessToken: endpoint.accessToken,
    );
    try {
      final results = await serverProvider.searchAll(kind: kind, title: trimmed, year: year);
      if (results.isNotEmpty) {
        return [
          for (final c in results)
            ScrapedCandidate(
              source: c.source,
              id: c.id,
              title: c.title,
              originalTitle: c.originalTitle,
              year: c.year,
              summary: c.summary,
              posterUrl: normalizePublicArtworkUrl(c.posterUrl),
            ),
        ];
      }
    } catch (e) {
      appLogger.d('AggregatorScraperService: server search failed, checking local TMDB fallback: $e');
    } finally {
      serverProvider.close();
    }

    final localTmdb = await _createLocalTmdbProvider();
    if (localTmdb == null) return const [];
    try {
      return kind == 'show'
          ? await localTmdb.searchShow(trimmed, year: year)
          : await localTmdb.searchMovie(trimmed, year: year);
    } catch (_) {
      return const [];
    } finally {
      localTmdb.close();
    }
  }

  /// Binds a manually selected metadata candidate to [item] (stored only in aggregator cache).
  Future<AggregatorScrapedMeta?> bindManualCandidate(
    AggregatorVodItem item,
    ScrapedCandidate candidate, {
    required String kind,
  }) async {
    await warmCache();
    ScrapedTitle? work;
    final endpoint = ServerMetadataProvider.officialEndpoint(_sessionProvider?.call());
    final serverProvider = ServerMetadataProvider(
      serverUrl: endpoint.serverUrl,
      accessToken: endpoint.accessToken,
    );
    try {
      work = await serverProvider.workFor(provider: candidate.source, kind: kind, id: candidate.id);
    } catch (e) {
      appLogger.d('AggregatorScraperService: manual workFor failed: $e');
    } finally {
      serverProvider.close();
    }

    if (work == null && candidate.source == 'tmdb') {
      final localTmdb = await _createLocalTmdbProvider();
      if (localTmdb != null) {
        try {
          work = kind == 'show' ? await localTmdb.show(candidate.id) : await localTmdb.movie(candidate.id);
        } catch (_) {} finally {
          localTmdb.close();
        }
      }
    }

    final overrideKey = _itemOverrideKey(item);
    final meta = work != null
        ? AggregatorScrapedMeta.fromScrapedTitle(overrideKey, work, kind: kind, manualOverride: true)
        : AggregatorScrapedMeta(
            cacheKey: overrideKey,
            matched: true,
            source: candidate.source,
            externalId: candidate.id,
            kind: kind,
            title: candidate.title,
            originalTitle: candidate.originalTitle,
            year: candidate.year,
            summary: candidate.summary,
            posterUrl: normalizePublicArtworkUrl(candidate.posterUrl),
            manualOverride: true,
            updatedAt: DateTime.now().millisecondsSinceEpoch,
          );

    _putCache(overrideKey, meta);
    if (!_disposed) notifyListeners();
    return meta;
  }

  /// Removes a manual scrape override for [item].
  void clearManualMatch(AggregatorVodItem item) {
    final removedOverride = _cache.remove(_itemOverrideKey(item));
    final query = cleanVodTitle(item.vodName, rawYear: item.vodYear, typeName: item.typeName, remarks: item.vodRemarks);
    final removedAuto = _cache.remove(query.cacheKey);
    if (removedOverride != null || removedAuto != null) {
      _scheduleSave();
      if (!_disposed) notifyListeners();
    }
  }

  Future<AggregatorScrapedMeta?> _identifyQuery(CleanedVodQuery query, {bool forceRefresh = false}) {
    final existing = _inFlight[query.cacheKey];
    if (existing != null && !forceRefresh) return existing;

    final future = () async {
      try {
        if (_customIdentify != null) {
          final custom = await _customIdentify(query);
          final stored = custom ?? AggregatorScrapedMeta.miss(query.cacheKey);
          _putCache(query.cacheKey, stored);
          if (!_disposed && stored.matched) notifyListeners();
          return stored;
        }

        final endpoint = ServerMetadataProvider.officialEndpoint(_sessionProvider?.call());
        final serverProvider = ServerMetadataProvider(
          serverUrl: endpoint.serverUrl,
          accessToken: endpoint.accessToken,
        );
        try {
          final identified = await serverProvider.identify(
            title: query.title,
            year: query.year,
            kind: query.kind,
            isAnime: query.isAnime,
            allowKindChange: !query.strictKind,
            refresh: forceRefresh,
          );
          if (identified.matched &&
              identified.work != null &&
              isPlausibleAutoMatch(query, identified.work!)) {
            final meta = AggregatorScrapedMeta.fromScrapedTitle(
              query.cacheKey,
              identified.work!,
              kind: identified.kind,
            );
            _putCache(query.cacheKey, meta);
            if (!_disposed) notifyListeners();
            return meta;
          }
        } catch (e) {
          appLogger.d('AggregatorScraperService: server identify failed for "${query.title}": $e');
        } finally {
          serverProvider.close();
        }

        // Local TMDB fallback if user configured a personal TMDB key in ScraperSettings.
        final localTmdb = await _createLocalTmdbProvider();
        if (localTmdb != null) {
          try {
            final candidates = query.kind == 'show'
                ? await localTmdb.searchShow(query.title, year: query.year)
                : await localTmdb.searchMovie(query.title, year: query.year);
            if (candidates.isNotEmpty) {
              final best = candidates.first;
              final work = query.kind == 'show' ? await localTmdb.show(best.id) : await localTmdb.movie(best.id);
              if (isPlausibleAutoMatch(query, work)) {
                final meta = AggregatorScrapedMeta.fromScrapedTitle(query.cacheKey, work, kind: query.kind);
                _putCache(query.cacheKey, meta);
                if (!_disposed) notifyListeners();
                return meta;
              }
            }
          } catch (e) {
            appLogger.d('AggregatorScraperService: local TMDB fallback failed for "${query.title}": $e');
          } finally {
            localTmdb.close();
          }
        }

        final miss = AggregatorScrapedMeta.miss(query.cacheKey);
        _putCache(query.cacheKey, miss);
        return miss;
      } finally {
        unawaited(_inFlight.remove(query.cacheKey));
      }
    }();

    _inFlight[query.cacheKey] = future;
    return future;
  }

  Future<TmdbProvider?> _createLocalTmdbProvider() async {
    final store = _librarySettingsStore;
    if (store == null) return null;
    try {
      final settings = await store.loadScraper();
      if (!settings.hasTmdb) return null;
      return TmdbProvider(
        apiKey: settings.tmdbApiKey,
        language: settings.language,
        apiBase: settings.tmdbApiBase,
        imageBase: settings.tmdbImageBase,
      );
    } catch (_) {
      return null;
    }
  }

  void _putCache(String key, AggregatorScrapedMeta meta) {
    _cache.remove(key);
    _cache[key] = meta;
    _trimCache();
    _scheduleSave();
  }

  void _trimCache() {
    while (_cache.length > _maxCacheEntries) {
      _cache.remove(_cache.keys.first);
    }
  }

  void _scheduleSave() {
    if (_disableDiskCache || _disposed) return;
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(seconds: 2), () {
      unawaited(_flushCacheToDisk());
    });
  }

  Future<File?> _cacheFile() async {
    if (_disableDiskCache) return null;
    try {
      final root = _cacheDirectoryProvider != null
          ? await _cacheDirectoryProvider()
          : await getApplicationSupportDirectory();
      final dir = Directory(p.join(root.path, 'aggregator_cache'));
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      return File(p.join(dir.path, 'scrape_cache_v2.json'));
    } catch (_) {
      return null;
    }
  }

  Future<void> _flushCacheToDisk() async {
    final file = await _cacheFile();
    if (file == null) return;
    final tmp = File('${file.path}.tmp');
    try {
      final snapshot = [for (final entry in _cache.values) entry.toJson()];
      await tmp.writeAsString(jsonEncode(snapshot), flush: true);
      if (await file.exists()) await file.delete();
      await tmp.rename(file.path);
    } catch (e) {
      appLogger.d('AggregatorScraperService: failed to save scrape cache: $e');
      try {
        if (await tmp.exists()) await tmp.delete();
      } catch (_) {}
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _saveTimer?.cancel();
    _bgQueue.clear();
    _bgQueuedKeys.clear();
    super.dispose();
  }
}
