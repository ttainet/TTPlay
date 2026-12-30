import 'dart:async';
import 'dart:math' as math;

import 'package:cached_network_image_ce/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../focus/focus_memory_tracker.dart';
import '../../focus/focusable_action_bar.dart';
import '../../focus/focusable_text_field.dart';
import '../../focus/focusable_wrapper.dart';
import '../../i18n/strings.g.dart';
import '../../iptv/iptv_models.dart';
import '../../iptv/iptv_playback_session.dart';
import '../../iptv/iptv_provider.dart';
import '../../mixins/refreshable.dart';
import '../../navigation/main_screen_scope.dart';
import '../../providers/multi_server_provider.dart';
import '../../theme/mono_tokens.dart';
import '../../theme/v3_surfaces.dart';
import '../livetv/live_tv_screen.dart';
import '../../utils/app_logger.dart';
import '../../utils/desktop_window_padding.dart';
import '../../utils/dialogs.dart';
import '../../utils/platform_detector.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/app_menu.dart';
import '../../widgets/desktop_top_bar.dart';
import '../../widgets/dialog_action_button.dart';
import '../../widgets/focusable_list_tile.dart';
import '../../widgets/focusable_tab_chip.dart';
import '../../widgets/system_bottom_inset.dart';
import '../libraries/state_messages.dart';
import '../ttplay_admin/ttplay_admin_guard.dart';
import '../aggregator/aggregator_screen.dart';
import 'iptv_sources_screen.dart';

/// Dedicated IPTV screen displaying grouped live channels, favorites, search, multi-line picker, and EPG info.
class IptvScreen extends StatefulWidget {
  const IptvScreen({super.key});

  @override
  State<IptvScreen> createState() => _IptvScreenState();
}

class _IptvScreenState extends State<IptvScreen> with FocusableTab, ManualRefreshable {
  static const String _allGroupKey = '__iptv_all__';
  static const String _favoritesGroupKey = '__iptv_favorites__';
  static final DateFormat _epgTimeFmt = DateFormat('HH:mm');
  static final DateFormat _cacheTimeFmt = DateFormat('MM-dd HH:mm');

  final GlobalKey<FocusableActionBarState> _actionBarKey = GlobalKey();
  final FocusNode _firstContentFocusNode = FocusNode(debugLabel: 'iptv_first_content');
  final FocusNode _searchFocusNode = FocusNode(debugLabel: 'iptv_search');
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _gridScrollController = ScrollController();
  final FocusMemoryTracker _groupFocusTracker = FocusMemoryTracker(debugLabelPrefix: 'iptv_group');
  final List<FocusNode> _sourceTabFocusNodes = [];

  String? _lastObservedSourceId;
  String? _selectedGroup;
  bool _searchVisible = false;
  String _searchQuery = '';
  bool _isRefreshing = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncObservedActiveSource(context.read<IptvProvider>());
  }

  @override
  void dispose() {
    _firstContentFocusNode.dispose();
    _searchFocusNode.dispose();
    _searchController.dispose();
    _gridScrollController.dispose();
    _groupFocusTracker.dispose();
    for (final node in _sourceTabFocusNodes) {
      node.dispose();
    }
    _sourceTabFocusNodes.clear();
    super.dispose();
  }

  void _syncSourceTabFocusNodes(int count) {
    while (_sourceTabFocusNodes.length < count) {
      _sourceTabFocusNodes.add(FocusNode(debugLabel: 'iptv_source_${_sourceTabFocusNodes.length}'));
    }
    while (_sourceTabFocusNodes.length > count) {
      _sourceTabFocusNodes.removeLast().dispose();
    }
  }

  String _groupFocusKey(String? group) {
    if (group == null) return _allGroupKey;
    if (group == _favoritesGroupKey) return _favoritesGroupKey;
    return 'g:$group';
  }

  void _syncObservedActiveSource(IptvProvider provider) {
    final active = provider.activeSource;
    if (active == null) {
      _lastObservedSourceId = null;
      return;
    }
    if (_lastObservedSourceId == active.id) return;
    _lastObservedSourceId = active.id;
    _selectedGroup = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_gridScrollController.hasClients) {
        _gridScrollController.jumpTo(0);
      }
      unawaited(provider.ensureLoaded(active));
    });
  }

  void _selectSource(IptvSource source) {
    final provider = context.read<IptvProvider>();
    if (provider.activeSource?.id == source.id) return;
    _lastObservedSourceId = source.id;
    setState(() => _selectedGroup = null);
    if (_gridScrollController.hasClients) {
      _gridScrollController.jumpTo(0);
    }
    provider.selectSource(source.id);
    unawaited(provider.ensureLoaded(source));
  }

  void _focusSidebar() => MainScreenFocusScope.focusSidebarOf(context);

  void _focusSelectedGroup() {
    final target =
        _groupFocusTracker.nodeFor(_groupFocusKey(_selectedGroup)) ?? _groupFocusTracker.nodeFor(_allGroupKey);
    if (target != null && target.canRequestFocus) {
      target.requestFocus();
    } else {
      _focusSidebar();
    }
  }

  void _focusChannelGrid() {
    if (_firstContentFocusNode.canRequestFocus) {
      _firstContentFocusNode.requestFocus();
      return;
    }
    if (_searchVisible && _searchFocusNode.canRequestFocus) {
      _searchFocusNode.requestFocus();
    }
  }

  void _focusAppBar({bool hasSourceChips = false}) {
    if (hasSourceChips && _sourceTabFocusNodes.isNotEmpty && _sourceTabFocusNodes.first.canRequestFocus) {
      _sourceTabFocusNodes.first.requestFocus();
      return;
    }
    _actionBarKey.currentState?.requestFocusOnFirst();
  }

  void _selectGroup(String? group, {bool focusGridIfAlreadySelected = false}) {
    if (_selectedGroup == group) {
      if (focusGridIfAlreadySelected) {
        _focusChannelGrid();
      }
      return;
    }
    setState(() => _selectedGroup = group);
    if (_gridScrollController.hasClients) {
      _gridScrollController.jumpTo(0);
    }
  }

  void _selectGroupAndFocusGrid(String? group) {
    if (_selectedGroup != group) {
      setState(() => _selectedGroup = group);
      if (_gridScrollController.hasClients) {
        _gridScrollController.jumpTo(0);
      }
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _focusChannelGrid();
    });
  }

  @override
  void focusActiveTabIfReady() {
    if (!mounted) return;
    final activeGroupNode =
        _groupFocusTracker.nodeFor(_groupFocusKey(_selectedGroup)) ?? _groupFocusTracker.nodeFor(_allGroupKey);
    if (activeGroupNode != null && activeGroupNode.canRequestFocus) {
      activeGroupNode.requestFocus();
      return;
    }
    if (_firstContentFocusNode.canRequestFocus) {
      _firstContentFocusNode.requestFocus();
    }
  }

  @override
  void manualRefresh() {
    unawaited(_refreshFromToolbar());
  }

  Future<void> _refreshFromToolbar() async {
    if (_isRefreshing) return;
    final provider = context.read<IptvProvider>();
    final appSession = maybeReadAppSession(context);
    final binder = maybeReadTtplayBinder(context);
    final isSelfHosted = (appSession?.isSelfHosted ?? false) || provider.isCloudMode;

    setState(() => _isRefreshing = true);
    try {
      if (isSelfHosted && binder != null && binder.isMediaLibraryV1Active) {
        try {
          await binder.syncCloudProjection(full: false);
        } catch (e) {
          appLogger.w('IPTV cloud projection sync failed: $e');
        }
      }
      if (!mounted) return;
      final active = provider.activeSource;
      if (active != null) {
        await provider.ensureLoaded(active, forceRefresh: true);
      }
    } finally {
      if (mounted) {
        setState(() => _isRefreshing = false);
      }
    }
  }

  void _toggleSearch({bool restoreGroupFocus = false}) {
    final opening = !_searchVisible;
    setState(() {
      _searchVisible = opening;
      if (!opening) {
        _searchQuery = '';
        _searchController.clear();
      }
    });
    if (opening) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _searchFocusNode.requestFocus();
      });
    } else if (restoreGroupFocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focusSelectedGroup();
      });
    }
  }

  void _openManageSources() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'IPTV 直播源'),
        builder: (_) => const IptvSourcesScreen(),
      ),
    );
  }

  void _playChannel(IptvChannel channel, List<IptvChannel> queue, {int variantIndex = 0}) {
    unawaited(navigateToIptvChannel(context, channel: channel, channels: queue, variantIndex: variantIndex));
  }

  Future<void> _showChannelActions(IptvChannel channel, List<IptvChannel> queue) async {
    final provider = context.read<IptvProvider>();
    final isFav = provider.isFavorite(channel);
    await showScopedDialog<void>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(channel.name),
          content: SizedBox(
            width: 340,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                FocusableListTile(
                  autofocus: true,
                  leading: const AppIcon(Symbols.play_arrow_rounded),
                  title: const Text('立即播放'),
                  onTap: () {
                    Navigator.of(dialogContext).pop();
                    _playChannel(channel, queue);
                  },
                ),
                if (channel.variants.length > 1)
                  FocusableListTile(
                    leading: const AppIcon(Symbols.alt_route_rounded),
                    title: Text('选择线路（${channel.variants.length} 条）'),
                    onTap: () {
                      Navigator.of(dialogContext).pop();
                      unawaited(_pickAndPlayVariant(channel, queue));
                    },
                  ),
                FocusableListTile(
                  leading: AppIcon(
                    isFav ? Symbols.star_rounded : Symbols.star_outline_rounded,
                    fill: isFav ? 1.0 : 0.0,
                    color: isFav ? Colors.amber : null,
                  ),
                  title: Text(isFav ? '取消收藏' : '收藏频道'),
                  onTap: () {
                    Navigator.of(dialogContext).pop();
                    unawaited(provider.toggleFavorite(channel));
                  },
                ),
              ],
            ),
          ),
          actions: [DialogActionButton(onPressed: () => Navigator.of(dialogContext).pop(), label: '取消')],
        );
      },
    );
  }

  Future<void> _pickAndPlayVariant(IptvChannel channel, List<IptvChannel> queue) async {
    final chosen = await showScopedDialog<int>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text('${channel.name} · 选择线路'),
          content: SizedBox(
            width: 380,
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: channel.variants.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (_, idx) {
                final variant = channel.variants[idx];
                final uri = Uri.tryParse(variant.url);
                final subtitle = uri != null && uri.host.isNotEmpty
                    ? '${uri.scheme.toUpperCase()} · ${uri.host}'
                    : variant.url;
                return FocusableListTile(
                  autofocus: idx == 0,
                  leading: CircleAvatar(radius: 14, child: Text('${idx + 1}')),
                  title: Text(variant.label?.isNotEmpty == true ? variant.label! : '线路 ${idx + 1}'),
                  subtitle: Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
                  trailing: const AppIcon(Symbols.play_arrow_rounded),
                  onTap: () => Navigator.of(dialogContext).pop(idx),
                );
              },
            ),
          ),
          actions: [DialogActionButton(onPressed: () => Navigator.of(dialogContext).pop(), label: '取消')],
        );
      },
    );
    if (chosen == null || !mounted) return;
    _playChannel(channel, queue, variantIndex: chosen);
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<IptvProvider>();
    _syncObservedActiveSource(provider);
    final sources = provider.sources;
    final useSideNav = PlatformDetector.shouldUseSideNavigation(context);
    final hasSourceChips = !useSideNav && sources.length > 1;
    _syncSourceTabFocusNodes(hasSourceChips ? sources.length : 0);
    final activeSource = provider.activeSource;
    final appSession = maybeWatchAppSession(context);
    final isSelfHosted = (appSession?.isSelfHosted ?? false) || provider.isCloudMode;
    final isPhone = PlatformDetector.isPhone(context);
    bool hasLiveTv = false;
    try {
      hasLiveTv = context.select<MultiServerProvider, bool>((p) => p.hasLiveTv);
    } on ProviderNotFoundException {
      hasLiveTv = false;
    }
    final isRefreshing = _isRefreshing || (activeSource != null && provider.isLoading(activeSource.id));
    final refreshTooltip = isSelfHosted ? '同步并刷新频道列表' : '刷新频道列表';
    final hasDesktopTopBar = PlatformDetector.isDesktopNonTv(context) && DesktopTopBarScope.of(context);

    return Scaffold(
      appBar: hasDesktopTopBar
          ? null
          : AppBar(
        centerTitle: false,
        titleSpacing: isPhone ? 16 : null,
        title: isPhone
            ? Text(t.liveTv.live, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700))
            : _buildAppBarTitle(sources, activeSource, hasSourceChips: hasSourceChips),
        bottom: isPhone && hasSourceChips
            ? PreferredSize(
                preferredSize: const Size.fromHeight(48),
                child: Container(
                  height: 48,
                  width: double.infinity,
                  alignment: AlignmentDirectional.centerStart,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: _buildAppBarTitle(sources, activeSource, hasSourceChips: true),
                ),
              )
            : null,
        actions: DesktopAppBarHelper.buildAdjustedActions([
          FocusableActionBar(
            key: _actionBarKey,
            onBack: _focusSidebar,
            onNavigateLeft: hasSourceChips && _sourceTabFocusNodes.isNotEmpty
                ? () => _sourceTabFocusNodes.last.requestFocus()
                : _focusSidebar,
            onNavigateDown: focusActiveTabIfReady,
            actions: [
              if (activeSource != null)
                FocusableAction(
                  icon: _searchVisible ? Symbols.search_off_rounded : Symbols.search_rounded,
                  tooltip: _searchVisible ? '收起搜索' : '搜索频道',
                  onPressed: () => _toggleSearch(),
                ),
              if (isPhone)
                FocusableAction(
                  icon: Symbols.more_horiz_rounded,
                  tooltip: t.common.options,
                  onPressed: () async {
                    final action = await showAdaptiveAppMenu<VoidCallback>(
                      context,
                      entries: [
                        if (activeSource != null || isSelfHosted)
                          AppMenuItem(
                            value: manualRefresh,
                            icon: Symbols.refresh_rounded,
                            label: refreshTooltip,
                            enabled: !isRefreshing,
                          ),
                        AppMenuItem(value: _openManageSources, icon: Symbols.tune_rounded, label: '管理直播源'),
                        AppMenuItem(
                          value: () => Navigator.of(
                            context,
                          ).push(MaterialPageRoute<void>(builder: (_) => const AggregatorScreen())),
                          icon: Symbols.movie_filter_rounded,
                          label: '聚合源（点播）',
                        ),
                        if (hasLiveTv)
                          AppMenuItem(
                            value: () => Navigator.of(
                              context,
                            ).push(MaterialPageRoute<void>(builder: (_) => const LiveTvScreen())),
                            icon: Symbols.dvr_rounded,
                            label: t.navigation.liveTv,
                          ),
                      ],
                    );
                    if (mounted) action?.call();
                  },
                ),
              if (!isPhone && (activeSource != null || isSelfHosted))
                FocusableAction(
                  icon: Symbols.refresh_rounded,
                  tooltip: refreshTooltip,
                  onPressed: isRefreshing ? null : manualRefresh,
                  child: isRefreshing
                      ? IconButton(
                          onPressed: null,
                          tooltip: refreshTooltip,
                          icon: SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Theme.of(context).colorScheme.onSurface,
                            ),
                          ),
                        )
                      : null,
                ),
              if (!isPhone)
                FocusableAction(icon: Symbols.tune_rounded, tooltip: '管理 IPTV 源', onPressed: _openManageSources),
            ],
          ),
        ]),
      ),
      body: SafeArea(
        top: false,
        bottom: false,
        child: activeSource == null
            ? EmptyStateWidget(
                icon: Symbols.live_tv_rounded,
                message: '暂无 IPTV 直播源',
                subtitle: '添加 M3U / M3U8 / TXT 订阅后即可在此浏览分组与观看直播',
                actionLabel: isPhone ? '添加直播源' : '管理 IPTV 源',
                actionIcon: Symbols.add_rounded,
                actionFocusNode: _firstContentFocusNode,
                onActionNavigateLeft: _focusSidebar,
                onActionNavigateUp: () => _focusAppBar(hasSourceChips: hasSourceChips),
                onActionBack: _focusSidebar,
                onAction: _openManageSources,
              )
            : _buildSourceBody(provider, activeSource, hasSourceChips: hasSourceChips),
      ),
    );
  }

  Widget _buildAppBarTitle(List<IptvSource> sources, IptvSource? active, {required bool hasSourceChips}) {
    if (sources.isEmpty || active == null) return const Text('IPTV');
    if (!hasSourceChips) return Text(active.name);
    return TabChipStrip(
      children: [
        for (int i = 0; i < sources.length; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          FocusableTabChip(
            focusNode: _sourceTabFocusNodes[i],
            label: sources[i].name,
            isSelected: sources[i].id == active.id,
            onSelect: () => _selectSource(sources[i]),
            onBack: _focusSidebar,
            onNavigateDown: focusActiveTabIfReady,
            onNavigateLeft: i == 0 ? _focusSidebar : () => _sourceTabFocusNodes[i - 1].requestFocus(),
            onNavigateRight: i == sources.length - 1
                ? () => _actionBarKey.currentState?.requestFocusOnFirst()
                : () => _sourceTabFocusNodes[i + 1].requestFocus(),
          ),
        ],
      ],
    );
  }

  Widget _buildSourceBody(IptvProvider provider, IptvSource activeSource, {required bool hasSourceChips}) {
    final channels = provider.channelsFor(activeSource.id);
    final isLoading = provider.isLoading(activeSource.id);
    final error = provider.errorFor(activeSource.id);

    if (isLoading && channels.isEmpty) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [CircularProgressIndicator(), SizedBox(height: 12), Text('正在加载频道订阅...')],
        ),
      );
    }

    if (error != null && channels.isEmpty) {
      return ErrorStateWidget(
        message: error,
        icon: Symbols.error_outline_rounded,
        onRetry: manualRefresh,
        actionFocusNode: _firstContentFocusNode,
        onActionNavigateLeft: _focusSidebar,
        onActionNavigateUp: () => _focusAppBar(hasSourceChips: hasSourceChips),
        onActionBack: _focusSidebar,
      );
    }

    if (channels.isEmpty) {
      return EmptyStateWidget(
        icon: Symbols.live_tv_rounded,
        message: '订阅内暂无频道',
        actionLabel: '重新加载',
        actionIcon: Symbols.refresh_rounded,
        actionFocusNode: _firstContentFocusNode,
        onActionNavigateLeft: _focusSidebar,
        onActionNavigateUp: () => _focusAppBar(hasSourceChips: hasSourceChips),
        onActionBack: _focusSidebar,
        onAction: manualRefresh,
      );
    }

    final groupCounts = <String, int>{};
    var favoriteCount = 0;
    for (final ch in channels) {
      groupCounts[ch.group] = (groupCounts[ch.group] ?? 0) + 1;
      if (provider.isFavorite(ch)) favoriteCount++;
    }

    var effectiveGroup = _selectedGroup;
    if (effectiveGroup == _favoritesGroupKey && favoriteCount == 0) {
      effectiveGroup = null;
    } else if (effectiveGroup != null &&
        effectiveGroup != _favoritesGroupKey &&
        !groupCounts.containsKey(effectiveGroup)) {
      effectiveGroup = null;
    }

    final categoryEntries = <({String? value, String key, String label, int count, IconData? icon, Color? iconColor})>[
      (
        value: null,
        key: _allGroupKey,
        label: '全部',
        count: channels.length,
        icon: Symbols.grid_view_rounded,
        iconColor: null,
      ),
      if (favoriteCount > 0)
        (
          value: _favoritesGroupKey,
          key: _favoritesGroupKey,
          label: '收藏',
          count: favoriteCount,
          icon: Symbols.star_rounded,
          iconColor: Colors.amber,
        ),
      for (final entry in groupCounts.entries)
        (
          value: entry.key,
          key: _groupFocusKey(entry.key),
          label: entry.key,
          count: entry.value,
          icon: null,
          iconColor: null,
        ),
    ];
    _groupFocusTracker.pruneExcept({for (final entry in categoryEntries) entry.key});

    final epg = provider.epgFor(activeSource.id);
    final cachedAt = provider.cachedAtFor(activeSource.id);
    final normalizedQuery = _searchQuery.trim().toLowerCase();
    final filtered = [
      for (final ch in channels)
        if ((effectiveGroup == null ||
                (effectiveGroup == _favoritesGroupKey && provider.isFavorite(ch)) ||
                ch.group == effectiveGroup) &&
            (normalizedQuery.isEmpty ||
                ch.name.toLowerCase().contains(normalizedQuery) ||
                ch.group.toLowerCase().contains(normalizedQuery) ||
                (epg.currentAndNextFor(ch).current?.title.toLowerCase().contains(normalizedQuery) ?? false)))
          ch,
    ];
    final scheme = Theme.of(context).colorScheme;
    final tTokens = maybeTokens(context);

    Widget buildSearchBar({double padBottom = 6, required bool compactLayout}) {
      return Padding(
        padding: EdgeInsets.fromLTRB(16, 10, 16, padBottom),
        child: FocusableTextField(
          controller: _searchController,
          focusNode: _searchFocusNode,
          decoration: InputDecoration(
            hintText: '搜索频道名称或分组...',
            prefixIcon: const AppIcon(Symbols.search_rounded),
            suffixIcon: _searchQuery.isEmpty
                ? null
                : ExcludeFocus(
                    child: IconButton(
                      icon: const AppIcon(Symbols.close_rounded),
                      onPressed: () {
                        _searchController.clear();
                        setState(() => _searchQuery = '');
                      },
                    ),
                  ),
            border: const OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(999))),
            enabledBorder: OutlineInputBorder(
              borderRadius: const BorderRadius.all(Radius.circular(999)),
              borderSide: BorderSide(
                color: (tTokens?.isDark ?? scheme.brightness == Brightness.dark)
                    ? (tTokens?.outline ?? scheme.outlineVariant)
                    : (tTokens?.outlineStrong ?? scheme.onSurface.withValues(alpha: 0.16)),
              ),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: const BorderRadius.all(Radius.circular(999)),
              borderSide: BorderSide(color: scheme.primary, width: 1.5),
            ),
            isDense: true,
          ),
          onChanged: (v) => setState(() => _searchQuery = v),
          onNavigateUp: () => _focusAppBar(hasSourceChips: hasSourceChips),
          onNavigateDown: _focusChannelGrid,
          onNavigateLeft: compactLayout ? null : _focusSelectedGroup,
          onBack: () => _toggleSearch(restoreGroupFocus: !compactLayout),
        ),
      );
    }

    Widget buildChannelGrid({
      required int crossAxisCount,
      required double mainAxisExtent,
      required double spacing,
      required EdgeInsets padding,
      required bool phoneLayout,
    }) {
      if (filtered.isEmpty) {
        return EmptyStateWidget(
          icon: Symbols.filter_alt_off_rounded,
          message: '未找到匹配的频道',
          actionLabel: '清除筛选',
          actionIcon: Symbols.clear_all_rounded,
          actionFocusNode: _firstContentFocusNode,
          onActionNavigateLeft: phoneLayout ? null : _focusSelectedGroup,
          onActionNavigateUp: _searchVisible
              ? () => _searchFocusNode.requestFocus()
              : () => _focusAppBar(hasSourceChips: hasSourceChips),
          onActionBack: phoneLayout ? null : _focusSelectedGroup,
          onAction: () {
            _searchController.clear();
            setState(() {
              _selectedGroup = null;
              _searchQuery = '';
            });
            if (_gridScrollController.hasClients) {
              _gridScrollController.jumpTo(0);
            }
          },
        );
      }

      return CustomScrollView(
        controller: _gridScrollController,
        slivers: [
          SliverPadding(
            padding: padding,
            sliver: SliverGrid(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: crossAxisCount,
                mainAxisSpacing: spacing,
                crossAxisSpacing: spacing,
                mainAxisExtent: mainAxisExtent,
              ),
              delegate: SliverChildBuilderDelegate((context, idx) {
                final channel = filtered[idx];
                final prog = epg.currentAndNextFor(channel);
                return _IptvChannelCard(
                  channel: channel,
                  focusNode: idx == 0 ? _firstContentFocusNode : null,
                  isFavorite: provider.isFavorite(channel),
                  currentProgram: prog.current,
                  nextProgram: prog.next,
                  timeFormat: _epgTimeFmt,
                  compact: phoneLayout,
                  onTap: () => _playChannel(channel, filtered),
                  onLongPress: () => unawaited(_showChannelActions(channel, filtered)),
                  onToggleFavorite: () => unawaited(provider.toggleFavorite(channel)),
                  onPickVariant: channel.variants.length > 1
                      ? () => unawaited(_pickAndPlayVariant(channel, filtered))
                      : null,
                  onNavigateLeft: !phoneLayout && idx % crossAxisCount == 0 ? _focusSelectedGroup : null,
                  onNavigateUp: idx < crossAxisCount
                      ? (_searchVisible
                            ? () => _searchFocusNode.requestFocus()
                            : () => _focusAppBar(hasSourceChips: hasSourceChips))
                      : null,
                  onBack: phoneLayout ? null : _focusSelectedGroup,
                );
              }, childCount: filtered.length),
            ),
          ),
          const SliverSystemBottomInset(),
        ],
      );
    }

    return Column(
      children: [
        if (isLoading) const LinearProgressIndicator(minHeight: 2),
        if (error != null && !isLoading)
          ExcludeFocus(
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest.withValues(alpha: 0.55),
                border: Border(bottom: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.45))),
              ),
              child: Row(
                children: [
                  AppIcon(Symbols.cloud_off_rounded, size: 16, color: scheme.onSurfaceVariant),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      cachedAt != null ? '订阅刷新失败，当前显示本地缓存（${_cacheTimeFmt.format(cachedAt)}）' : '订阅刷新失败，当前显示本地缓存',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  TextButton(
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: manualRefresh,
                    child: const Text('重试'),
                  ),
                ],
              ),
            ),
          ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final usePhoneCards = PlatformDetector.isPhone(context) && constraints.maxWidth < 600;
              if (usePhoneCards) {
                return Column(
                  children: [
                    if (_searchVisible) buildSearchBar(padBottom: 4, compactLayout: true),
                    SizedBox(
                      height: 48,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
                        itemCount: categoryEntries.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 8),
                        itemBuilder: (_, index) {
                          final item = categoryEntries[index];
                          final selected = effectiveGroup == item.value;
                          return Material(
                            color: selected ? scheme.primary : (tTokens?.surface ?? scheme.surface),
                            shape: StadiumBorder(
                              side: BorderSide(
                                color: selected ? scheme.primary : (tTokens?.outline ?? scheme.outlineVariant),
                                width: 0.9,
                              ),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              onTap: () => _selectGroup(item.value),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (item.icon != null) ...[
                                      AppIcon(
                                        item.icon!,
                                        size: 14,
                                        fill: 1.0,
                                        color: selected ? scheme.onPrimary : (item.iconColor ?? scheme.onSurface),
                                      ),
                                      const SizedBox(width: 5),
                                    ],
                                    Text(
                                      item.label,
                                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                                        color: selected ? scheme.onPrimary : scheme.onSurface,
                                        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                                      ),
                                    ),
                                    const SizedBox(width: 5),
                                    Text(
                                      '${item.count}',
                                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                                        color: selected
                                            ? scheme.onPrimary.withValues(alpha: 0.82)
                                            : (tTokens?.textMuted ?? scheme.onSurfaceVariant),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    Expanded(
                      child: buildChannelGrid(
                        crossAxisCount: 2,
                        mainAxisExtent: 170,
                        spacing: 10,
                        padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
                        phoneLayout: true,
                      ),
                    ),
                  ],
                );
              }

              final isDesktopNonTv = PlatformDetector.isDesktopNonTv(context);
              final isTv = PlatformDetector.isTV();
              final categoryWidth = isDesktopNonTv
                  ? (constraints.maxWidth >= 960 ? 204.0 : 184.0)
                  : (constraints.maxWidth >= 720 ? (isTv ? 212.0 : 196.0) : 136.0);
              final rightWidth = (constraints.maxWidth - categoryWidth - 1).clamp(1.0, double.infinity);
              final gridUsableWidth = (rightWidth - (isTv ? 40 : 32)).clamp(1.0, double.infinity);
              final crossAxisCount = isTv
                  ? ((gridUsableWidth + 14) / (310 + 14)).floor().clamp(2, 3)
                  : ((gridUsableWidth + 10) / (215 + 10)).floor().clamp(2, 4);

              Widget buildDesktopSourceStatusCard() {
                final accent = tTokens?.accent ?? scheme.primary;
                return Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 8, 6),
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: tTokens?.surface ?? scheme.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: tTokens?.outline ?? scheme.outlineVariant),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            AppIcon(Symbols.live_tv_rounded, size: 15, fill: 1, color: accent),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                activeSource.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '${channels.length} 频道 · ${epg.isEmpty ? '无 EPG 节目单' : 'EPG 已加载'}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: tTokens?.textMuted ?? scheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 8),
                        InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: _openManageSources,
                          child: Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                            decoration: BoxDecoration(
                              color: tTokens?.surfaceElevated ?? scheme.surfaceContainerHigh,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: tTokens?.outline ?? scheme.outlineVariant),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                AppIcon(
                                  Symbols.tune_rounded,
                                  size: 13,
                                  color: tTokens?.textMuted ?? scheme.onSurfaceVariant,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  '管理直播源',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: tTokens?.textMuted ?? scheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }

              Widget buildTvSourceHeaderCard() {
                final accent = tTokens?.accent ?? scheme.primary;
                return Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 8, 4),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      color: tTokens?.surface ?? scheme.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: tTokens?.outline ?? scheme.outlineVariant),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(
                                color: tTokens?.good ?? Colors.green,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                activeSource.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: accent,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '${channels.length} 频道 · ${epg.isEmpty ? '暂无 EPG' : 'EPG 就绪'}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: tTokens?.textMuted ?? scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }

              Widget buildDesktopToolbar() {
                final accent = tTokens?.accent ?? scheme.primary;
                final refreshingNow = _isRefreshing || isLoading;
                final isFavOnly = effectiveGroup == _favoritesGroupKey;
                final favCount = categoryEntries
                    .where((e) => e.value == _favoritesGroupKey)
                    .map((e) => e.count)
                    .firstOrNull;
                return Container(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
                  decoration: BoxDecoration(
                    border: Border(bottom: BorderSide(color: tTokens?.outline ?? scheme.outlineVariant)),
                  ),
                  child: Row(
                    children: [
                      SizedBox(
                        width: math.min(320.0, math.max(180.0, rightWidth * 0.42)),
                        child: FocusableTextField(
                          controller: _searchController,
                          focusNode: _searchFocusNode,
                          decoration: InputDecoration(
                            hintText: '搜索频道、分组或节目…',
                            prefixIcon: const AppIcon(Symbols.search_rounded, size: 18),
                            suffixIcon: _searchQuery.isEmpty
                                ? null
                                : ExcludeFocus(
                                    child: IconButton(
                                      icon: const AppIcon(Symbols.close_rounded, size: 18),
                                      onPressed: () {
                                        _searchController.clear();
                                        setState(() => _searchQuery = '');
                                      },
                                    ),
                                  ),
                            border: const OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(999))),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: const BorderRadius.all(Radius.circular(999)),
                              borderSide: BorderSide(
                                color: (tTokens?.isDark ?? scheme.brightness == Brightness.dark)
                                    ? (tTokens?.outline ?? scheme.outlineVariant)
                                    : (tTokens?.outlineStrong ?? scheme.onSurface.withValues(alpha: 0.16)),
                              ),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: const BorderRadius.all(Radius.circular(999)),
                              borderSide: BorderSide(color: accent, width: 1.5),
                            ),
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          ),
                          onChanged: (v) => setState(() => _searchQuery = v),
                          onNavigateUp: () => _focusAppBar(hasSourceChips: hasSourceChips),
                          onNavigateDown: _focusChannelGrid,
                          onNavigateLeft: _focusSelectedGroup,
                        ),
                      ),
                      const SizedBox(width: 10),
                      V3StatusPill(
                        label: '${filtered.length} 个频道',
                        color: tTokens?.textMuted ?? scheme.onSurfaceVariant,
                        backgroundColor: tTokens?.surfaceElevated ?? scheme.surfaceContainerHigh,
                        borderColor: tTokens?.outline ?? scheme.outlineVariant,
                        showDot: false,
                      ),
                      if (favCount != null && favCount > 0) ...[
                        const SizedBox(width: 8),
                        InkWell(
                          borderRadius: BorderRadius.circular(999),
                          onTap: () => _selectGroup(isFavOnly ? null : _favoritesGroupKey),
                          child: V3StatusPill(
                            label: '我的收藏 ($favCount)',
                            color: isFavOnly ? accent : (tTokens?.textMuted ?? scheme.onSurfaceVariant),
                            backgroundColor: isFavOnly
                                ? (tTokens?.accentSoft ?? accent.withValues(alpha: 0.14))
                                : (tTokens?.surfaceElevated ?? scheme.surfaceContainerHigh),
                            borderColor: isFavOnly
                                ? (tTokens?.accentBorder ?? accent)
                                : (tTokens?.outline ?? scheme.outlineVariant),
                            showDot: false,
                          ),
                        ),
                      ],
                      if (provider.sources.length > 1) ...[
                        const SizedBox(width: 8),
                        Expanded(
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                for (final src in provider.sources)
                                  Padding(
                                    padding: const EdgeInsets.only(right: 6),
                                    child: ChoiceChip(
                                      label: Text(src.name),
                                      selected: src.id == activeSource.id,
                                      visualDensity: VisualDensity.compact,
                                      onSelected: src.id == activeSource.id
                                          ? null
                                          : (_) => provider.selectSource(src.id),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ] else
                        const Spacer(),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        onPressed: refreshingNow ? null : manualRefresh,
                        icon: refreshingNow
                            ? SizedBox.square(
                                dimension: 14,
                                child: CircularProgressIndicator(strokeWidth: 1.8, color: accent),
                              )
                            : const AppIcon(Symbols.refresh_rounded, size: 16),
                        label: Text(refreshingNow ? '刷新中…' : '刷新 EPG'),
                        style: OutlinedButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        ),
                      ),
                    ],
                  ),
                );
              }

              return Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: categoryWidth,
                    child: FocusTraversalGroup(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (isDesktopNonTv)
                            buildDesktopSourceStatusCard()
                          else if (PlatformDetector.isTV())
                            ExcludeFocus(child: buildTvSourceHeaderCard()),
                          Expanded(
                            child: ListView.separated(
                              padding: const EdgeInsets.fromLTRB(12, 8, 8, 24),
                              itemCount: categoryEntries.length,
                              separatorBuilder: (_, _) => const SizedBox(height: 4),
                              itemBuilder: (_, index) {
                                final item = categoryEntries[index];
                                return _GroupNavTile(
                                  focusNode: _groupFocusTracker.get(item.key),
                                  label: item.label,
                                  count: item.count,
                                  icon: item.icon,
                                  iconColor: item.iconColor,
                                  selected: effectiveGroup == item.value,
                                  onTap: () => _selectGroup(item.value),
                                  onSelect: () => _selectGroup(item.value, focusGridIfAlreadySelected: true),
                                  onNavigateUp: index == 0 ? () => _focusAppBar(hasSourceChips: hasSourceChips) : null,
                                  onNavigateLeft: _focusSidebar,
                                  onNavigateRight: () => _selectGroupAndFocusGrid(item.value),
                                  onBack: _focusSidebar,
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  VerticalDivider(width: 1, thickness: 1, color: scheme.outlineVariant.withValues(alpha: 0.45)),
                  Expanded(
                    child: FocusTraversalGroup(
                      child: Column(
                        children: [
                          if (isDesktopNonTv)
                            buildDesktopToolbar()
                          else if (_searchVisible)
                            buildSearchBar(compactLayout: false),
                          Expanded(
                            child: buildChannelGrid(
                              crossAxisCount: crossAxisCount,
                              mainAxisExtent: PlatformDetector.isTV() ? 184 : 146,
                              spacing: PlatformDetector.isTV() ? 14 : 10,
                              padding: PlatformDetector.isTV()
                                  ? const EdgeInsets.fromLTRB(20, 12, 20, 48)
                                  : const EdgeInsets.fromLTRB(16, 10, 16, 24),
                              phoneLayout: false,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

class _GroupNavTile extends StatelessWidget {
  final FocusNode focusNode;
  final String label;
  final int count;
  final IconData? icon;
  final Color? iconColor;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onSelect;
  final VoidCallback? onNavigateUp;
  final VoidCallback? onNavigateLeft;
  final VoidCallback? onNavigateRight;
  final VoidCallback? onBack;

  const _GroupNavTile({
    required this.focusNode,
    required this.label,
    required this.count,
    this.icon,
    this.iconColor,
    required this.selected,
    required this.onTap,
    required this.onSelect,
    this.onNavigateUp,
    this.onNavigateLeft,
    this.onNavigateRight,
    this.onBack,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final tTokens = maybeTokens(context);
    final fg = selected ? scheme.primary : scheme.onSurface;
    final countFg = selected ? scheme.primary : scheme.onSurfaceVariant;

    final isTv = PlatformDetector.isTV();
    return FocusableWrapper(
      focusNode: focusNode,
      borderRadius: 12,
      useBackgroundFocus: !isTv,
      disableScale: true,
      descendantsAreFocusable: false,
      semanticLabel: '$label ($count)',
      checked: selected,
      onSelect: onSelect,
      onNavigateUp: onNavigateUp,
      onNavigateLeft: onNavigateLeft,
      onNavigateRight: onNavigateRight,
      onBack: onBack,
      child: Material(
        color: selected ? (tTokens?.accentSoft ?? scheme.primary.withValues(alpha: 0.14)) : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: selected ? (tTokens?.accentBorder ?? scheme.primary.withValues(alpha: 0.4)) : Colors.transparent,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          canRequestFocus: false,
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: isTv ? 12 : 10, vertical: isTv ? 9 : 7),
            child: Row(
              children: [
                if (icon != null) ...[
                  AppIcon(icon!, size: isTv ? 19 : 17, fill: 1.0, color: iconColor ?? fg),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontSize: isTv ? 14.5 : null,
                      color: fg,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: selected
                        ? scheme.primary.withValues(alpha: 0.16)
                        : (tTokens?.surfaceElevated ?? scheme.surfaceContainerHighest.withValues(alpha: 0.7)),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '$count',
                    style: theme.textTheme.labelSmall?.copyWith(color: countFg, fontWeight: FontWeight.w600),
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

class _IptvChannelCard extends StatefulWidget {
  final IptvChannel channel;
  final FocusNode? focusNode;
  final bool isFavorite;
  final bool compact;
  final IptvEpgProgram? currentProgram;
  final IptvEpgProgram? nextProgram;
  final DateFormat timeFormat;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final VoidCallback onToggleFavorite;
  final VoidCallback? onPickVariant;
  final VoidCallback? onNavigateUp;
  final VoidCallback? onNavigateLeft;
  final VoidCallback? onBack;

  const _IptvChannelCard({
    required this.channel,
    this.focusNode,
    required this.isFavorite,
    this.compact = false,
    required this.currentProgram,
    required this.nextProgram,
    required this.timeFormat,
    required this.onTap,
    required this.onLongPress,
    required this.onToggleFavorite,
    this.onPickVariant,
    this.onNavigateUp,
    this.onNavigateLeft,
    this.onBack,
  });

  @override
  State<_IptvChannelCard> createState() => _IptvChannelCardState();
}

class _IptvChannelCardState extends State<_IptvChannelCard> {
  static const _brandTints = [
    Color(0xFFCF3A34),
    Color(0xFF2874C8),
    Color(0xFF7D48C8),
    Color(0xFF1F8E6E),
    Color(0xFFC86D25),
    Color(0xFF3E63D4),
  ];

  bool _hovered = false;

  Color _ambientTint() {
    var hash = 0;
    for (final unit in ('${widget.channel.group}:${widget.channel.name}').codeUnits) {
      hash = (hash * 31 + unit) & 0x3fffffff;
    }
    return _brandTints[hash % _brandTints.length];
  }

  @override
  Widget build(BuildContext context) {
    final channel = widget.channel;
    final focusNode = widget.focusNode;
    final isFavorite = widget.isFavorite;
    final compact = widget.compact;
    final currentProgram = widget.currentProgram;
    final nextProgram = widget.nextProgram;
    final timeFormat = widget.timeFormat;
    final onTap = widget.onTap;
    final onLongPress = widget.onLongPress;
    final onToggleFavorite = widget.onToggleFavorite;
    final onPickVariant = widget.onPickVariant;
    final onNavigateUp = widget.onNavigateUp;
    final onNavigateLeft = widget.onNavigateLeft;
    final onBack = widget.onBack;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final tTokens = maybeTokens(context);
    final accent = tTokens?.accent ?? scheme.primary;
    final tint = _ambientTint();
    final isDark = theme.brightness == Brightness.dark;

    String programLabel;
    String? programTimePrefix;
    String programTitle = channel.group;
    String? subProgramLabel;
    bool hasLiveEpg = false;
    double? epgProgress;
    if (currentProgram != null) {
      hasLiveEpg = true;
      final cur = currentProgram;
      programTimePrefix = timeFormat.format(cur.start.toLocal());
      programTitle = cur.title;
      programLabel = '$programTimePrefix ${cur.title}';
      final totalMs = cur.end.difference(cur.start).inMilliseconds;
      if (totalMs > 0) {
        epgProgress = (DateTime.now().difference(cur.start).inMilliseconds / totalMs).clamp(0.0, 1.0);
      }
      if (nextProgram != null) {
        subProgramLabel = '稍后 ${timeFormat.format(nextProgram.start.toLocal())} ${nextProgram.title}';
      } else {
        subProgramLabel = channel.group;
      }
    } else if (nextProgram != null) {
      programLabel = '稍后 ${timeFormat.format(nextProgram.start.toLocal())} ${nextProgram.title}';
      subProgramLabel = channel.group;
    } else {
      programLabel = channel.group;
      subProgramLabel = '点击立即观看';
    }

    final isTv = !compact && PlatformDetector.isTV();
    return FocusableWrapper(
      focusNode: focusNode,
      borderRadius: 16,
      enableLongPress: true,
      descendantsAreFocusable: false,
      semanticLabel: channel.name,
      onSelect: onTap,
      onLongPress: onLongPress,
      onNavigateUp: onNavigateUp,
      onNavigateLeft: onNavigateLeft,
      onBack: onBack,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: Card(
          margin: EdgeInsets.zero,
          clipBehavior: Clip.antiAlias,
          color: _hovered && !compact ? (tTokens?.surfaceElevated ?? scheme.surfaceContainerHigh) : null,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(
              color: _hovered && !compact ? (tTokens?.outlineStrong ?? scheme.outline) : (tTokens?.outline ?? scheme.outline),
            ),
          ),
        child: InkWell(
          canRequestFocus: false,
          onTap: onTap,
          onLongPress: onLongPress,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: isTv ? 76 : (compact ? 66 : 62),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            tint.withValues(alpha: isDark ? 0.34 : 0.22),
                            tint.withValues(alpha: isDark ? 0.12 : 0.08),
                          ],
                        ),
                      ),
                    ),
                    Padding(
                      padding: EdgeInsets.fromLTRB(isTv ? 12 : 10, 8, isTv ? 10 : 8, 8),
                      child: Row(
                        children: [
                          _ChannelLogo(logoUrl: channel.logo, accentTint: tint, size: isTv ? 50 : 44),
                          const Spacer(),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Builder(
                                    builder: (_) {
                                      final upper = channel.name.toUpperCase();
                                      final quality = (upper.contains('4K') || upper.contains('2160'))
                                          ? '4K'
                                          : (upper.contains('1080') || upper.contains('FHD'))
                                              ? '1080P'
                                              : (upper.contains('HD') || upper.contains('720'))
                                                  ? 'HD'
                                                  : null;
                                      if (quality == null) return const SizedBox.shrink();
                                      return Padding(
                                        padding: const EdgeInsets.only(right: 4),
                                        child: V3StatusPill(
                                          label: quality,
                                          color: tTokens?.textMuted ?? scheme.onSurfaceVariant,
                                          backgroundColor: tTokens?.glassStrong ?? scheme.surface.withValues(alpha: 0.85),
                                          borderColor: tTokens?.outline ?? scheme.outlineVariant,
                                          showDot: false,
                                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                                          fontSize: 9,
                                        ),
                                      );
                                    },
                                  ),
                                  V3StatusPill(
                                    label: '直播中',
                                    color: tTokens?.liveRed ?? const Color(0xFFFF4D4F),
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                    fontSize: 9.5,
                                  ),
                                  const SizedBox(width: 2),
                                  ExcludeFocus(
                                    child: IconButton(
                                      visualDensity: VisualDensity.compact,
                                      style: IconButton.styleFrom(tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                                      padding: EdgeInsets.zero,
                                      constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
                                      tooltip: isFavorite ? '取消收藏' : '收藏频道',
                                      icon: AppIcon(
                                        isFavorite ? Symbols.star_rounded : Symbols.star_outline_rounded,
                                        size: 17,
                                        fill: isFavorite ? 1.0 : 0.0,
                                        color: isFavorite ? (tTokens?.warn ?? Colors.amber) : scheme.onSurfaceVariant,
                                      ),
                                      onPressed: onToggleFavorite,
                                    ),
                                  ),
                                ],
                              ),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (onPickVariant != null)
                                    ExcludeFocus(
                                      child: InkWell(
                                        canRequestFocus: false,
                                        borderRadius: BorderRadius.circular(999),
                                        onTap: onPickVariant,
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: (tTokens?.glassStrong ?? scheme.surface.withValues(alpha: 0.85)),
                                            borderRadius: BorderRadius.circular(999),
                                            border: Border.all(color: tTokens?.outline ?? scheme.outline, width: 0.8),
                                          ),
                                          child: Text(
                                            '${channel.variants.length} 线路 ▾',
                                            style: theme.textTheme.labelSmall?.copyWith(
                                              fontSize: 10,
                                              color: scheme.onSurface,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  if (isTv) ...[
                                    if (onPickVariant != null) const SizedBox(width: 6),
                                    Container(
                                      width: 24,
                                      height: 24,
                                      decoration: BoxDecoration(
                                        color: tTokens?.accentSoft ?? accent.withValues(alpha: 0.22),
                                        shape: BoxShape.circle,
                                        border: Border.all(color: accent.withValues(alpha: 0.4)),
                                      ),
                                      child: AppIcon(Symbols.play_arrow_rounded, size: 15, fill: 1, color: accent),
                                    ),
                                  ],
                                ],
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    if (epgProgress != null)
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: LinearProgressIndicator(
                          value: epgProgress,
                          minHeight: isTv ? 3.5 : 3,
                          backgroundColor: (tTokens?.outline ?? scheme.outline).withValues(alpha: 0.4),
                          valueColor: AlwaysStoppedAnimation<Color>(tint),
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(isTv ? 14 : 12, isTv ? 10 : 8, isTv ? 14 : 12, isTv ? 10 : 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        channel.name,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontSize: isTv ? 16.5 : null,
                          fontWeight: FontWeight.w700,
                          height: 1.2,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 4),
                      if (hasLiveEpg && programTimePrefix != null)
                        Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: '$programTimePrefix ',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  fontFamily: 'Consolas',
                                  fontSize: isTv ? 13.5 : null,
                                  color: accent,
                                  fontWeight: FontWeight.w700,
                                  height: 1.25,
                                ),
                              ),
                              TextSpan(
                                text: programTitle,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  fontSize: isTv ? 13.5 : null,
                                  color: scheme.onSurface,
                                  fontWeight: FontWeight.w600,
                                  height: 1.25,
                                ),
                              ),
                            ],
                          ),
                          maxLines: compact ? 2 : 1,
                          overflow: TextOverflow.ellipsis,
                        )
                      else
                        Text(
                          programLabel,
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontSize: isTv ? 13.5 : null,
                            color: tTokens?.textMuted ?? scheme.onSurfaceVariant,
                            fontWeight: FontWeight.w400,
                            height: 1.25,
                          ),
                          maxLines: compact ? 2 : 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      const Spacer(),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              subProgramLabel,
                              style: theme.textTheme.labelSmall?.copyWith(
                                fontSize: isTv ? 11.5 : null,
                                color: tTokens?.textMuted ?? scheme.onSurfaceVariant,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (isTv && onPickVariant != null)
                            ExcludeFocus(
                              child: V3StatusPill(
                                label: '${channel.variants.length} 线路 · 长按切线',
                                color: accent,
                                backgroundColor: tTokens?.accentSoft ?? accent.withValues(alpha: 0.14),
                                borderColor: tTokens?.accentBorder ?? accent.withValues(alpha: 0.35),
                                showDot: false,
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                fontSize: 10,
                              ),
                            )
                          else if (isTv)
                            ExcludeFocus(
                              child: V3StatusPill(
                                label: '1 线路',
                                color: tTokens?.textMuted ?? scheme.onSurfaceVariant,
                                backgroundColor: tTokens?.surfaceElevated ?? scheme.surfaceContainerHigh,
                                borderColor: tTokens?.outline ?? scheme.outlineVariant,
                                showDot: false,
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                fontSize: 10,
                              ),
                            ),
                          if (!compact && PlatformDetector.isDesktopNonTv(context))
                            AnimatedOpacity(
                              opacity: _hovered ? 1.0 : 0.72,
                              duration: const Duration(milliseconds: 140),
                              child: Container(
                                width: 24,
                                height: 24,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: _hovered ? accent : (tTokens?.accentSoft ?? accent.withValues(alpha: 0.22)),
                                ),
                                child: Icon(
                                  Symbols.play_arrow_rounded,
                                  size: 15,
                                  fill: 1,
                                  color: _hovered ? scheme.onPrimary : accent,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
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

class _ChannelLogo extends StatelessWidget {
  final String? logoUrl;
  final Color accentTint;
  final double size;

  const _ChannelLogo({this.logoUrl, required this.accentTint, this.size = 44});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tTokens = maybeTokens(context);
    final url = logoUrl?.trim();
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: tTokens?.surface ?? const Color(0xFF1E222B),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: tTokens?.outline ?? scheme.outline, width: 0.8),
        ),
        child: SizedBox.square(
          dimension: size,
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(7),
              child: Container(
                color: const Color(0xFF1E222B),
                alignment: Alignment.center,
                child: (url != null && (url.startsWith('http://') || url.startsWith('https://')))
                    ? CachedNetworkImage(
                        imageUrl: url,
                        fit: BoxFit.contain,
                        placeholder: (_, _) => AppIcon(Symbols.tv_rounded, size: 22, color: accentTint),
                        errorBuilder: (_, _, _) => AppIcon(Symbols.tv_rounded, size: 22, color: accentTint),
                      )
                    : AppIcon(Symbols.tv_rounded, size: 22, color: accentTint),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
