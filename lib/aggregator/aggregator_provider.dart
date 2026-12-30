import 'dart:async';
import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:drift/drift.dart' show TableUpdateQuery;
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../database/app_database.dart';
import '../models/sync_config_entry.dart';
import '../services/sync_config_store.dart';
import '../utils/app_logger.dart';
import 'aggregator_cache.dart';
import 'aggregator_models.dart';
import 'aggregator_presets.dart';
import 'aggregator_scraper_service.dart';
import 'cms_api_client.dart';
import 'tvbox_config_parser.dart';

/// Manages TVBox / MacCMS VOD aggregator sources, multi-repo & site resolution,
/// health probing, browsing/search pagination, favorites, watch progress, and
/// cloud-synced configuration via [SyncConfigStore] (independent of Media Library).
class AggregatorProvider extends ChangeNotifier {
  static const String _prefsLocalCustomSourcesKey = 'aggregator_custom_sources_v1';
  static const String _prefsLocalStateKey = 'aggregator_state_v1';
  static const String _prefsLocalFavoritesKey = 'aggregator_favorites_v1';
  static const String _prefsLocalHistoryKey = 'aggregator_history_v1';

  static const String specialCategoryFavorites = '__agg_favorites__';
  static const String specialCategoryHistory = '__agg_history__';

  AggregatorProvider({
    this._syncConfigStore,
    this._database,
    http.Client Function()? httpClientFactory,
    AggregatorCache? cache,
    AggregatorScraperService? scraperService,
    CmsApiClient? cmsApiClient,
  }) : _httpClientFactory = httpClientFactory ?? http.Client.new,
       _cache = cache ?? AggregatorCache.createDefault(),
       _cmsClient = cmsApiClient ?? CmsApiClient(httpClientFactory: httpClientFactory),
       scraper = scraperService ?? AggregatorScraperService(),
       _ownsScraper = scraperService == null {
    _syncSub = _syncConfigStore?.changes.listen(_handleSyncConfigChange);
    _settingsTableSub = _database
        ?.tableUpdates(const TableUpdateQuery.onTableName('library_settings'))
        .listen((_) {
          if (!_ignoringDbReload) {
            unawaited(_reloadConfigFromStore());
          }
        });
  }

  final SyncConfigStore? _syncConfigStore;
  final AppDatabase? _database;
  final http.Client Function() _httpClientFactory;
  final AggregatorCache _cache;
  final CmsApiClient _cmsClient;
  final AggregatorScraperService scraper;
  final bool _ownsScraper;

  StreamSubscription<SyncConfigChange>? _syncSub;
  StreamSubscription<Object?>? _settingsTableSub;

  bool _disposed = false;
  bool _initialized = false;
  bool _ignoringDbReload = false;
  bool _cloudMode = false;
  String _accountScopeKey = '';

  // Persisted / synced configuration state
  final Set<String> _disabledPresetIds = {};
  final List<AggregatorSource> _customSources = [];
  String? _selectedSourceId;
  String? _selectedSubRepoUrl; // null => 全部子仓聚合
  String? _selectedSiteKey;
  bool _aggregateSearch = true;
  AggregatorScrapePosterMode _scrapePosterMode = AggregatorScrapePosterMode.fallback;

  final Map<String, AggregatorFavoriteItem> _favorites = {};
  final Map<String, AggregatorWatchProgress> _history = {};

  // Runtime resolved repo / health / browse / search state
  final Map<String, AggregatorResolvedRepo> _resolvedRepos = {};
  final Map<String, AggregatorSiteHealth> _healthBySiteKey = {};
  final Map<String, List<AggregatorCategory>> _categoriesBySiteKey = {};
  final Set<String> _loadingRepoIds = {};
  final Map<String, String?> _repoErrorBySourceId = {};
  final Map<String, ({int completed, int total})> _repoProgressBySourceId = {};

  bool _probing = false;
  int _probeCompleted = 0;
  int _probeTotal = 0;
  int _probeAliveCount = 0;
  int _probeGeneration = 0;

  String? _selectedCategoryId; // null => 全部, specialCategoryFavorites, specialCategoryHistory, or CMS type_id
  String _searchQuery = '';
  bool _isSearchActive = false;
  List<AggregatorVodItem> _items = const [];
  int _currentPage = 1;
  int _pageCount = 1;
  bool _loadingItems = false;
  bool _loadingMore = false;
  String? _itemsError;
  int _browseGeneration = 0;
  int _searchGeneration = 0;

  // Public getters
  bool get isInitialized => _initialized;
  bool get isCloudMode => _cloudMode;
  bool get aggregateSearch => _aggregateSearch;
  AggregatorScrapePosterMode get scrapePosterMode => _scrapePosterMode;

  /// All sources (PDF presets + custom sources), sorted by category and sortOrder.
  List<AggregatorSource> get allSources {
    final merged = <AggregatorSource>[
      for (final preset in AggregatorPresets.all)
        preset.copyWith(enabled: !_disabledPresetIds.contains(preset.id)),
      ..._customSources,
    ];
    merged.sort((a, b) {
      final catCmp = a.category.index.compareTo(b.category.index);
      if (catCmp != 0) return catCmp;
      return a.sortOrder.compareTo(b.sortOrder);
    });
    return List<AggregatorSource>.unmodifiable(merged);
  }

  /// Enabled sources available for browsing in Dropdown 1.
  List<AggregatorSource> get enabledSources =>
      List<AggregatorSource>.unmodifiable(allSources.where((s) => s.enabled));

  bool get hasSources => enabledSources.isNotEmpty;

  AggregatorSource? get activeSource {
    final enabled = enabledSources;
    if (enabled.isEmpty) return null;
    if (_selectedSourceId != null) {
      final found = enabled.firstWhereOrNull((s) => s.id == _selectedSourceId);
      if (found != null) return found;
    }
    return enabled.firstWhereOrNull((s) => s.id == AggregatorPresets.defaultSourceId) ?? enabled.first;
  }

  AggregatorResolvedRepo? get activeResolvedRepo {
    final src = activeSource;
    return src == null ? null : _resolvedRepos[src.id];
  }

  bool get isLoadingActiveRepo {
    final src = activeSource;
    return src != null && _loadingRepoIds.contains(src.id);
  }

  String? get activeRepoError {
    final src = activeSource;
    return src == null ? null : _repoErrorBySourceId[src.id];
  }

  ({int completed, int total})? get activeRepoProgress {
    final src = activeSource;
    return src == null ? null : _repoProgressBySourceId[src.id];
  }

  String? get selectedSubRepoUrl => _selectedSubRepoUrl;

  /// Sites belonging to the active sub-repo (or all deduplicated sites when `_selectedSubRepoUrl == null`),
  /// sorted with verified-alive sites first (by lowest latency), then unprobed, then dead.
  List<AggregatorCmsSite> get activeSubRepoSites {
    final repo = activeResolvedRepo;
    if (repo == null) return const [];
    final List<AggregatorCmsSite> raw;
    if (!repo.isMultiRepo || _selectedSubRepoUrl == null) {
      raw = repo.allUniqueSites;
    } else {
      final sub = repo.subRepos.firstWhereOrNull((r) => r.url == _selectedSubRepoUrl);
      raw = sub?.sites ?? repo.allUniqueSites;
    }
    final sorted = List<AggregatorCmsSite>.of(raw);
    sorted.sort((a, b) {
      final ha = _healthBySiteKey[a.siteKey];
      final hb = _healthBySiteKey[b.siteKey];
      final ra = ha == null ? 1 : (ha.alive ? 0 : 2);
      final rb = hb == null ? 1 : (hb.alive ? 0 : 2);
      if (ra != rb) return ra.compareTo(rb);
      if (ra == 0) {
        return (ha?.latencyMs ?? 99999).compareTo(hb?.latencyMs ?? 99999);
      }
      return 0;
    });
    return List<AggregatorCmsSite>.unmodifiable(sorted);
  }

  AggregatorCmsSite? get activeSite {
    final sites = activeSubRepoSites;
    if (sites.isEmpty) return null;
    if (_selectedSiteKey != null) {
      final exact = sites.firstWhereOrNull((s) => s.siteKey == _selectedSiteKey);
      if (exact != null) return exact;
    }
    return sites.first;
  }

  AggregatorSiteHealth? healthForSite(String siteKey) => _healthBySiteKey[siteKey];

  bool get isProbing => _probing;
  int get probeCompleted => _probeCompleted;
  int get probeTotal => _probeTotal;
  int get probeAliveCount => _probeAliveCount;

  List<AggregatorCategory> get activeCategories {
    final site = activeSite;
    if (site == null) return const [];
    return _categoriesBySiteKey[site.siteKey] ?? const [];
  }

  String? get selectedCategoryId => _selectedCategoryId;
  String get searchQuery => _searchQuery;
  bool get isSearchActive => _isSearchActive;
  bool get isLoadingItems => _loadingItems;
  bool get isLoadingMore => _loadingMore;
  bool get hasMoreItems => !_isSearchActive && _selectedCategoryId != specialCategoryFavorites && _selectedCategoryId != specialCategoryHistory && _currentPage < _pageCount;
  String? get itemsError => _itemsError;

  List<AggregatorVodItem> get visibleItems {
    if (_selectedCategoryId == specialCategoryFavorites) {
      final favs = _favorites.values.toList()..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      return [for (final f in favs) f.toVodItem()];
    }
    if (_selectedCategoryId == specialCategoryHistory) {
      final hist = _history.values.toList()..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      return [for (final h in hist) h.toVodItem()];
    }
    return List<AggregatorVodItem>.unmodifiable(_items);
  }

  int get favoritesCount => _favorites.length;
  int get historyCount => _history.length;

  bool isFavorite(AggregatorVodItem item) =>
      _favorites.containsKey(AggregatorFavoriteItem.storageKeyFor(item.siteKey, item.vodId));

  AggregatorWatchProgress? watchProgressFor(AggregatorVodItem item) =>
      _history[AggregatorFavoriteItem.storageKeyFor(item.siteKey, item.vodId)];

  // ─── Initialization & Session Scope ──────────────────────────────────────

  Future<void> initialize() async {
    await scraper.warmCache();
    final cachedHealth = await _cache.readSiteHealth();
    if (!_disposed && cachedHealth.isNotEmpty) {
      _healthBySiteKey.addAll(cachedHealth);
    }
    await _reloadConfigFromStore();
    _initialized = true;
    if (!_disposed) notifyListeners();
  }

  Future<void> setSessionScope({required bool isSelfHosted, String? accountScopeKey}) async {
    final trimmed = accountScopeKey?.trim() ?? '';
    if (_cloudMode == isSelfHosted && _accountScopeKey == trimmed) return;
    _cloudMode = isSelfHosted;
    _accountScopeKey = trimmed;
    await _reloadConfigFromStore();
  }

  Future<void> _reloadConfigFromStore() async {
    if (_disposed) return;
    final store = _syncConfigStore;
    if (store != null) {
      try {
        final prefsMap = await store.readRaw(SyncConfigScope.account, SyncConfigNamespaces.aggregatorPrefs, 'state');
        final rawSources = await store.listRawByNamespace(
          SyncConfigScope.account,
          SyncConfigNamespaces.aggregatorSources,
        );
        final rawFavs = await store.listRawByNamespace(
          SyncConfigScope.account,
          SyncConfigNamespaces.aggregatorFavorites,
        );
        final rawHist = await store.listRawByNamespace(
          SyncConfigScope.account,
          SyncConfigNamespaces.aggregatorHistory,
        );
        if (_disposed) return;
        _applyLoadedState(prefsMap: prefsMap, rawSources: rawSources, rawFavorites: rawFavs, rawHistory: rawHist);
      } catch (e) {
        appLogger.w('AggregatorProvider: failed to reload from SyncConfigStore: $e');
      }
    } else {
      final prefs = await SharedPreferences.getInstance();
      if (_disposed) return;
      Map<String, dynamic>? decodeMap(String? raw) {
        if (raw == null || raw.trim().isEmpty) return null;
        try {
          final d = jsonDecode(raw);
          return d is Map ? Map<String, dynamic>.from(d) : null;
        } catch (_) {
          return null;
        }
      }

      final stateMap = decodeMap(prefs.getString(_prefsLocalStateKey));
      final sourcesMap = decodeMap(prefs.getString(_prefsLocalCustomSourcesKey)) ?? const {};
      final favsMap = decodeMap(prefs.getString(_prefsLocalFavoritesKey)) ?? const {};
      final histMap = decodeMap(prefs.getString(_prefsLocalHistoryKey)) ?? const {};

      Map<String, Map<String, dynamic>> toNested(Map<String, dynamic> src) => {
        for (final e in src.entries)
          if (e.value is Map) e.key: Map<String, dynamic>.from(e.value as Map),
      };

      _applyLoadedState(
        prefsMap: stateMap,
        rawSources: toNested(sourcesMap),
        rawFavorites: toNested(favsMap),
        rawHistory: toNested(histMap),
      );
    }

    if (!_disposed) notifyListeners();
  }

  void _applyLoadedState({
    required Map<String, dynamic>? prefsMap,
    required Map<String, Map<String, dynamic>> rawSources,
    required Map<String, Map<String, dynamic>> rawFavorites,
    required Map<String, Map<String, dynamic>> rawHistory,
  }) {
    _disabledPresetIds.clear();
    if (prefsMap != null) {
      final disabled = prefsMap['disabled_preset_ids'];
      if (disabled is List) {
        for (final id in disabled) {
          if ('$id'.trim().isNotEmpty) _disabledPresetIds.add('$id'.trim());
        }
      }
      final selSource = (prefsMap['selected_source_id'] as String?)?.trim();
      if (selSource != null && selSource.isNotEmpty) _selectedSourceId = selSource;
      final selSub = (prefsMap['selected_sub_repo_url'] as String?)?.trim();
      _selectedSubRepoUrl = (selSub == null || selSub.isEmpty) ? null : selSub;
      final selSite = (prefsMap['selected_site_key'] as String?)?.trim();
      if (selSite != null && selSite.isNotEmpty) _selectedSiteKey = selSite;
      if (prefsMap['aggregate_search'] is bool) {
        _aggregateSearch = prefsMap['aggregate_search'] as bool;
      }
      if (prefsMap['scrape_poster_mode'] is String) {
        _scrapePosterMode = AggregatorScrapePosterMode.fromId(prefsMap['scrape_poster_mode'] as String);
      }
    }

    _customSources.clear();
    for (final map in rawSources.values) {
      final parsed = AggregatorSource.fromJson(map);
      if (parsed.id.isNotEmpty && parsed.url.isNotEmpty && !parsed.isPreset) {
        _customSources.add(parsed);
      }
    }

    _favorites.clear();
    for (final entry in rawFavorites.entries) {
      final fav = AggregatorFavoriteItem.fromJson(entry.value);
      if (fav.vodId.isNotEmpty && fav.siteApi.isNotEmpty) {
        _favorites[fav.key.isNotEmpty ? fav.key : entry.key] = fav;
      }
    }

    _history.clear();
    for (final entry in rawHistory.entries) {
      final item = AggregatorWatchProgress.fromJson(entry.value);
      if (item.vodId.isNotEmpty && item.siteApi.isNotEmpty) {
        _history[item.key.isNotEmpty ? item.key : entry.key] = item;
      }
    }
  }

  void _handleSyncConfigChange(SyncConfigChange change) {
    if (!change.fromRemote || _disposed) return;
    if (change.namespace == SyncConfigNamespaces.aggregatorSources ||
        change.namespace == SyncConfigNamespaces.aggregatorPrefs ||
        change.namespace == SyncConfigNamespaces.aggregatorFavorites ||
        change.namespace == SyncConfigNamespaces.aggregatorHistory) {
      unawaited(_reloadConfigFromStore());
    }
  }

  Future<void> _persistPrefs() async {
    final payload = <String, dynamic>{
      'disabled_preset_ids': _disabledPresetIds.toList()..sort(),
      if (_selectedSourceId != null) 'selected_source_id': _selectedSourceId,
      'selected_sub_repo_url': _selectedSubRepoUrl ?? '',
      if (_selectedSiteKey != null) 'selected_site_key': _selectedSiteKey,
      'aggregate_search': _aggregateSearch,
      'scrape_poster_mode': _scrapePosterMode.id,
    };
    final store = _syncConfigStore;
    if (store != null) {
      _ignoringDbReload = true;
      try {
        await store.writeRaw(
          scope: SyncConfigScope.account,
          namespace: SyncConfigNamespaces.aggregatorPrefs,
          itemKey: 'state',
          value: payload,
        );
      } finally {
        _ignoringDbReload = false;
      }
    } else {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsLocalStateKey, jsonEncode(payload));
    }
  }

  Future<void> _persistLocalFallbackSources() async {
    final prefs = await SharedPreferences.getInstance();
    final map = <String, dynamic>{for (final s in _customSources) s.id: s.toJson()};
    await prefs.setString(_prefsLocalCustomSourcesKey, jsonEncode(map));
  }

  // ─── Source CRUD & Preset Controls ───────────────────────────────────────

  Future<void> setPresetEnabled(String presetId, bool enabled) async {
    if (enabled) {
      _disabledPresetIds.remove(presetId);
    } else {
      _disabledPresetIds.add(presetId);
    }
    if (!_disposed) notifyListeners();
    await _persistPrefs();
  }

  Future<void> setCategoryEnabled(AggregatorSourceCategory category, bool enabled) async {
    for (final preset in AggregatorPresets.all) {
      if (preset.category == category) {
        if (enabled) {
          _disabledPresetIds.remove(preset.id);
        } else {
          _disabledPresetIds.add(preset.id);
        }
      }
    }
    if (!_disposed) notifyListeners();
    await _persistPrefs();
  }

  Future<void> restoreAllPresets() async {
    _disabledPresetIds.clear();
    if (!_disposed) notifyListeners();
    await _persistPrefs();
  }

  Future<void> upsertCustomSource(AggregatorSource source) async {
    final clean = source.copyWith(isPreset: false, category: AggregatorSourceCategory.custom);
    final idx = _customSources.indexWhere((s) => s.id == clean.id);
    if (idx >= 0) {
      if (_customSources[idx].fingerprint != clean.fingerprint) {
        _resolvedRepos.remove(clean.id);
        unawaited(_cache.deleteRepo(clean.id));
      }
      _customSources[idx] = clean;
    } else {
      _customSources.add(clean);
    }
    if (!_disposed) notifyListeners();

    final store = _syncConfigStore;
    if (store != null) {
      _ignoringDbReload = true;
      try {
        await store.writeRaw(
          scope: SyncConfigScope.account,
          namespace: SyncConfigNamespaces.aggregatorSources,
          itemKey: clean.id,
          value: clean.toJson(),
        );
      } finally {
        _ignoringDbReload = false;
      }
    } else {
      await _persistLocalFallbackSources();
    }
  }

  Future<void> removeCustomSource(String sourceId) async {
    _customSources.removeWhere((s) => s.id == sourceId);
    _resolvedRepos.remove(sourceId);
    unawaited(_cache.deleteRepo(sourceId));
    if (_selectedSourceId == sourceId) {
      _selectedSourceId = null;
      _selectedSubRepoUrl = null;
      _selectedSiteKey = null;
    }
    if (!_disposed) notifyListeners();

    final store = _syncConfigStore;
    if (store != null) {
      _ignoringDbReload = true;
      try {
        await store.delete(
          scope: SyncConfigScope.account,
          namespace: SyncConfigNamespaces.aggregatorSources,
          itemKey: sourceId,
        );
      } finally {
        _ignoringDbReload = false;
      }
    } else {
      await _persistLocalFallbackSources();
    }
  }

  Future<AggregatorResolvedRepo> previewAndValidateSource(AggregatorSource candidate) {
    final client = _httpClientFactory();
    return TvboxConfigParser.fetchAndResolve(candidate, client: client).whenComplete(client.close);
  }

  // ─── Selection, Repo Loading & Probing ───────────────────────────────────

  Future<void> selectSource(String sourceId, {bool loadNow = true}) async {
    if (_selectedSourceId == sourceId && _resolvedRepos.containsKey(sourceId)) return;
    _selectedSourceId = sourceId;
    _selectedSubRepoUrl = null;
    _selectedSiteKey = null;
    _selectedCategoryId = null;
    _isSearchActive = false;
    _searchQuery = '';
    _items = const [];
    _itemsError = null;
    if (!_disposed) notifyListeners();
    unawaited(_persistPrefs());
    if (loadNow) {
      final target = activeSource;
      if (target != null) {
        await ensureRepoLoaded(target);
      }
    }
  }

  Future<void> selectSubRepo(String? subRepoUrl) async {
    if (_selectedSubRepoUrl == subRepoUrl) return;
    _selectedSubRepoUrl = subRepoUrl;
    _selectedSiteKey = null;
    _selectedCategoryId = null;
    _isSearchActive = false;
    _items = const [];
    _itemsError = null;
    if (!_disposed) notifyListeners();
    unawaited(_persistPrefs());
    await loadCurrentSitePage(reset: true);
  }

  Future<void> selectSite(String siteKey) async {
    if (_selectedSiteKey == siteKey && _items.isNotEmpty && !_isSearchActive) return;
    _selectedSiteKey = siteKey;
    _selectedCategoryId = null;
    _isSearchActive = false;
    _items = const [];
    _itemsError = null;
    if (!_disposed) notifyListeners();
    unawaited(_persistPrefs());
    await loadCurrentSitePage(reset: true);
  }

  Future<void> selectCategory(String? categoryId) async {
    if (_selectedCategoryId == categoryId && !_isSearchActive) return;
    _selectedCategoryId = categoryId;
    _isSearchActive = false;
    _itemsError = null;
    if (categoryId == specialCategoryFavorites || categoryId == specialCategoryHistory) {
      if (!_disposed) notifyListeners();
      return;
    }
    _items = const [];
    if (!_disposed) notifyListeners();
    await loadCurrentSitePage(reset: true);
  }

  void setAggregateSearch(bool value) {
    if (_aggregateSearch == value) return;
    _aggregateSearch = value;
    if (!_disposed) notifyListeners();
    unawaited(_persistPrefs());
  }

  void setScrapePosterMode(AggregatorScrapePosterMode mode) {
    if (_scrapePosterMode == mode) return;
    _scrapePosterMode = mode;
    if (!_disposed) notifyListeners();
    unawaited(_persistPrefs());
  }

  /// Ensures [source] is resolved (warming from disk cache first, then refreshing from network if needed).
  Future<void> ensureRepoLoaded(AggregatorSource source, {bool forceRefresh = false}) async {
    if (!forceRefresh && _resolvedRepos.containsKey(source.id)) {
      if (_items.isEmpty && !_loadingItems && !_isSearchActive) {
        await loadCurrentSitePage(reset: true, autoFallbackOnFailure: true);
      }
      return;
    }
    if (_loadingRepoIds.contains(source.id) && !forceRefresh) return;

    _loadingRepoIds.add(source.id);
    _repoErrorBySourceId[source.id] = null;
    if (!_disposed) notifyListeners();

    if (!forceRefresh && !_resolvedRepos.containsKey(source.id)) {
      final cached = await _cache.readRepo(sourceId: source.id, expectedFingerprint: source.fingerprint);
      if (!_disposed && cached != null && cached.allUniqueSites.isNotEmpty) {
        _resolvedRepos[source.id] = cached;
        _loadingRepoIds.remove(source.id);
        notifyListeners();
        await loadCurrentSitePage(reset: true, autoFallbackOnFailure: true);
        return;
      }
    }

    final client = _httpClientFactory();
    try {
      final resolved = await TvboxConfigParser.fetchAndResolve(
        source,
        client: client,
        onSubRepoProgress: (completed, total) {
          if (_disposed) return;
          _repoProgressBySourceId[source.id] = (completed: completed, total: total);
          notifyListeners();
        },
      );
      if (_disposed) return;
      _resolvedRepos[source.id] = resolved;
      _repoErrorBySourceId[source.id] = null;
      unawaited(_cache.writeRepo(resolved));
    } catch (e) {
      if (_disposed) return;
      _repoErrorBySourceId[source.id] = e is FormatException ? e.message : '$e';
    } finally {
      client.close();
      _loadingRepoIds.remove(source.id);
      _repoProgressBySourceId.remove(source.id);
      if (!_disposed) notifyListeners();
    }

    if (!_disposed && activeSource?.id == source.id && activeSite != null) {
      await loadCurrentSitePage(reset: true, autoFallbackOnFailure: true);
    }
  }

  /// Loads page 1 (or next page) of the active CMS site.
  Future<void> loadCurrentSitePage({bool reset = false, bool autoFallbackOnFailure = false}) async {
    final site = activeSite;
    if (site == null) return;
    // Pin the currently loaded site so background sorting during probing cannot
    // cause the site dropdown to drift away from the displayed poster wall.
    _selectedSiteKey ??= site.siteKey;
    if (_selectedCategoryId == specialCategoryFavorites || _selectedCategoryId == specialCategoryHistory) {
      return;
    }
    if (!reset && (_loadingMore || _loadingItems || !hasMoreItems)) return;

    final gen = ++_browseGeneration;
    final nextPage = reset ? 1 : (_currentPage + 1);
    if (reset) {
      _loadingItems = true;
      _itemsError = null;
    } else {
      _loadingMore = true;
    }
    if (!_disposed) notifyListeners();

    try {
      final result = await _cmsClient.fetchCategoryPage(
        site,
        typeId: _selectedCategoryId,
        page: nextPage,
        includeCategories: reset && (_categoriesBySiteKey[site.siteKey]?.isEmpty ?? true),
      );
      if (_disposed || gen != _browseGeneration) return;

      if (result.categories.isNotEmpty) {
        final existing = _categoriesBySiteKey[site.siteKey] ?? const <AggregatorCategory>[];
        if (existing.isEmpty) {
          _categoriesBySiteKey[site.siteKey] = result.categories;
        } else {
          final seen = {for (final c in existing) c.typeId};
          final merged = [
            ...existing,
            for (final c in result.categories)
              if (seen.add(c.typeId)) c,
          ];
          _categoriesBySiteKey[site.siteKey] = List<AggregatorCategory>.unmodifiable(merged);
        }
      }
      _currentPage = result.page;
      _pageCount = result.pageCount;
      _items = reset ? result.items : [..._items, ...result.items];
      _itemsError = null;
      _healthBySiteKey[site.siteKey] = AggregatorSiteHealth(
        alive: true,
        latencyMs: _healthBySiteKey[site.siteKey]?.latencyMs,
        checkedAt: DateTime.now(),
      );
    } catch (e) {
      if (_disposed || gen != _browseGeneration) return;
      final msg = e is FormatException ? e.message : '$e';
      _healthBySiteKey[site.siteKey] = AggregatorSiteHealth(alive: false, checkedAt: DateTime.now(), error: msg);

      // On first-load failure of an unverified default site, automatically probe a fast batch to land on a live site.
      if (reset && autoFallbackOnFailure && activeSubRepoSites.length > 1) {
        final switched = await _findFirstAliveSiteFast(excludeSiteKey: site.siteKey);
        if (_disposed || gen != _browseGeneration) return;
        if (switched != null) {
          _selectedSiteKey = switched.siteKey;
          _loadingItems = false;
          notifyListeners();
          await loadCurrentSitePage(reset: true, autoFallbackOnFailure: false);
          return;
        }
      }
      _itemsError = msg;
    } finally {
      if (gen == _browseGeneration) {
        _loadingItems = false;
        _loadingMore = false;
      }
      if (!_disposed) notifyListeners();
    }
  }

  /// Fast bounded probe (first 16 candidate sites, stopping as soon as we discover healthy responsive endpoints).
  Future<AggregatorCmsSite?> _findFirstAliveSiteFast({required String excludeSiteKey}) async {
    final candidates = [
      for (final s in activeSubRepoSites)
        if (s.siteKey != excludeSiteKey && _healthBySiteKey[s.siteKey]?.alive != false) s,
    ].take(18).toList(growable: false);
    if (candidates.isEmpty) return null;

    AggregatorCmsSite? fastest;
    var bestLatency = 1 << 30;
    const batchSize = 6;
    for (var start = 0; start < candidates.length; start += batchSize) {
      final chunk = candidates.skip(start).take(batchSize).toList(growable: false);
      final results = await Future.wait([
        for (final site in chunk) _cmsClient.probeSite(site).then((h) => (site: site, health: h)),
      ]);
      if (_disposed) return null;
      for (final r in results) {
        _healthBySiteKey[r.site.siteKey] = r.health;
        if (r.health.alive && (r.health.latencyMs ?? 99999) < bestLatency) {
          bestLatency = r.health.latencyMs ?? 99999;
          fastest = r.site;
        }
      }
      if (fastest != null) break;
    }
    unawaited(_cache.writeSiteHealth(_healthBySiteKey));
    return fastest;
  }

  /// Probes all standard CMS sites in the active sub-repo (`⚡ 测活优选`), sorts by latency,
  /// and automatically switches to the fastest working site.
  Future<({int alive, int total, AggregatorCmsSite? bestSite})> probeAndSelectBestSite() async {
    final sites = activeSubRepoSites;
    if (sites.isEmpty) return (alive: 0, total: 0, bestSite: null);
    // Keep the currently visible site pinned while probing so dropdown,
    // categories, and posters stay synchronized until probing finishes.
    _selectedSiteKey ??= activeSite?.siteKey;

    final gen = ++_probeGeneration;
    _probing = true;
    _probeCompleted = 0;
    _probeTotal = sites.length;
    _probeAliveCount = 0;
    if (!_disposed) notifyListeners();

    AggregatorCmsSite? bestSite;
    var bestLatency = 1 << 30;
    var nextIndex = 0;
    const concurrency = 10;

    await Future.wait([
      for (var w = 0; w < (sites.length < concurrency ? sites.length : concurrency); w++)
        () async {
          while (!_disposed && gen == _probeGeneration) {
            final idx = nextIndex++;
            if (idx >= sites.length) break;
            final site = sites[idx];
            final health = await _cmsClient.probeSite(site);
            if (_disposed || gen != _probeGeneration) return;
            _healthBySiteKey[site.siteKey] = health;
            _probeCompleted++;
            if (health.alive) {
              _probeAliveCount++;
              final lat = health.latencyMs ?? 99999;
              if (lat < bestLatency) {
                bestLatency = lat;
                bestSite = site;
              }
            }
            notifyListeners();
          }
        }(),
    ]);

    if (_disposed || gen != _probeGeneration) {
      return (alive: _probeAliveCount, total: _probeTotal, bestSite: bestSite);
    }

    _probing = false;
    unawaited(_cache.writeSiteHealth(_healthBySiteKey));

    if (bestSite != null) {
      _selectedSiteKey = bestSite!.siteKey;
      _selectedCategoryId = null;
      _isSearchActive = false;
      unawaited(_persistPrefs());
      notifyListeners();
      await loadCurrentSitePage(reset: true);
    } else {
      notifyListeners();
    }
    return (alive: _probeAliveCount, total: _probeTotal, bestSite: bestSite);
  }

  // ─── Search (Single-Site & Top-10 Aggregate Search) ──────────────────────

  Future<void> runSearch(String rawKeyword) async {
    final keyword = rawKeyword.trim();
    _searchQuery = keyword;
    if (keyword.isEmpty) {
      await clearSearch();
      return;
    }

    final gen = ++_searchGeneration;
    _browseGeneration++;
    _isSearchActive = true;
    _loadingItems = true;
    _items = const [];
    _itemsError = null;
    if (!_disposed) notifyListeners();

    if (!_aggregateSearch) {
      final site = activeSite;
      if (site == null) {
        _loadingItems = false;
        _itemsError = '当前没有可用采集站点';
        if (!_disposed) notifyListeners();
        return;
      }
      try {
        final page = await _cmsClient.searchSite(site, keyword, page: 1);
        if (_disposed || gen != _searchGeneration) return;
        _items = page.items;
        _currentPage = page.page;
        _pageCount = page.pageCount;
      } catch (e) {
        if (_disposed || gen != _searchGeneration) return;
        _itemsError = e is FormatException ? e.message : '$e';
      } finally {
        if (gen == _searchGeneration) _loadingItems = false;
        if (!_disposed) notifyListeners();
      }
      return;
    }

    // Aggregate search across top 10 searchable sites (prioritizing alive & fastest sites).
    final candidates = [
      for (final s in activeSubRepoSites)
        if (s.searchable && _healthBySiteKey[s.siteKey]?.alive != false) s,
    ].take(10).toList(growable: false);

    if (candidates.isEmpty) {
      _loadingItems = false;
      _itemsError = '当前没有可搜索的采集接口';
      if (!_disposed) notifyListeners();
      return;
    }

    final accumulated = <AggregatorVodItem>[];
    final seen = <String>{};
    await Future.wait([
      for (final site in candidates)
        () async {
          try {
            final page = await _cmsClient.searchSite(site, keyword, page: 1);
            if (_disposed || gen != _searchGeneration) return;
            var added = false;
            for (final item in page.items) {
              if (seen.add(item.uniqueKey)) {
                accumulated.add(item);
                added = true;
              }
            }
            if (added) {
              _items = List<AggregatorVodItem>.unmodifiable(accumulated);
              notifyListeners();
            }
          } catch (_) {
            // Individual site errors are ignored during aggregate search.
          }
        }(),
    ]);

    if (_disposed || gen != _searchGeneration) return;
    _loadingItems = false;
    _currentPage = 1;
    _pageCount = 1;
    notifyListeners();
  }

  Future<void> clearSearch() async {
    _searchGeneration++;
    _searchQuery = '';
    if (!_isSearchActive) return;
    _isSearchActive = false;
    _items = const [];
    _itemsError = null;
    if (!_disposed) notifyListeners();
    await loadCurrentSitePage(reset: true);
  }

  // ─── Detail, Cross-Site Matching & Playback Resolution ───────────────────

  Future<AggregatorVodItem> fetchVodDetail(AggregatorVodItem item) async {
    if (item.hasPlayableRoutes && (item.vodContent?.isNotEmpty ?? false)) {
      return item;
    }
    final site =
        activeSubRepoSites.firstWhereOrNull((s) => s.siteKey == item.siteKey) ??
        AggregatorCmsSite(
          siteKey: item.siteKey,
          rawKey: item.siteKey,
          name: item.siteName,
          api: item.siteApi,
          apiFormat: item.apiFormat,
          playUrl: item.playUrlPrefix,
        );
    final fetched = await _cmsClient.fetchDetail(site, item.vodId);
    return fetched ?? item;
  }

  /// Searches top alive sites for alternative play sources matching [vodName].
  Future<List<AggregatorVodItem>> searchSameTitleAcrossSites(
    String vodName, {
    String? excludeSiteKey,
    int maxSites = 8,
  }) async {
    final cleaned = AggregatorScraperService.cleanVodTitle(vodName).title;
    final query = cleaned.isNotEmpty ? cleaned : vodName.trim();
    if (query.isEmpty) return const [];

    final sites = [
      for (final s in activeSubRepoSites)
        if (s.searchable && s.siteKey != excludeSiteKey && _healthBySiteKey[s.siteKey]?.alive != false) s,
    ].take(maxSites).toList(growable: false);

    final matches = <AggregatorVodItem>[];
    final normTarget = query.toLowerCase().replaceAll(RegExp(r'\s+'), '');

    await Future.wait([
      for (final site in sites)
        () async {
          try {
            final page = await _cmsClient.searchSite(site, query, page: 1, timeout: const Duration(seconds: 6));
            AggregatorVodItem? best;
            for (final candidate in page.items) {
              final normCand = AggregatorScraperService.cleanVodTitle(candidate.vodName)
                  .title
                  .toLowerCase()
                  .replaceAll(RegExp(r'\s+'), '');
              if (normCand == normTarget) {
                best = candidate;
                break;
              }
              best ??= (normCand.contains(normTarget) || normTarget.contains(normCand)) ? candidate : null;
            }
            if (best != null) {
              matches.add(best);
            }
          } catch (_) {}
        }(),
    ]);

    return matches;
  }

  Future<({String url, Map<String, String> headers})> resolveEpisodePlayUrl(
    AggregatorEpisode episode, {
    String? sitePlayUrl,
    String? routeName,
  }) {
    return _cmsClient.resolvePlayableUrl(
      episode,
      sitePlayUrl: sitePlayUrl,
      repoParses: activeResolvedRepo?.parses ?? const [],
      routeName: routeName,
    );
  }

  // ─── Favorites & Independent Watch History (Synced via SyncConfigStore) ──

  Future<void> toggleFavorite(AggregatorVodItem item) async {
    final key = AggregatorFavoriteItem.storageKeyFor(item.siteKey, item.vodId);
    final existed = _favorites.remove(key) != null;

    AggregatorFavoriteItem? created;
    if (!existed) {
      created = AggregatorFavoriteItem(
        key: key,
        vodId: item.vodId,
        siteKey: item.siteKey,
        siteName: item.siteName,
        siteApi: item.siteApi,
        apiFormat: item.apiFormat,
        vodName: item.vodName,
        vodPic: item.vodPic,
        vodRemarks: item.vodRemarks,
        vodYear: item.vodYear,
        typeName: item.typeName,
        updatedAt: DateTime.now().millisecondsSinceEpoch,
      );
      _favorites[key] = created;
    }
    if (!_disposed) notifyListeners();

    final store = _syncConfigStore;
    if (store != null) {
      _ignoringDbReload = true;
      try {
        if (created == null) {
          await store.delete(
            scope: SyncConfigScope.account,
            namespace: SyncConfigNamespaces.aggregatorFavorites,
            itemKey: key,
          );
        } else {
          await store.writeRaw(
            scope: SyncConfigScope.account,
            namespace: SyncConfigNamespaces.aggregatorFavorites,
            itemKey: key,
            value: created.toJson(),
          );
        }
      } finally {
        _ignoringDbReload = false;
      }
    } else {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _prefsLocalFavoritesKey,
        jsonEncode({for (final e in _favorites.entries) e.key: e.value.toJson()}),
      );
    }
  }

  Future<void> recordWatchProgress({
    required AggregatorVodItem item,
    required String routeName,
    required int episodeIndex,
    required String episodeName,
    required int positionMs,
    required int durationMs,
  }) async {
    final key = AggregatorFavoriteItem.storageKeyFor(item.siteKey, item.vodId);
    final entry = AggregatorWatchProgress(
      key: key,
      vodId: item.vodId,
      siteKey: item.siteKey,
      siteName: item.siteName,
      siteApi: item.siteApi,
      apiFormat: item.apiFormat,
      vodName: item.vodName,
      vodPic: item.vodPic,
      vodYear: item.vodYear,
      typeName: item.typeName,
      routeName: routeName,
      episodeIndex: episodeIndex,
      episodeName: episodeName,
      positionMs: positionMs,
      durationMs: durationMs,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
    _history[key] = entry;

    // Trim oldest local history beyond 100 entries.
    String? evictedKey;
    if (_history.length > 100) {
      final oldest = _history.entries.reduce((a, b) => a.value.updatedAt < b.value.updatedAt ? a : b);
      evictedKey = oldest.key;
      _history.remove(evictedKey);
    }
    if (!_disposed) notifyListeners();

    final store = _syncConfigStore;
    if (store != null) {
      _ignoringDbReload = true;
      try {
        await store.writeRaw(
          scope: SyncConfigScope.account,
          namespace: SyncConfigNamespaces.aggregatorHistory,
          itemKey: key,
          value: entry.toJson(),
        );
        if (evictedKey != null) {
          await store.delete(
            scope: SyncConfigScope.account,
            namespace: SyncConfigNamespaces.aggregatorHistory,
            itemKey: evictedKey,
          );
        }
      } finally {
        _ignoringDbReload = false;
      }
    } else {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _prefsLocalHistoryKey,
        jsonEncode({for (final e in _history.entries) e.key: e.value.toJson()}),
      );
    }
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_syncSub?.cancel());
    unawaited(_settingsTableSub?.cancel());
    if (_ownsScraper) {
      scraper.dispose();
    }
    super.dispose();
  }
}
