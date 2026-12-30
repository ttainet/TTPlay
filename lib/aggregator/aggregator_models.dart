import 'dart:convert';

import 'package:crypto/crypto.dart';

/// Categorization of aggregator VOD sources matching the curated TVBox PDF sections.
enum AggregatorSourceCategory {
  primary('primary', '已配置 · 主力聚合'),
  multiSubRepo('multi_sub', '多仓里的20个点播源'),
  backupRaw('backup_raw', '备用单源（原始地址）'),
  custom('custom', '自定义聚合源');

  const AggregatorSourceCategory(this.id, this.label);

  final String id;
  final String label;

  static AggregatorSourceCategory fromId(String? raw) {
    final normalized = raw?.trim().toLowerCase() ?? '';
    for (final value in values) {
      if (value.id == normalized) return value;
    }
    return AggregatorSourceCategory.custom;
  }
}

/// Standard HTTP API format exposed by a MacCMS / AppleCMS VOD endpoint.
enum AggregatorApiFormat {
  json('json', 'JSON'),
  xml('xml', 'XML');

  const AggregatorApiFormat(this.id, this.label);

  final String id;
  final String label;

  static AggregatorApiFormat fromId(String? raw) =>
      raw?.trim().toLowerCase() == 'xml' ? AggregatorApiFormat.xml : AggregatorApiFormat.json;
}

/// Controls how independent metadata scraping enhances poster cards.
enum AggregatorScrapePosterMode {
  fallback('fallback', '破图自动刮削补全'),
  prefer('prefer', '优先使用刮削海报'),
  off('off', '关闭卡片刮削');

  const AggregatorScrapePosterMode(this.id, this.label);

  final String id;
  final String label;

  static AggregatorScrapePosterMode fromId(String? raw) {
    final normalized = raw?.trim().toLowerCase() ?? '';
    for (final value in values) {
      if (value.id == normalized) return value;
    }
    return AggregatorScrapePosterMode.fallback;
  }
}

/// One configured aggregator subscription (TVBox multi-repo, single-repo, or direct MacCMS API).
class AggregatorSource {
  const AggregatorSource({
    required this.id,
    required this.name,
    required this.url,
    required this.category,
    this.enabled = true,
    this.sortOrder = 0,
    this.userAgent,
    this.referer,
    this.isPreset = false,
  });

  final String id;
  final String name;
  final String url;
  final AggregatorSourceCategory category;
  final bool enabled;
  final int sortOrder;
  final String? userAgent;
  final String? referer;
  final bool isPreset;

  static String customIdForUrl(String url) => 'agg-${sha256.convert(utf8.encode(url.trim())).toString().substring(0, 24)}';

  String get fingerprint => jsonEncode({
    'url': url.trim(),
    'ua': userAgent?.trim() ?? '',
    'ref': referer?.trim() ?? '',
  });

  AggregatorSource copyWith({
    String? id,
    String? name,
    String? url,
    AggregatorSourceCategory? category,
    bool? enabled,
    int? sortOrder,
    String? userAgent,
    bool clearUserAgent = false,
    String? referer,
    bool clearReferer = false,
    bool? isPreset,
  }) {
    return AggregatorSource(
      id: id ?? this.id,
      name: name ?? this.name,
      url: url ?? this.url,
      category: category ?? this.category,
      enabled: enabled ?? this.enabled,
      sortOrder: sortOrder ?? this.sortOrder,
      userAgent: clearUserAgent ? null : (userAgent ?? this.userAgent),
      referer: clearReferer ? null : (referer ?? this.referer),
      isPreset: isPreset ?? this.isPreset,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'url': url,
    'category': category.id,
    'enabled': enabled,
    'sort_order': sortOrder,
    if (userAgent != null && userAgent!.trim().isNotEmpty) 'user_agent': userAgent!.trim(),
    if (referer != null && referer!.trim().isNotEmpty) 'referer': referer!.trim(),
    'is_preset': isPreset,
  };

  factory AggregatorSource.fromJson(Map<String, dynamic> json) {
    String? opt(String key) {
      final raw = (json[key] as String?)?.trim();
      return (raw == null || raw.isEmpty) ? null : raw;
    }

    return AggregatorSource(
      id: (json['id'] as String? ?? '').trim(),
      name: (json['name'] as String? ?? '').trim(),
      url: (json['url'] as String? ?? '').trim(),
      category: AggregatorSourceCategory.fromId(json['category'] as String?),
      enabled: json['enabled'] != false,
      sortOrder: (json['sort_order'] as num?)?.toInt() ?? 0,
      userAgent: opt('user_agent'),
      referer: opt('referer'),
      isPreset: json['is_preset'] == true,
    );
  }
}

/// Optional JSON parse endpoint declared in a TVBox repo (`parses` with `type == 1`).
class AggregatorParseEndpoint {
  const AggregatorParseEndpoint({
    required this.name,
    required this.url,
    this.flags = const [],
  });

  final String name;
  final String url;
  final List<String> flags;

  Map<String, dynamic> toJson() => {
    'name': name,
    'url': url,
    if (flags.isNotEmpty) 'flags': flags,
  };

  factory AggregatorParseEndpoint.fromJson(Map<String, dynamic> json) {
    final rawFlags = json['flags'];
    return AggregatorParseEndpoint(
      name: (json['name'] as String? ?? '').trim(),
      url: (json['url'] as String? ?? '').trim(),
      flags: [
        if (rawFlags is List)
          for (final item in rawFlags)
            if ('$item'.trim().isNotEmpty) '$item'.trim(),
      ],
    );
  }
}

/// One standard HTTP MacCMS / AppleCMS VOD site extracted from a TVBox config.
class AggregatorCmsSite {
  const AggregatorCmsSite({
    required this.siteKey,
    required this.rawKey,
    required this.name,
    required this.api,
    required this.apiFormat,
    this.originRepoName,
    this.searchable = true,
    this.quickSearch = true,
    this.playUrl,
    this.allowedCategories = const [],
    this.headers = const {},
  });

  /// Normalized API URL used as the stable deduplication & probe key.
  final String siteKey;
  final String rawKey;
  final String name;
  final String api;
  final AggregatorApiFormat apiFormat;
  final String? originRepoName;
  final bool searchable;
  final bool quickSearch;
  final String? playUrl;
  final List<String> allowedCategories;
  final Map<String, String> headers;

  String get displayLabel {
    final base = '$name (${apiFormat.label})';
    final origin = originRepoName?.trim();
    if (origin == null || origin.isEmpty) return base;
    return '$base · $origin';
  }

  /// Normalizes a CMS API URL for deduplication (strips trailing slashes & `ac=list` query noise).
  static String normalizeApiKey(String rawUrl) {
    final trimmed = rawUrl.trim();
    final uri = Uri.tryParse(trimmed);
    if (uri == null) return trimmed.toLowerCase();
    final scheme = uri.scheme.toLowerCase();
    final host = uri.host.toLowerCase();
    final port = uri.hasPort &&
            !((scheme == 'http' && uri.port == 80) || (scheme == 'https' && uri.port == 443))
        ? ':${uri.port}'
        : '';
    var path = uri.path.replaceAll(RegExp(r'/+$'), '');
    if (path.isEmpty) path = '';
    final filteredQuery = Map<String, String>.from(uri.queryParameters)..remove('ac');
    final querySuffix = filteredQuery.isEmpty
        ? ''
        : '?${(filteredQuery.entries.toList()..sort((a, b) => a.key.compareTo(b.key))).map((e) => '${e.key}=${e.value}').join('&')}';
    return '$scheme://$host$port$path$querySuffix';
  }

  Map<String, dynamic> toJson() => {
    'site_key': siteKey,
    'raw_key': rawKey,
    'name': name,
    'api': api,
    'api_format': apiFormat.id,
    if (originRepoName != null && originRepoName!.isNotEmpty) 'origin_repo_name': originRepoName,
    'searchable': searchable,
    'quick_search': quickSearch,
    if (playUrl != null && playUrl!.isNotEmpty) 'play_url': playUrl,
    if (allowedCategories.isNotEmpty) 'allowed_categories': allowedCategories,
    if (headers.isNotEmpty) 'headers': headers,
  };

  factory AggregatorCmsSite.fromJson(Map<String, dynamic> json) {
    final api = (json['api'] as String? ?? '').trim();
    final rawKey = (json['raw_key'] as String? ?? '').trim();
    final siteKey = (json['site_key'] as String? ?? '').trim();
    final rawCats = json['allowed_categories'];
    final rawHeaders = json['headers'];
    return AggregatorCmsSite(
      siteKey: siteKey.isNotEmpty ? siteKey : normalizeApiKey(api),
      rawKey: rawKey.isNotEmpty ? rawKey : siteKey,
      name: (json['name'] as String? ?? '').trim(),
      api: api,
      apiFormat: AggregatorApiFormat.fromId(json['api_format'] as String?),
      originRepoName: (json['origin_repo_name'] as String?)?.trim(),
      searchable: json['searchable'] != false,
      quickSearch: json['quick_search'] != false,
      playUrl: (json['play_url'] as String?)?.trim(),
      allowedCategories: [
        if (rawCats is List)
          for (final item in rawCats)
            if ('$item'.trim().isNotEmpty) '$item'.trim(),
      ],
      headers: {
        if (rawHeaders is Map)
          for (final entry in rawHeaders.entries)
            if ('${entry.key}'.trim().isNotEmpty) '${entry.key}'.trim(): '${entry.value}',
      },
    );
  }
}

/// One resolved child warehouse (`子仓`) inside a multi-repo subscription.
class AggregatorSubRepo {
  const AggregatorSubRepo({
    required this.id,
    required this.name,
    required this.url,
    required this.sites,
    this.parses = const [],
    this.skippedIncompatibleCount = 0,
    this.dedupedCount = 0,
    this.error,
  });

  final String id;
  final String name;
  final String url;
  final List<AggregatorCmsSite> sites;
  final List<AggregatorParseEndpoint> parses;
  final int skippedIncompatibleCount;
  final int dedupedCount;
  final String? error;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'url': url,
    'sites': [for (final s in sites) s.toJson()],
    if (parses.isNotEmpty) 'parses': [for (final p in parses) p.toJson()],
    'skipped_incompatible_count': skippedIncompatibleCount,
    'deduped_count': dedupedCount,
    if (error != null && error!.isNotEmpty) 'error': error,
  };

  factory AggregatorSubRepo.fromJson(Map<String, dynamic> json) {
    final rawSites = json['sites'];
    final rawParses = json['parses'];
    return AggregatorSubRepo(
      id: (json['id'] as String? ?? '').trim(),
      name: (json['name'] as String? ?? '').trim(),
      url: (json['url'] as String? ?? '').trim(),
      sites: [
        if (rawSites is List)
          for (final item in rawSites)
            if (item is Map) AggregatorCmsSite.fromJson(Map<String, dynamic>.from(item)),
      ],
      parses: [
        if (rawParses is List)
          for (final item in rawParses)
            if (item is Map) AggregatorParseEndpoint.fromJson(Map<String, dynamic>.from(item)),
      ],
      skippedIncompatibleCount: (json['skipped_incompatible_count'] as num?)?.toInt() ?? 0,
      dedupedCount: (json['deduped_count'] as num?)?.toInt() ?? 0,
      error: (json['error'] as String?)?.trim(),
    );
  }
}

/// Complete resolved snapshot of one [AggregatorSource] (multi-repo or single-repo).
class AggregatorResolvedRepo {
  const AggregatorResolvedRepo({
    required this.sourceId,
    required this.fingerprint,
    required this.isMultiRepo,
    required this.subRepos,
    required this.allUniqueSites,
    required this.totalDedupedCount,
    required this.totalSkippedIncompatible,
    required this.cachedAt,
    this.parses = const [],
  });

  final String sourceId;
  final String fingerprint;
  final bool isMultiRepo;
  final List<AggregatorSubRepo> subRepos;
  final List<AggregatorCmsSite> allUniqueSites;
  final int totalDedupedCount;
  final int totalSkippedIncompatible;
  final DateTime cachedAt;
  final List<AggregatorParseEndpoint> parses;

  int get totalUniqueSites => allUniqueSites.length;

  Map<String, dynamic> toJson() => {
    'source_id': sourceId,
    'fingerprint': fingerprint,
    'is_multi_repo': isMultiRepo,
    'sub_repos': [for (final r in subRepos) r.toJson()],
    'all_unique_sites': [for (final s in allUniqueSites) s.toJson()],
    'total_deduped_count': totalDedupedCount,
    'total_skipped_incompatible': totalSkippedIncompatible,
    'cached_at': cachedAt.millisecondsSinceEpoch,
    if (parses.isNotEmpty) 'parses': [for (final p in parses) p.toJson()],
  };

  factory AggregatorResolvedRepo.fromJson(Map<String, dynamic> json) {
    final rawSub = json['sub_repos'];
    final rawSites = json['all_unique_sites'];
    final rawParses = json['parses'];
    return AggregatorResolvedRepo(
      sourceId: (json['source_id'] as String? ?? '').trim(),
      fingerprint: (json['fingerprint'] as String? ?? '').trim(),
      isMultiRepo: json['is_multi_repo'] == true,
      subRepos: [
        if (rawSub is List)
          for (final item in rawSub)
            if (item is Map) AggregatorSubRepo.fromJson(Map<String, dynamic>.from(item)),
      ],
      allUniqueSites: [
        if (rawSites is List)
          for (final item in rawSites)
            if (item is Map) AggregatorCmsSite.fromJson(Map<String, dynamic>.from(item)),
      ],
      totalDedupedCount: (json['total_deduped_count'] as num?)?.toInt() ?? 0,
      totalSkippedIncompatible: (json['total_skipped_incompatible'] as num?)?.toInt() ?? 0,
      cachedAt: DateTime.fromMillisecondsSinceEpoch((json['cached_at'] as num?)?.toInt() ?? 0),
      parses: [
        if (rawParses is List)
          for (final item in rawParses)
            if (item is Map) AggregatorParseEndpoint.fromJson(Map<String, dynamic>.from(item)),
      ],
    );
  }
}

/// Result of probing one CMS site for availability and latency.
class AggregatorSiteHealth {
  const AggregatorSiteHealth({
    required this.alive,
    this.latencyMs,
    required this.checkedAt,
    this.error,
  });

  final bool alive;
  final int? latencyMs;
  final DateTime checkedAt;
  final String? error;

  Map<String, dynamic> toJson() => {
    'alive': alive,
    if (latencyMs != null) 'latency_ms': latencyMs,
    'checked_at': checkedAt.millisecondsSinceEpoch,
    if (error != null && error!.isNotEmpty) 'error': error,
  };

  factory AggregatorSiteHealth.fromJson(Map<String, dynamic> json) => AggregatorSiteHealth(
    alive: json['alive'] == true,
    latencyMs: (json['latency_ms'] as num?)?.toInt(),
    checkedAt: DateTime.fromMillisecondsSinceEpoch((json['checked_at'] as num?)?.toInt() ?? 0),
    error: (json['error'] as String?)?.trim(),
  );
}

/// One VOD category chip returned by a CMS site (`class`).
class AggregatorCategory {
  const AggregatorCategory({
    required this.typeId,
    required this.typeName,
  });

  final String typeId;
  final String typeName;

  /// Leaf label for hierarchical names such as `电视剧/国产剧` -> `国产剧`.
  String get shortLabel {
    final trimmed = typeName.trim();
    final idx = trimmed.lastIndexOf('/');
    if (idx >= 0 && idx + 1 < trimmed.length) {
      return trimmed.substring(idx + 1).trim();
    }
    return trimmed;
  }
}

/// One playable episode inside an [AggregatorPlayRoute].
class AggregatorEpisode {
  const AggregatorEpisode({
    required this.name,
    required this.rawUrl,
    this.directUrl,
  });

  final String name;
  final String rawUrl;

  /// Unwrapped direct stream URL when [rawUrl] is directly playable or wraps an `.m3u8`/`.mp4` query parameter.
  final String? directUrl;

  String get effectiveUrl => (directUrl != null && directUrl!.isNotEmpty) ? directUrl! : rawUrl;
  bool get isDirectStream => directUrl != null && directUrl!.isNotEmpty;
}

/// One playback line (`vod_play_from` slot) containing episodes for a VOD item.
class AggregatorPlayRoute {
  const AggregatorPlayRoute({
    required this.routeName,
    required this.episodes,
    required this.isDirectPlayable,
  });

  final String routeName;
  final List<AggregatorEpisode> episodes;
  final bool isDirectPlayable;
}

/// One VOD work returned by a MacCMS/AppleCMS list, search, or detail endpoint.
class AggregatorVodItem {
  const AggregatorVodItem({
    required this.vodId,
    required this.siteKey,
    required this.siteName,
    required this.siteApi,
    required this.apiFormat,
    required this.vodName,
    this.vodSub,
    this.vodPic,
    this.vodRemarks,
    this.vodYear,
    this.typeId,
    this.typeName,
    this.vodArea,
    this.vodLang,
    this.vodActor,
    this.vodDirector,
    this.vodContent,
    this.vodScore,
    this.vodTime,
    this.playUrlPrefix,
    this.playRoutes = const [],
  });

  final String vodId;
  final String siteKey;
  final String siteName;
  final String siteApi;
  final AggregatorApiFormat apiFormat;
  final String vodName;
  final String? vodSub;
  final String? vodPic;
  final String? vodRemarks;
  final String? vodYear;
  final String? typeId;
  final String? typeName;
  final String? vodArea;
  final String? vodLang;
  final String? vodActor;
  final String? vodDirector;
  final String? vodContent;
  final String? vodScore;
  final String? vodTime;
  final String? playUrlPrefix;
  final List<AggregatorPlayRoute> playRoutes;

  String get uniqueKey => '$siteKey::$vodId';

  String get shortTypeName {
    final raw = typeName?.trim() ?? '';
    final idx = raw.lastIndexOf('/');
    if (idx >= 0 && idx + 1 < raw.length) {
      return raw.substring(idx + 1).trim();
    }
    return raw;
  }

  /// Concise card subtitle matching the reference design: `2026 · 国产剧 · 🐍|索尼|高清`.
  String get cardSubtitle {
    final parts = <String>[
      if (vodYear != null && vodYear!.trim().isNotEmpty && vodYear!.trim() != '0') vodYear!.trim(),
      if (shortTypeName.isNotEmpty) shortTypeName,
      if (siteName.trim().isNotEmpty) siteName.trim(),
    ];
    return parts.join(' · ');
  }

  bool get hasPlayableRoutes => playRoutes.any((r) => r.episodes.isNotEmpty);

  AggregatorVodItem copyWith({
    String? vodPic,
    String? vodRemarks,
    String? vodYear,
    String? typeId,
    String? typeName,
    String? vodArea,
    String? vodLang,
    String? vodActor,
    String? vodDirector,
    String? vodContent,
    String? vodScore,
    String? vodTime,
    String? playUrlPrefix,
    List<AggregatorPlayRoute>? playRoutes,
  }) {
    return AggregatorVodItem(
      vodId: vodId,
      siteKey: siteKey,
      siteName: siteName,
      siteApi: siteApi,
      apiFormat: apiFormat,
      vodName: vodName,
      vodSub: vodSub,
      vodPic: vodPic ?? this.vodPic,
      vodRemarks: vodRemarks ?? this.vodRemarks,
      vodYear: vodYear ?? this.vodYear,
      typeId: typeId ?? this.typeId,
      typeName: typeName ?? this.typeName,
      vodArea: vodArea ?? this.vodArea,
      vodLang: vodLang ?? this.vodLang,
      vodActor: vodActor ?? this.vodActor,
      vodDirector: vodDirector ?? this.vodDirector,
      vodContent: vodContent ?? this.vodContent,
      vodScore: vodScore ?? this.vodScore,
      vodTime: vodTime ?? this.vodTime,
      playUrlPrefix: playUrlPrefix ?? this.playUrlPrefix,
      playRoutes: playRoutes ?? this.playRoutes,
    );
  }
}

/// Paginated VOD query result from a CMS site.
class AggregatorVodPage {
  const AggregatorVodPage({
    required this.items,
    required this.page,
    required this.pageCount,
    this.total,
    this.categories = const [],
  });

  final List<AggregatorVodItem> items;
  final int page;
  final int pageCount;
  final int? total;
  final List<AggregatorCategory> categories;

  bool get hasMore => page < pageCount && items.isNotEmpty;
}

/// Synced favorite entry stored independently of the media library.
class AggregatorFavoriteItem {
  const AggregatorFavoriteItem({
    required this.key,
    required this.vodId,
    required this.siteKey,
    required this.siteName,
    required this.siteApi,
    required this.apiFormat,
    required this.vodName,
    this.vodPic,
    this.vodRemarks,
    this.vodYear,
    this.typeName,
    required this.updatedAt,
  });

  final String key;
  final String vodId;
  final String siteKey;
  final String siteName;
  final String siteApi;
  final AggregatorApiFormat apiFormat;
  final String vodName;
  final String? vodPic;
  final String? vodRemarks;
  final String? vodYear;
  final String? typeName;
  final int updatedAt;

  static String storageKeyFor(String siteKey, String vodId) =>
      sha256.convert(utf8.encode('$siteKey::$vodId')).toString().substring(0, 24);

  AggregatorVodItem toVodItem() => AggregatorVodItem(
    vodId: vodId,
    siteKey: siteKey,
    siteName: siteName,
    siteApi: siteApi,
    apiFormat: apiFormat,
    vodName: vodName,
    vodPic: vodPic,
    vodRemarks: vodRemarks,
    vodYear: vodYear,
    typeName: typeName,
  );

  Map<String, dynamic> toJson() => {
    'key': key,
    'vod_id': vodId,
    'site_key': siteKey,
    'site_name': siteName,
    'site_api': siteApi,
    'api_format': apiFormat.id,
    'vod_name': vodName,
    if (vodPic != null && vodPic!.isNotEmpty) 'vod_pic': vodPic,
    if (vodRemarks != null && vodRemarks!.isNotEmpty) 'vod_remarks': vodRemarks,
    if (vodYear != null && vodYear!.isNotEmpty) 'vod_year': vodYear,
    if (typeName != null && typeName!.isNotEmpty) 'type_name': typeName,
    'updated_at': updatedAt,
  };

  factory AggregatorFavoriteItem.fromJson(Map<String, dynamic> json) => AggregatorFavoriteItem(
    key: (json['key'] as String? ?? '').trim(),
    vodId: (json['vod_id'] as String? ?? '').trim(),
    siteKey: (json['site_key'] as String? ?? '').trim(),
    siteName: (json['site_name'] as String? ?? '').trim(),
    siteApi: (json['site_api'] as String? ?? '').trim(),
    apiFormat: AggregatorApiFormat.fromId(json['api_format'] as String?),
    vodName: (json['vod_name'] as String? ?? '').trim(),
    vodPic: (json['vod_pic'] as String?)?.trim(),
    vodRemarks: (json['vod_remarks'] as String?)?.trim(),
    vodYear: (json['vod_year'] as String?)?.trim(),
    typeName: (json['type_name'] as String?)?.trim(),
    updatedAt: (json['updated_at'] as num?)?.toInt() ?? 0,
  );
}

/// Independent VOD watch history / resume record synced via SyncConfigStore.
class AggregatorWatchProgress {
  const AggregatorWatchProgress({
    required this.key,
    required this.vodId,
    required this.siteKey,
    required this.siteName,
    required this.siteApi,
    required this.apiFormat,
    required this.vodName,
    this.vodPic,
    this.vodYear,
    this.typeName,
    required this.routeName,
    required this.episodeIndex,
    required this.episodeName,
    required this.positionMs,
    required this.durationMs,
    required this.updatedAt,
  });

  final String key;
  final String vodId;
  final String siteKey;
  final String siteName;
  final String siteApi;
  final AggregatorApiFormat apiFormat;
  final String vodName;
  final String? vodPic;
  final String? vodYear;
  final String? typeName;
  final String routeName;
  final int episodeIndex;
  final String episodeName;
  final int positionMs;
  final int durationMs;
  final int updatedAt;

  AggregatorVodItem toVodItem() => AggregatorVodItem(
    vodId: vodId,
    siteKey: siteKey,
    siteName: siteName,
    siteApi: siteApi,
    apiFormat: apiFormat,
    vodName: vodName,
    vodPic: vodPic,
    vodRemarks: episodeName.isNotEmpty ? '看到 $episodeName' : null,
    vodYear: vodYear,
    typeName: typeName,
  );

  Map<String, dynamic> toJson() => {
    'key': key,
    'vod_id': vodId,
    'site_key': siteKey,
    'site_name': siteName,
    'site_api': siteApi,
    'api_format': apiFormat.id,
    'vod_name': vodName,
    if (vodPic != null && vodPic!.isNotEmpty) 'vod_pic': vodPic,
    if (vodYear != null && vodYear!.isNotEmpty) 'vod_year': vodYear,
    if (typeName != null && typeName!.isNotEmpty) 'type_name': typeName,
    'route_name': routeName,
    'episode_index': episodeIndex,
    'episode_name': episodeName,
    'position_ms': positionMs,
    'duration_ms': durationMs,
    'updated_at': updatedAt,
  };

  factory AggregatorWatchProgress.fromJson(Map<String, dynamic> json) => AggregatorWatchProgress(
    key: (json['key'] as String? ?? '').trim(),
    vodId: (json['vod_id'] as String? ?? '').trim(),
    siteKey: (json['site_key'] as String? ?? '').trim(),
    siteName: (json['site_name'] as String? ?? '').trim(),
    siteApi: (json['site_api'] as String? ?? '').trim(),
    apiFormat: AggregatorApiFormat.fromId(json['api_format'] as String?),
    vodName: (json['vod_name'] as String? ?? '').trim(),
    vodPic: (json['vod_pic'] as String?)?.trim(),
    vodYear: (json['vod_year'] as String?)?.trim(),
    typeName: (json['type_name'] as String?)?.trim(),
    routeName: (json['route_name'] as String? ?? '').trim(),
    episodeIndex: (json['episode_index'] as num?)?.toInt() ?? 0,
    episodeName: (json['episode_name'] as String? ?? '').trim(),
    positionMs: (json['position_ms'] as num?)?.toInt() ?? 0,
    durationMs: (json['duration_ms'] as num?)?.toInt() ?? 0,
    updatedAt: (json['updated_at'] as num?)?.toInt() ?? 0,
  );
}
