import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:cached_network_image_ce/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../aggregator/aggregator_models.dart';
import '../../aggregator/aggregator_playback_session.dart';
import '../../aggregator/aggregator_provider.dart';
import '../../aggregator/aggregator_scraper_service.dart';
import '../../library/scrapers/scraped_metadata.dart';
import '../../theme/mono_tokens.dart';
import '../../utils/dialogs.dart';
import '../../utils/platform_detector.dart';
import '../../utils/snackbar_helper.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/desktop_top_bar.dart';

/// Detail page for an Aggregator VOD item with independent on-demand metadata scraping,
/// manual scrape match dialog, cross-site source switching, route tabs, and episode selection.
class AggregatorDetailScreen extends StatefulWidget {
  const AggregatorDetailScreen({super.key, required this.item});

  final AggregatorVodItem item;

  @override
  State<AggregatorDetailScreen> createState() => _AggregatorDetailScreenState();
}

class _AggregatorDetailScreenState extends State<AggregatorDetailScreen> {
  late AggregatorVodItem _activeItem;
  bool _loadingDetail = true;
  String? _detailError;

  AggregatorScrapedMeta? _scrapedMeta;
  bool _scrapingMeta = false;
  int _scrapeGeneration = 0;

  List<AggregatorVodItem> _altSiteItems = const [];
  bool _searchingAltSites = false;

  int _selectedRouteIndex = 0;
  bool _reverseEpisodeOrder = false;
  int _episodeChunkIndex = 0;
  static const int _chunkSize = 50;

  @override
  void initState() {
    super.initState();
    _activeItem = widget.item;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(_loadDetailFor(_activeItem));
      unawaited(_scrapeMetadata(forceRefresh: false));
      unawaited(_searchAlternativeSites());
    });
  }

  Future<void> _loadDetailFor(AggregatorVodItem target, {bool reScrape = false}) async {
    setState(() {
      _activeItem = target;
      _loadingDetail = true;
      _detailError = null;
      _selectedRouteIndex = 0;
      _episodeChunkIndex = 0;
    });
    try {
      final detailed = await context.read<AggregatorProvider>().fetchVodDetail(target);
      if (!mounted) return;
      final savedProgress = context.read<AggregatorProvider>().watchProgressFor(detailed);
      var routeIdx = 0;
      if (savedProgress != null && detailed.playRoutes.isNotEmpty) {
        final found = detailed.playRoutes.indexWhere((r) => r.routeName == savedProgress.routeName);
        if (found >= 0) routeIdx = found;
      }
      final metaHintChanged =
          (detailed.vodYear ?? '') != (target.vodYear ?? '') ||
          (detailed.typeName ?? '') != (target.typeName ?? '');
      setState(() {
        _activeItem = detailed;
        _selectedRouteIndex = routeIdx;
        _loadingDetail = false;
      });
      if (_scrapedMeta?.manualOverride != true && (reScrape || metaHintChanged || (_scrapedMeta == null && !_scrapingMeta))) {
        unawaited(_scrapeMetadata(forceRefresh: false));
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingDetail = false;
        _detailError = e is FormatException ? e.message : '$e';
      });
    }
  }

  Future<void> _scrapeMetadata({required bool forceRefresh}) async {
    final gen = ++_scrapeGeneration;
    final targetItem = _activeItem;
    setState(() => _scrapingMeta = true);
    try {
      final meta = await context.read<AggregatorProvider>().scraper.scrapeForDetail(
        targetItem,
        forceRefresh: forceRefresh,
      );
      if (!mounted || gen != _scrapeGeneration) return;
      setState(() {
        _scrapedMeta = meta;
        _scrapingMeta = false;
      });
    } catch (_) {
      if (mounted && gen == _scrapeGeneration) setState(() => _scrapingMeta = false);
    }
  }

  Future<void> _searchAlternativeSites() async {
    setState(() => _searchingAltSites = true);
    try {
      final alts = await context.read<AggregatorProvider>().searchSameTitleAcrossSites(
        _activeItem.vodName,
        excludeSiteKey: _activeItem.siteKey,
      );
      if (!mounted) return;
      setState(() {
        _altSiteItems = alts;
        _searchingAltSites = false;
      });
    } catch (_) {
      if (mounted) setState(() => _searchingAltSites = false);
    }
  }

  Future<void> _openManualScrapeDialog() async {
    final scraper = context.read<AggregatorProvider>().scraper;
    final cleaned = AggregatorScraperService.cleanVodTitle(
      _activeItem.vodName,
      rawYear: _activeItem.vodYear,
      typeName: _activeItem.typeName,
      remarks: _activeItem.vodRemarks,
    );
    final result = await showScopedDialog<AggregatorScrapedMeta?>(
      context: context,
      builder: (_) => _ManualScrapeMatchDialog(
        scraper: scraper,
        item: _activeItem,
        initialQuery: cleaned.title,
        initialKind: cleaned.kind,
        initialYear: cleaned.year,
      ),
    );
    if (!mounted || result == null) return;
    setState(() => _scrapedMeta = result);
    showSuccessSnackBar(context, '已更新刮削信息：${result.title ?? _activeItem.vodName}');
  }

  void _openPlayer({required int routeIndex, required int episodeIndex, Duration? startPosition}) {
    final posterUrl = (_scrapedMeta?.posterUrl?.isNotEmpty == true) ? _scrapedMeta!.posterUrl : _activeItem.vodPic;
    unawaited(
      navigateToAggregatorVod(
        context,
        item: _activeItem,
        initialRouteIndex: routeIndex,
        initialEpisodeIndex: episodeIndex,
        initialPosition: startPosition,
        alternativeSites: _altSiteItems,
        posterUrl: posterUrl,
        scrapedYear: _scrapedMeta?.year,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AggregatorProvider>();
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final th = maybeTokens(context);
    final accent = th?.accent ?? scheme.primary;
    final isFav = provider.isFavorite(_activeItem);
    final progress = provider.watchProgressFor(_activeItem);
    final inDesktopTopBar = DesktopTopBarScope.isActive(context);
    final isWide = !PlatformDetector.isPhone(context) && MediaQuery.sizeOf(context).width >= 760;

    final displayTitle = (_scrapedMeta?.manualOverride == true && (_scrapedMeta?.title?.isNotEmpty ?? false))
        ? _scrapedMeta!.title!
        : _activeItem.vodName;
    final aliasParts = <String>[
      if (_scrapedMeta?.matched == true &&
          _scrapedMeta!.title != null &&
          _scrapedMeta!.title!.isNotEmpty &&
          _scrapedMeta!.title != displayTitle)
        _scrapedMeta!.title!,
      if (_scrapedMeta?.matched == true &&
          _scrapedMeta!.originalTitle != null &&
          _scrapedMeta!.originalTitle!.isNotEmpty &&
          _scrapedMeta!.originalTitle != displayTitle &&
          _scrapedMeta!.originalTitle != _scrapedMeta!.title)
        _scrapedMeta!.originalTitle!,
    ];
    final scrapedAliasSubtitle = aliasParts.isEmpty ? null : aliasParts.join(' · ');

    final posterUrls = <String>[
      if (_scrapedMeta?.posterUrl != null && _scrapedMeta!.posterUrl!.isNotEmpty) _scrapedMeta!.posterUrl!,
      if (_activeItem.vodPic != null && _activeItem.vodPic!.isNotEmpty) _activeItem.vodPic!,
    ];
    final backdropUrls = <String>[
      if (_scrapedMeta?.backdropUrl != null && _scrapedMeta!.backdropUrl!.isNotEmpty) _scrapedMeta!.backdropUrl!,
      ...posterUrls,
    ];
    final overview = _scrapedMeta?.summary?.isNotEmpty == true ? _scrapedMeta!.summary : _activeItem.vodContent;
    final rating = _scrapedMeta?.rating != null ? _scrapedMeta!.rating!.toStringAsFixed(1) : _activeItem.vodScore;
    final genres = _scrapedMeta?.genres.isNotEmpty == true
        ? _scrapedMeta!.genres
        : [if (_activeItem.shortTypeName.isNotEmpty) _activeItem.shortTypeName];
    final credits = _scrapedMeta?.credits ?? const <ScrapedCredit>[];

    final routes = _activeItem.playRoutes;
    final safeRouteIdx = routes.isEmpty ? 0 : _selectedRouteIndex.clamp(0, routes.length - 1);
    final currentRoute = routes.isEmpty ? null : routes[safeRouteIdx];

    return Scaffold(
      appBar: inDesktopTopBar
          ? null
          : AppBar(
              title: Text(displayTitle, maxLines: 1, overflow: TextOverflow.ellipsis),
              actions: [
                IconButton(
                  tooltip: isFav ? '取消收藏' : '收藏',
                  onPressed: () => unawaited(provider.toggleFavorite(_activeItem)),
                  icon: AppIcon(
                    isFav ? Symbols.star_rounded : Symbols.star_outline_rounded,
                    fill: isFav ? 1 : 0,
                    color: isFav ? Colors.amber : null,
                  ),
                ),
                IconButton(
                  tooltip: '手动刮削匹配',
                  onPressed: () => unawaited(_openManualScrapeDialog()),
                  icon: const AppIcon(Symbols.auto_awesome_rounded),
                ),
              ],
            ),
      body: Stack(
        children: [
          if (backdropUrls.isNotEmpty)
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: 360,
              child: ClipRect(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ImageFiltered(
                      imageFilter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
                      child: _FallbackNetworkImage(
                        urls: backdropUrls,
                        fit: BoxFit.cover,
                        fallback: const SizedBox.shrink(),
                      ),
                    ),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            scheme.surface.withValues(alpha: 0.48),
                            scheme.surface.withValues(alpha: 0.92),
                            scheme.surface,
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ListView(
            padding: EdgeInsets.fromLTRB(isWide ? 28 : 16, isWide ? 22 : 14, isWide ? 28 : 16, 40),
            children: [
              // Hero Header (Poster + Metadata + Action Buttons)
              _buildHeroHeader(
                context,
                isWide: isWide,
                posterUrls: posterUrls,
                displayTitle: displayTitle,
                scrapedAliasSubtitle: scrapedAliasSubtitle,
                rating: rating,
                genres: genres,
                overview: overview,
                isFav: isFav,
                progress: progress,
                accent: accent,
                th: th,
                scheme: scheme,
                routes: routes,
                safeRouteIdx: safeRouteIdx,
              ),

              const SizedBox(height: 22),

              // Cross-Site Switching Bar (同名跨站换源)
              _buildSiteSwitcherSection(context, th: th, scheme: scheme, accent: accent),

              const SizedBox(height: 18),

              // Playback Routes + Episodes
              if (_loadingDetail)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 36),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_detailError != null && routes.isEmpty)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Row(
                      children: [
                        AppIcon(Symbols.error_outline_rounded, color: scheme.error),
                        const SizedBox(width: 12),
                        Expanded(child: Text(_detailError!)),
                        TextButton(onPressed: () => unawaited(_loadDetailFor(_activeItem)), child: const Text('重试')),
                      ],
                    ),
                  ),
                )
              else if (routes.isEmpty)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Text(
                      '当前站点未返回可播放剧集，请尝试切换上方「同名换源」中的其他采集站点。',
                      style: TextStyle(color: th?.textMuted ?? scheme.onSurfaceVariant),
                    ),
                  ),
                )
              else ...[
                _buildRoutesAndEpisodes(
                  context,
                  routes: routes,
                  safeRouteIdx: safeRouteIdx,
                  currentRoute: currentRoute!,
                  progress: progress,
                  accent: accent,
                  th: th,
                  scheme: scheme,
                ),
              ],

              // Scraped Cast Strip (if available)
              if (credits.isNotEmpty) ...[
                const SizedBox(height: 24),
                Text('演职员（独立刮削）', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 12),
                SizedBox(
                  height: 126,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: credits.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 12),
                    itemBuilder: (context, idx) {
                      final person = credits[idx];
                      return SizedBox(
                        width: 78,
                        child: Column(
                          children: [
                            ClipOval(
                              child: SizedBox.square(
                                dimension: 66,
                                child: person.photoUrl != null && person.photoUrl!.isNotEmpty
                                    ? CachedNetworkImage(
                                        imageUrl: person.photoUrl!,
                                        fit: BoxFit.cover,
                                        httpHeaders: const {
                                          'User-Agent':
                                              'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/126.0.0.0',
                                        },
                                        errorBuilder: (_, _, _) => _CastAvatarFallback(name: person.name),
                                      )
                                    : _CastAvatarFallback(name: person.name),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              person.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                            ),
                            if (person.character != null && person.character!.isNotEmpty)
                              Text(
                                person.character!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: TextStyle(fontSize: 10.5, color: th?.textMuted ?? scheme.onSurfaceVariant),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildHeroHeader(
    BuildContext context, {
    required bool isWide,
    required List<String> posterUrls,
    required String displayTitle,
    required String? scrapedAliasSubtitle,
    required String? rating,
    required List<String> genres,
    required String? overview,
    required bool isFav,
    required AggregatorWatchProgress? progress,
    required Color accent,
    required MonoTokens? th,
    required ColorScheme scheme,
    required List<AggregatorPlayRoute> routes,
    required int safeRouteIdx,
  }) {
    final theme = Theme.of(context);
    final muted = th?.textMuted ?? scheme.onSurfaceVariant;

    final posterBox = Container(
      width: isWide ? 185 : 124,
      height: isWide ? 275 : 184,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: th?.outline ?? scheme.outlineVariant),
        color: th?.surfaceElevated ?? scheme.surfaceContainerHigh,
      ),
      clipBehavior: Clip.antiAlias,
      child: _FallbackNetworkImage(
        urls: posterUrls,
        fit: BoxFit.cover,
        fallback: const Center(child: AppIcon(Symbols.movie_rounded, size: 36)),
      ),
    );

    final metaColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              displayTitle,
              style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
            ),
            if (_scrapedMeta?.matched == true)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: accent.withValues(alpha: 0.45)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AppIcon(Symbols.auto_awesome_rounded, size: 12, color: accent),
                    const SizedBox(width: 4),
                    Text(
                      '已刮削 (${(_scrapedMeta!.source ?? 'TMDB').toUpperCase()})',
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: accent),
                    ),
                  ],
                ),
              )
            else if (_scrapingMeta)
              Text('正在刮削元数据…', style: TextStyle(fontSize: 11.5, color: muted)),
          ],
        ),
        if (scrapedAliasSubtitle != null) ...[
          const SizedBox(height: 4),
          Text(
            scrapedAliasSubtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12.5, color: muted),
          ),
        ],
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            if (rating != null && rating.isNotEmpty)
              _MetaBadge(label: '★ $rating', color: Colors.amber),
            if ((_scrapedMeta?.year?.toString() ?? _activeItem.vodYear) case final y? when y.isNotEmpty)
              _MetaBadge(label: y),
            if (_activeItem.vodArea != null && _activeItem.vodArea!.isNotEmpty)
              _MetaBadge(label: _activeItem.vodArea!),
            if (_activeItem.vodRemarks != null && _activeItem.vodRemarks!.isNotEmpty)
              _MetaBadge(label: _activeItem.vodRemarks!),
            for (final g in genres.take(4)) _MetaBadge(label: g),
            _MetaBadge(label: '来源：${_activeItem.siteName}', color: accent),
          ],
        ),
        if (_activeItem.vodDirector != null && _activeItem.vodDirector!.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text('导演：${_activeItem.vodDirector}', style: TextStyle(fontSize: 12.5, color: muted)),
        ],
        if (_activeItem.vodActor != null && _activeItem.vodActor!.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            '主演：${_activeItem.vodActor}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12.5, color: muted),
          ),
        ],
        if (overview != null && overview.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(
            overview,
            maxLines: isWide ? 5 : 4,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium?.copyWith(height: 1.5),
          ),
        ],
        const SizedBox(height: 16),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            FilledButton.icon(
              onPressed: routes.isEmpty
                  ? null
                  : () {
                      final epIdx = progress != null &&
                              progress.episodeIndex >= 0 &&
                              progress.episodeIndex < routes[safeRouteIdx].episodes.length
                          ? progress.episodeIndex
                          : 0;
                      final resumePos = progress != null && progress.positionMs > 5000
                          ? Duration(milliseconds: progress.positionMs)
                          : null;
                      _openPlayer(routeIndex: safeRouteIdx, episodeIndex: epIdx, startPosition: resumePos);
                    },
              icon: const AppIcon(Symbols.play_arrow_rounded, size: 20, fill: 1),
              label: Text(
                progress != null && progress.episodeName.isNotEmpty
                    ? '继续播放 · ${progress.episodeName}'
                    : '立即播放',
              ),
            ),
            OutlinedButton.icon(
              onPressed: () => unawaited(context.read<AggregatorProvider>().toggleFavorite(_activeItem)),
              icon: AppIcon(
                isFav ? Symbols.star_rounded : Symbols.star_outline_rounded,
                size: 18,
                fill: isFav ? 1 : 0,
                color: isFav ? Colors.amber : null,
              ),
              label: Text(isFav ? '已收藏' : '收藏'),
            ),
            OutlinedButton.icon(
              onPressed: () => unawaited(_openManualScrapeDialog()),
              icon: const AppIcon(Symbols.auto_awesome_rounded, size: 17),
              label: const Text('刮削匹配'),
            ),
            if (_scrapedMeta?.manualOverride == true)
              TextButton(
                onPressed: () {
                  context.read<AggregatorProvider>().scraper.clearManualMatch(_activeItem);
                  setState(() => _scrapedMeta = null);
                  unawaited(_scrapeMetadata(forceRefresh: true));
                },
                child: const Text('重置刮削'),
              ),
          ],
        ),
      ],
    );

    if (isWide) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          posterBox,
          const SizedBox(width: 22),
          Expanded(child: metaColumn),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            posterBox,
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(displayTitle, style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                  if (scrapedAliasSubtitle != null) ...[
                    const SizedBox(height: 3),
                    Text(
                      scrapedAliasSubtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: muted),
                    ),
                  ],
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      if (rating != null && rating.isNotEmpty) _MetaBadge(label: '★ $rating', color: Colors.amber),
                      if (_activeItem.vodYear != null) _MetaBadge(label: _activeItem.vodYear!),
                      if (_activeItem.vodRemarks != null) _MetaBadge(label: _activeItem.vodRemarks!),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text('来源：${_activeItem.siteName}', style: TextStyle(fontSize: 12, color: accent)),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        metaColumn,
      ],
    );
  }

  Widget _buildSiteSwitcherSection(
    BuildContext context, {
    required MonoTokens? th,
    required ColorScheme scheme,
    required Color accent,
  }) {
    final allSiteOptions = <AggregatorVodItem>[
      _activeItem,
      for (final alt in _altSiteItems)
        if (alt.siteKey != _activeItem.siteKey) alt,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text('片源站点（同名聚合换源）', style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(width: 8),
            if (_searchingAltSites)
              const SizedBox.square(dimension: 13, child: CircularProgressIndicator(strokeWidth: 2))
            else
              Text(
                '共 ${allSiteOptions.length} 个站点',
                style: TextStyle(fontSize: 12, color: th?.textMuted ?? scheme.onSurfaceVariant),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final candidate in allSiteOptions)
              ChoiceChip(
                selected: candidate.siteKey == _activeItem.siteKey,
                label: Text(
                  candidate.vodRemarks != null && candidate.vodRemarks!.isNotEmpty
                      ? '${candidate.siteName} · ${candidate.vodRemarks}'
                      : candidate.siteName,
                  style: const TextStyle(fontSize: 12),
                ),
                onSelected: (selected) {
                  if (selected && candidate.siteKey != _activeItem.siteKey) {
                    unawaited(_loadDetailFor(candidate, reScrape: true));
                  }
                },
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildRoutesAndEpisodes(
    BuildContext context, {
    required List<AggregatorPlayRoute> routes,
    required int safeRouteIdx,
    required AggregatorPlayRoute currentRoute,
    required AggregatorWatchProgress? progress,
    required Color accent,
    required MonoTokens? th,
    required ColorScheme scheme,
  }) {
    final rawEpisodes = currentRoute.episodes;
    final indexed = [
      for (var i = 0; i < rawEpisodes.length; i++) (origIndex: i, episode: rawEpisodes[i]),
    ];
    final ordered = _reverseEpisodeOrder ? indexed.reversed.toList() : indexed;
    final chunkCount = (ordered.length / _chunkSize).ceil().clamp(1, 999);
    final safeChunk = _episodeChunkIndex.clamp(0, chunkCount - 1);
    final sliceStart = safeChunk * _chunkSize;
    final sliceEnd = (sliceStart + _chunkSize).clamp(0, ordered.length);
    final visibleEpisodes = ordered.sublist(sliceStart, sliceEnd);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Play Routes Strip
        Row(
          children: [
            Text('播放线路', style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
            const Spacer(),
            TextButton.icon(
              onPressed: () => setState(() => _reverseEpisodeOrder = !_reverseEpisodeOrder),
              icon: AppIcon(_reverseEpisodeOrder ? Symbols.arrow_upward_rounded : Symbols.arrow_downward_rounded, size: 16),
              label: Text(_reverseEpisodeOrder ? '倒序' : '正序', style: const TextStyle(fontSize: 12.5)),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (var i = 0; i < routes.length; i++)
              ChoiceChip(
                selected: i == safeRouteIdx,
                label: Text(
                  '${routes[i].routeName}${routes[i].isDirectPlayable ? ' (直链)' : ''} · ${routes[i].episodes.length}集',
                  style: const TextStyle(fontSize: 12),
                ),
                onSelected: (_) => setState(() {
                  _selectedRouteIndex = i;
                  _episodeChunkIndex = 0;
                }),
              ),
          ],
        ),

        if (chunkCount > 1) ...[
          const SizedBox(height: 12),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (var c = 0; c < chunkCount; c++)
                FilterChip(
                  selected: c == safeChunk,
                  label: Text('${c * _chunkSize + 1}-${((c + 1) * _chunkSize).clamp(1, ordered.length)}'),
                  onSelected: (_) => setState(() => _episodeChunkIndex = c),
                ),
            ],
          ),
        ],

        const SizedBox(height: 14),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: visibleEpisodes.length,
          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 124,
            mainAxisExtent: 38,
            crossAxisSpacing: 8,
            mainAxisSpacing: 8,
          ),
          itemBuilder: (_, idx) {
            final entry = visibleEpisodes[idx];
            return _EpisodeChipButton(
              label: entry.episode.name,
              isLastWatched: progress != null &&
                  progress.routeName == currentRoute.routeName &&
                  progress.episodeIndex == entry.origIndex,
              accent: accent,
              th: th,
              scheme: scheme,
              onTap: () => _openPlayer(routeIndex: safeRouteIdx, episodeIndex: entry.origIndex),
            );
          },
        ),
      ],
    );
  }
}

class _MetaBadge extends StatelessWidget {
  const _MetaBadge({required this.label, this.color});

  final String label;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final th = maybeTokens(context);
    final scheme = Theme.of(context).colorScheme;
    final fg = color ?? (th?.text ?? scheme.onSurface);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
      decoration: BoxDecoration(
        color: (color ?? (th?.surfaceElevated ?? scheme.surfaceContainerHigh)).withValues(alpha: color != null ? 0.14 : 0.85),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: color != null ? color!.withValues(alpha: 0.4) : (th?.outline ?? scheme.outlineVariant),
        ),
      ),
      child: Text(label, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: fg)),
    );
  }
}

class _EpisodeChipButton extends StatelessWidget {
  const _EpisodeChipButton({
    required this.label,
    required this.isLastWatched,
    required this.accent,
    required this.th,
    required this.scheme,
    required this.onTap,
  });

  final String label;
  final bool isLastWatched;
  final Color accent;
  final MonoTokens? th;
  final ColorScheme scheme;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: label,
      waitDuration: const Duration(milliseconds: 500),
      child: Material(
        color: isLastWatched ? accent.withValues(alpha: 0.18) : (th?.surfaceElevated ?? scheme.surfaceContainerHigh),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(9),
          side: BorderSide(color: isLastWatched ? accent : (th?.outline ?? scheme.outlineVariant)),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: isLastWatched ? FontWeight.w700 : FontWeight.w500,
                color: isLastWatched ? accent : (th?.text ?? scheme.onSurface),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FallbackNetworkImage extends StatefulWidget {
  const _FallbackNetworkImage({
    required this.urls,
    this.fit = BoxFit.cover,
    required this.fallback,
  });

  final List<String> urls;
  final BoxFit fit;
  final Widget fallback;

  @override
  State<_FallbackNetworkImage> createState() => _FallbackNetworkImageState();
}

class _FallbackNetworkImageState extends State<_FallbackNetworkImage> {
  static const Map<String, String> _headers = {
    'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/126.0.0.0',
  };

  late List<String> _dedupedUrls;
  int _index = 0;

  @override
  void initState() {
    super.initState();
    _dedupedUrls = _normalizeUrls(widget.urls);
  }

  @override
  void didUpdateWidget(covariant _FallbackNetworkImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = _normalizeUrls(widget.urls);
    if (!_listEquals(_dedupedUrls, next)) {
      _dedupedUrls = next;
      _index = 0;
    }
  }

  static List<String> _normalizeUrls(List<String> raw) {
    final out = <String>[];
    final seen = <String>{};
    for (final u in raw) {
      final trimmed = u.trim();
      if (trimmed.isNotEmpty && seen.add(trimmed)) {
        out.add(trimmed);
      }
    }
    return out;
  }

  static bool _listEquals(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  void _advanceFrom(int failedIndex) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _index != failedIndex) return;
      setState(() => _index = failedIndex + 1);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_index >= _dedupedUrls.length) return widget.fallback;
    final currentIdx = _index;
    final url = _dedupedUrls[currentIdx];
    return CachedNetworkImage(
      key: ValueKey(url),
      imageUrl: url,
      fit: widget.fit,
      httpHeaders: _headers,
      errorBuilder: (_, _, _) {
        if (currentIdx + 1 < _dedupedUrls.length) {
          _advanceFrom(currentIdx);
        }
        return widget.fallback;
      },
    );
  }
}

class _CastAvatarFallback extends StatelessWidget {
  const _CastAvatarFallback({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      color: scheme.surfaceContainerHighest,
      child: Center(
        child: Text(
          name.isNotEmpty ? name.substring(0, 1) : '?',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: scheme.onSurfaceVariant),
        ),
      ),
    );
  }
}

class _ManualScrapeMatchDialog extends StatefulWidget {
  const _ManualScrapeMatchDialog({
    required this.scraper,
    required this.item,
    required this.initialQuery,
    required this.initialKind,
    this.initialYear,
  });

  final AggregatorScraperService scraper;
  final AggregatorVodItem item;
  final String initialQuery;
  final String initialKind;
  final int? initialYear;

  @override
  State<_ManualScrapeMatchDialog> createState() => _ManualScrapeMatchDialogState();
}

class _ManualScrapeMatchDialogState extends State<_ManualScrapeMatchDialog> {
  late final TextEditingController _queryCtrl;
  late String _kind;
  bool _searching = false;
  bool _binding = false;
  List<ScrapedCandidate> _candidates = const [];

  @override
  void initState() {
    super.initState();
    _queryCtrl = TextEditingController(text: widget.initialQuery);
    _kind = widget.initialKind;
    unawaited(_search());
  }

  @override
  void dispose() {
    _queryCtrl.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final q = _queryCtrl.text.trim();
    if (q.isEmpty) return;
    setState(() => _searching = true);
    try {
      final hits = await widget.scraper.searchCandidates(q, kind: _kind, year: widget.initialYear);
      if (!mounted) return;
      setState(() {
        _candidates = hits;
        _searching = false;
      });
    } catch (_) {
      if (mounted) setState(() => _searching = false);
    }
  }

  Future<void> _selectCandidate(ScrapedCandidate candidate) async {
    setState(() => _binding = true);
    try {
      final bound = await widget.scraper.bindManualCandidate(widget.item, candidate, kind: _kind);
      if (!mounted) return;
      Navigator.of(context).pop(bound);
    } catch (_) {
      if (mounted) setState(() => _binding = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('独立刮削匹配（仅作用于聚合源展示）'),
      content: SizedBox(
        width: 520,
        height: 440,
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _queryCtrl,
                    decoration: const InputDecoration(
                      hintText: '输入片名搜索 TMDB / 豆瓣 / Bangumi...',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    onSubmitted: (_) => unawaited(_search()),
                  ),
                ),
                const SizedBox(width: 8),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'movie', label: Text('电影')),
                    ButtonSegment(value: 'show', label: Text('剧集')),
                  ],
                  selected: {_kind},
                  onSelectionChanged: (set) {
                    setState(() => _kind = set.first);
                    unawaited(_search());
                  },
                ),
                const SizedBox(width: 8),
                FilledButton(onPressed: _searching ? null : () => unawaited(_search()), child: const Text('搜')),
              ],
            ),
            const SizedBox(height: 12),
            Expanded(
              child: _binding
                  ? const Center(child: CircularProgressIndicator())
                  : _searching
                  ? const Center(child: CircularProgressIndicator())
                  : _candidates.isEmpty
                  ? const Center(child: Text('未找到匹配候选，请尝试精简关键词或切换电影/剧集'))
                  : ListView.separated(
                      itemCount: _candidates.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (context, idx) {
                        final c = _candidates[idx];
                        return ListTile(
                          leading: ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: SizedBox(
                              width: 40,
                              height: 58,
                              child: c.posterUrl != null && c.posterUrl!.isNotEmpty
                                  ? CachedNetworkImage(
                                      imageUrl: c.posterUrl!,
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, _, _) => const AppIcon(Symbols.movie_rounded),
                                    )
                                  : const AppIcon(Symbols.movie_rounded),
                            ),
                          ),
                          title: Text(c.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                          subtitle: Text(
                            [
                              c.source.toUpperCase(),
                              if (c.year != null) '${c.year}',
                              if (c.originalTitle != null && c.originalTitle != c.title) c.originalTitle!,
                            ].join(' · '),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: const AppIcon(Symbols.check_circle_outline_rounded),
                          onTap: () => unawaited(_selectCandidate(c)),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('关闭')),
      ],
    );
  }
}
