import 'dart:async';

import 'package:cached_network_image_ce/cached_network_image.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../aggregator/aggregator_models.dart';
import '../../aggregator/aggregator_provider.dart';
import '../../aggregator/aggregator_scraper_service.dart';
import '../../focus/focusable_wrapper.dart';
import '../../mixins/refreshable.dart';
import '../../navigation/main_screen_scope.dart';
import '../../theme/mono_tokens.dart';
import '../../utils/platform_detector.dart';
import '../../utils/snackbar_helper.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/desktop_top_bar.dart';
import '../../widgets/system_bottom_inset.dart';
import '../libraries/state_messages.dart';
import 'aggregator_detail_screen.dart';
import 'aggregator_sources_screen.dart';

/// Main Aggregator VOD hub screen with flush-aligned 3-level source/sub-repo/site toolbar,
/// inline probe progress, aggregate search, expandable desktop-scrollable category pills,
/// and independent on-demand poster scraping fallback.
class AggregatorScreen extends StatefulWidget {
  const AggregatorScreen({super.key});

  @override
  State<AggregatorScreen> createState() => _AggregatorScreenState();
}

class _AggregatorScreenState extends State<AggregatorScreen> with FocusableTab, ManualRefreshable {
  static const double _controlHeight = 34.0;
  static const double _controlRadius = 8.0;

  final TextEditingController _searchController = TextEditingController();
  final ScrollController _gridScrollController = ScrollController();
  final ScrollController _categoryScrollController = ScrollController();
  final FocusNode _firstContentFocusNode = FocusNode(debugLabel: 'aggregator_first_content');

  String? _bootstrappedSourceId;
  bool _categoriesExpanded = false;

  @override
  void initState() {
    super.initState();
    _gridScrollController.addListener(_handleScroll);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final provider = context.read<AggregatorProvider>();
    _ensureBootstrapped(provider);
  }

  @override
  void dispose() {
    _gridScrollController
      ..removeListener(_handleScroll)
      ..dispose();
    _categoryScrollController.dispose();
    _searchController.dispose();
    _firstContentFocusNode.dispose();
    super.dispose();
  }

  void _ensureBootstrapped(AggregatorProvider provider) {
    final active = provider.activeSource;
    if (active == null) return;
    if (_bootstrappedSourceId == active.id && (provider.activeResolvedRepo != null || provider.isLoadingActiveRepo)) {
      return;
    }
    _bootstrappedSourceId = active.id;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(provider.ensureRepoLoaded(active));
    });
  }

  void _handleScroll() {
    if (!_gridScrollController.hasClients) return;
    final pos = _gridScrollController.position;
    if (pos.pixels >= pos.maxScrollExtent - 420) {
      final provider = context.read<AggregatorProvider>();
      if (provider.hasMoreItems && !provider.isLoadingMore && !provider.isLoadingItems) {
        unawaited(provider.loadCurrentSitePage());
      }
    }
  }

  void _scrollToTop() {
    if (_gridScrollController.hasClients) {
      _gridScrollController.jumpTo(0);
    }
  }

  @override
  void focusActiveTabIfReady() {
    if (mounted && _firstContentFocusNode.canRequestFocus) {
      _firstContentFocusNode.requestFocus();
    }
  }

  @override
  void manualRefresh() {
    final provider = context.read<AggregatorProvider>();
    final src = provider.activeSource;
    if (src == null) return;
    if (provider.isSearchActive && provider.searchQuery.isNotEmpty) {
      unawaited(provider.runSearch(provider.searchQuery));
    } else if (provider.activeResolvedRepo == null) {
      unawaited(provider.ensureRepoLoaded(src, forceRefresh: true));
    } else {
      unawaited(provider.loadCurrentSitePage(reset: true));
    }
  }

  Future<void> _runProbe() async {
    final provider = context.read<AggregatorProvider>();
    if (provider.isProbing) return;
    final res = await provider.probeAndSelectBestSite();
    if (!mounted) return;
    if (res.bestSite != null) {
      final lat = provider.healthForSite(res.bestSite!.siteKey)?.latencyMs;
      showSuccessSnackBar(
        context,
        '测活完成：${res.alive}/${res.total} 个接口可用，已优选「${res.bestSite!.name}」${lat != null ? ' (${lat}ms)' : ''}',
      );
    } else {
      showErrorSnackBar(context, '测活完成：当前子仓暂无可直连的标准接口，请尝试切换其他订阅源');
    }
  }

  void _openManageSources() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: '管理聚合源'),
        builder: (_) => const AggregatorSourcesScreen(),
      ),
    );
  }

  void _openDetail(AggregatorVodItem item) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: RouteSettings(name: item.vodName),
        builder: (_) => AggregatorDetailScreen(item: item),
      ),
    );
  }

  void _submitSearch() {
    final q = _searchController.text.trim();
    _scrollToTop();
    unawaited(context.read<AggregatorProvider>().runSearch(q));
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AggregatorProvider>();
    _ensureBootstrapped(provider);

    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final th = maybeTokens(context);
    final isPhone = PlatformDetector.isPhone(context);
    final hasDesktopTopBar = DesktopTopBarScope.isActive(context);
    final pad = isPhone ? 12.0 : 20.0;

    final activeSource = provider.activeSource;
    final resolvedRepo = provider.activeResolvedRepo;
    final sites = provider.activeSubRepoSites;
    final activeSite = provider.activeSite;

    return Scaffold(
      appBar: hasDesktopTopBar
          ? null
          : AppBar(
              centerTitle: false,
              title: const Text('聚合源'),
              actions: [
                IconButton(
                  tooltip: '刷新当前站点',
                  onPressed: manualRefresh,
                  icon: const AppIcon(Symbols.refresh_rounded),
                ),
                IconButton(
                  tooltip: '管理聚合源',
                  onPressed: _openManageSources,
                  icon: const AppIcon(Symbols.tune_rounded),
                ),
              ],
            ),
      body: SafeArea(
        top: false,
        bottom: false,
        child: activeSource == null
            ? EmptyStateWidget(
                icon: Symbols.movie_filter_rounded,
                message: '暂无已启用的聚合源',
                subtitle: '可在聚合源管理中启用内置 TVBox 多仓 / 备用源，或添加自定义采集地址',
                actionLabel: '管理聚合源',
                actionIcon: Symbols.tune_rounded,
                actionFocusNode: _firstContentFocusNode,
                onActionBack: () => MainScreenFocusScope.focusSidebarOf(context),
                onAction: _openManageSources,
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildControlPanel(
                    context,
                    provider: provider,
                    activeSource: activeSource,
                    resolvedRepo: resolvedRepo,
                    sites: sites,
                    activeSite: activeSite,
                    th: th,
                    scheme: scheme,
                    isPhone: isPhone,
                    pad: pad,
                  ),
                  _buildCategoryStrip(
                    context,
                    provider: provider,
                    resolvedRepo: resolvedRepo,
                    th: th,
                    scheme: scheme,
                    pad: pad,
                  ),
                  Expanded(
                    child: _buildBodyContent(
                      context,
                      provider: provider,
                      activeSource: activeSource,
                      resolvedRepo: resolvedRepo,
                      isPhone: isPhone,
                      pad: pad,
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _buildControlPanel(
    BuildContext context, {
    required AggregatorProvider provider,
    required AggregatorSource activeSource,
    required AggregatorResolvedRepo? resolvedRepo,
    required List<AggregatorCmsSite> sites,
    required AggregatorCmsSite? activeSite,
    required MonoTokens? th,
    required ColorScheme scheme,
    required bool isPhone,
    required double pad,
  }) {
    final surfaceBg = th?.surface ?? scheme.surfaceContainerLow;
    final controlBg = th?.surfaceElevated ?? scheme.surfaceContainerHigh;
    final borderColor = th?.outline ?? scheme.outlineVariant;
    final mutedColor = th?.textMuted ?? scheme.onSurfaceVariant;
    final accent = th?.accent ?? scheme.primary;

    Widget buildSourcePicker({double? maxWidth}) => _SourcePickerButton(
      activeSource: activeSource,
      sources: provider.enabledSources,
      bgColor: controlBg,
      borderColor: borderColor,
      height: _controlHeight,
      radius: _controlRadius,
      maxWidth: maxWidth ?? 168,
      onSelected: (src) {
        _searchController.clear();
        _scrollToTop();
        unawaited(provider.selectSource(src.id));
      },
    );

    Widget? buildSubRepoPicker({double? maxWidth}) => resolvedRepo == null
        ? null
        : _SubRepoPickerButton(
            repo: resolvedRepo,
            selectedSubRepoUrl: provider.selectedSubRepoUrl,
            bgColor: controlBg,
            borderColor: borderColor,
            height: _controlHeight,
            radius: _controlRadius,
            maxWidth: maxWidth ?? 172,
            onSelected: (subUrl) {
              _scrollToTop();
              unawaited(provider.selectSubRepo(subUrl));
            },
          );

    Widget? buildSitePicker({bool expand = false, double maxWidth = 220}) =>
        (sites.isEmpty || activeSite == null)
        ? null
        : _SitePickerButton(
            sites: sites,
            activeSite: activeSite,
            healthLookup: provider.healthForSite,
            bgColor: controlBg,
            borderColor: borderColor,
            height: _controlHeight,
            radius: _controlRadius,
            expand: expand,
            maxWidth: maxWidth,
            onSelected: (site) {
              _scrollToTop();
              unawaited(provider.selectSite(site.siteKey));
            },
          );

    Widget buildProbeButton() => _ToolbarProbeButton(
      isProbing: provider.isProbing,
      completed: provider.probeCompleted,
      total: provider.probeTotal,
      alive: provider.probeAliveCount,
      enabled: sites.isNotEmpty && !provider.isProbing,
      height: _controlHeight,
      radius: _controlRadius,
      bgColor: controlBg,
      borderColor: borderColor,
      accent: th?.good ?? Colors.tealAccent,
      onTap: () => unawaited(_runProbe()),
    );

    Widget buildSearchInput({double? width}) {
      final field = SizedBox(
        height: _controlHeight,
        child: TextField(
          controller: _searchController,
          textInputAction: TextInputAction.search,
          onSubmitted: (_) => _submitSearch(),
          style: const TextStyle(fontSize: 12.5),
          decoration: InputDecoration(
            hintText: '搜索当前聚合源影片…',
            hintStyle: TextStyle(fontSize: 12, color: mutedColor),
            prefixIcon: AppIcon(Symbols.search_rounded, size: 15, color: mutedColor),
            prefixIconConstraints: const BoxConstraints(minWidth: 32, minHeight: _controlHeight),
            suffixIcon: _searchController.text.isEmpty && !provider.isSearchActive
                ? null
                : IconButton(
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 28, minHeight: _controlHeight),
                    icon: const AppIcon(Symbols.close_rounded, size: 14),
                    onPressed: () {
                      _searchController.clear();
                      unawaited(provider.clearSearch());
                    },
                  ),
            filled: true,
            fillColor: controlBg,
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(_controlRadius),
              borderSide: BorderSide(color: borderColor),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(_controlRadius),
              borderSide: BorderSide(color: borderColor),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(_controlRadius),
              borderSide: BorderSide(color: accent, width: 1.3),
            ),
          ),
          onChanged: (_) => setState(() {}),
        ),
      );
      return width != null ? SizedBox(width: width, child: field) : field;
    }

    Widget buildAggregateToggle({bool compact = false}) {
      final active = provider.aggregateSearch;
      return Tooltip(
        message: '开启后并发检索前 10 个可用采集站',
        child: Material(
          color: active ? accent.withValues(alpha: 0.14) : controlBg,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(_controlRadius),
            side: BorderSide(color: active ? accent.withValues(alpha: 0.55) : borderColor),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => provider.setAggregateSearch(!active),
            child: Container(
              height: _controlHeight,
              padding: EdgeInsets.symmetric(horizontal: compact ? 8 : 10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AppIcon(
                    active ? Symbols.check_box_rounded : Symbols.check_box_outline_blank_rounded,
                    size: 15,
                    fill: active ? 1 : 0,
                    color: active ? accent : mutedColor,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    compact ? '聚合搜' : '聚合搜(前10站)',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                      color: active ? accent : (th?.text ?? scheme.onSurface),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    Widget buildSearchActionButton() => Material(
      color: accent,
      borderRadius: BorderRadius.circular(_controlRadius),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: _submitSearch,
        child: Container(
          height: _controlHeight,
          padding: const EdgeInsets.symmetric(horizontal: 13),
          alignment: Alignment.center,
          child: Text(
            '搜索',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: ThemeData.estimateBrightnessForColor(accent) == Brightness.dark ? Colors.white : Colors.black,
            ),
          ),
        ),
      ),
    );

    Widget buildScrapeMenuButton({bool iconOnly = false}) {
      final mode = provider.scrapePosterMode;
      final isOn = mode != AggregatorScrapePosterMode.off;
      return PopupMenuButton<AggregatorScrapePosterMode>(
        tooltip: '独立刮削海报：${mode.label}',
        initialValue: mode,
        onSelected: provider.setScrapePosterMode,
        itemBuilder: (_) => [
          for (final m in AggregatorScrapePosterMode.values)
            CheckedPopupMenuItem(value: m, checked: mode == m, child: Text(m.label)),
        ],
        child: Container(
          height: _controlHeight,
          padding: EdgeInsets.symmetric(horizontal: iconOnly ? 9 : 10),
          decoration: BoxDecoration(
            color: controlBg,
            borderRadius: BorderRadius.circular(_controlRadius),
            border: Border.all(color: isOn ? accent.withValues(alpha: 0.45) : borderColor),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppIcon(Symbols.auto_awesome_rounded, size: 15, color: isOn ? accent : mutedColor),
              if (!iconOnly) ...[
                const SizedBox(width: 5),
                Text(
                  mode == AggregatorScrapePosterMode.prefer
                      ? '优先刮削'
                      : (mode == AggregatorScrapePosterMode.fallback ? '破图刮削' : '不刮削'),
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ],
            ],
          ),
        ),
      );
    }

    Widget buildRefreshRepoButton() => Tooltip(
      message: '重新拉取并刷新当前源配置',
      child: Material(
        color: controlBg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(_controlRadius),
          side: BorderSide(color: borderColor),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => unawaited(provider.ensureRepoLoaded(activeSource, forceRefresh: true)),
          child: SizedBox(
            width: _controlHeight,
            height: _controlHeight,
            child: Center(
              child: provider.isLoadingActiveRepo
                  ? SizedBox.square(
                      dimension: 14,
                      child: CircularProgressIndicator(strokeWidth: 1.8, color: accent),
                    )
                  : const AppIcon(Symbols.refresh_rounded, size: 16),
            ),
          ),
        ),
      ),
    );

    Widget buildManageSourcesButton({bool iconOnly = false}) => Tooltip(
      message: '管理聚合源与 PDF 预设分类',
      child: Material(
        color: controlBg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(_controlRadius),
          side: BorderSide(color: borderColor),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: _openManageSources,
          child: Container(
            height: _controlHeight,
            padding: EdgeInsets.symmetric(horizontal: iconOnly ? 9 : 10),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const AppIcon(Symbols.tune_rounded, size: 15),
                if (!iconOnly) ...[
                  const SizedBox(width: 5),
                  const Text('管理源', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                ],
              ],
            ),
          ),
        ),
      ),
    );

    return Container(
      width: double.infinity,
      margin: EdgeInsets.fromLTRB(pad, isPhone ? 8 : 10, pad, 6),
      padding: EdgeInsets.symmetric(horizontal: isPhone ? 10 : 12, vertical: isPhone ? 9 : 8),
      decoration: BoxDecoration(
        color: surfaceBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: borderColor),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final w = constraints.maxWidth;
          final subPicker = buildSubRepoPicker(maxWidth: w >= 1320 ? 195 : 158);
          final sitePickerExpanded = buildSitePicker(expand: true);

          // Wide desktop (>= 1040 logical px, including 1759px @ 125% DPI = ~1120px inner):
          // Single flush edge-to-edge toolbar row with clear left/right zones.
          if (!isPhone && w >= 1040) {
            final ultraWide = w >= 1280;
            return Row(
              children: [
                buildSourcePicker(maxWidth: ultraWide ? 175 : 154),
                if (subPicker != null) ...[
                  const SizedBox(width: 7),
                  subPicker,
                ],
                if (sitePickerExpanded != null) ...[
                  const SizedBox(width: 7),
                  Expanded(flex: 3, child: sitePickerExpanded),
                ] else
                  const Spacer(),
                const SizedBox(width: 7),
                buildProbeButton(),
                Container(
                  width: 1,
                  height: 18,
                  margin: const EdgeInsets.symmetric(horizontal: 10),
                  color: borderColor,
                ),
                SizedBox(
                  width: ultraWide ? 220 : 172,
                  child: buildSearchInput(),
                ),
                const SizedBox(width: 7),
                buildAggregateToggle(compact: !ultraWide),
                const SizedBox(width: 7),
                buildSearchActionButton(),
                const SizedBox(width: 7),
                buildScrapeMenuButton(iconOnly: !ultraWide),
                const SizedBox(width: 6),
                buildRefreshRepoButton(),
                const SizedBox(width: 6),
                buildManageSourcesButton(iconOnly: false),
              ],
            );
          }

          // Medium desktop / tablet (620 .. 1039): two balanced full-width rows.
          if (!isPhone && w >= 620) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    buildSourcePicker(maxWidth: 168),
                    if (subPicker != null) ...[
                      const SizedBox(width: 7),
                      subPicker,
                    ],
                    if (sitePickerExpanded != null) ...[
                      const SizedBox(width: 7),
                      Expanded(child: sitePickerExpanded),
                    ] else
                      const Spacer(),
                    const SizedBox(width: 7),
                    buildProbeButton(),
                    const SizedBox(width: 6),
                    buildManageSourcesButton(),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(child: buildSearchInput()),
                    const SizedBox(width: 7),
                    buildAggregateToggle(compact: false),
                    const SizedBox(width: 7),
                    buildSearchActionButton(),
                    const SizedBox(width: 7),
                    buildScrapeMenuButton(),
                    const SizedBox(width: 6),
                    buildRefreshRepoButton(),
                  ],
                ),
              ],
            );
          }

          // Phone / narrow (< 620): compact scrollable picker row + search row.
          final sitePickerScrollable = buildSitePicker(expand: false, maxWidth: 195);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    buildSourcePicker(maxWidth: 155),
                    if (subPicker != null) ...[
                      const SizedBox(width: 6),
                      subPicker,
                    ],
                    if (sitePickerScrollable != null) ...[
                      const SizedBox(width: 6),
                      sitePickerScrollable,
                    ],
                    const SizedBox(width: 6),
                    buildProbeButton(),
                    const SizedBox(width: 6),
                    buildScrapeMenuButton(iconOnly: true),
                    const SizedBox(width: 6),
                    buildManageSourcesButton(iconOnly: true),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(child: buildSearchInput()),
                  const SizedBox(width: 6),
                  buildAggregateToggle(compact: true),
                  const SizedBox(width: 6),
                  buildSearchActionButton(),
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildCategoryStrip(
    BuildContext context, {
    required AggregatorProvider provider,
    required AggregatorResolvedRepo? resolvedRepo,
    required MonoTokens? th,
    required ColorScheme scheme,
    required double pad,
  }) {
    final categories = provider.activeCategories;
    final selectedId = provider.selectedCategoryId;
    final accent = th?.accent ?? scheme.primary;
    final activeTextColor = ThemeData.estimateBrightnessForColor(accent) == Brightness.dark ? Colors.white : Colors.black;
    final chipBg = th?.surface ?? scheme.surfaceContainerLow;
    final borderColor = th?.outline ?? scheme.outlineVariant;
    final muted = th?.textMuted ?? scheme.onSurfaceVariant;

    final chips = <({String? id, String label, IconData? icon, Color? iconColor})>[
      (
        id: null,
        label: provider.isSearchActive ? '搜索结果 (${provider.visibleItems.length})' : '全部',
        icon: null,
        iconColor: null,
      ),
      if (provider.favoritesCount > 0)
        (
          id: AggregatorProvider.specialCategoryFavorites,
          label: '收藏 (${provider.favoritesCount})',
          icon: Symbols.star_rounded,
          iconColor: Colors.amber,
        ),
      if (provider.historyCount > 0)
        (
          id: AggregatorProvider.specialCategoryHistory,
          label: '观看记录 (${provider.historyCount})',
          icon: Symbols.history_rounded,
          iconColor: null,
        ),
      for (final c in categories) (id: c.typeId, label: c.shortLabel, icon: null, iconColor: null),
    ];

    final repoProgress = provider.activeRepoProgress;
    final fullStatsTooltip = resolvedRepo != null
        ? '已加载 ${resolvedRepo.totalUniqueSites} 个唯一接口 · 去重 ${resolvedRepo.totalDedupedCount} 个 · 跳过 ${resolvedRepo.totalSkippedIncompatible} 个不兼容插件项'
        : (provider.isLoadingActiveRepo
              ? (repoProgress != null
                    ? '正在解析多仓 (${repoProgress.completed}/${repoProgress.total})…'
                    : '正在加载订阅配置…')
              : null);
    final compactStats = resolvedRepo != null
        ? '${resolvedRepo.totalUniqueSites} 接口 · 去重 ${resolvedRepo.totalDedupedCount}'
        : (provider.isLoadingActiveRepo && repoProgress != null
              ? '解析 ${repoProgress.completed}/${repoProgress.total}'
              : null);

    Widget buildChip(({String? id, String label, IconData? icon, Color? iconColor}) entry) {
      final active = !provider.isSearchActive ? selectedId == entry.id : entry.id == null;
      return Material(
        color: active ? accent : chipBg,
        shape: StadiumBorder(
          side: BorderSide(color: active ? accent : borderColor, width: 0.9),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            _scrollToTop();
            if (entry.id == null && provider.isSearchActive) {
              _searchController.clear();
              unawaited(provider.clearSearch());
            } else {
              unawaited(provider.selectCategory(entry.id));
            }
          },
          child: Container(
            height: 29,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            alignment: Alignment.center,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (entry.icon != null) ...[
                  AppIcon(
                    entry.icon!,
                    size: 13.5,
                    fill: 1,
                    color: active ? activeTextColor : (entry.iconColor ?? muted),
                  ),
                  const SizedBox(width: 4),
                ],
                Text(
                  entry.label,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.1,
                    fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                    color: active ? activeTextColor : (th?.text ?? scheme.onSurface),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final showExpandButton = chips.length > 8;
    final trailingMeta = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showExpandButton) ...[
          const SizedBox(width: 8),
          Tooltip(
            message: _categoriesExpanded ? '收起分类栏' : '展开全部分类',
            child: Material(
              color: chipBg,
              shape: StadiumBorder(side: BorderSide(color: borderColor, width: 0.9)),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => setState(() => _categoriesExpanded = !_categoriesExpanded),
                child: Container(
                  height: 29,
                  padding: const EdgeInsets.symmetric(horizontal: 9),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_categoriesExpanded ? '收起' : '展开', style: TextStyle(fontSize: 11.5, color: muted)),
                      const SizedBox(width: 2),
                      AppIcon(
                        _categoriesExpanded ? Symbols.expand_less_rounded : Symbols.expand_more_rounded,
                        size: 15,
                        color: muted,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
        if (compactStats != null && !PlatformDetector.isPhone(context)) ...[
          const SizedBox(width: 10),
          Tooltip(
            message: fullStatsTooltip ?? compactStats,
            child: Text(
              compactStats,
              style: TextStyle(fontSize: 11.5, color: muted),
            ),
          ),
        ],
      ],
    );

    if (_categoriesExpanded) {
      return Padding(
        padding: EdgeInsets.fromLTRB(pad, 4, pad, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Wrap(
                    spacing: 7,
                    runSpacing: 7,
                    children: [for (final entry in chips) buildChip(entry)],
                  ),
                ),
                trailingMeta,
              ],
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: EdgeInsets.fromLTRB(pad, 4, pad, 6),
      child: SizedBox(
        height: 31,
        child: Row(
          children: [
            Expanded(
              child: Listener(
                onPointerSignal: (event) {
                  if (event is PointerScrollEvent && _categoryScrollController.hasClients) {
                    final delta = event.scrollDelta.dx != 0 ? event.scrollDelta.dx : event.scrollDelta.dy;
                    final pos = _categoryScrollController.position;
                    final target = (pos.pixels + delta).clamp(pos.minScrollExtent, pos.maxScrollExtent);
                    if (target != pos.pixels) {
                      _categoryScrollController.jumpTo(target);
                    }
                  }
                },
                child: ScrollConfiguration(
                  behavior: ScrollConfiguration.of(context).copyWith(
                    scrollbars: false,
                    dragDevices: const {
                      PointerDeviceKind.touch,
                      PointerDeviceKind.mouse,
                      PointerDeviceKind.trackpad,
                    },
                  ),
                  child: ListView.separated(
                    controller: _categoryScrollController,
                    scrollDirection: Axis.horizontal,
                    itemCount: chips.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 7),
                    itemBuilder: (_, idx) => Center(child: buildChip(chips[idx])),
                  ),
                ),
              ),
            ),
            trailingMeta,
          ],
        ),
      ),
    );
  }

  Widget _buildBodyContent(
    BuildContext context, {
    required AggregatorProvider provider,
    required AggregatorSource activeSource,
    required AggregatorResolvedRepo? resolvedRepo,
    required bool isPhone,
    required double pad,
  }) {
    final items = provider.visibleItems;

    if (provider.isLoadingActiveRepo && resolvedRepo == null) {
      final prog = provider.activeRepoProgress;
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 14),
            Text(
              prog != null
                  ? '正在解析多仓订阅「${activeSource.name}」(${prog.completed}/${prog.total})...'
                  : '正在加载聚合源「${activeSource.name}」...',
            ),
          ],
        ),
      );
    }

    if (provider.activeRepoError != null && resolvedRepo == null) {
      return ErrorStateWidget(
        message: provider.activeRepoError!,
        icon: Symbols.cloud_off_rounded,
        onRetry: () => unawaited(provider.ensureRepoLoaded(activeSource, forceRefresh: true)),
        actionFocusNode: _firstContentFocusNode,
      );
    }

    if (resolvedRepo != null && resolvedRepo.allUniqueSites.isEmpty) {
      return EmptyStateWidget(
        icon: Symbols.extension_off_rounded,
        message: '该订阅下没有可直接调用的标准 JSON/XML 接口',
        subtitle: '已跳过 ${resolvedRepo.totalSkippedIncompatible} 个仅限 Android TVBox 插件/JAR 运行时的条目，请切换其他聚合源或子仓',
        actionLabel: '管理聚合源',
        actionIcon: Symbols.tune_rounded,
        actionFocusNode: _firstContentFocusNode,
        onAction: _openManageSources,
      );
    }

    if (provider.isLoadingItems && items.isEmpty) {
      return _PosterSkeletonGrid(isPhone: isPhone, pad: pad);
    }

    if (provider.itemsError != null && items.isEmpty) {
      return Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppIcon(Symbols.wifi_off_rounded, size: 52, color: Theme.of(context).colorScheme.error),
                const SizedBox(height: 14),
                Text(
                  provider.itemsError!,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: 18),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  alignment: WrapAlignment.center,
                  children: [
                    FilledButton.icon(
                      focusNode: _firstContentFocusNode,
                      onPressed: () => unawaited(_runProbe()),
                      icon: const AppIcon(Symbols.bolt_rounded, size: 18),
                      label: const Text('测活并自动切换可用站'),
                    ),
                    OutlinedButton.icon(
                      onPressed: manualRefresh,
                      icon: const AppIcon(Symbols.refresh_rounded, size: 18),
                      label: const Text('重试当前站'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (items.isEmpty) {
      return EmptyStateWidget(
        icon: Symbols.movie_off_rounded,
        message: provider.isSearchActive ? '未搜索到相关影片' : '当前分类暂无影片',
        subtitle: provider.isSearchActive ? '可尝试勾选「聚合搜(前10站)」或换一个关键词' : '可切换其他分类或点击「测活优选」切换站点',
        actionLabel: provider.isSearchActive ? '清除搜索' : '测活优选',
        actionIcon: provider.isSearchActive ? Symbols.clear_all_rounded : Symbols.bolt_rounded,
        actionFocusNode: _firstContentFocusNode,
        onAction: () {
          if (provider.isSearchActive) {
            _searchController.clear();
            unawaited(provider.clearSearch());
          } else {
            unawaited(_runProbe());
          }
        },
      );
    }

    return ListenableBuilder(
      listenable: provider.scraper,
      builder: (context, _) {
        return CustomScrollView(
          controller: _gridScrollController,
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(pad, 6, pad, 16),
              sliver: SliverGrid(
                gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: isPhone ? 132 : 182,
                  mainAxisSpacing: isPhone ? 14 : 18,
                  crossAxisSpacing: isPhone ? 10 : 14,
                  childAspectRatio: 0.57,
                ),
                delegate: SliverChildBuilderDelegate((context, index) {
                  final item = items[index];
                  return _VodPosterCard(
                    item: item,
                    focusNode: index == 0 ? _firstContentFocusNode : null,
                    isFavorite: provider.isFavorite(item),
                    scrapedMeta: provider.scraper.peekForItem(item),
                    scrapePosterMode: provider.scrapePosterMode,
                    onRequestScrapeFallback: () => provider.scraper.enqueueCardScrape(item),
                    onTap: () => _openDetail(item),
                    onToggleFavorite: () => unawaited(provider.toggleFavorite(item)),
                  );
                }, childCount: items.length),
              ),
            ),
            if (provider.isLoadingMore)
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.symmetric(vertical: 20),
                  child: Center(child: CircularProgressIndicator(strokeWidth: 2.5)),
                ),
              )
            else if (provider.hasMoreItems)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 20),
                  child: Center(
                    child: OutlinedButton(
                      onPressed: () => unawaited(provider.loadCurrentSitePage()),
                      child: const Text('加载更多'),
                    ),
                  ),
                ),
              ),
            const SliverSystemBottomInset(),
          ],
        );
      },
    );
  }
}

class _ToolbarProbeButton extends StatelessWidget {
  const _ToolbarProbeButton({
    required this.isProbing,
    required this.completed,
    required this.total,
    required this.alive,
    required this.enabled,
    required this.height,
    required this.radius,
    required this.bgColor,
    required this.borderColor,
    required this.accent,
    required this.onTap,
  });

  final bool isProbing;
  final int completed;
  final int total;
  final int alive;
  final bool enabled;
  final double height;
  final double radius;
  final Color bgColor;
  final Color borderColor;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final progress = (isProbing && total > 0) ? (completed / total).clamp(0.0, 1.0) : 0.0;
    return Tooltip(
      message: isProbing ? '正在并发探测标准接口延迟与可用性…' : '并发探测所有标准接口并自动切换至最快可用站点',
      child: Material(
        color: bgColor,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius),
          side: BorderSide(color: isProbing ? accent.withValues(alpha: 0.55) : borderColor),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: enabled ? onTap : null,
          child: SizedBox(
            height: height,
            child: Stack(
              alignment: Alignment.center,
              children: [
                if (isProbing && progress > 0)
                  Positioned.fill(
                    child: FractionallySizedBox(
                      alignment: Alignment.centerLeft,
                      widthFactor: progress,
                      child: ColoredBox(color: accent.withValues(alpha: 0.18)),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (isProbing)
                        SizedBox.square(
                          dimension: 13,
                          child: CircularProgressIndicator(strokeWidth: 1.8, color: accent),
                        )
                      else
                        AppIcon(Symbols.bolt_rounded, size: 15, color: accent),
                      const SizedBox(width: 5),
                      Text(
                        isProbing ? '测活 $completed/$total · $alive活' : '测活优选',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: enabled || isProbing
                              ? Theme.of(context).colorScheme.onSurface
                              : Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.45),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PosterSkeletonGrid extends StatelessWidget {
  const _PosterSkeletonGrid({required this.isPhone, required this.pad});

  final bool isPhone;
  final double pad;

  @override
  Widget build(BuildContext context) {
    final th = maybeTokens(context);
    final scheme = Theme.of(context).colorScheme;
    final boxColor = (th?.surfaceElevated ?? scheme.surfaceContainerHigh).withValues(alpha: 0.65);
    return GridView.builder(
      padding: EdgeInsets.fromLTRB(pad, 6, pad, 16),
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: isPhone ? 132 : 182,
        mainAxisSpacing: isPhone ? 14 : 18,
        crossAxisSpacing: isPhone ? 10 : 14,
        childAspectRatio: 0.57,
      ),
      itemCount: 14,
      itemBuilder: (_, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                color: boxColor,
                borderRadius: BorderRadius.circular(11),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Container(
            height: 12,
            width: 110,
            decoration: BoxDecoration(color: boxColor, borderRadius: BorderRadius.circular(4)),
          ),
          const SizedBox(height: 5),
          Container(
            height: 10,
            width: 78,
            decoration: BoxDecoration(color: boxColor.withValues(alpha: 0.6), borderRadius: BorderRadius.circular(4)),
          ),
        ],
      ),
    );
  }
}

class _SourcePickerButton extends StatelessWidget {
  const _SourcePickerButton({
    required this.activeSource,
    required this.sources,
    required this.bgColor,
    required this.borderColor,
    required this.height,
    required this.radius,
    required this.maxWidth,
    required this.onSelected,
  });

  final AggregatorSource activeSource;
  final List<AggregatorSource> sources;
  final Color bgColor;
  final Color borderColor;
  final double height;
  final double radius;
  final double maxWidth;
  final ValueChanged<AggregatorSource> onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final entries = <PopupMenuEntry<AggregatorSource>>[];
    AggregatorSourceCategory? lastCategory;
    for (final src in sources) {
      if (src.category != lastCategory) {
        if (entries.isNotEmpty) entries.add(const PopupMenuDivider(height: 8));
        lastCategory = src.category;
        entries.add(
          PopupMenuItem<AggregatorSource>(
            enabled: false,
            height: 28,
            child: Text(
              src.category.label,
              style: theme.textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
        );
      }
      entries.add(
        CheckedPopupMenuItem<AggregatorSource>(
          value: src,
          checked: src.id == activeSource.id,
          child: Text(src.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      );
    }

    return PopupMenuButton<AggregatorSource>(
      tooltip: '切换聚合订阅源',
      onSelected: onSelected,
      constraints: const BoxConstraints(maxHeight: 460, minWidth: 220),
      itemBuilder: (_) => entries,
      child: _DropdownShell(
        label: activeSource.name,
        bgColor: bgColor,
        borderColor: borderColor,
        height: height,
        radius: radius,
        maxWidth: maxWidth,
      ),
    );
  }
}

class _SubRepoPickerButton extends StatelessWidget {
  const _SubRepoPickerButton({
    required this.repo,
    required this.selectedSubRepoUrl,
    required this.bgColor,
    required this.borderColor,
    required this.height,
    required this.radius,
    required this.maxWidth,
    required this.onSelected,
  });

  final AggregatorResolvedRepo repo;
  final String? selectedSubRepoUrl;
  final Color bgColor;
  final Color borderColor;
  final double height;
  final double radius;
  final double maxWidth;
  final ValueChanged<String?> onSelected;

  @override
  Widget build(BuildContext context) {
    if (!repo.isMultiRepo) {
      return _DropdownShell(
        label: '当前单仓 (${repo.totalUniqueSites} 接口)',
        bgColor: bgColor,
        borderColor: borderColor,
        height: height,
        radius: radius,
        maxWidth: maxWidth,
        showArrow: false,
      );
    }

    final currentLabel = selectedSubRepoUrl == null
        ? '全部子仓聚合 (${repo.totalUniqueSites} 接口)'
        : () {
            for (final sub in repo.subRepos) {
              if (sub.url == selectedSubRepoUrl) {
                return '${sub.name} (${sub.sites.length} 接口)';
              }
            }
            return '全部子仓聚合 (${repo.totalUniqueSites} 接口)';
          }();

    return PopupMenuButton<String>(
      tooltip: '切换子仓范围',
      onSelected: (val) => onSelected(val == '__all__' ? null : val),
      constraints: const BoxConstraints(maxHeight: 460, minWidth: 240),
      itemBuilder: (_) => [
        CheckedPopupMenuItem<String>(
          value: '__all__',
          checked: selectedSubRepoUrl == null,
          child: Text('全部子仓聚合 (${repo.totalUniqueSites} 个标准接口)'),
        ),
        const PopupMenuDivider(height: 8),
        for (final sub in repo.subRepos)
          CheckedPopupMenuItem<String>(
            value: sub.url,
            checked: selectedSubRepoUrl == sub.url,
            child: Row(
              children: [
                Expanded(child: Text(sub.name, maxLines: 1, overflow: TextOverflow.ellipsis)),
                const SizedBox(width: 8),
                Text(
                  sub.error != null ? '失败' : '${sub.sites.length}',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: sub.error != null
                        ? Theme.of(context).colorScheme.error
                        : Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
      ],
      child: _DropdownShell(
        label: currentLabel,
        bgColor: bgColor,
        borderColor: borderColor,
        height: height,
        radius: radius,
        maxWidth: maxWidth,
      ),
    );
  }
}

class _SitePickerButton extends StatelessWidget {
  const _SitePickerButton({
    required this.sites,
    required this.activeSite,
    required this.healthLookup,
    required this.bgColor,
    required this.borderColor,
    required this.height,
    required this.radius,
    required this.maxWidth,
    this.expand = false,
    required this.onSelected,
  });

  final List<AggregatorCmsSite> sites;
  final AggregatorCmsSite activeSite;
  final AggregatorSiteHealth? Function(String siteKey) healthLookup;
  final Color bgColor;
  final Color borderColor;
  final double height;
  final double radius;
  final double maxWidth;
  final bool expand;
  final ValueChanged<AggregatorCmsSite> onSelected;

  @override
  Widget build(BuildContext context) {
    final activeHealth = healthLookup(activeSite.siteKey);
    final latSuffix = (activeHealth?.alive == true && activeHealth?.latencyMs != null)
        ? ' · ${activeHealth!.latencyMs}ms'
        : '';

    return PopupMenuButton<AggregatorCmsSite>(
      tooltip: '切换标准采集接口：${activeSite.displayLabel}$latSuffix',
      onSelected: onSelected,
      constraints: const BoxConstraints(maxHeight: 480, minWidth: 280),
      itemBuilder: (context) => [
        for (final site in sites)
          CheckedPopupMenuItem<AggregatorCmsSite>(
            value: site,
            checked: site.siteKey == activeSite.siteKey,
            child: Builder(
              builder: (ctx) {
                final h = healthLookup(site.siteKey);
                final dotColor = h == null ? Colors.grey : (h.alive ? Colors.greenAccent : Colors.redAccent);
                return Row(
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(site.displayLabel, maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                    if (h != null) ...[
                      const SizedBox(width: 8),
                      Text(
                        h.alive ? '${h.latencyMs ?? 0}ms' : '失效',
                        style: TextStyle(
                          fontSize: 11,
                          color: h.alive ? Colors.greenAccent : Theme.of(ctx).colorScheme.error,
                        ),
                      ),
                    ],
                  ],
                );
              },
            ),
          ),
      ],
      child: _DropdownShell(
        label: '${activeSite.displayLabel}$latSuffix',
        bgColor: bgColor,
        borderColor: borderColor,
        height: height,
        radius: radius,
        maxWidth: expand ? double.infinity : maxWidth,
        expand: expand,
        statusColor: activeHealth == null ? null : (activeHealth.alive ? Colors.greenAccent : Colors.redAccent),
      ),
    );
  }
}

class _DropdownShell extends StatelessWidget {
  const _DropdownShell({
    required this.label,
    required this.bgColor,
    required this.borderColor,
    required this.height,
    required this.radius,
    required this.maxWidth,
    this.expand = false,
    this.showArrow = true,
    this.statusColor,
  });

  final String label;
  final Color bgColor;
  final Color borderColor;
  final double height;
  final double radius;
  final double maxWidth;
  final bool expand;
  final bool showArrow;
  final Color? statusColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      width: expand ? double.infinity : null,
      constraints: expand ? null : BoxConstraints(maxWidth: maxWidth),
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
        children: [
          if (statusColor != null) ...[
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(color: statusColor, shape: BoxShape.circle),
            ),
            const SizedBox(width: 6),
          ],
          if (expand)
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
              ),
            )
          else
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
              ),
            ),
          if (showArrow) ...[
            const SizedBox(width: 3),
            const AppIcon(Symbols.keyboard_arrow_down_rounded, size: 16),
          ],
        ],
      ),
    );
  }
}

class _VodPosterCard extends StatefulWidget {
  const _VodPosterCard({
    required this.item,
    this.focusNode,
    required this.isFavorite,
    required this.scrapedMeta,
    required this.scrapePosterMode,
    required this.onRequestScrapeFallback,
    required this.onTap,
    required this.onToggleFavorite,
  });

  final AggregatorVodItem item;
  final FocusNode? focusNode;
  final bool isFavorite;
  final AggregatorScrapedMeta? scrapedMeta;
  final AggregatorScrapePosterMode scrapePosterMode;
  final VoidCallback onRequestScrapeFallback;
  final VoidCallback onTap;
  final VoidCallback onToggleFavorite;

  @override
  State<_VodPosterCard> createState() => _VodPosterCardState();
}

class _VodPosterCardState extends State<_VodPosterCard> {
  bool _hovered = false;
  bool _triggeredFallback = false;
  final Set<String> _failedUrls = {};

  @override
  void initState() {
    super.initState();
    _maybeQueueScrape();
  }

  @override
  void didUpdateWidget(covariant _VodPosterCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.uniqueKey != widget.item.uniqueKey) {
      _triggeredFallback = false;
      _failedUrls.clear();
    }
    if (oldWidget.scrapePosterMode != widget.scrapePosterMode || oldWidget.item.uniqueKey != widget.item.uniqueKey) {
      _maybeQueueScrape();
    }
  }

  void _maybeQueueScrape() {
    if (widget.scrapePosterMode == AggregatorScrapePosterMode.off) return;
    final hasRawPic = widget.item.vodPic != null && widget.item.vodPic!.isNotEmpty;
    final hasScrapedPic = widget.scrapedMeta?.posterUrl?.isNotEmpty == true;
    if (hasScrapedPic) return;

    if (widget.scrapePosterMode == AggregatorScrapePosterMode.prefer || !hasRawPic) {
      if (!_triggeredFallback) {
        _triggeredFallback = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) widget.onRequestScrapeFallback();
        });
      }
    }
  }

  String? _resolvePosterUrl() {
    final scrapedPic = widget.scrapedMeta?.posterUrl;
    final rawPic = widget.item.vodPic;
    final candidates = <String>[
      if (widget.scrapePosterMode == AggregatorScrapePosterMode.prefer) ...[
        if (scrapedPic != null && scrapedPic.isNotEmpty) scrapedPic,
        if (rawPic != null && rawPic.isNotEmpty) rawPic,
      ] else ...[
        if (rawPic != null && rawPic.isNotEmpty && !_triggeredFallback) rawPic,
        if (scrapedPic != null && scrapedPic.isNotEmpty) scrapedPic,
        if (rawPic != null && rawPic.isNotEmpty) rawPic,
      ],
    ];
    for (final url in candidates) {
      if (!_failedUrls.contains(url)) return url;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final th = maybeTokens(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final posterUrl = _resolvePosterUrl();
    final rating = widget.scrapedMeta?.rating != null
        ? widget.scrapedMeta!.rating!.toStringAsFixed(1)
        : widget.item.vodScore;

    return FocusableWrapper(
      focusNode: widget.focusNode,
      onSelect: widget.onTap,
      onLongPress: widget.onToggleFavorite,
      borderRadius: 12,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          onTap: widget.onTap,
          onLongPress: widget.onToggleFavorite,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 140),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(
                      color: _hovered
                          ? (th?.accent ?? scheme.primary).withValues(alpha: 0.78)
                          : (th?.outline ?? scheme.outlineVariant).withValues(alpha: 0.55),
                      width: _hovered ? 1.5 : 0.8,
                    ),
                    color: th?.surfaceElevated ?? scheme.surfaceContainerHighest,
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (posterUrl != null && posterUrl.isNotEmpty)
                        CachedNetworkImage(
                          key: ValueKey(posterUrl),
                          imageUrl: posterUrl,
                          fit: BoxFit.cover,
                          httpHeaders: const {
                            'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/126.0.0.0',
                          },
                          placeholder: (_, _) => _PosterPlaceholder(title: widget.item.vodName),
                          errorBuilder: (_, _, _) {
                            if (!_failedUrls.contains(posterUrl)) {
                              WidgetsBinding.instance.addPostFrameCallback((_) {
                                if (!mounted) return;
                                setState(() => _failedUrls.add(posterUrl));
                                if (widget.scrapePosterMode != AggregatorScrapePosterMode.off && !_triggeredFallback) {
                                  _triggeredFallback = true;
                                  widget.onRequestScrapeFallback();
                                }
                              });
                            }
                            return _PosterPlaceholder(title: widget.item.vodName);
                          },
                        )
                      else
                        _PosterPlaceholder(title: widget.item.vodName),

                      const Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        height: 46,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.bottomCenter,
                              end: Alignment.topCenter,
                              colors: [Color(0xC8000000), Colors.transparent],
                            ),
                          ),
                        ),
                      ),

                      if (rating != null && rating.isNotEmpty)
                        Positioned(
                          top: 7,
                          left: 7,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: const Color(0xCC111318),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              '★ $rating',
                              style: const TextStyle(
                                color: Colors.amber,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),

                      if (widget.isFavorite)
                        Positioned(
                          top: 7,
                          right: 7,
                          child: Container(
                            padding: const EdgeInsets.all(4),
                            decoration: const BoxDecoration(
                              color: Color(0xB8111318),
                              shape: BoxShape.circle,
                            ),
                            child: const AppIcon(Symbols.star_rounded, size: 13, fill: 1, color: Colors.amber),
                          ),
                        ),

                      if (widget.item.vodRemarks != null && widget.item.vodRemarks!.isNotEmpty)
                        Positioned(
                          right: 7,
                          bottom: 7,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 130),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
                              decoration: BoxDecoration(
                                color: const Color(0xCC111318),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                widget.item.vodRemarks!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 7),
              Text(
                widget.item.vodName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(fontSize: 13, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 2),
              Text(
                widget.item.cardSubtitle.isNotEmpty ? widget.item.cardSubtitle : widget.item.siteName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontSize: 11,
                  color: th?.textMuted ?? scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PosterPlaceholder extends StatelessWidget {
  const _PosterPlaceholder({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final th = maybeTokens(context);
    final scheme = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            th?.surfaceElevated ?? scheme.surfaceContainerHigh,
            th?.surface ?? scheme.surfaceContainerLowest,
          ],
        ),
      ),
      padding: const EdgeInsets.all(12),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppIcon(Symbols.movie_rounded, size: 28, color: (th?.textMuted ?? scheme.onSurfaceVariant).withValues(alpha: 0.5)),
            const SizedBox(height: 8),
            Text(
              title,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 11.5, color: th?.textMuted ?? scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}
