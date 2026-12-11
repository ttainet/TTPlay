import 'dart:async';
import '../media/ids.dart';
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show KeyDownEvent, LogicalKeyboardKey;
import 'package:ttplay/widgets/app_icon.dart';
import '../widgets/server_activities_button.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';
import '../focus/focusable_action_bar.dart';
import '../focus/hub_vertical_navigation.dart';
import '../focus/locked_hub_controller.dart';
import '../focus/input_mode_tracker.dart';
import '../focus/key_event_utils.dart';

import '../media/media_item.dart';
import '../media/media_item_types.dart';
import '../media/media_server_client.dart';
import '../media/media_hub.dart';
import '../utils/media_image_helper.dart';
import '../utils/media_navigation_helper.dart';
import '../utils/media_quality_labels.dart';
import '../utils/content_utils.dart';
import '../widgets/desktop_top_bar.dart';
import '../theme/v3_surfaces.dart';
import 'hub_detail_screen.dart';
import '../widgets/cycling_media_backdrop.dart';
import '../widgets/hero_carousel_backdrop.dart';
import '../widgets/optimized_media_image.dart' show ClearLogoImage, OptimizedMediaImage, blurArtwork;
import '../widgets/rasterized_gradient.dart';
import '../widgets/toolbar_scrim.dart';
import '../widgets/system_clock.dart';
import '../providers/discover_provider.dart';
import '../providers/multi_server_provider.dart';
import '../providers/update_provider.dart';
import '../providers/watch_state_store.dart';
import '../widgets/hub_section.dart';
import '../widgets/app_menu.dart';
import '../widgets/clickable_cursor.dart';
import '../widgets/loading_indicator_box.dart';
import 'auth/device_login_screen.dart';
import 'storage/lan_devices_screen.dart';
import 'storage/library_preview_screen.dart';
import 'storage/mount_edit_screen.dart';
import '../library/library_scan_service.dart';
import '../services/companion_remote/lan_pairing_service.dart';
import '../session/app_session_controller.dart';
import '../library_cloud/cloud_projection_engine.dart' show CloudSyncResult;
import '../ttplay/ttplay_session_binder.dart';
import '../utils/initials_palette.dart';
import '../services/settings_service.dart';
import '../widgets/settings_builder.dart';
import '../widgets/fitting_title_text.dart';
import '../widgets/tv_browse_rail.dart';
import '../widgets/tv_spotlight_scaffold.dart';
import '../mixins/refreshable.dart';
import '../mixins/tab_visibility_aware.dart';
import '../i18n/strings.g.dart';
import '../widgets/library_status_indicator.dart';
import '../utils/app_logger.dart';
import '../utils/dialogs.dart';
import '../utils/formatters.dart';
import '../utils/hub_icons.dart';
import '../utils/provider_extensions.dart';
import '../utils/snackbar_helper.dart';
import '../utils/update_dialog.dart';
import '../utils/video_player_navigation.dart';
import '../utils/layout_constants.dart';
import '../utils/platform_detector.dart';
import '../utils/tone_mapped_logo_image.dart';
import '../theme/mono_tokens.dart';
import 'libraries/content_state_builder.dart';
import 'libraries/state_messages.dart';
import 'main_screen.dart';
import '../navigation/settings_shortcut.dart';
import '../providers/companion_remote_provider.dart';
import '../widgets/companion_remote/remote_device_menu.dart';
import '../widgets/library_scan_controls.dart';

class DiscoverScreen extends StatefulWidget {
  const DiscoverScreen({super.key});

  @override
  State<DiscoverScreen> createState() => _DiscoverScreenState();
}

class _DiscoverScreenState extends State<DiscoverScreen>
    with Refreshable, ManualRefreshable, FullRefreshable, TabVisibilityAware, FocusableTab, WidgetsBindingObserver {
  static const Duration _heroAutoScrollDuration = Duration(seconds: 8);
  static const Duration _indicatorUpdateInterval = Duration(milliseconds: 200);

  /// Data + refresh policy live in [DiscoverProvider]; this state keeps only
  /// UI concerns (hero carousel, focus, spotlight). The proxy getters keep
  /// the build code reading naturally.
  late final DiscoverProvider _discover;
  int _seenLoadGeneration = 0;

  List<MediaItem> get _onDeck => _discover.onDeck;
  List<MediaHub> get _hubs => _discover.hubs;
  bool get _hasMoreContinueWatching => _discover.hasMoreContinueWatching;
  bool get _isLoading => _discover.isLoading;
  bool get _areHubsLoading => _discover.areHubsLoading;
  String? get _errorMessage => _discover.errorMessage == null ? null : t.errors.unableToLoad(context: t.discover.title);

  final PageController _heroController = PageController();
  final ScrollController _scrollController = ScrollController();
  final ValueNotifier<int> _heroIndex = ValueNotifier<int>(0);
  Timer? _autoScrollTimer;
  Timer? _indicatorTimer;
  final ValueNotifier<double> _indicatorProgress = ValueNotifier(0.0);
  bool _isAutoScrollPaused = false;
  bool _heroFocusPausedAutoScroll = false;
  final TvSpotlightController _spotlight = TvSpotlightController();
  bool _isTabVisible = true;

  bool _initialLoadComplete = false;
  bool _pendingTvBrowseRailFocus = false;
  bool _isManualRefreshing = false;
  bool _unmatchedBannerDismissed = false;
  bool _unmatchedBannerHovered = false;
  LibraryScanService? _observedScans;
  Future<({int queued, int unmatched})>? _pendingCountsFuture;

  /// The armed rail claim is the screen's first focus (its initial load),
  /// which a root route covering the session holds for the uncover instead of
  /// dropping; see [TvBrowseRailState.requestInitialFocus].
  bool _pendingTvBrowseRailFocusIsInitial = false;

  /// Primary focus when the rail claim was armed; see [_railClaimAbandoned].
  FocusNode? _railClaimFocusOrigin;

  GlobalKey<HubSectionState>? _continueWatchingHubKey;
  final Map<String, GlobalKey<HubSectionState>> _hubKeysByIdentity = {};
  List<GlobalKey<HubSectionState>> _orderedHubKeys = const [];
  final _tvBrowseRailKey = GlobalKey<TvBrowseRailState>();
  final _hubFocusMemory = HubFocusMemory();

  late FocusNode _heroFocusNode;
  final _actionBarKey = GlobalKey<FocusableActionBarState>();
  final _serverActivitiesButtonKey = GlobalKey<ServerActivitiesButtonState>();
  final _remoteMenuButtonKey = GlobalKey();
  final _userMenuKey = GlobalKey<AppMenuButtonState<String>>();

  /// Backend-neutral hero client lookup. Returns the actual
  /// [MediaServerClient] for the item's server (Plex or Jellyfin) so
  /// [MediaImageHelper] uses the right transcoder for sized URLs.
  MediaServerClient? _getMediaClientForItem(MediaItem? item) {
    final serverId = item?.serverId;
    if (serverId == null) {
      return context.tryGetMediaClientForServer(null);
    }
    return context.tryGetMediaClientForServer(ServerId(serverId));
  }

  String _hubIdentity(MediaHub hub) => '${hub.serverId ?? ''}:${hub.identifier ?? hub.id}';

  /// Rebuild the per-hub focus keys, keyed by hub *identity* rather than
  /// list position so a row's focus memory follows it when the provider
  /// re-sorts hubs (library-order change). Existing keys are reused to avoid
  /// mass deep unmounts (ARM32 stack overflow during finalizeTree);
  /// duplicate identities get positional suffixes so two rows can never
  /// share a GlobalKey.
  void _updateHubKeys() {
    final occurrences = <String, int>{};
    final liveIdentities = <String>{};
    final ordered = <GlobalKey<HubSectionState>>[];
    for (final hub in _hubs) {
      var identity = _hubIdentity(hub);
      final occurrence = occurrences.update(identity, (n) => n + 1, ifAbsent: () => 0);
      if (occurrence > 0) identity = '$identity#$occurrence';
      liveIdentities.add(identity);
      ordered.add(_hubKeysByIdentity.putIfAbsent(identity, GlobalKey<HubSectionState>.new));
    }
    _hubKeysByIdentity.removeWhere((identity, _) => !liveIdentities.contains(identity));
    _orderedHubKeys = ordered;
    _continueWatchingHubKey ??= GlobalKey<HubSectionState>();
  }

  List<GlobalKey<HubSectionState>> get _allHubKeys {
    final keys = <GlobalKey<HubSectionState>>[];
    if (_continueWatchingHubKey != null && _onDeck.isNotEmpty && !PlatformDetector.isDesktopNonTv(context)) {
      keys.add(_continueWatchingHubKey!);
    }
    keys.addAll(_orderedHubKeys);
    return keys;
  }

  bool get _isHeroSectionVisible => _onDeck.isNotEmpty && context.settingsRead(SettingsService.showHeroSection);

  // Memoized on provider list identity (the provider always replaces _onDeck/
  // _hubs with fresh instances on change, never mutates in place) so unrelated
  // rebuilds hand TvBrowseRail the same hubs list and its didUpdateWidget
  // fast path — and the cached rail widget below — kick in.
  List<MediaHub>? _tvBrowseHubsCache;
  (List<MediaItem>, List<MediaHub>, bool, String)? _tvBrowseHubsCacheKey;

  List<MediaHub> get _tvBrowseHubs {
    final key = (_onDeck, _hubs, _hasMoreContinueWatching, t.discover.continueWatching);
    if (_tvBrowseHubsCache != null && key == _tvBrowseHubsCacheKey) return _tvBrowseHubsCache!;
    final hubs = <MediaHub>[];
    if (_onDeck.isNotEmpty) {
      hubs.add(_continueWatchingHub);
    }
    hubs.addAll(_hubs.where((hub) => hub.items.isNotEmpty));
    _tvBrowseHubsCache = hubs;
    _tvBrowseHubsCacheKey = key;
    return hubs;
  }

  /// The synthesized Continue Watching row, rendered ahead of the backend hubs
  /// on both the mobile list and the TV rail.
  MediaHub get _continueWatchingHub => MediaHub(
    id: 'continue_watching',
    title: t.discover.continueWatching,
    type: 'mixed',
    identifier: '_continue_watching_',
    size: _onDeck.length + (_hasMoreContinueWatching ? 1 : 0),
    more: _hasMoreContinueWatching,
    items: _onDeck,
  );

  void _setSpotlightItem(MediaItem item) => _spotlight.select(item);

  void _scrollToTop() {
    if (!_scrollController.hasClients) return;
    _scrollController.animateTo(0, duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
  }

  void _focusTopActions() {
    if (!(ModalRoute.of(context)?.isCurrent ?? false)) return;
    final actionBar = _actionBarKey.currentState;
    if (actionBar != null) {
      actionBar.requestFocusOnFirst();
      return;
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? false)) return;
      _actionBarKey.currentState?.requestFocusOnFirst();
    });
  }

  void _focusTopBoundary() {
    if (!(ModalRoute.of(context)?.isCurrent ?? false)) return;
    if (PlatformDetector.isTV()) {
      _focusTopActions();
    } else if (_isHeroSectionVisible) {
      _heroFocusNode.requestFocus();
    } else {
      _focusTopActions();
    }
    _scrollToTop();
  }

  void _focusContentFromAppBar() {
    if (PlatformDetector.isTV()) {
      _focusTvBrowseRailWhenReady(immediate: true);
      return;
    }

    if (_isHeroSectionVisible) {
      _heroFocusNode.requestFocus();
      return;
    }

    final keys = _allHubKeys;
    if (keys.isNotEmpty) {
      keys.first.currentState?.requestFocusFromMemory();
    }
  }

  void _focusTvBrowseRailWhenReady({bool immediate = false, bool initial = false}) {
    if (!PlatformDetector.isTV()) return;
    if (!_isTabVisible || !(ModalRoute.of(context)?.isCurrent ?? false)) {
      _pendingTvBrowseRailFocus = false;
      return;
    }

    _pendingTvBrowseRailFocus = true;
    _pendingTvBrowseRailFocusIsInitial = initial;
    _railClaimFocusOrigin = FocusManager.instance.primaryFocus;
    if (immediate && _tvBrowseHubs.isNotEmpty) {
      final rail = _tvBrowseRailKey.currentState;
      if (rail != null) {
        _claimTvBrowseRail(rail);
        return;
      }
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!_isTabVisible || !(ModalRoute.of(context)?.isCurrent ?? false)) {
        _pendingTvBrowseRailFocus = false;
        return;
      }
      if (_tvBrowseHubs.isEmpty) return;
      final rail = _tvBrowseRailKey.currentState;
      if (rail == null) return;
      _claimTvBrowseRail(rail);
    });
  }

  void _claimTvBrowseRail(TvBrowseRailState rail) {
    _pendingTvBrowseRailFocus = false;
    if (_pendingTvBrowseRailFocusIsInitial) {
      rail.requestInitialFocus();
    } else {
      rail.requestFocus();
    }
  }

  /// A rail-focus request stays armed while the rail has no hubs to focus
  /// (empty first load), so hubs landing later still receive it. It must not
  /// outlive the user's own navigation: hubs arriving minutes later would
  /// yank the remote off a sidebar item the user has since moved to.
  ///
  /// Where focus *sits* cannot tell those apart — MainScreen hands a tab over
  /// while focus is still on the sidebar item that selected it, and that
  /// request is as live as one made from a bare scope. What distinguishes a
  /// stale claim is that focus *moved* after the request was armed and now
  /// rests on a control off this screen. A bare scope — MainScreen's content
  /// scope before any child has focus — is "nowhere yet", not a destination.
  bool get _railClaimAbandoned {
    final node = FocusManager.instance.primaryFocus;
    if (identical(node, _railClaimFocusOrigin)) return false;
    final focusContext = node?.context;
    if (node == null || node is FocusScopeNode || focusContext == null) return false;
    return !identical(focusContext.findAncestorStateOfType<_DiscoverScreenState>(), this);
  }

  void _applyPendingTvBrowseRailFocus() {
    if (!_pendingTvBrowseRailFocus) return;
    if (_railClaimAbandoned) {
      _pendingTvBrowseRailFocus = false;
      return;
    }
    _focusTvBrowseRailWhenReady(initial: _pendingTvBrowseRailFocusIsInitial);
  }

  /// Handle vertical navigation between hubs
  /// Returns true if the navigation was handled
  bool _handleVerticalNavigation(int hubIndex, bool isUp) {
    final keys = _allHubKeys;
    return navigateVerticalHubRows(
      hubCount: keys.length,
      hubIndex: hubIndex,
      isUp: isUp,
      onTopBoundary: _focusTopBoundary,
      requestFocus: (targetIndex) {
        keys[targetIndex].currentState?.requestFocusFromMemory();
      },
    );
  }

  void _navigateToSidebar() {
    MainScreenFocusScope.focusSidebarOf(context);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _heroFocusNode = FocusNode(debugLabel: 'hero_section');
    _heroFocusNode.addListener(_onHeroFocusChanged);
    _discover = context.read<DiscoverProvider>();
    _seenLoadGeneration = _discover.loadGeneration;
    _discover.addListener(_onDiscoverChanged);
    _updateHubKeys();
    unawaited(_discover.load());
    _startAutoScroll();
  }

  /// Mirror provider changes into this state's UI concerns: rebuild, apply
  /// pending TV-rail focus, and keep the hero carousel index in sync — a
  /// fresh [DiscoverProvider.load] resets it, a background Continue Watching
  /// refresh only clamps it.
  /// Everything the build reads from the provider (list identities — the
  /// provider replaces lists on change — plus the scalar flags). Notifies
  /// that leave this unchanged (e.g. a watch-state-driven Continue Watching
  /// refresh that found nothing new) skip the setState so the whole screen —
  /// TV rail included — is not rebuilt for nothing.
  (List<MediaItem>, List<MediaHub>, bool, bool, bool, String?) get _renderSignature =>
      (_onDeck, _hubs, _hasMoreContinueWatching, _isLoading, _areHubsLoading, _discover.errorMessage);

  (List<MediaItem>, List<MediaHub>, bool, bool, bool, String?)? _seenRenderSignature;

  void _onDiscoverChanged() {
    if (!mounted) return;
    final generation = _discover.loadGeneration;
    final isNewLoad = generation != _seenLoadGeneration;
    _seenLoadGeneration = generation;
    final heroOutOfBounds = _heroIndex.value >= _onDeck.length;
    final signature = _renderSignature;
    final renderChanged = isNewLoad || heroOutOfBounds || signature != _seenRenderSignature;
    _seenRenderSignature = signature;

    if (renderChanged) {
      setState(() {
        if (isNewLoad || heroOutOfBounds) _heroIndex.value = 0;
        _updateHubKeys();
      });
    }
    _applyPendingTvBrowseRailFocus();

    if ((isNewLoad || heroOutOfBounds) && _heroController.hasClients && _onDeck.isNotEmpty) {
      _heroController.jumpToPage(0);
    }
    // Focus hero when fresh content lands, but only if no modal route is on top
    if (isNewLoad && !PlatformDetector.isTV() && _onDeck.isNotEmpty && (ModalRoute.of(context)?.isCurrent ?? false)) {
      _heroFocusNode.requestFocus();
    }

    // On initial load, focus content so the user doesn't start on the toolbar
    if (!_initialLoadComplete) {
      if (PlatformDetector.isTV() && (_onDeck.isNotEmpty || _hubs.isNotEmpty)) {
        _initialLoadComplete = true;
        _focusTvBrowseRailWhenReady(initial: true);
      } else if (!PlatformDetector.isTV() && _onDeck.isNotEmpty) {
        _initialLoadComplete = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? false)) return;
          if (_heroFocusNode.canRequestFocus) {
            _heroFocusNode.requestFocus();
          }
        });
      }
    }
  }

  void _onHeroFocusChanged() {
    if (!PlatformDetector.isTV()) return;

    if (_heroFocusNode.hasFocus) {
      _heroFocusPausedAutoScroll = true;
      _autoScrollTimer?.cancel();
      _stopIndicatorProgress();
      return;
    }

    if (_heroFocusPausedAutoScroll) {
      _heroFocusPausedAutoScroll = false;
      if (_isTabVisible && !_isAutoScrollPaused) _startAutoScroll();
    }
  }

  /// Handle key events for the hero section.
  KeyEventResult _handleHeroKeyEvent(FocusNode node, KeyEvent event) {
    final backResult = handleBackKeyAction(event, _navigateToSidebar);
    if (backResult != KeyEventResult.ignored) return backResult;

    return dpadKeyHandler(
      onDown: () {
        final keys = _allHubKeys;
        if (keys.isNotEmpty) keys.first.currentState?.requestFocusFromMemory();
      },
      onUp: _focusTopActions,
      onLeft: () {
        if (_heroIndex.value > 0) {
          _heroController.previousPage(duration: tokens(context).slow, curve: Curves.easeInOut);
        } else {
          _navigateToSidebar();
        }
      },
      onRight: () {
        if (_heroIndex.value < _onDeck.length - 1) {
          _heroController.nextPage(duration: tokens(context).slow, curve: Curves.easeInOut);
        }
      },
      onSelect: () {
        final heroIndex = _heroIndex.value;
        if (_onDeck.isNotEmpty && heroIndex < _onDeck.length) {
          _playHomeItem(_onDeck[heroIndex]);
        }
      },
    )(node, event);
  }

  void _syncObservedScans(LibraryScanService? scans) {
    if (identical(_observedScans, scans)) return;
    _observedScans?.removeListener(_onScansChanged);
    _observedScans = scans;
    if (scans != null) {
      scans.addListener(_onScansChanged);
      _pendingCountsFuture = scans.repository.pendingCounts();
    } else {
      _pendingCountsFuture = null;
    }
  }

  void _onScansChanged() {
    final scans = _observedScans;
    if (!mounted || scans == null) return;
    setState(() {
      _pendingCountsFuture = scans.repository.pendingCounts();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    LibraryScanService? scans;
    try {
      scans = Provider.of<LibraryScanService?>(context, listen: false);
    } on ProviderNotFoundException {
      scans = null;
    }
    _syncObservedScans(scans);
  }

  @override
  void dispose() {
    _observedScans?.removeListener(_onScansChanged);
    _discover.removeListener(_onDiscoverChanged);
    WidgetsBinding.instance.removeObserver(this);
    _autoScrollTimer?.cancel();
    _indicatorTimer?.cancel();
    _spotlight.dispose();
    _indicatorProgress.dispose();
    _heroIndex.dispose();
    _heroController.dispose();
    _scrollController.dispose();
    _heroFocusNode.removeListener(_onHeroFocusChanged);
    _heroFocusNode.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // Restart auto-scroll only if discover tab is visible
      if (_isTabVisible && !_isAutoScrollPaused) _startAutoScroll();
      // Stale hubs refetch on every resume — cheap timestamp check, and a
      // desktop window-focus gain after hours away should refresh too (#1646).
      final startedFullPass = _discover.refreshIfStale();
      // Refresh continue watching on mobile only
      // (on desktop, "resumed" fires on every window focus gain)
      if (!startedFullPass && (Platform.isIOS || Platform.isAndroid)) {
        unawaited(_discover.refreshContinueWatching());
      }
    } else if (state == AppLifecycleState.inactive || state == AppLifecycleState.hidden) {
      // Stop animations to prevent scroll state corruption while backgrounded
      _autoScrollTimer?.cancel();
      _stopIndicatorProgress();
    }
  }

  void _startAutoScroll() {
    _autoScrollTimer?.cancel();
    if (PlatformDetector.isTV()) return;
    if (_isAutoScrollPaused) return;

    _startIndicatorProgress();
    _autoScrollTimer = Timer.periodic(_heroAutoScrollDuration, (timer) {
      if (_onDeck.isEmpty || !_heroController.hasClients || _isAutoScrollPaused) {
        return;
      }

      // Validate current index is within bounds before calculating next page
      if (_heroIndex.value >= _onDeck.length) _heroIndex.value = 0;

      final nextPage = (_heroIndex.value + 1) % _onDeck.length;
      _heroController.animateToPage(nextPage, duration: const Duration(milliseconds: 500), curve: Curves.easeInOut);
      // Wait for page transition to complete before resetting progress
      Future.delayed(const Duration(milliseconds: 500), () {
        if (mounted && !_isAutoScrollPaused) {
          _startIndicatorProgress();
        }
      });
    });
  }

  void _startIndicatorProgress() {
    if (!mounted) return;
    _indicatorTimer?.cancel();
    _indicatorProgress.value = 0.0;
    final totalSteps = _heroAutoScrollDuration.inMilliseconds ~/ _indicatorUpdateInterval.inMilliseconds;
    int step = 0;
    _indicatorTimer = Timer.periodic(_indicatorUpdateInterval, (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      step++;
      _indicatorProgress.value = (step / totalSteps).clamp(0.0, 1.0);
      if (step >= totalSteps) {
        timer.cancel();
      }
    });
  }

  void _stopIndicatorProgress() {
    _indicatorTimer?.cancel();
  }

  void _resetAutoScrollTimer() {
    _autoScrollTimer?.cancel();
    _startAutoScroll();
  }

  void _pauseAutoScroll() {
    setState(() {
      _isAutoScrollPaused = true;
    });
    _autoScrollTimer?.cancel();
    _stopIndicatorProgress();
  }

  void _resumeAutoScroll() {
    setState(() {
      _isAutoScrollPaused = false;
    });
    _startAutoScroll();
  }

  @override
  void onTabHidden() {
    _isTabVisible = false;
    _pendingTvBrowseRailFocus = false;
    _autoScrollTimer?.cancel();
    _stopIndicatorProgress();
  }

  @override
  void onTabShown() {
    _isTabVisible = true;
    _discover.refreshIfStale();
    if (!_isAutoScrollPaused) {
      _startAutoScroll();
    }
  }

  @override
  void focusActiveTabIfReady() {
    if (PlatformDetector.isTV()) {
      _focusTvBrowseRailWhenReady();
      return;
    }
    _focusTopBoundary();
  }

  // Helper method to calculate visible dot range (max 5 dots)
  ({int start, int end}) _getVisibleDotRange() {
    final totalDots = _onDeck.length;
    if (totalDots <= 5) {
      return (start: 0, end: totalDots - 1);
    }

    // Center the active dot when possible
    final center = _heroIndex.value;
    final int start = (center - 2).clamp(0, totalDots - 5);
    final int end = start + 4; // 5 dots total (0-4 inclusive)

    return (start: start, end: end);
  }

  // Helper method to determine dot size based on position
  double _getDotSize(int dotIndex, int start, int end) {
    final totalDots = _onDeck.length;

    // If we have 5 or fewer dots, all are full size (8px)
    if (totalDots <= 5) {
      return 8.0;
    }

    // First and last visible dots are smaller if there are more items beyond them
    final isFirstVisible = dotIndex == start && start > 0;
    final isLastVisible = dotIndex == end && end < totalDots - 1;

    if (isFirstVisible || isLastVisible) {
      return 5.0; // Smaller edge dots
    }

    return 8.0; // Normal size
  }

  @override
  void manualRefresh() {
    unawaited(_refreshFromToolbar());
  }

  Future<void> _refreshFromToolbar() async {
    if (_isManualRefreshing) return;
    setState(() => _isManualRefreshing = true);
    OptimizedMediaImage.retryFailedImages();
    final totalWatch = Stopwatch()..start();
    var cloudSyncMs = -1;
    var discoverMs = -1;

    TtplaySessionBinder? binder;
    try {
      binder = context.read<TtplaySessionBinder?>();
    } on ProviderNotFoundException {
      binder = null;
    }

    var isCloudV1 = binder != null && binder.isMediaLibraryV1Active;
    CloudSyncResult? cloudRes;
    var cloudSyncFailed = false;
    DiscoverRefreshOutcome? outcome;

    try {
      if (binder != null && !isCloudV1 && binder.sessionController.isSelfHosted) {
        try {
          await binder.syncFromSession(refreshExternalServers: false, awaitCloudSync: false);
        } catch (e) {
          appLogger.w('Discover pre-refresh binder syncFromSession failed: $e');
        }
        if (!mounted) return;
        isCloudV1 = binder.isMediaLibraryV1Active;
      }
      if (binder != null && isCloudV1) {
        final cloudSw = Stopwatch()..start();
        try {
          cloudRes = await binder.syncCloudProjection(full: false);
        } catch (e) {
          cloudSyncFailed = true;
          appLogger.w('Discover cloud projection sync failed: $e');
        } finally {
          cloudSyncMs = cloudSw.elapsedMilliseconds;
        }
        if (!mounted) return;
      }
      unawaited(triggerLocalToolbarIncrementalRefresh(context, source: '首页'));
      final discoverSw = Stopwatch()..start();
      try {
        outcome = await _discover.refreshNow();
      } finally {
        discoverMs = discoverSw.elapsedMilliseconds;
      }
    } finally {
      appLogger.d(
        'Discover toolbar refresh: total=${totalWatch.elapsedMilliseconds}ms cloudV1=$isCloudV1 '
        'cloudSync=${cloudSyncMs}ms(fullReset=${cloudRes?.fullReset ?? false},'
        'changes=${cloudRes?.hasChanges ?? false},items=${cloudRes?.itemsProjected ?? 0},'
        'files=${cloudRes?.filesProjected ?? 0},failed=$cloudSyncFailed) '
        'discover=${discoverMs}ms(outcome=${outcome?.name ?? 'none'})',
      );
      if (mounted) {
        setState(() => _isManualRefreshing = false);
      }
    }

    if (!mounted) return;
    switch (outcome) {
      case DiscoverRefreshOutcome.failed:
        showErrorSnackBar(context, t.errors.unableToLoad(context: t.discover.title));
      case DiscoverRefreshOutcome.degraded:
        appLogger.w('Discover refresh completed with partial server failures');
      case DiscoverRefreshOutcome.cancelled:
        break;
      case DiscoverRefreshOutcome.refreshed:
        if (isCloudV1) {
          if (cloudSyncFailed) {
            showErrorSnackBar(context, t.errors.unableToLoad(context: t.discover.title));
          } else if (cloudRes != null &&
              (cloudRes.fullReset ||
                  cloudRes.itemsProjected > 0 ||
                  cloudRes.filesProjected > 0 ||
                  cloudRes.hasChanges)) {
            showAppSnackBar(context, '已同步最新片库');
          } else {
            showAppSnackBar(context, '片库已是最新');
          }
        }
        break;
    }
  }

  // Public method to refresh content (for normal navigation)
  @override
  void refresh() {
    // A stale-resume refresh must also refetch the home hubs; otherwise new
    // server-side media never appears until a restart (#1646). When fresh,
    // only Continue Watching refetches — one on-deck call, zero hub calls.
    if (_discover.refreshIfStale()) return;
    unawaited(_discover.refreshContinueWatching());
  }

  // Public method to fully reload all content (for profile switches)
  @override
  void fullRefresh() {
    unawaited(_discover.load());
  }

  @override
  void primeRefresh() {
    // `initState` already fired `load()`. On cold start that pass is still
    // running when the online-entry hook primes the tab, and asking again only
    // queues an identical trailing pass — the whole home fan-out twice (#1784).
    // When nothing is in flight (reconnect-from-offline, a first pass that
    // gave up because no server was online yet, or one skipped because the
    // profile was still binding) a real refresh is still owed.
    if (_discover.isLoadInFlight) return;
    fullRefresh();
  }

  /// Whether the loaded hubs span more than one connected server.
  bool _hubsSpanMultipleServers() {
    final serverIds = _hubs.where((hub) => hub.serverId != null).map((hub) => hub.serverId).toSet();
    return serverIds.length > 1;
  }

  Future<void> _handleLogout() async {
    final confirm = await showConfirmDialog(
      context,
      title: t.common.logout,
      message: t.messages.logoutConfirm,
      confirmText: t.common.logout,
      isDestructive: true,
    );

    if (confirm && mounted) {
      final session = context.read<AppSessionController?>();
      final binder = context.read<TtplaySessionBinder?>();
      await session?.selectOfflineMode();
      await binder?.syncFromSession();
    }
  }

  void _handleOpenSettings(BuildContext context) {
    final mainScope = MainScreenFocusScope.of(context, listen: false);
    if (mainScope != null) {
      mainScope.openSettings?.call();
      return;
    }

    Navigator.push(context, buildSettingsRoute());
  }

  Future<void> _handleUpdateAction(BuildContext context, UpdateProvider updateProvider) async {
    switch (updateProvider.phase) {
      case UpdatePhase.readyToRestart:
        await showRestartToUpdateDialog(context, updateProvider);
      case UpdatePhase.restarting:
        return;
      case UpdatePhase.downloading || UpdatePhase.extracting:
        _handleOpenSettings(context);
      case UpdatePhase.available || UpdatePhase.error:
        if (updateProvider.isDesktopBackgroundUpdateSupported && updateProvider.desktopAsset != null) {
          unawaited(updateProvider.startBackgroundDownload());
          if (mounted && context.mounted) {
            showAppSnackBar(context, t.update.downloading);
          }
        } else if (updateProvider.updateInfo != null) {
          await showUpdateAvailableDialog(
            context,
            updateProvider.updateInfo!,
            title: t.update.available,
            dismissLabel: t.common.later,
            showSkipVersion: true,
          );
        }
      case UpdatePhase.idle || UpdatePhase.checking:
        return;
    }
  }

  FocusableAction _buildUpdateToolbarAction(
    BuildContext context,
    UpdateProvider updateProvider,
    Color foregroundColor,
  ) {
    final colorScheme = Theme.of(context).colorScheme;
    final phase = updateProvider.phase;
    final isProgress = phase == UpdatePhase.downloading || phase == UpdatePhase.extracting;
    final isRestart = phase == UpdatePhase.readyToRestart || phase == UpdatePhase.restarting;

    final tooltip = switch (phase) {
      UpdatePhase.readyToRestart || UpdatePhase.restarting => t.update.restartToUpdate,
      UpdatePhase.downloading => t.update.downloading,
      UpdatePhase.extracting => t.update.preparingUpdate,
      UpdatePhase.available || UpdatePhase.error || UpdatePhase.idle || UpdatePhase.checking => t.update.installUpdate,
    };

    final Widget buttonChild;
    if (isProgress) {
      buttonChild = IconButton(
        tooltip: tooltip,
        onPressed: () => unawaited(_handleUpdateAction(context, updateProvider)),
        icon: SizedBox.square(
          dimension: 18,
          child: CircularProgressIndicator(
            value: phase == UpdatePhase.downloading ? updateProvider.downloadProgress : null,
            strokeWidth: 2,
            color: colorScheme.primary,
          ),
        ),
      );
    } else {
      buttonChild = Stack(
        children: [
          IconButton(
            tooltip: tooltip,
            icon: AppIcon(
              isRestart ? Symbols.restart_alt_rounded : Symbols.system_update_rounded,
              fill: 1,
              color: colorScheme.primary,
            ),
            onPressed: () => unawaited(_handleUpdateAction(context, updateProvider)),
          ),
          Positioned(
            top: 6,
            right: 6,
            child: IgnorePointer(
              child: Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: colorScheme.primary,
                  shape: BoxShape.circle,
                  border: Border.fromBorderSide(BorderSide(color: foregroundColor, width: 1)),
                ),
              ),
            ),
          ),
        ],
      );
    }

    return FocusableAction(
      tooltip: tooltip,
      onPressed: () => unawaited(_handleUpdateAction(context, updateProvider)),
      child: buttonChild,
    );
  }

  /// Build the [FocusableAction] wrapping the top-right mode & devices menu.
  FocusableAction _buildUserMenuAction(BuildContext context) {
    return FocusableAction(
      onPressed: () => _userMenuKey.currentState?.showButtonMenu(focusFirstItem: true),
      child: Builder(
        builder: (menuBtnContext) {
          final appSession = menuBtnContext.watch<AppSessionController?>();
          final lan = menuBtnContext.watch<LanPairingService?>();
          final updateProvider = menuBtnContext.watch<UpdateProvider?>();
          final selfHosted = appSession?.selfHostedSession;
          final isSelfHosted = selfHosted != null;
          final requestCount = lan?.incomingPairRequests.length ?? 0;
          final theme = Theme.of(menuBtnContext);
          final colorScheme = theme.colorScheme;

          final Widget iconWidget = isSelfHosted
              ? ClipOval(
                  child: Container(
                    width: 32,
                    height: 32,
                    color: colorForName(selfHosted.username, theme),
                    alignment: Alignment.center,
                    child: Text(
                      initialOf(selfHosted.username),
                      style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600),
                    ),
                  ),
                )
              : Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: colorScheme.onSurface.withValues(alpha: 0.14),
                        shape: BoxShape.circle,
                      ),
                      alignment: Alignment.center,
                      child: AppIcon(Symbols.devices_rounded, size: 18, color: colorScheme.onSurface),
                    ),
                    if (requestCount > 0)
                      Positioned(
                        top: 0,
                        right: 0,
                        child: IgnorePointer(
                          child: Container(
                            width: 9,
                            height: 9,
                            decoration: BoxDecoration(
                              color: colorScheme.primary,
                              shape: BoxShape.circle,
                              border: Border.fromBorderSide(BorderSide(color: colorScheme.surface, width: 1.5)),
                            ),
                          ),
                        ),
                      ),
                  ],
                );

          return AppMenuButton<String>(
            key: _userMenuKey,
            icon: iconWidget,
            tooltip: t.sync.userMenuTooltip,
            adaptiveSheet: true,
            anchorAlignment: AppMenuAnchorAlignment.end,
            onSelected: (value) => unawaited(_handleUserMenuAction(menuBtnContext, value)),
            entriesBuilder: (menuContext) => _userMenuItems(
              menuContext,
              appSession: Provider.of<AppSessionController?>(menuContext, listen: false) ?? appSession,
              lan: Provider.of<LanPairingService?>(menuContext, listen: false) ?? lan,
              updateProvider: Provider.of<UpdateProvider?>(menuContext, listen: false) ?? updateProvider,
            ),
          );
        },
      ),
    );
  }

  AppMenuItem<String>? _buildUpdateMenuItem(BuildContext context, UpdateProvider? updateProvider) {
    if (updateProvider == null || !updateProvider.hasVisibleUpdateEntry) return null;
    final colorScheme = Theme.of(context).colorScheme;
    final version = updateProvider.availableVersion;
    final versionLabel = (version != null && version.isNotEmpty) ? 'v$version' : null;

    switch (updateProvider.phase) {
      case UpdatePhase.readyToRestart:
        return AppMenuItem<String>(
          value: 'app_update',
          icon: Symbols.restart_alt_rounded,
          foregroundColor: colorScheme.primary,
          label: t.update.restartToUpdate,
          subtitle: versionLabel,
        );
      case UpdatePhase.restarting:
        return AppMenuItem<String>(
          value: 'app_update',
          icon: Symbols.restart_alt_rounded,
          label: t.update.restarting,
          enabled: false,
        );
      case UpdatePhase.downloading:
        final progress = updateProvider.downloadProgress;
        final pct = progress != null ? '${(progress * 100).round()}%' : versionLabel;
        return AppMenuItem<String>(
          value: 'app_update',
          icon: Symbols.downloading_rounded,
          foregroundColor: colorScheme.primary,
          label: t.update.downloading,
          subtitle: pct,
        );
      case UpdatePhase.extracting:
        return AppMenuItem<String>(
          value: 'app_update',
          icon: Symbols.folder_zip_rounded,
          label: t.update.preparingUpdate,
          subtitle: versionLabel,
        );
      case UpdatePhase.available:
      case UpdatePhase.error:
        return AppMenuItem<String>(
          value: 'app_update',
          icon: Symbols.system_update_rounded,
          foregroundColor: colorScheme.primary,
          label: t.update.installUpdate,
          subtitle: versionLabel,
        );
      case UpdatePhase.idle:
      case UpdatePhase.checking:
        return null;
    }
  }

  List<AppMenuEntry<String>> _userMenuItems(
    BuildContext context, {
    required AppSessionController? appSession,
    required LanPairingService? lan,
    UpdateProvider? updateProvider,
  }) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final selfHosted = appSession?.selfHostedSession;
    final requestCount = lan?.incomingPairRequests.length ?? 0;
    final updateItem = _buildUpdateMenuItem(context, updateProvider);

    if (selfHosted != null) {
      final serverLabel = (selfHosted.serverName?.isNotEmpty == true)
          ? selfHosted.serverName!
          : (Uri.tryParse(selfHosted.serverUrl)?.host ?? selfHosted.serverUrl);
      return [
        AppMenuHeader<String>(
          icon: Symbols.dns_rounded,
          label: selfHosted.nickname ?? selfHosted.username,
          subtitle: t.session.menuModeSelfHostedSubtitle(user: selfHosted.username, server: serverLabel),
        ),
        const AppMenuDivider<String>(),
        ?updateItem,
        AppMenuItem<String>(
          value: 'lan_devices',
          icon: Symbols.devices_rounded,
          label: t.sync.lanDevicesTitle,
          subtitle: requestCount > 0 ? t.sync.lanPairRequestBadge(count: requestCount) : null,
        ),
        AppMenuItem<String>(value: 'settings', icon: Symbols.settings_rounded, label: t.common.settings),
        AppMenuItem<String>(value: 'logout', icon: Symbols.logout_rounded, label: t.common.logout),
      ];
    }

    final deviceName = lan?.deviceName ?? 'TTPlay';
    final discoveredCount = lan?.discoveredPeers.length ?? 0;

    return [
      AppMenuHeader<String>(
        icon: Symbols.devices_rounded,
        label: '未登录',
        subtitle: t.session.menuModeOfflineSubtitle(device: deviceName),
      ),
      const AppMenuDivider<String>(),
      ?updateItem,
      AppMenuItem<String>(value: 'self_hosted_login', icon: Symbols.account_circle_rounded, label: '登录并同步'),
      AppMenuItem<String>(
        value: 'lan_devices',
        icon: Symbols.devices_rounded,
        label: t.sync.lanDevicesTitle,
        subtitle: requestCount > 0 ? t.sync.lanPairRequestBadge(count: requestCount) : null,
        trailing: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(
            color: discoveredCount > 0 ? colorScheme.primaryContainer : colorScheme.surfaceContainerHighest,
            borderRadius: const BorderRadius.all(Radius.circular(999)),
          ),
          child: Text(
            t.sync.lanDiscoveredCount(count: discoveredCount),
            style: theme.textTheme.labelSmall?.copyWith(
              color: discoveredCount > 0 ? colorScheme.onPrimaryContainer : colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
      AppMenuItem<String>(value: 'settings', icon: Symbols.settings_rounded, label: t.common.settings),
    ];
  }

  Future<void> _handleUserMenuAction(BuildContext context, String value) async {
    switch (value) {
      case 'app_update':
        UpdateProvider? updateProvider;
        try {
          updateProvider = context.read<UpdateProvider?>();
        } on ProviderNotFoundException {
          updateProvider = null;
        }
        if (updateProvider != null) {
          await _handleUpdateAction(context, updateProvider);
        }
      case 'lan_devices':
        unawaited(
          Navigator.push(
            context,
            MaterialPageRoute(
              settings: RouteSettings(name: t.sync.lanDevicesTitle),
              builder: (_) => const LanDevicesScreen(),
            ),
          ),
        );
      case 'self_hosted_login':
        AppSessionController? appSession;
        TtplaySessionBinder? ttplayBinder;
        try {
          appSession = context.read<AppSessionController?>();
        } on ProviderNotFoundException {
          appSession = null;
        }
        try {
          ttplayBinder = context.read<TtplaySessionBinder?>();
        } on ProviderNotFoundException {
          ttplayBinder = null;
        }
        final signedIn = await openAccountLogin(context);
        if (!mounted) return;
        if (signedIn == true || appSession?.isSelfHosted == true) {
          await ttplayBinder?.syncFromSession(refreshExternalServers: true);
        }
      case 'settings':
        _handleOpenSettings(context);
      case 'logout':
        unawaited(_handleLogout());
    }
  }

  Widget _buildOverlaidAppBar() {
    final colorScheme = Theme.of(context).colorScheme;
    final foregroundColor = colorScheme.onSurface;
    return ToolbarScrim(
      child: Row(
        children: [
          if (!PlatformDetector.isTV())
            Text(
              t.discover.title,
              style: Theme.of(context).textTheme.titleLarge?.copyWith(color: foregroundColor, fontWeight: .bold),
            ),
          Expanded(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                // Fullscreen TV has no system clock outside the app.
                if (PlatformDetector.isTV()) ...[
                  SystemClock(
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(color: foregroundColor, fontWeight: .w500),
                  ),
                  const SizedBox(width: 12),
                ],
                const Flexible(child: LibraryStatusIndicator()),
              ],
            ),
          ),
          Consumer<CompanionRemoteProvider>(
            builder: (context, companionRemote, _) {
              final updateProvider = Provider.of<UpdateProvider?>(context);
              return FocusableActionBar(
                key: _actionBarKey,
                onNavigateLeft: _navigateToSidebar,
                onNavigateDown: _focusContentFromAppBar,
                actions: [
                  FocusableAction(
                    icon: Symbols.refresh_rounded,
                    iconColor: foregroundColor,
                    tooltip: t.common.refresh,
                    onPressed: _isManualRefreshing ? null : manualRefresh,
                    child: _isManualRefreshing
                        ? IconButton(
                            onPressed: null,
                            tooltip: t.common.refresh,
                            icon: SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(strokeWidth: 2, color: foregroundColor),
                            ),
                          )
                        : null,
                  ),
                  // Companion Remote & Multi-Device Playback Status (controller UI hidden on TV)
                  if (PlatformDetector.supportsRemoteControllerUI())
                    FocusableAction(
                      onPressed: () {
                        final btnCtx = _remoteMenuButtonKey.currentContext ?? context;
                        unawaited(showRemoteDevicesStatusMenu(btnCtx));
                      },
                      child: Builder(
                        key: _remoteMenuButtonKey,
                        builder: (remoteBtnContext) => Stack(
                          children: [
                            IconButton(
                              icon: AppIcon(
                                companionRemote.hasActiveControlLink
                                    ? Symbols.cast_connected_rounded
                                    : Symbols.devices_rounded,
                                fill: companionRemote.hasActiveControlLink ? 1 : 0,
                                color: companionRemote.hasActiveControlLink ? colorScheme.primary : foregroundColor,
                              ),
                              onPressed: () => unawaited(showRemoteDevicesStatusMenu(remoteBtnContext)),
                              tooltip: t.companionRemote.remoteDevices,
                            ),
                            if (companionRemote.hasActiveControlLink)
                              Positioned(
                                top: 6,
                                right: 6,
                                child: IgnorePointer(
                                  child: Container(
                                    width: 8,
                                    height: 8,
                                    decoration: BoxDecoration(
                                      color: Colors.green,
                                      shape: BoxShape.circle,
                                      border: Border.fromBorderSide(BorderSide(color: foregroundColor, width: 1)),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  // Server Tasks — Plex-only (`/activities` API has no
                  // Jellyfin equivalent), hide the button entirely on
                  // Jellyfin-only profiles so the chrome doesn't show
                  // a permanently empty popover.
                  if (PlatformDetector.isDesktop(context) &&
                      context.select<MultiServerProvider, bool>((p) => p.hasOnlinePlexServers))
                    FocusableAction(
                      onPressed: () => _serverActivitiesButtonKey.currentState?.togglePanel(),
                      child: ServerActivitiesButton(key: _serverActivitiesButtonKey),
                    ),
                  if (updateProvider != null && updateProvider.hasVisibleUpdateEntry)
                    _buildUpdateToolbarAction(context, updateProvider, foregroundColor),
                  // Sync mode & devices menu
                  _buildUserMenuAction(context),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SettingsBuilder(
      prefs: const [
        SettingsService.showServerNameOnHubs,
        SettingsService.showHeroSection,
        SettingsService.hideSpoilers,
        SettingsService.libraryDensity,
        SettingsService.episodePosterMode,
      ],
      builder: (context) => _buildContent(context),
    );
  }

  Widget _buildContent(BuildContext context) {
    final svc = SettingsService.instance;
    final showHeroSection = svc.read(SettingsService.showHeroSection);

    if (PlatformDetector.isTV()) {
      return _buildTvContent(context);
    }

    final isDesktopNonTv = PlatformDetector.isDesktopNonTv(context);
    final hasDesktopTopBar = isDesktopNonTv && DesktopTopBarScope.of(context);
    final showServerNameOnHubs = svc.read(SettingsService.showServerNameOnHubs);
    final hubsSpanMultipleServers = _hubsSpanMultipleServers();

    final bottomPadding = MediaQuery.paddingOf(context).bottom;
    final theme = Theme.of(context);
    final continueWatchingHub = _onDeck.isEmpty ? null : _continueWatchingHub;
    final usesDesktopContinueWatchingGrid = isDesktopNonTv && continueWatchingHub != null;
    return Material(
      color: theme.scaffoldBackgroundColor,
      child: Stack(
        children: [
          CustomScrollView(
            controller: _scrollController,
            slivers: [
              // Hero Section (Continue Watching) - at top of screen
              Builder(
                builder: (context) {
                  if (_onDeck.isNotEmpty && showHeroSection) {
                    return isDesktopNonTv ? _buildDesktopHeroSection(context) : _buildHeroSection();
                  }
                  // Add top padding when hero is not shown
                  return SliverToBoxAdapter(
                    child: SizedBox(
                      height: hasDesktopTopBar ? 16 : kToolbarHeight + MediaQuery.paddingOf(context).top + 16,
                    ),
                  );
                },
              ),
              if (_isLoading) LoadingIndicatorBox.sliver,
              if (_errorMessage != null) SliverErrorState(message: _errorMessage!, onRetry: _discover.load),
              if (!_isLoading && _errorMessage == null) ...[
                if (isDesktopNonTv && !_unmatchedBannerDismissed) _buildDesktopUnmatchedBannerSliver(context),

                if (continueWatchingHub != null)
                  SliverToBoxAdapter(
                    child: usesDesktopContinueWatchingGrid
                        ? _buildDesktopContinueWatchingSection(context, continueWatchingHub)
                        : HubSection(
                            key: _continueWatchingHubKey,
                            hub: continueWatchingHub,
                            focusMemory: _hubFocusMemory,
                            icon: hubIconFor(continueWatchingHub),
                            onRefresh: _discover.updateItem,
                            onRemoveFromContinueWatching: _discover.refreshContinueWatching,
                            isInContinueWatching: true,
                            loadMoreItems: _discover.loadAllContinueWatching,
                            onVerticalNavigation: (isUp) => _handleVerticalNavigation(0, isUp),
                            onNavigateUp: _focusTopBoundary,
                            onNavigateToSidebar: _navigateToSidebar,
                          ),
                  ),

                // Recommendation Hubs (Trending, Top in Genre, etc.)
                for (int i = 0; i < _hubs.length; i++)
                  SliverToBoxAdapter(
                    child: HubSection(
                      key: i < _orderedHubKeys.length ? _orderedHubKeys[i] : null,
                      hub: _hubs[i],
                      focusMemory: _hubFocusMemory,
                      icon: hubIconFor(_hubs[i]),
                      showServerName: showServerNameOnHubs || hubsSpanMultipleServers,
                      onRefresh: _discover.updateItem,
                      // Hub index omits Continue Watching when Desktop renders it as a card grid.
                      onVerticalNavigation: (isUp) =>
                          _handleVerticalNavigation((_onDeck.isNotEmpty && !isDesktopNonTv) ? i + 1 : i, isUp),
                      onNavigateUp: (i == 0 && (_onDeck.isEmpty || isDesktopNonTv)) ? _focusTopBoundary : null,
                      onNavigateToSidebar: _navigateToSidebar,
                    ),
                  ),

                // Show loading skeleton for hubs while they're loading
                if (_areHubsLoading && _hubs.isEmpty)
                  for (int i = 0; i < 3; i++)
                    SliverToBoxAdapter(
                      child: Container(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: .start,
                          children: [
                            Container(
                              width: 200,
                              height: 24,
                              decoration: BoxDecoration(
                                color: theme.colorScheme.surfaceContainerHighest,
                                borderRadius: const BorderRadius.all(Radius.circular(4)),
                              ),
                            ),
                            const SizedBox(height: 16),
                            SizedBox(
                              height: 200,
                              child: ListView.builder(
                                scrollDirection: Axis.horizontal,
                                itemCount: 5,
                                itemBuilder: (context, index) {
                                  return Container(
                                    margin: const EdgeInsets.only(right: 12),
                                    width: 140,
                                    decoration: BoxDecoration(
                                      color: Theme.of(context).colorScheme.surfaceContainerHighest,
                                      borderRadius: BorderRadius.circular(tokens(context).radiusSm),
                                    ),
                                  );
                                },
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                if (_onDeck.isEmpty && _hubs.isEmpty && !_areHubsLoading)
                  if (!PlatformDetector.isTV() && PlatformDetector.isDesktop(context))
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              t.discover.noContentAvailable,
                              textAlign: TextAlign.center,
                              style: theme.textTheme.titleMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                            ),
                            const SizedBox(height: 16),
                            FilledButton.icon(
                              onPressed: () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  settings: RouteSettings(name: t.storage.addMount),
                                  builder: (_) => const MountEditScreen.fromHome(),
                                ),
                              ),
                              style: FilledButton.styleFrom(minimumSize: const Size(200, 52)),
                              icon: const AppIcon(Symbols.add_rounded),
                              label: Text(t.storage.addMount),
                            ),
                          ],
                        ),
                      ),
                    )
                  else
                    SliverEmptyState(
                      message: t.discover.noContentAvailable,
                      subtitle: t.discover.addMediaToLibraries,
                      icon: Symbols.movie_rounded,
                    ),

                SliverToBoxAdapter(child: SizedBox(height: 24 + bottomPadding)),
              ],
            ],
          ),
          // Overlaid app bar — omitted when DesktopTopBar is mounted above the shell,
          // while kept for mobile and standalone DiscoverScreen widget tests.
          if (!hasDesktopTopBar)
            Positioned(top: 0, left: 0, right: 0, child: ExcludeFocusTraversal(child: _buildOverlaidAppBar())),
        ],
      ),
    );
  }

  // Cached so unrelated _buildTvContent rebuilds (loading flags, spotlight
  // geometry) hand Element.updateChild the identical widget instance and the
  // whole rail subtree is skipped. Rebuilt only when its actual inputs change.
  TvBrowseRail? _tvBrowseRailWidget;
  (List<MediaHub>, bool)? _tvBrowseRailWidgetKey;

  Widget _cachedTvBrowseRail(List<MediaHub> browseHubs, {required bool showServerName}) {
    final key = (browseHubs, showServerName);
    if (_tvBrowseRailWidget != null && key == _tvBrowseRailWidgetKey) return _tvBrowseRailWidget!;
    _tvBrowseRailWidgetKey = key;
    return _tvBrowseRailWidget = TvBrowseRail(
      key: _tvBrowseRailKey,
      hubs: browseHubs,
      initialHubId: 'continue_watching',
      focusMemory: _hubFocusMemory,
      showServerName: showServerName,
      iconForHub: (hub, _) => hubIconFor(hub),
      onFocusedItemChanged: _setSpotlightItem,
      onActivateItem: (hub, item) {
        if (hub.id != 'continue_watching') return false;
        _playHomeItem(item);
        return true;
      },
      onRefresh: _discover.updateItem,
      onRemoveFromContinueWatching: _discover.refreshContinueWatching,
      isContinueWatchingHub: (hub) => hub.isContinueWatchingHub,
      usesContinueWatchingAction: (hub) => hub.usesContinueWatchingAction,
      // Every other hub pages from its server in View All, as on phones; handing
      // it the preview items only showed that preview again.
      loadMoreItems: (hub) => hub.id == 'continue_watching' ? _discover.loadAllContinueWatching : null,
      onNavigateUp: _focusTopActions,
      onNavigateToSidebar: _navigateToSidebar,
      tallPosterScale: TvBrowseRailLayout.compactTallPosterScale,
      widePosterScale: TvBrowseRailLayout.compactEpisodeThumbnailScale,
    );
  }

  // Cached for the same reason: every provider notification (Continue
  // Watching refreshes on return from Detail or the player) rebuilds this
  // screen, and the toolbar was most of that rebuild. Its own content reads
  // only the theme and translations; the providers and clock inside it
  // rebuild themselves.
  Widget? _tvToolbarOverlayWidget;
  (ThemeData, Translations, bool)? _tvToolbarOverlayWidgetKey;

  Widget _cachedTvToolbarOverlay() {
    final key = (Theme.of(context), t, _isManualRefreshing);
    if (_tvToolbarOverlayWidget != null && key == _tvToolbarOverlayWidgetKey) return _tvToolbarOverlayWidget!;
    _tvToolbarOverlayWidgetKey = key;
    return _tvToolbarOverlayWidget = TvToolbarOverlay(child: _buildOverlaidAppBar());
  }

  Widget _buildTvContent(BuildContext context) {
    final svc = SettingsService.instance;
    final hideSpoilers = svc.read(SettingsService.hideSpoilers);
    final showServerNameOnHubs = svc.read(SettingsService.showServerNameOnHubs);
    final hubsSpanMultipleServers = _hubsSpanMultipleServers();
    final browseHubs = _tvBrowseHubs;

    return TvSpotlightScaffold(
      hubs: browseHubs,
      spotlightListenable: _spotlight,
      resolveSpotlight: () => _spotlight.resolve(browseHubs),
      resolveClient: _getMediaClientForItem,
      hideSpoilers: hideSpoilers,
      foreground: Stack(
        fit: StackFit.expand,
        clipBehavior: Clip.none,
        children: [
          if ((_isLoading || _areHubsLoading) && browseHubs.isEmpty) const Center(child: CircularProgressIndicator()),
          if (_errorMessage != null)
            ErrorStateWidget(
              message: _errorMessage!,
              icon: Symbols.error_outline_rounded,
              onRetry: _discover.load,
              actionAutofocus: true,
              actionUseBackgroundFocus: true,
            ),
          if (!_isLoading && _errorMessage == null && browseHubs.isEmpty && !_areHubsLoading)
            EmptyStateWidget(
              message: t.discover.noContentAvailable,
              subtitle: t.discover.addMediaToLibraries,
              icon: Symbols.movie_rounded,
            ),
          if (browseHubs.isNotEmpty)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: _cachedTvBrowseRail(browseHubs, showServerName: showServerNameOnHubs || hubsSpanMultipleServers),
            ),
          _cachedTvToolbarOverlay(),
        ],
      ),
    );
  }

  Widget _buildHeroSection() {
    final statusBarHeight = MediaQuery.paddingOf(context).top;
    final useSideNav = PlatformDetector.shouldUseSideNavigation(context);
    final isTv = PlatformDetector.isTV();
    final viewportHeight = MediaQuery.sizeOf(context).height;
    final isLandscape = MediaQuery.orientationOf(context) == Orientation.landscape;
    // Mobile keeps its fixed hero, except where that would swamp the screen.
    // A landscape phone is shorter than the hero itself: fill the viewport
    // and let the item compact. A short portrait viewport (iPhone Duo, compact
    // phones) caps it at about two thirds so the first hub row still shows.
    final heroHeight = isTv
        ? viewportHeight * 0.82
        : useSideNav
        ? (viewportHeight * 0.58).clamp(360.0, 520.0)
        : isLandscape
        ? math.min(500 + statusBarHeight, viewportHeight)
        : math.min(500 + statusBarHeight, viewportHeight * 0.65);
    return SliverToBoxAdapter(
      child: Focus(
        focusNode: _heroFocusNode,
        onKeyEvent: _handleHeroKeyEvent,
        child: SizedBox(
          height: heroHeight,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(child: _buildHeroBackdrop(heroHeight)),
              PageView.builder(
                controller: _heroController,
                itemCount: _onDeck.length,
                onPageChanged: (index) {
                  if (index >= 0 && index < _onDeck.length) {
                    _heroIndex.value = index;
                    _resetAutoScrollTimer();
                  }
                },
                itemBuilder: (context, index) {
                  return _buildHeroItem(_onDeck[index], heroHeight);
                },
              ),
              // Page indicators with animated progress and pause/play button.
              // Hidden on TV only (issue #600: pointer-only control unreachable
              // via d-pad) — never gated on transient input mode, which back-key
              // events, BT keyboards, and gamepads can flip on phones/desktop.
              if (!isTv)
                Positioned(
                  bottom: 16,
                  left: -26,
                  right: 0,
                  // Centered on the same safe width as the hero item above it.
                  child: SafeArea(top: false, bottom: false, child: _buildHeroIndicatorBar(context)),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeroIndicatorBar(BuildContext context) {
    return Row(
      mainAxisAlignment: .center,
      children: [
        // Pause/Play button
        ClickableCursor(
          child: GestureDetector(
            onTap: () {
              if (_isAutoScrollPaused) {
                _resumeAutoScroll();
              } else {
                _pauseAutoScroll();
              }
            },
            child: AppIcon(
              _isAutoScrollPaused ? Symbols.play_arrow_rounded : Symbols.pause_rounded,
              fill: 1,
              color: Theme.of(context).colorScheme.onSurface,
              size: 18,
              semanticLabel: _isAutoScrollPaused ? t.accessibility.autoScrollPlay : t.accessibility.autoScrollPause,
            ),
          ),
        ),
        const SizedBox(width: 8),
        ValueListenableBuilder<int>(
          valueListenable: _heroIndex,
          builder: (context, heroIndex, _) {
            final range = _getVisibleDotRange();
            return Row(
              mainAxisSize: MainAxisSize.min,
              children: List.generate(range.end - range.start + 1, (i) {
                final index = range.start + i;
                final isActive = heroIndex == index;
                final dotSize = _getDotSize(index, range.start, range.end);

                return isActive
                    ? ValueListenableBuilder<double>(
                        valueListenable: _indicatorProgress,
                        builder: (context, progress, child) {
                          final maxWidth = dotSize * 3;
                          final fillWidth = dotSize + ((maxWidth - dotSize) * progress);
                          final onSurface = Theme.of(context).colorScheme.onSurface;
                          return Container(
                            margin: const EdgeInsets.symmetric(horizontal: 4),
                            width: maxWidth,
                            height: dotSize,
                            decoration: BoxDecoration(
                              color: onSurface.withValues(alpha: 0.4),
                              borderRadius: BorderRadius.circular(dotSize / 2),
                            ),
                            child: Align(
                              alignment: .centerLeft,
                              child: Container(
                                width: fillWidth,
                                height: dotSize,
                                decoration: BoxDecoration(
                                  color: onSurface,
                                  borderRadius: BorderRadius.circular(dotSize / 2),
                                ),
                              ),
                            ),
                          );
                        },
                      )
                    : AnimatedContainer(
                        duration: tokens(context).slow,
                        curve: Curves.easeInOut,
                        margin: const EdgeInsets.symmetric(horizontal: 4),
                        width: dotSize,
                        height: dotSize,
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.4),
                          borderRadius: BorderRadius.circular(dotSize / 2),
                        ),
                      );
              }),
            );
          },
        ),
      ],
    );
  }

  Widget _buildDesktopHeroSection(BuildContext context) {
    final theme = Theme.of(context);
    final tTokens = maybeTokens(context);
    final viewportHeight = MediaQuery.sizeOf(context).height;
    final heroHeight = (viewportHeight * 0.40).clamp(290.0, 356.0);
    return SliverToBoxAdapter(
      child: Focus(
        focusNode: _heroFocusNode,
        onKeyEvent: _handleHeroKeyEvent,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 6),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: tTokens?.outline ?? theme.colorScheme.outlineVariant),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: SizedBox(
                height: heroHeight,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned.fill(child: _buildHeroBackdrop(heroHeight)),
                    Positioned.fill(
                      child: IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.centerLeft,
                              end: Alignment.centerRight,
                              stops: const [0.0, 0.54, 1.0],
                              colors: [
                                theme.scaffoldBackgroundColor.withValues(alpha: 0.92),
                                theme.scaffoldBackgroundColor.withValues(alpha: 0.45),
                                Colors.transparent,
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    PageView.builder(
                      controller: _heroController,
                      itemCount: _onDeck.length,
                      onPageChanged: (index) {
                        if (index >= 0 && index < _onDeck.length) {
                          _heroIndex.value = index;
                          _resetAutoScrollTimer();
                        }
                      },
                      itemBuilder: (context, index) => Builder(
                        builder: (itemContext) => _buildDesktopHeroItem(itemContext, _onDeck[index], heroHeight),
                      ),
                    ),
                    Positioned(bottom: 16, right: 24, child: _buildHeroIndicatorBar(context)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDesktopHeroItem(BuildContext context, MediaItem rawItem, double heroHeight) {
    final heroItem = context.withFreshWatchState(rawItem);
    final heroClient = _getMediaClientForItem(heroItem);
    final showName = heroItem.grandparentTitle ?? heroItem.displayTitle;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final tTokens = maybeTokens(context);
    final contentTypeLabel = heroItem.isMovie ? t.discover.movie : t.discover.tvShow;
    final hideSpoilers = SettingsService.instance.read(SettingsService.hideSpoilers);
    final shouldHideSpoiler = hideSpoilers && heroItem.shouldHideSpoiler;
    final qualityLabels = buildMediaQualityLabels(heroItem);
    final pillBg = tTokens?.glass ?? colorScheme.surface.withValues(alpha: 0.72);
    final pillBorder = tTokens?.outline ?? colorScheme.outlineVariant;

    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 24, 32, 24),
      child: Align(
        alignment: Alignment.bottomLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              LayoutBuilder(
                builder: (context, constraints) => ClearLogoImage(
                  client: heroClient,
                  logoPath: heroItem.clearLogoPath,
                  width: math.min(340.0, constraints.maxWidth),
                  height: 70,
                  fallbackWidth: ClearLogoImage.fallbackWidthFor(logoWidth: 340.0, available: constraints.maxWidth),
                  alignment: Alignment.bottomLeft,
                  logoToneTarget: logoToneTargetFor(
                    surface: theme.scaffoldBackgroundColor,
                    foreground: colorScheme.onSurface,
                    adaptDarkOnDark: true,
                  ),
                  fallbackBuilder: (context) => FittingTitleText(
                    showName,
                    style: theme.textTheme.headlineMedium?.copyWith(
                      color: colorScheme.onSurface,
                      fontWeight: FontWeight.w800,
                      fontSize: 30,
                      letterSpacing: -0.5,
                    ),
                    textAlign: TextAlign.left,
                    alignment: Alignment.centerLeft,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  V3StatusPill(label: contentTypeLabel, color: tTokens?.accent ?? colorScheme.primary, showDot: false),
                  if (heroItem.rating != null)
                    V3StatusPill(
                      label: '★ ${formatRating(heroItem.rating!)}',
                      color: colorScheme.onSurface,
                      backgroundColor: pillBg,
                      borderColor: pillBorder,
                      showDot: false,
                    ),
                  if (heroItem.year != null)
                    V3StatusPill(
                      label: heroItem.year.toString(),
                      color: colorScheme.onSurface,
                      backgroundColor: pillBg,
                      borderColor: pillBorder,
                      showDot: false,
                    ),
                  for (final label in qualityLabels.take(3))
                    V3StatusPill(
                      label: label,
                      color: colorScheme.onSurface,
                      backgroundColor: pillBg,
                      borderColor: pillBorder,
                      showDot: false,
                    ),
                  if (heroItem.serverName?.trim().isNotEmpty == true &&
                      heroItem.serverName!.trim() != '媒体库' &&
                      heroItem.serverName!.trim() != '本地媒体库')
                    V3StatusPill(
                      label: heroItem.serverName!.trim(),
                      color: colorScheme.onSurfaceVariant,
                      backgroundColor: pillBg,
                      borderColor: pillBorder,
                      showDot: false,
                    ),
                ],
              ),
              if (heroItem.summary != null && !shouldHideSpoiler) ...[
                const SizedBox(height: 10),
                Text(
                  heroItem.isEpisode && heroItem.parentIndex != null && heroItem.index != null
                      ? 'S${heroItem.parentIndex}E${heroItem.index} · ${heroItem.summary!}'
                      : heroItem.summary!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: colorScheme.onSurface.withValues(alpha: 0.78), fontSize: 13.5, height: 1.45),
                ),
              ] else if (shouldHideSpoiler &&
                  heroItem.isEpisode &&
                  heroItem.parentIndex != null &&
                  heroItem.index != null) ...[
                const SizedBox(height: 10),
                Text(
                  'S${heroItem.parentIndex}E${heroItem.index}: ${heroItem.title}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: colorScheme.onSurface.withValues(alpha: 0.78), fontSize: 13.5, height: 1.45),
                ),
              ],
              const SizedBox(height: 16),
              Wrap(
                spacing: 12,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _buildSmartPlayButton(heroItem),
                  OutlinedButton.icon(
                    onPressed: () =>
                        unawaited(navigateToMediaItemDetails(context, heroItem, onRefresh: _discover.updateItem)),
                    icon: const AppIcon(Symbols.info_rounded, size: 18),
                    label: const Text('查看详情'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: colorScheme.onSurface,
                      backgroundColor: pillBg,
                      side: BorderSide(color: pillBorder),
                      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDesktopUnmatchedBannerSliver(BuildContext context) {
    final future = _pendingCountsFuture;
    if (future == null) return const SliverToBoxAdapter(child: SizedBox.shrink());
    return SliverToBoxAdapter(
      child: FutureBuilder<({int queued, int unmatched})>(
        future: future,
        builder: (context, snapshot) {
          final unmatched = snapshot.data?.unmatched ?? 0;
          if (unmatched <= 0) return const SizedBox.shrink();
          final th = maybeTokens(context);
          final scheme = Theme.of(context).colorScheme;
          final warnColor = th?.warn ?? Colors.amber;

          void openUnmatched() {
            Navigator.of(context).push(
              MaterialPageRoute<void>(
                settings: const RouteSettings(name: '未自动匹配文件'),
                builder: (_) => LibraryPreviewScreen(initialTab: LibraryPreviewScreen.unmatchedTab),
              ),
            );
          }

          return Padding(
            padding: const EdgeInsets.fromLTRB(24, 10, 24, 4),
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              onEnter: (_) => setState(() => _unmatchedBannerHovered = true),
              onExit: (_) => setState(() => _unmatchedBannerHovered = false),
              child: Material(
                color: warnColor.withValues(alpha: _unmatchedBannerHovered ? 0.14 : 0.10),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(color: warnColor.withValues(alpha: _unmatchedBannerHovered ? 0.58 : 0.35)),
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: openUnmatched,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    child: Row(
                      children: [
                        AppIcon(Symbols.warning_amber_rounded, size: 18, color: warnColor),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '有 $unmatched 个视频文件未自动刮削匹配',
                                style: Theme.of(
                                  context,
                                ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700, color: scheme.onSurface),
                              ),
                              const SizedBox(height: 1),
                              Text(
                                '网盘 / NAS 新增文件等待人工确认片名与海报',
                                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                  fontSize: 11.5,
                                  color: th?.textMuted ?? scheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          decoration: BoxDecoration(color: warnColor, borderRadius: BorderRadius.circular(999)),
                          child: const Text(
                            '立即人工纠偏',
                            style: TextStyle(color: Color(0xFF140C09), fontSize: 11.5, fontWeight: FontWeight.w700),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Tooltip(
                          message: '暂不提示',
                          child: IconButton(
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints.tightFor(width: 26, height: 26),
                            icon: AppIcon(
                              Symbols.close_rounded,
                              size: 15,
                              color: th?.textMuted ?? scheme.onSurfaceVariant,
                            ),
                            onPressed: () => setState(() => _unmatchedBannerDismissed = true),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildDesktopContinueWatchingSection(BuildContext context, MediaHub continueWatchingHub) {
    final th = maybeTokens(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final items = _onDeck.take(4).toList(growable: false);
    final showServerNameOnHubs = SettingsService.instance.read(SettingsService.showServerNameOnHubs);
    final showSource = showServerNameOnHubs || _hubsSpanMultipleServers();

    void openAll() {
      Navigator.push(
        context,
        MaterialPageRoute(
          settings: RouteSettings(name: continueWatchingHub.title),
          builder: (_) => HubDetailScreen(
            hub: continueWatchingHub,
            loadItems: _discover.loadAllContinueWatching,
            isInContinueWatching: true,
            usesContinueWatchingAction: true,
            onRemoveFromContinueWatching: _discover.refreshContinueWatching,
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  color: th?.accentSoft ?? scheme.primary.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(5),
                  child: AppIcon(
                    hubIconFor(continueWatchingHub),
                    fill: 1,
                    size: 18,
                    color: th?.accent ?? scheme.primary,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                continueWatchingHub.title,
                style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.2),
              ),
              const SizedBox(width: 8),
              V3StatusPill(
                label: '${_onDeck.length} 项',
                color: th?.textMuted ?? scheme.onSurfaceVariant,
                backgroundColor: th?.surfaceElevated ?? scheme.surfaceContainerHigh,
                borderColor: th?.outline ?? scheme.outlineVariant,
                showDot: false,
              ),
              const Spacer(),
              InkWell(
                onTap: openAll,
                borderRadius: BorderRadius.circular(999),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: th?.surfaceElevated ?? scheme.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: th?.outline ?? scheme.outlineVariant),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        t.common.viewAll,
                        style: theme.textTheme.labelMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: th?.textMuted ?? scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(width: 2),
                      AppIcon(
                        Symbols.chevron_right_rounded,
                        fill: 1,
                        size: 16,
                        color: th?.textMuted ?? scheme.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final cols = constraints.maxWidth >= 760 ? 4 : (constraints.maxWidth >= 520 ? 3 : 2);
              const gap = 14.0;
              final cardWidth = (constraints.maxWidth - gap * (cols - 1)) / cols;
              final cardHeight = cardWidth / (16 / 9.4);
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  for (final item in items)
                    SizedBox(
                      width: cardWidth,
                      height: cardHeight,
                      child: _DesktopContinueWatchingCard(
                        item: item,
                        client: _getMediaClientForItem(item),
                        showSource: showSource,
                        width: cardWidth,
                        height: cardHeight,
                        onPlay: () => _playHomeItem(item),
                        onOpenDetails: () =>
                            unawaited(navigateToMediaItemDetails(context, item, onRefresh: _discover.updateItem)),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  /// Artwork and scrim behind the hero pages. One shared layer instead of
  /// per-page artwork, so a swipe crossfades between backdrops rather than
  /// sliding two images past each other with a hard seam (#2660).
  Widget _buildHeroBackdrop(double heroHeight) {
    final isTv = PlatformDetector.isTV();
    return IgnorePointer(
      child: Stack(
        fit: StackFit.expand,
        clipBehavior: Clip.none,
        children: [
          // Vertical-scroll parallax plus a fade/zoom when the hero first shows.
          ClipRect(
            child: AnimatedBuilder(
              animation: _scrollController,
              builder: (context, child) {
                final scrollOffset = _scrollController.hasClients ? _scrollController.offset : 0.0;
                return Transform.translate(offset: Offset(0, scrollOffset * 0.3), child: child);
              },
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0.0, end: 1.0),
                duration: const Duration(milliseconds: 800),
                curve: Curves.easeOut,
                builder: (context, value, child) {
                  return Transform.scale(
                    scale: 1.0 + (0.1 * (1 - value)),
                    child: Opacity(opacity: value, child: child),
                  );
                },
                child: ValueListenableBuilder<int>(
                  valueListenable: _heroIndex,
                  builder: (context, heroIndex, _) => HeroCarouselBackdrop(
                    controller: _heroController,
                    currentIndex: heroIndex,
                    itemCount: _onDeck.length,
                    backdropBuilder: (context, index, active, artSize) =>
                        _buildHeroArtwork(_onDeck[index], heroHeight, artSize: artSize, active: active),
                  ),
                ),
              ),
            ),
          ),
          // Gradient Overlay - blends into scaffold background. Rasterised:
          // Impeller's GLES gradient shader over the artwork pushed raster
          // frames past 30ms while scrolling a full-size Linux window; the
          // strip texture keeps the hero at flat-quad cost (~2ms).
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            bottom: -4, // Extend past stack bounds to ensure coverage
            child: Builder(
              builder: (context) {
                final bgColor = Theme.of(context).scaffoldBackgroundColor;
                return RasterizedGradient(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    // Reach full bg before the bottom edge so the hero
                    // blends seamlessly into the content below and the
                    // page dots sit on a solid band.
                    colors: [bgColor.withValues(alpha: 0), bgColor.withValues(alpha: 0.9), bgColor, bgColor],
                    stops: isTv ? const [0.25, 0.78, 0.94, 1.0] : const [0.5, 0.85, 0.94, 1.0],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeroArtwork(MediaItem heroItem, double heroHeight, {required Size artSize, required bool active}) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final heroAspectRatio = screenWidth / heroHeight;
    final heroArtPaths = heroItem.heroArtCandidates(containerAspectRatio: heroAspectRatio);
    final fallbackColor = Theme.of(context).colorScheme.surfaceContainerHighest;
    if (heroArtPaths.isEmpty) return ColoredBox(color: fallbackColor);
    // heroClient resolves to the actual server's client (Plex or Jellyfin) so
    // each backend's transcoder builds sized URLs. Size the request to the
    // drift box, which is wider than the hero, so the art stays sharp.
    return blurArtwork(
      CyclingMediaBackdrop(
        mediaKey: heroItem.globalKey,
        imagePaths: heroItem.heroRotationPaths(containerAspectRatio: heroAspectRatio),
        fallbackImagePaths: heroArtPaths,
        client: _getMediaClientForItem(heroItem),
        active: active && _isTabVisible,
        width: artSize.width,
        height: artSize.height,
        fallbackColor: fallbackColor,
      ),
    );
  }

  Widget _buildHeroItem(MediaItem heroItem, double heroHeight) {
    final heroClient = _getMediaClientForItem(heroItem);
    final isEpisode = heroItem.isEpisode;
    final showName = heroItem.grandparentTitle ?? heroItem.displayTitle;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final isLargeScreen = ScreenBreakpoints.isWideTabletOrLarger(screenWidth);
    final isTv = PlatformDetector.isTV();
    final alignLeft = isTv || isLargeScreen;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    // A landscape phone hands the hero its whole ~400dp viewport, and a short
    // portrait one its capped height; the usual logo and bottom offset would
    // push the content up into the top bar.
    final compact = !isTv && heroHeight < 450;
    final heroLogoWidth = isTv ? TvLayoutConstants.heroLogoWidth : 400.0;
    final heroLogoHeight = isTv
        ? TvLayoutConstants.heroLogoHeight
        : compact
        ? 80.0
        : 120.0;
    final heroTitleStyle = theme.textTheme.displaySmall?.copyWith(
      color: colorScheme.onSurface,
      fontWeight: .bold,
      fontSize: isTv ? 52 : null,
      shadows: [Shadow(color: colorScheme.surface.withValues(alpha: 0.8), blurRadius: 8)],
    );

    final contentTypeLabel = heroItem.isMovie ? t.discover.movie : t.discover.tvShow;

    final hideSpoilers = SettingsService.instance.read(SettingsService.hideSpoilers);
    final shouldHideSpoiler = hideSpoilers && heroItem.shouldHideSpoiler;

    return Stack(
      fit: StackFit.expand,
      clipBehavior: Clip.none,
      children: [
        // Content with responsive alignment. Compact trims the offset
        // but still clears the page indicator row (bottom 16, ~18 tall)
        // that sits over every handheld hero.
        Positioned(
          bottom: isTv
              ? 88
              : compact
              ? 44
              : isLargeScreen
              ? 80
              : 50,
          left: 0,
          right: isTv
              ? screenWidth * 0.36
              : isLargeScreen
              ? 200
              : 0,
          // Horizontal-only SafeArea: the PageView artwork behind stays
          // full-bleed; the foreground text/buttons clear the landscape
          // notch. Vertical placement is handled by `bottom` above.
          child: SafeArea(
            top: false,
            bottom: false,
            child: Padding(
              padding: .symmetric(
                horizontal: isTv
                    ? TvLayoutConstants.horizontalInset
                    : isLargeScreen
                    ? 40
                    : 24,
              ),
              child: Align(
                alignment: alignLeft ? Alignment.centerLeft : Alignment.center,
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: isTv ? TvLayoutConstants.heroContentMaxWidth : double.infinity),
                  child: Column(
                    crossAxisAlignment: alignLeft ? CrossAxisAlignment.start : CrossAxisAlignment.center,
                    mainAxisSize: .min,
                    children: [
                      // Show logo, falling back to the name/title. The
                      // logo keeps its slot; the title gets a wider one.
                      LayoutBuilder(
                        builder: (context, constraints) => ClearLogoImage(
                          client: heroClient,
                          logoPath: heroItem.clearLogoPath,
                          width: math.min(heroLogoWidth, constraints.maxWidth),
                          height: heroLogoHeight,
                          fallbackWidth: ClearLogoImage.fallbackWidthFor(
                            logoWidth: heroLogoWidth,
                            available: constraints.maxWidth,
                          ),
                          alignment: alignLeft ? Alignment.bottomLeft : Alignment.bottomCenter,
                          // The hero scrim washes artwork toward the scaffold
                          // background; light themes recolor light-toned logos.
                          logoToneTarget: logoToneTargetFor(
                            surface: theme.scaffoldBackgroundColor,
                            foreground: colorScheme.onSurface,
                            adaptDarkOnDark: true,
                          ),
                          fallbackBuilder: (context) => FittingTitleText(
                            showName,
                            style: heroTitleStyle,
                            textAlign: alignLeft ? TextAlign.left : TextAlign.center,
                            alignment: alignLeft ? Alignment.centerLeft : Alignment.center,
                          ),
                        ),
                      ),

                      // Metadata as dot-separated text with content type
                      if (heroItem.year != null || heroItem.contentRating != null || heroItem.rating != null) ...[
                        const SizedBox(height: 16),
                        Text(
                          [
                            contentTypeLabel,
                            if (heroItem.rating != null) '★ ${formatRating(heroItem.rating!)}',
                            if (heroItem.contentRating != null) formatContentRating(heroItem.contentRating!),
                            if (heroItem.year != null) heroItem.year.toString(),
                          ].join(' • '),
                          style: TextStyle(color: colorScheme.onSurface, fontSize: isTv ? 18 : 14, fontWeight: .w600),
                          textAlign: alignLeft ? TextAlign.left : TextAlign.center,
                        ),
                      ],

                      if (!alignLeft) ...[const SizedBox(height: 20), _buildSmartPlayButton(heroItem)],

                      if (heroItem.summary != null && !shouldHideSpoiler) ...[
                        const SizedBox(height: 12),
                        RichText(
                          maxLines: isTv ? 3 : 2,
                          overflow: .ellipsis,
                          textAlign: alignLeft ? TextAlign.left : TextAlign.center,
                          text: TextSpan(
                            style: TextStyle(
                              color: colorScheme.onSurface.withValues(alpha: 0.7),
                              fontSize: isTv ? 18 : 14,
                              height: isTv ? 1.45 : 1.4,
                            ),
                            children: [
                              if (isEpisode && heroItem.parentIndex != null && heroItem.index != null)
                                TextSpan(
                                  text: 'S${heroItem.parentIndex}, E${heroItem.index}: ',
                                  style: TextStyle(fontWeight: .bold, color: colorScheme.onSurface),
                                ),
                              TextSpan(
                                text: heroItem.summary?.isNotEmpty == true
                                    ? heroItem.summary!
                                    : t.messages.noDescriptionAvailable,
                              ),
                            ],
                          ),
                        ),
                      ] else if (shouldHideSpoiler &&
                          isEpisode &&
                          heroItem.parentIndex != null &&
                          heroItem.index != null) ...[
                        const SizedBox(height: 12),
                        Text(
                          'S${heroItem.parentIndex}, E${heroItem.index}: ${heroItem.title}',
                          maxLines: 2,
                          overflow: .ellipsis,
                          textAlign: alignLeft ? TextAlign.left : TextAlign.center,
                          style: TextStyle(
                            color: colorScheme.onSurface.withValues(alpha: 0.7),
                            fontSize: isTv ? 18 : 14,
                            height: isTv ? 1.45 : 1.4,
                          ),
                        ),
                      ],

                      if (alignLeft) ...[SizedBox(height: isTv ? 28 : 20), _buildSmartPlayButton(heroItem)],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  void _playHomeItem(MediaItem item) {
    unawaited(navigateToVideoPlayer(context, metadata: item));
  }

  Widget _buildSmartPlayButton(MediaItem rawHeroItem) {
    return Builder(
      builder: (context) {
        // The on-deck snapshot refetches shortly after a watch event; the store
        // patch bridges the gap so "minutes left" never lags.
        final heroItem = context.withFreshWatchState(rawHeroItem);
        final hasProgress = heroItem.hasActiveProgress;
        final isTv = PlatformDetector.isTV();

        final minutesLeft = hasProgress ? ((heroItem.durationMs! - heroItem.viewOffsetMs!) / 60_000).round() : 0;

        final progress = hasProgress ? heroItem.viewOffsetMs! / heroItem.durationMs! : 0.0;

        return ListenableBuilder(
          listenable: _heroFocusNode,
          builder: (context, _) {
            final showFocus = isTv && _heroFocusNode.hasFocus && InputModeTracker.isKeyboardMode(context);
            final colorScheme = Theme.of(context).colorScheme;
            final backgroundColor = !isTv || showFocus ? colorScheme.primary : Colors.white;
            final foregroundColor = !isTv || showFocus ? colorScheme.onPrimary : Colors.black;
            return InkWell(
              onTap: () => _playHomeItem(heroItem),
              borderRadius: BorderRadius.all(Radius.circular(isTv ? 32 : 24)),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                curve: Curves.easeOutCubic,
                padding: .symmetric(horizontal: isTv ? 34 : 24, vertical: isTv ? 16 : 12),
                decoration: BoxDecoration(
                  color: backgroundColor,
                  borderRadius: BorderRadius.all(Radius.circular(isTv ? 32 : 24)),
                  boxShadow: showFocus || !isTv
                      ? [
                          BoxShadow(
                            color: colorScheme.primary.withValues(alpha: showFocus ? 0.42 : 0.28),
                            blurRadius: showFocus ? 28 : 18,
                            spreadRadius: showFocus ? 4 : 0,
                          ),
                        ]
                      : null,
                ),
                child: Row(
                  mainAxisSize: .min,
                  children: [
                    AppIcon(Symbols.play_arrow_rounded, fill: 1, size: isTv ? 28 : 20, color: foregroundColor),
                    SizedBox(width: isTv ? 12 : 8),
                    if (hasProgress) ...[
                      // Progress bar
                      Container(
                        width: isTv ? 56 : 40,
                        height: isTv ? 8 : 6,
                        decoration: BoxDecoration(
                          color: foregroundColor.withValues(alpha: 0.25),
                          borderRadius: BorderRadius.all(Radius.circular(isTv ? 4 : 3)),
                        ),
                        child: FractionallySizedBox(
                          alignment: .centerLeft,
                          widthFactor: progress,
                          child: Container(
                            decoration: BoxDecoration(
                              color: foregroundColor,
                              borderRadius: BorderRadius.all(Radius.circular(isTv ? 3 : 2)),
                            ),
                          ),
                        ),
                      ),
                      SizedBox(width: isTv ? 12 : 8),
                      Text(
                        t.discover.minutesLeft(minutes: minutesLeft),
                        style: TextStyle(
                          color: foregroundColor,
                          fontSize: isTv ? 18 : 14,
                          fontWeight: isTv ? FontWeight.w700 : FontWeight.w600,
                        ),
                      ),
                    ] else
                      Text(
                        t.common.play,
                        style: TextStyle(
                          color: foregroundColor,
                          fontSize: isTv ? 18 : 14,
                          fontWeight: isTv ? FontWeight.w700 : FontWeight.w600,
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _DesktopContinueWatchingCard extends StatefulWidget {
  const _DesktopContinueWatchingCard({
    required this.item,
    required this.client,
    required this.showSource,
    required this.width,
    required this.height,
    required this.onPlay,
    required this.onOpenDetails,
  });

  final MediaItem item;
  final MediaServerClient? client;
  final bool showSource;
  final double width;
  final double height;
  final VoidCallback onPlay;
  final VoidCallback onOpenDetails;

  @override
  State<_DesktopContinueWatchingCard> createState() => _DesktopContinueWatchingCardState();
}

class _DesktopContinueWatchingCardState extends State<_DesktopContinueWatchingCard> {
  bool _hovered = false;
  bool _focused = false;
  bool _infoHovered = false;

  @override
  Widget build(BuildContext context) {
    final item = context.withFreshWatchState(widget.item);
    final th = maybeTokens(context);
    final scheme = Theme.of(context).colorScheme;
    final accent = th?.accent ?? scheme.primary;
    final hasProgress = item.hasActiveProgress && (item.durationMs ?? 0) > 0;
    final progress = hasProgress ? (item.viewOffsetMs! / item.durationMs!).clamp(0.0, 1.0) : 0.0;
    final minutesLeft = hasProgress ? ((item.durationMs! - item.viewOffsetMs!) / 60_000).round().clamp(1, 9999) : 0;

    final imagePath =
        item.heroArtCandidates(containerAspectRatio: 16 / 9.4).firstOrNull ?? item.thumbPath ?? item.artPath;
    final title = item.grandparentTitle ?? item.displayTitle;
    final specLabel = item.isEpisode && item.parentIndex != null && item.index != null
        ? 'S${item.parentIndex}E${item.index}'
        : buildMediaQualityLabels(item).firstOrNull ?? item.year?.toString();
    final epTitle = item.title;
    final subLabel = hasProgress
        ? t.discover.minutesLeft(minutes: minutesLeft)
        : (item.isEpisode && epTitle != null && epTitle.isNotEmpty
              ? epTitle
              : (item.year?.toString() ?? t.common.play));
    final highlighted = _hovered || _focused;

    return Focus(
      onFocusChange: (f) {
        if (_focused != f && mounted) setState(() => _focused = f);
      },
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent &&
            (event.logicalKey == LogicalKeyboardKey.enter ||
                event.logicalKey == LogicalKeyboardKey.numpadEnter ||
                event.logicalKey == LogicalKeyboardKey.space)) {
          widget.onPlay();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) {
          if (!_hovered && mounted) setState(() => _hovered = true);
        },
        onExit: (_) {
          if (_hovered && mounted) setState(() => _hovered = false);
        },
        child: GestureDetector(
          onTap: widget.onPlay,
          onSecondaryTap: widget.onOpenDetails,
          onLongPress: widget.onOpenDetails,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                width: _focused ? 2 : 1,
                color: highlighted
                    ? (th?.accentBorder ?? accent.withValues(alpha: 0.72))
                    : (th?.outline ?? scheme.outlineVariant),
              ),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(11),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  AnimatedScale(
                    scale: highlighted ? 1.04 : 1.0,
                    duration: const Duration(milliseconds: 180),
                    curve: Curves.easeOutCubic,
                    child: OptimizedMediaImage(
                      client: widget.client,
                      imagePath: imagePath,
                      width: widget.width,
                      height: widget.height,
                      fit: BoxFit.cover,
                      imageType: ImageType.art,
                      fallbackIcon: Symbols.movie_rounded,
                    ),
                  ),
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: [0.0, 0.45, 1.0],
                        colors: [Color(0x44000000), Colors.transparent, Color(0xCC0A0A0D)],
                      ),
                    ),
                  ),
                  if (specLabel != null)
                    Positioned(
                      top: 8,
                      left: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                        decoration: BoxDecoration(
                          color: th?.badgeBg ?? const Color(0xBD0C0E12),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
                        ),
                        child: Text(
                          specLabel,
                          style: const TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                  if (widget.showSource &&
                      item.serverName?.trim().isNotEmpty == true &&
                      item.serverName!.trim() != '媒体库' &&
                      item.serverName!.trim() != '本地媒体库')
                    Positioned(
                      top: 8,
                      right: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                        decoration: BoxDecoration(
                          color: th?.badgeBg ?? const Color(0xBD0C0E12),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
                        ),
                        child: Text(
                          item.serverName!.trim(),
                          style: const TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                  Positioned(
                    left: 10,
                    right: 78,
                    bottom: 10,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          subLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: Colors.white.withValues(alpha: 0.72), fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                  Positioned(
                    right: 10,
                    bottom: 10,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AnimatedOpacity(
                          opacity: highlighted ? 1.0 : 0.0,
                          duration: const Duration(milliseconds: 150),
                          child: IgnorePointer(
                            ignoring: !highlighted,
                            child: Tooltip(
                              message: '查看详情与片源',
                              child: MouseRegion(
                                cursor: SystemMouseCursors.click,
                                onEnter: (_) => setState(() => _infoHovered = true),
                                onExit: (_) => setState(() => _infoHovered = false),
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: widget.onOpenDetails,
                                  child: Container(
                                    width: 28,
                                    height: 28,
                                    margin: const EdgeInsets.only(right: 6),
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: _infoHovered ? const Color(0xDF0C0E12) : const Color(0xAD0C0E12),
                                      border: Border.all(
                                        color: _infoHovered ? accent : Colors.white.withValues(alpha: 0.24),
                                      ),
                                    ),
                                    child: const Icon(Symbols.info_rounded, size: 15, color: Colors.white),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: highlighted ? accent : Colors.white.withValues(alpha: 0.92),
                          ),
                          child: Icon(
                            Symbols.play_arrow_rounded,
                            size: 18,
                            fill: 1,
                            color: highlighted ? scheme.onPrimary : Colors.black,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (hasProgress)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: SizedBox(
                        height: 3,
                        child: Stack(
                          children: [
                            ColoredBox(color: Colors.white.withValues(alpha: 0.2)),
                            FractionallySizedBox(
                              alignment: Alignment.centerLeft,
                              widthFactor: progress,
                              child: ColoredBox(color: accent),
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
      ),
    );
  }
}
