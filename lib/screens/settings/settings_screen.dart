import '../auth/account_qr_screen.dart';
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../widgets/account_avatar.dart';
import 'package:flutter/services.dart';
import 'package:ttplay/widgets/app_icon.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../focus/focus_memory_tracker.dart';
import '../../focus/focusable_wrapper.dart';
import '../../focus/input_mode_tracker.dart';
import '../../focus/key_event_utils.dart';
import '../../theme/mono_tokens.dart';
import '../../theme/v3_surfaces.dart';
import '../../i18n/strings.g.dart';
import '../main_screen.dart';
import '../../mixins/mounted_set_state_mixin.dart';
import '../../mixins/refreshable.dart';
import '../../providers/account_preferences_controller.dart';
import '../../providers/hidden_libraries_provider.dart';
import '../../providers/download_provider.dart';
import '../../providers/libraries_provider.dart';
import '../../services/donation_service.dart';
import '../../services/download_storage_service.dart';
import '../../services/file_picker_service.dart';
import '../../services/saf_storage_service.dart';
import '../../services/settings_export_service.dart';
import '../../providers/theme_provider.dart';
import '../../providers/seerr_account_provider.dart';
import '../../providers/update_provider.dart';
import '../../services/account_preferences_accounts.dart';
import '../../services/keyboard_shortcuts_service.dart';
import '../../services/background_work_diagnostics_service.dart';
import '../../services/settings_service.dart' as settings;
import '../../services/settings_mutation_service.dart';
import '../../services/device_performance.dart';
import '../../services/dlna/dlna_receiver_service.dart';
import '../../services/supporter/supporter_mode.dart';
import '../../widgets/background_download_warning_banner.dart';
import '../../services/update_service.dart';
import '../../utils/dialogs.dart';
import '../../utils/formatters.dart';
import '../../utils/snackbar_helper.dart';
import '../../utils/platform_detector.dart';
import '../../utils/update_dialog.dart';
import '../../widgets/desktop_app_bar.dart';
import '../../widgets/desktop_top_bar.dart';
import '../../widgets/dialog_action_button.dart';
import '../../widgets/focusable_list_tile.dart';
import '../../widgets/library_management_sheet.dart';
import '../../widgets/overlay_sheet.dart';
import '../../widgets/setting_tile.dart';
import '../../widgets/settings_builder.dart';
import '../../widgets/settings_section.dart';
import '../../widgets/system_bottom_inset.dart';
import 'about_screen.dart';
import 'account_preferences_screen.dart';
import 'appearance_settings_screen.dart';
import 'desktop_flat_settings_view.dart';
import 'general_settings_screen.dart';
import 'keyboard_shortcuts_screen.dart';
import '../storage/desktop_sources_hub_screen.dart';
import '../../connection/connection_registry.dart';
import '../../connection/connection.dart';
import '../../session/app_session_controller.dart';
import '../../session/app_session_models.dart';
import '../../ttplay/ttplay_session_binder.dart';
import '../auth/device_login_screen.dart';

import '../downloads/downloads_screen.dart';
import '../aggregator/aggregator_sources_screen.dart';
import '../iptv/iptv_sources_screen.dart';
import '../profile/profile_detail_screen.dart';

import '../storage/lan_devices_screen.dart';
import '../storage/mounts_screen.dart';
import '../storage/scraper_settings_screen.dart';
import '../ttplay_admin/ttplay_admin_guard.dart';
import 'logs_screen.dart';
import 'playback_settings_screen.dart';
import 'services_settings_screen.dart';
import 'settings_utils.dart';
import 'subtitle_styling_screen.dart';
import 'supporter_settings_tile.dart';
import 'tracker_service_info.dart';
import '../../widgets/loading_indicator_box.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    this.downloadDirectoryWritableChecker,
    this.settingsExporter,
    this.settingsImporter,
    this.backgroundWorkDiagnosticsService,
    this.dlnaSupportedOverride,
  });

  @visibleForTesting
  final Future<bool> Function(Directory directory)? downloadDirectoryWritableChecker;

  @visibleForTesting
  final Future<String?> Function()? settingsExporter;

  @visibleForTesting
  final Future<ImportResult?> Function()? settingsImporter;
  @visibleForTesting
  final BackgroundWorkDiagnosticsService? backgroundWorkDiagnosticsService;
  @visibleForTesting
  final bool? dlnaSupportedOverride;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> with FocusableTab, MountedSetStateMixin {
  BackgroundWorkDiagnosticsService get _backgroundWorkDiagnostics =>
      widget.backgroundWorkDiagnosticsService ?? BackgroundWorkDiagnosticsService.instance;
  late final FocusMemoryTracker _focusTracker;
  late final FocusMemoryTracker _navFocusTracker;
  final FocusScopeNode _detailFocusScope = FocusScopeNode(debugLabel: 'settings_detail_scope');
  late final List<FocusNode> _tvThemeFocusNodes = [
    FocusNode(debugLabel: 'tv_theme_oled'),
    FocusNode(debugLabel: 'tv_theme_dark'),
    FocusNode(debugLabel: 'tv_theme_light'),
  ];
  int _selectedCategory = 0;
  String _activeDualPaneCategoryKey = 'account';

  // Focus tracking keys
  static const _kDonate = 'donate';
  static const _kSupporter = 'supporter';
  static const _kGeneral = 'general';
  static const _kAppearance = 'appearance';
  static const _kPlayback = 'playback';
  static const _kManageLibraries = 'manage_libraries';
  static const _kServices = 'services';
  static const _kDownloadLocation = 'download_location';
  static const _kDownloadOnWifiOnly = 'download_on_wifi_only';
  static const _kAutoRemoveWatchedDownloads = 'auto_remove_watched_downloads';
  static const _kBackgroundDownloads = 'background_downloads';
  static const _kVideoPlayerControls = 'video_player_controls';
  static const _kVideoPlayerNavigation = 'video_player_navigation';
  static const _kCompanionRemoteServer = 'companion_remote_server';
  static const _kDlnaReceiver = 'dlna_receiver';
  static const _kCrashReporting = 'crash_reporting';
  static const _kDebugLogging = 'debug_logging';
  static const _kAutoHidePerformanceOverlay = 'auto_hide_performance_overlay';
  static const _kViewLogs = 'view_logs';
  static const _kStorageMounts = 'storage_mounts';
  static const _kMediaBrowserSources = 'media_browser_sources';
  static const _kIptvSources = 'iptv_sources';
  static const _kAggregatorSources = 'aggregator_sources';
  static const _kScraperSettings = 'scraper_settings';

  /// Whether any Plex/Jellyfin/Emby connection is stored. Their settings
  /// stay hidden for installs that only use the local library.
  bool _hasServerConnections = false;
  StreamSubscription<List<Connection>>? _connectionsSubscription;
  static const _kClearImageCache = 'clear_image_cache';
  static const _kResetSettings = 'reset_settings';
  static const _kCheckForUpdates = 'check_for_updates';
  static const _kAutoCheckUpdatesOnStartup = 'auto_check_updates_on_startup';
  static const _kAutoDownloadUpdates = 'auto_download_updates';
  static const _kAbout = 'about';
  static const _kExportSettings = 'export_settings';
  static const _kImportSettings = 'import_settings';
  static const _kAccountPreferences = 'account_preferences';

  KeyboardShortcutsService? _keyboardService;
  late final bool _keyboardShortcutsSupported = KeyboardShortcutsService.isPlatformSupported();

  // Update checking state
  bool _isCheckingForUpdate = false;
  Map<String, dynamic>? _updateInfo;

  @override
  void initState() {
    super.initState();
    _focusTracker = FocusMemoryTracker(debugLabelPrefix: 'settings');
    _navFocusTracker = FocusMemoryTracker(debugLabelPrefix: 'settings_nav');
    try {
      _connectionsSubscription = context.read<ConnectionRegistry>().watchConnections().listen(
        (connections) => setStateIfMounted(() => _hasServerConnections = connections.isNotEmpty),
        onError: (Object _) {},
      );
    } on ProviderNotFoundException {
      // Hosted without the registry (previews, tests): nothing to show.
    }
    if (_keyboardShortcutsSupported) {
      KeyboardShortcutsService.getInstance().then((s) {
        setStateIfMounted(() => _keyboardService = s);
      });
    }
  }

  @override
  void dispose() {
    _connectionsSubscription?.cancel();
    _focusTracker.dispose();
    _navFocusTracker.dispose();
    _detailFocusScope.dispose();
    for (final node in _tvThemeFocusNodes) {
      node.dispose();
    }
    super.dispose();
  }

  @override
  void focusActiveTabIfReady() {
    if (!InputModeTracker.isKeyboardMode(context, listen: false)) return;
    final size = MediaQuery.sizeOf(context);
    final isDual = size.width >= 800 && size.width > size.height && PlatformDetector.isTV();
    if (isDual) {
      final activeNode = _navFocusTracker.get(_activeDualPaneCategoryKey);
      if (activeNode.canRequestFocus) {
        activeNode.requestFocus();
      } else {
        _navFocusTracker.restoreFocus(fallbackKey: 'account');
      }
      return;
    }
    _focusTracker.restoreFocus(fallbackKey: _topTileKey);
  }

  static const _topTileKey = 'ttplay-account';
  static const _kAccountManage = 'ttplay-account-manage';

  void _focusDetailFirstItem(String categoryKey) {
    if (categoryKey == 'account' && _focusTracker.get(_topTileKey).canRequestFocus) {
      _focusTracker.get(_topTileKey).requestFocus();
      return;
    }
    if (categoryKey == 'tv_quick' && _tvThemeFocusNodes.first.canRequestFocus) {
      _tvThemeFocusNodes.first.requestFocus();
      return;
    }
    final currentChild = _detailFocusScope.focusedChild;
    if (currentChild != null && currentChild.canRequestFocus && currentChild != _detailFocusScope) {
      currentChild.requestFocus();
      return;
    }
    for (final node in _detailFocusScope.traversalDescendants) {
      if (node is! FocusScopeNode && node.canRequestFocus && !node.skipTraversal) {
        node.requestFocus();
        return;
      }
    }
    _detailFocusScope.requestFocus();
  }

  void _navigateToSidebar() {
    MainScreenFocusScope.focusSidebarOf(context);
  }

  KeyEventResult _handleKeyEvent(FocusNode _, KeyEvent event) {
    if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.arrowLeft) {
      _navigateToSidebar();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  settings.SettingsService get _settingsService => settings.SettingsService.instance;

  @override
  Widget build(BuildContext context) {
    final hasLibraries = context.select<LibrariesProvider, bool>((p) => p.libraries.isNotEmpty);

    if (OverlaySheetController.maybeOf(context) != null) {
      return _buildContent(context, hasLibraries: hasLibraries);
    }

    // Settings is hosted by MainScreen on side-navigation layouts, but it is a
    // separate pushed route on phones. Add a route-local host only for the
    // latter, and build its content from below the host so adaptive sheets do
    // not fall back to modal routes with a competing Android back path.
    return OverlaySheetHost(
      canPop: true,
      child: Builder(builder: (hostContext) => _buildContent(hostContext, hasLibraries: hasLibraries)),
    );
  }

  Widget _buildContent(BuildContext sheetContext, {required bool hasLibraries}) {
    if (PlatformDetector.isPhone(sheetContext)) {
      return _buildPhoneContent(sheetContext, hasLibraries: hasLibraries);
    }

    final size = MediaQuery.sizeOf(sheetContext);
    if (PlatformDetector.isDesktopNonTv(sheetContext) && size.width >= 720) {
      return Scaffold(
        body: SafeArea(
          top: false,
          bottom: false,
          child: DesktopFlatSettingsView(
            hasLibraries: hasLibraries,
            hasServerConnections: _hasServerConnections,
            keyboardService: _keyboardService,
            dlnaSupportedOverride: widget.dlnaSupportedOverride,
            backgroundWorkDiagnostics: _backgroundWorkDiagnostics,
            onChangeDownloadLocation: _showDownloadLocationDialog,
            onClearImageCache: _showClearImageCacheDialog,
            onResetSettings: _showResetSettingsDialog,
            onExportSettings: _handleExportSettings,
            onImportSettings: _showImportSettingsDialog,
            onOpenManageLibraries: () => showLibraryManagementSheet(sheetContext),
            onOpenBackgroundDiagnostics: _openBackgroundDiagnostics,
            showUpdates: UpdateService.isUpdateCheckAvailable,
            isCheckingForUpdate: _isCheckingForUpdate,
            updateInfo: _updateInfo,
            onCheckForUpdates: _checkForUpdates,
            onShowUpdateDialog: _showUpdateDialog,
            onCheckForDesktopUpdates: _checkForDesktopUpdates,
          ),
        ),
      );
    }

    final useDualPane =
        size.width >= 800 &&
        size.width > size.height &&
        PlatformDetector.isTV();
    if (useDualPane) {
      return _buildDualPaneContent(sheetContext, hasLibraries: hasLibraries);
    }
    return _buildSingleColumnContent(sheetContext, hasLibraries: hasLibraries);
  }

  Future<void> _openBackgroundDiagnostics(BuildContext targetContext) async {
    final diagnostics = _backgroundWorkDiagnostics;
    await diagnostics.refresh();
    if (!targetContext.mounted) return;
    if (diagnostics.status.isHealthy) {
      showAppSnackBar(targetContext, t.downloads.backgroundWarning.statusOk);
      return;
    }
    await showBackgroundDownloadWarningDialog(targetContext, service: diagnostics);
  }

  Widget _buildSingleColumnContent(BuildContext sheetContext, {required bool hasLibraries}) {
    return Scaffold(
      body: Focus(
        onKeyEvent: _handleKeyEvent,
        // Horizontal-only SafeArea: the groups clear a landscape notch or
        // iPhone Duo's portrait sensor column.
        child: SafeArea(
          top: false,
          bottom: false,
          child: CustomScrollView(
            primary: false,
            slivers: [
              if (!DesktopTopBarScope.isActive(sheetContext))
                ExcludeFocus(child: CustomAppBar(title: Text(t.settings.title), pinned: true)),
              SliverList(
                delegate: SliverChildListDelegate([
                  const SizedBox(height: 8),
                  _buildAccountCard(sheetContext),
                  SettingsGroup(
                    children: [
                      if (supporterBuildMode == SupporterMode.iap)
                        SupporterSettingsTile(focusNode: _focusTracker.get(_kSupporter))
                      else if (DonationService.isEnabled)
                        _buildDonateTile(),
                      _buildGeneralTile(),
                      _buildAppearanceTile(),
                      _buildPlaybackTile(),
                      if (hasLibraries) _buildManageLibrariesTile(sheetContext),
                      if (_hasServerConnections) _buildServicesTile(),
                    ],
                  ),

                  ...[
                    _buildMediaSourcesSection(sheetContext),
                    const SizedBox(height: 16),
                    SettingsGroup(
                      children: [
                        SettingNavigationTile(
                          focusNode: _focusTracker.get(_kScraperSettings),
                          icon: Symbols.travel_explore_rounded,
                          title: t.storage.scraperSettings,
                          subtitle: t.storage.scraperSettingsDescription,
                          destinationBuilder: (_) => const ScraperSettingsScreen(),
                        ),
                      ],
                    ),
                  ],

                  SettingsGroup(title: t.companionRemote.title, children: [_buildLanDevicesTile()]),

                  // Server connections only matter to installs that still have some.
                  if (_hasServerConnections) _buildConnectionsSection(sheetContext),

                  if (PlatformDetector.supportsDownloads()) _buildDownloadsSection(),

                  _buildControlsSection(),

                  _buildAdvancedSection(),

                  if (UpdateService.isUpdateCheckAvailable) ...[_buildUpdateSection()],

                  // Hidden on Android TV / tvOS (no document picker); desktop in
                  // force-TV mode keeps it — FilePickerService works there.
                  if (!PlatformDetector.isTV() || PlatformDetector.isDesktopOS()) _buildBackupSection(),

                  const SizedBox(height: 24),
                  SettingsGroup(
                    children: [
                      SettingNavigationTile(
                        focusNode: _focusTracker.get(_kAbout),
                        icon: Symbols.info_rounded,
                        title: t.settings.about,
                        subtitle: t.settings.aboutDescription,
                        destinationBuilder: (context) => const AboutScreen(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                ]),
              ),
              const SliverSystemBottomInset(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDualPaneContent(BuildContext sheetContext, {required bool hasLibraries}) {
    final tTokens = maybeTokens(sheetContext);
    final scheme = Theme.of(sheetContext).colorScheme;
    final hasDesktopTopBar = PlatformDetector.isDesktopNonTv(sheetContext) && DesktopTopBarScope.of(sheetContext);
    final isTv = PlatformDetector.isTV();

    final categories = <({String key, String label, IconData icon, Widget Function() builder})>[
      (
        key: 'account',
        label: '账号与概览',
        icon: Symbols.account_circle_rounded,
        builder: () {
          final accountServiceChildren = <Widget>[
            if (supporterBuildMode == SupporterMode.iap)
              SupporterSettingsTile(focusNode: _focusTracker.get(_kSupporter))
            else if (DonationService.isEnabled)
              _buildDonateTile(),
            if (hasLibraries) _buildManageLibrariesTile(sheetContext),
            if (_hasServerConnections) _buildServicesTile(),
          ];
          return _buildPaneList([
            if (isTv) ...[
              _buildTvAccountHeroCard(sheetContext, hasLibraries: hasLibraries),
            ] else ...[
              const SizedBox(height: 8),
              _buildAccountCard(sheetContext),
              const SizedBox(height: 12),
              _buildDesktopOverviewCard(sheetContext, hasLibraries: hasLibraries),
            ],
            if (accountServiceChildren.isNotEmpty)
              SettingsGroup(
                title: isTv ? '媒体库与服务' : null,
                children: accountServiceChildren,
              ),
            if (_hasServerConnections) _buildConnectionsSection(sheetContext),
          ]);
        },
      ),
      (
        key: 'tv_quick',
        label: 'TV快捷设置',
        icon: Symbols.tv_rounded,
        builder: () => _buildPaneList([
          _buildTvQuickThemeCard(sheetContext),
          _buildTvQuickSwitchesGroup(sheetContext),
        ]),
      ),
      (
        key: 'general',
        label: '常规',
        icon: Symbols.settings_rounded,
        builder: () => const GeneralSettingsScreen(embedded: true),
      ),
      (
        key: 'playback',
        label: '播放与字幕',
        icon: Symbols.play_circle_rounded,
        builder: () => const PlaybackSettingsScreen(embedded: true),
      ),
      (
        key: 'appearance',
        label: '外观',
        icon: Symbols.palette_rounded,
        builder: () => const AppearanceSettingsScreen(embedded: true),
      ),
      (
        key: 'sources',
        label: '媒体源与刮削',
        icon: Symbols.folder_open_rounded,
        builder: () => _buildPaneList([
          _buildMediaSourcesSection(sheetContext),
          SettingsGroup(
            children: [
              SettingNavigationTile(
                focusNode: _focusTracker.get(_kScraperSettings),
                icon: Symbols.travel_explore_rounded,
                title: t.storage.scraperSettings,
                subtitle: t.storage.scraperSettingsDescription,
                destinationBuilder: (_) => const ScraperSettingsScreen(),
              ),
            ],
          ),
          SettingsGroup(title: t.companionRemote.title, children: [_buildLanDevicesTile()]),
        ]),
      ),
      if (PlatformDetector.supportsDownloads())
        (
          key: 'downloads',
          label: '下载',
          icon: Symbols.download_rounded,
          builder: () => _buildPaneList([_buildDownloadsSection()]),
        ),
      (
        key: 'advanced',
        label: '控制与高级',
        icon: Symbols.tune_rounded,
        builder: () => _buildPaneList([_buildControlsSection(), _buildAdvancedSection()]),
      ),
      (
        key: 'about',
        label: '更新与关于',
        icon: Symbols.info_rounded,
        builder: () => _buildPaneList([
          if (UpdateService.isUpdateCheckAvailable) _buildUpdateSection(),
          if (!PlatformDetector.isTV() || PlatformDetector.isDesktopOS()) _buildBackupSection(),
          const AboutScreen(embedded: true),
        ]),
      ),
    ];

    final activeIdx = _selectedCategory.clamp(0, categories.length - 1);
    _activeDualPaneCategoryKey = categories[activeIdx].key;
    final navWidth = MediaQuery.sizeOf(sheetContext).width >= 1000 ? 228.0 : 204.0;

    return Scaffold(
      body: SafeArea(
        top: false,
        bottom: false,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              width: navWidth,
              decoration: BoxDecoration(
                color: tTokens?.surface ?? scheme.surface,
                border: Border(right: BorderSide(color: tTokens?.outline ?? scheme.outlineVariant)),
              ),
              child: FocusTraversalGroup(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (!hasDesktopTopBar)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 20, 16, 10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              t.settings.title,
                              style: Theme.of(sheetContext).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
                            ),
                            if (isTv) ...[
                              const SizedBox(height: 2),
                              Text(
                                '↑↓ 分类 · → 进入右侧',
                                style: Theme.of(sheetContext).textTheme.labelSmall?.copyWith(
                                  color: tTokens?.textMuted ?? scheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ],
                        ),
                      )
                    else
                      const SizedBox(height: 12),
                    Expanded(
                      child: ListView.separated(
                        padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
                        itemCount: categories.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 4),
                        itemBuilder: (_, index) {
                          final item = categories[index];
                          final selected = index == activeIdx;
                          final fg = selected ? (tTokens?.accent ?? scheme.primary) : scheme.onSurface;
                          return FocusableWrapper(
                            focusNode: _navFocusTracker.get(item.key),
                            borderRadius: 12,
                            disableScale: true,
                            descendantsAreFocusable: false,
                            semanticLabel: item.label,
                            checked: selected,
                            onFocusChange: (hasFocus) {
                              if (hasFocus && _selectedCategory != index) {
                                setState(() {
                                  _selectedCategory = index;
                                  _activeDualPaneCategoryKey = item.key;
                                });
                              }
                            },
                            onSelect: () {
                              setState(() {
                                _selectedCategory = index;
                                _activeDualPaneCategoryKey = item.key;
                              });
                              WidgetsBinding.instance.addPostFrameCallback((_) {
                                if (mounted) _focusDetailFirstItem(item.key);
                              });
                            },
                            onNavigateLeft: _navigateToSidebar,
                            onNavigateRight: () {
                              if (_selectedCategory != index) {
                                setState(() {
                                  _selectedCategory = index;
                                  _activeDualPaneCategoryKey = item.key;
                                });
                                WidgetsBinding.instance.addPostFrameCallback((_) {
                                  if (mounted) _focusDetailFirstItem(item.key);
                                });
                              } else {
                                _focusDetailFirstItem(item.key);
                              }
                            },
                            onBack: _navigateToSidebar,
                            child: Material(
                              color: selected
                                  ? (tTokens?.accentSoft ?? scheme.primary.withValues(alpha: 0.14))
                                  : Colors.transparent,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                                side: BorderSide(
                                  color: selected
                                      ? (tTokens?.accentBorder ?? scheme.primary.withValues(alpha: 0.35))
                                      : Colors.transparent,
                                ),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                canRequestFocus: false,
                                onTap: () => setState(() {
                                  _selectedCategory = index;
                                  _activeDualPaneCategoryKey = item.key;
                                }),
                                child: Padding(
                                  padding: EdgeInsets.symmetric(horizontal: isTv ? 14 : 12, vertical: isTv ? 11 : 10),
                                  child: Row(
                                    children: [
                                      AppIcon(item.icon, size: 19, fill: selected ? 1.0 : 0.0, color: fg),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Text(
                                          item.label,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: Theme.of(sheetContext).textTheme.bodyMedium?.copyWith(
                                            fontSize: isTv ? 15 : null,
                                            color: fg,
                                            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: Focus(
                canRequestFocus: false,
                skipTraversal: true,
                onKeyEvent: (node, event) {
                  final backResult = handleBackKeyAction(
                    event,
                    () => _navFocusTracker.get(categories[activeIdx].key).requestFocus(),
                  );
                  if (backResult != KeyEventResult.ignored) {
                    return backResult;
                  }
                  if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.arrowLeft) {
                    _navFocusTracker.get(categories[activeIdx].key).requestFocus();
                    return KeyEventResult.handled;
                  }
                  return KeyEventResult.ignored;
                },
                child: FocusScope(
                  node: _detailFocusScope,
                  child: KeyedSubtree(key: ValueKey(categories[activeIdx].key), child: categories[activeIdx].builder()),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTvQuickThemeCard(BuildContext context) {
    final th = maybeTokens(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final accent = th?.accent ?? scheme.primary;
    const options = <({settings.ThemeMode mode, String label, Color dotColor, Color bgColor})>[
      (mode: settings.ThemeMode.oled, label: 'OLED 纯黑（TV 推荐）', dotColor: Color(0xFFFF7E57), bgColor: Color(0xFF000000)),
      (mode: settings.ThemeMode.dark, label: '影院深色', dotColor: Color(0xFFFF7E57), bgColor: Color(0xFF141821)),
      (mode: settings.ThemeMode.light, label: '清透浅色', dotColor: Color(0xFFEF6337), bgColor: Color(0xFFF3F5F8)),
    ];

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: th?.surface ?? scheme.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: th?.outline ?? scheme.outlineVariant),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'TV 大屏主题（推荐 OLED 纯黑）',
              style: theme.textTheme.titleSmall?.copyWith(fontSize: 15, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 12),
            Consumer<ThemeProvider>(
              builder: (ctx, themeProvider, _) {
                final activeMode = themeProvider.themeMode;
                return Row(
                  children: [
                    for (var i = 0; i < options.length; i++) ...[
                      if (i > 0) const SizedBox(width: 10),
                      Expanded(
                        child: FocusableWrapper(
                          focusNode: _tvThemeFocusNodes[i],
                          borderRadius: 12,
                          disableScale: true,
                          descendantsAreFocusable: false,
                          semanticLabel: options[i].label,
                          checked: activeMode == options[i].mode,
                          onSelect: () => unawaited(
                            const SettingsMutationService().write(ctx, settings.SettingsService.themeMode, options[i].mode),
                          ),
                          onNavigateLeft: i == 0
                              ? () => _navFocusTracker.get(_activeDualPaneCategoryKey).requestFocus()
                              : () => _tvThemeFocusNodes[i - 1].requestFocus(),
                          onNavigateRight: i < options.length - 1
                              ? () => _tvThemeFocusNodes[i + 1].requestFocus()
                              : null,
                          onBack: () => _navFocusTracker.get(_activeDualPaneCategoryKey).requestFocus(),
                          child: InkWell(
                            canRequestFocus: false,
                            borderRadius: BorderRadius.circular(12),
                            onTap: () => unawaited(
                              const SettingsMutationService().write(ctx, settings.SettingsService.themeMode, options[i].mode),
                            ),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 140),
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                              decoration: BoxDecoration(
                                color: activeMode == options[i].mode
                                    ? (th?.accentSoft ?? accent.withValues(alpha: 0.14))
                                    : (th?.surfaceElevated ?? scheme.surfaceContainerHigh),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: activeMode == options[i].mode
                                      ? (th?.accentBorder ?? accent)
                                      : (th?.outline ?? scheme.outlineVariant),
                                ),
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    width: 18,
                                    height: 18,
                                    decoration: BoxDecoration(
                                      color: options[i].bgColor,
                                      shape: BoxShape.circle,
                                      border: Border.all(color: options[i].dotColor, width: 2),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      options[i].label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: activeMode == options[i].mode ? FontWeight.w700 : FontWeight.w600,
                                        color: activeMode == options[i].mode ? accent : scheme.onSurface,
                                      ),
                                    ),
                                  ),
                                  if (activeMode == options[i].mode)
                                    AppIcon(Symbols.check_circle_rounded, size: 16, fill: 1, color: accent),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTvQuickSwitchesGroup(BuildContext context) {
    final th = maybeTokens(context);
    final scheme = Theme.of(context).colorScheme;
    final accent = th?.accent ?? scheme.primary;
    return SettingsGroup(
      title: 'TV 高频选项',
      children: [
        SettingSwitchTile(
          pref: settings.SettingsService.enableHardwareDecoding,
          icon: Symbols.hardware_rounded,
          title: t.settings.hardwareDecoding,
          subtitle: t.settings.hardwareDecodingDescription,
        ),
        SettingsBuilder(
          prefs: const [settings.SettingsService.audioNormalization],
          builder: (ctx) {
            final normalizationOn = settings.SettingsService.instance.read(settings.SettingsService.audioNormalization);
            return SettingSwitchTile(
              pref: settings.SettingsService.audioPassthrough,
              icon: Symbols.surround_sound_rounded,
              title: t.settings.audioPassthrough,
              subtitle: normalizationOn
                  ? t.settings.audioPassthroughOverriddenByNormalization
                  : t.settings.audioPassthroughDescription,
              enabled: !normalizationOn,
            );
          },
        ),
        SettingSwitchTile(
          pref: settings.SettingsService.matchRefreshRate,
          icon: Symbols.display_settings_rounded,
          title: t.settings.matchRefreshRate,
          subtitle: t.settings.matchRefreshRateDescription,
        ),
        SettingValueBuilder<VisualEffectsSetting>(
          pref: settings.SettingsService.visualEffects,
          builder: (ctx, mode, _) {
            final isReduced = mode == VisualEffectsSetting.reduced;
            return FocusableListTile(
              leading: const AppIcon(Symbols.bolt_rounded),
              title: const Text('低配电视动效降级 (MonoMotion)'),
              subtitle: const Text('关闭焦点缩放与复杂动画，提升低配电视流畅度'),
              trailing: V3StatusPill(
                label: isReduced ? '已开启降级' : '正常动效',
                color: isReduced ? accent : (th?.textMuted ?? scheme.onSurfaceVariant),
                showDot: false,
              ),
              onTap: () => unawaited(
                const SettingsMutationService().write(
                  ctx,
                  settings.SettingsService.visualEffects,
                  isReduced ? VisualEffectsSetting.auto : VisualEffectsSetting.reduced,
                ),
              ),
            );
          },
        ),
        if (!PlatformDetector.isTVDevice())
          SettingSwitchTile(
            pref: settings.SettingsService.forceTvMode,
            icon: Symbols.tv_rounded,
            title: t.settings.forceTvMode,
            subtitle: '关闭后重启即可返回 PC 桌面模式',
          ),
      ],
    );
  }

  Widget _buildPaneList(List<Widget> children) {
    final isTv = PlatformDetector.isTV();
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: isTv ? 860 : 780),
        child: CustomScrollView(
          primary: false,
          slivers: [
            const SliverToBoxAdapter(child: SizedBox(height: 16)),
            SliverList(delegate: SliverChildListDelegate(children)),
            SliverToBoxAdapter(child: SizedBox(height: isTv ? 56 : 24)),
            const SliverSystemBottomInset(),
          ],
        ),
      ),
    );
  }

  Widget _buildPhoneContent(BuildContext sheetContext, {required bool hasLibraries}) {
    final hasAccounts = _safeHasAccountPreferences(sheetContext);
    final storageService = DownloadStorageService.instance;
    final isCustomDownloadPath = storageService.isUsingCustomPath();

    return Scaffold(
      body: SafeArea(
        top: false,
        bottom: false,
        child: CustomScrollView(
          primary: false,
          slivers: [
            SliverAppBar(
              pinned: true,
              centerTitle: true,
              automaticallyImplyLeading: ModalRoute.of(sheetContext)?.canPop ?? false,
              title: Text(t.settings.title),
            ),
            SliverList(
              delegate: SliverChildListDelegate([
                const SizedBox(height: 8),
                _buildAccountCard(sheetContext),
                _buildPhoneQuickThemeCard(sheetContext),
                SettingsGroup(
                  title: '常规与外观',
                  children: [
                    if (supporterBuildMode == SupporterMode.iap)
                      SupporterSettingsTile(focusNode: _focusTracker.get(_kSupporter))
                    else if (DonationService.isEnabled)
                      _buildDonateTile(),
                    SettingNavigationTile(
                      focusNode: _focusTracker.get(_kGeneral),
                      icon: Symbols.settings_rounded,
                      title: t.settings.general,
                      destinationBuilder: (_) => const GeneralSettingsScreen(),
                    ),
                    SettingNavigationTile(
                      focusNode: _focusTracker.get(_kAppearance),
                      icon: Symbols.palette_rounded,
                      title: t.settings.appearance,
                      destinationBuilder: (_) => const AppearanceSettingsScreen(),
                    ),
                  ],
                ),
                _buildMediaSourcesSection(sheetContext),
                SettingsGroup(
                  title: '媒体与播放',
                  children: [
                    SettingNavigationTile(
                      focusNode: _focusTracker.get(_kScraperSettings),
                      icon: Symbols.travel_explore_rounded,
                      title: t.storage.scraperSettings,
                      destinationBuilder: (_) => const ScraperSettingsScreen(),
                    ),
                    if (hasLibraries)
                      SettingNavigationTile(
                        focusNode: _focusTracker.get(_kManageLibraries),
                        icon: Symbols.video_library_rounded,
                        title: t.libraries.manageLibraries,
                        onTap: () => showLibraryManagementSheet(sheetContext),
                      ),
                    if (_hasServerConnections) ...[
                      SettingNavigationTile(
                        focusNode: _focusTracker.get(_kServices),
                        icon: Symbols.sync_rounded,
                        title: t.settings.services,
                        destinationBuilder: (_) => const ServicesSettingsScreen(),
                      ),
                      if (hasAccounts) _buildAccountPreferencesTile(sheetContext),
                    ],
                    SettingNavigationTile(
                      focusNode: _focusTracker.get(_kPlayback),
                      icon: Symbols.play_circle_rounded,
                      title: t.settings.videoPlayback,
                      destinationBuilder: (_) => const PlaybackSettingsScreen(),
                    ),
                    SettingNavigationTile(
                      icon: Symbols.subtitles_rounded,
                      title: t.screens.subtitleStyling,
                      destinationBuilder: (_) => const SubtitleStylingScreen(),
                    ),
                  ],
                ),
                SettingsGroup(
                  title: '下载与设备',
                  children: [
                    SettingNavigationTile(
                      icon: Symbols.download_rounded,
                      title: t.navigation.downloads,
                      destinationBuilder: (_) => const DownloadsScreen(),
                    ),
                    if (!Platform.isIOS)
                      FutureBuilder<String>(
                        future: storageService.getCurrentDownloadPathDisplay(),
                        builder: (context, snapshot) {
                          final currentPath = snapshot.data ?? '...';
                          return FocusableListTile(
                            focusNode: _focusTracker.get(_kDownloadLocation),
                            leading: const AppIcon(Symbols.folder_rounded, fill: 1),
                            title: Text(
                              isCustomDownloadPath
                                  ? t.settings.downloadLocationCustom
                                  : t.settings.downloadLocationDefault,
                            ),
                            subtitle: Text(currentPath, maxLines: 1, overflow: TextOverflow.ellipsis),
                            trailing: const AppIcon(Symbols.chevron_right_rounded, fill: 1),
                            onTap: () => _showDownloadLocationDialog(),
                          );
                        },
                      ),
                    SettingSwitchTile(
                      focusNode: _focusTracker.get(_kDownloadOnWifiOnly),
                      pref: settings.SettingsService.downloadOnWifiOnly,
                      icon: Symbols.wifi_rounded,
                      title: t.settings.downloadOnWifiOnly,
                    ),
                    SettingSwitchTile(
                      focusNode: _focusTracker.get(_kAutoRemoveWatchedDownloads),
                      pref: settings.SettingsService.autoRemoveWatchedDownloads,
                      icon: Symbols.delete_sweep_rounded,
                      title: t.settings.autoRemoveWatchedDownloads,
                    ),
                    if (_backgroundWorkDiagnostics.isSupported) _buildBackgroundDownloadsTile(),
                    SettingNavigationTile(
                      icon: Symbols.devices_rounded,
                      title: t.sync.lanDevicesTitle,
                      destinationBuilder: (_) => const LanDevicesScreen(),
                    ),
                    if (_keyboardService != null) ...[
                      SettingNavigationTile(
                        focusNode: _focusTracker.get(_kVideoPlayerControls),
                        icon: Symbols.keyboard_rounded,
                        title: t.settings.videoPlayerControls,
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) => KeyboardShortcutsScreen(keyboardService: _keyboardService!),
                            ),
                          );
                        },
                      ),
                      SettingSwitchTile(
                        focusNode: _focusTracker.get(_kVideoPlayerNavigation),
                        pref: settings.SettingsService.videoPlayerNavigationEnabled,
                        icon: Symbols.gamepad_rounded,
                        title: t.settings.videoPlayerNavigation,
                      ),
                    ],
                    SettingSwitchTile(
                      focusNode: _focusTracker.get(_kCompanionRemoteServer),
                      pref: settings.SettingsService.enableCompanionRemoteServer,
                      icon: Symbols.phone_android_rounded,
                      title: t.settings.companionRemoteServer,
                    ),
                    if (widget.dlnaSupportedOverride ?? DlnaReceiverService.isPlatformSupported())
                      _buildDlnaReceiverTile(sheetContext),
                  ],
                ),
                SettingsGroup(
                  title: '系统',
                  children: [
                    SettingSwitchTile(
                      focusNode: _focusTracker.get(_kCrashReporting),
                      pref: settings.SettingsService.crashReporting,
                      icon: Symbols.monitoring_rounded,
                      title: t.settings.crashReporting,
                    ),
                    SettingSwitchTile(
                      focusNode: _focusTracker.get(_kDebugLogging),
                      pref: settings.SettingsService.enableDebugLogging,
                      icon: Symbols.bug_report_rounded,
                      title: t.settings.debugLogging,
                    ),
                    SettingSwitchTile(
                      focusNode: _focusTracker.get(_kAutoHidePerformanceOverlay),
                      pref: settings.SettingsService.autoHidePerformanceOverlay,
                      icon: Symbols.speed_rounded,
                      title: t.settings.autoHidePerformanceOverlay,
                    ),
                    SettingNavigationTile(
                      focusNode: _focusTracker.get(_kViewLogs),
                      icon: Symbols.article_rounded,
                      title: t.settings.viewLogs,
                      destinationBuilder: (_) => const LogsScreen(),
                    ),
                    SettingNavigationTile(
                      focusNode: _focusTracker.get(_kClearImageCache),
                      icon: Symbols.cleaning_services_rounded,
                      title: t.settings.clearImageCache,
                      onTap: () => _showClearImageCacheDialog(),
                    ),
                    SettingNavigationTile(
                      focusNode: _focusTracker.get(_kResetSettings),
                      icon: Symbols.restore_rounded,
                      title: t.settings.resetSettings,
                      onTap: () => _showResetSettingsDialog(),
                    ),
                    if (!PlatformDetector.isTV() || PlatformDetector.isDesktopOS()) ...[
                      SettingNavigationTile(
                        focusNode: _focusTracker.get(_kExportSettings),
                        icon: Symbols.upload_rounded,
                        title: t.settings.exportSettings,
                        onTap: _handleExportSettings,
                      ),
                      SettingNavigationTile(
                        focusNode: _focusTracker.get(_kImportSettings),
                        icon: Symbols.download_rounded,
                        title: t.settings.importSettings,
                        onTap: _showImportSettingsDialog,
                      ),
                    ],
                    SettingNavigationTile(
                      focusNode: _focusTracker.get(_kAbout),
                      icon: Symbols.info_rounded,
                      title: t.settings.about,
                      destinationBuilder: (_) => const AboutScreen(),
                    ),
                    if (kDebugMode) ...[
                      SettingNavigationTile(
                        icon: Symbols.error_rounded,
                        title: 'Test Sentry',
                        onTap: () {
                          throw Exception("Example exception");
                        },
                      ),
                      SettingNavigationTile(
                        icon: Symbols.timer_rounded,
                        title: 'Test ANR',
                        onTap: () {
                          showSnackBar(context, 'Blocking main thread...');
                          final end = DateTime.now().add(const Duration(seconds: 10));
                          while (DateTime.now().isBefore(end)) {}
                        },
                      ),
                    ],
                  ],
                ),
                if (UpdateService.isUpdateCheckAvailable) _buildUpdateSection(),
                const SizedBox(height: 24),
              ]),
            ),
            const SliverSystemBottomInset(),
          ],
        ),
      ),
    );
  }

  bool _safeHasAccountPreferences(BuildContext context) {
    try {
      return context.select<AccountPreferencesController, bool>((c) => c.accounts.isNotEmpty);
    } on ProviderNotFoundException {
      return false;
    }
  }

  Widget _buildPhoneQuickThemeCard(BuildContext context) {
    ThemeProvider? themeProvider;
    try {
      themeProvider = context.watch<ThemeProvider>();
    } on ProviderNotFoundException {
      themeProvider = null;
    }
    if (themeProvider == null) return const SizedBox.shrink();

    final th = maybeTokens(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final accent = th?.accent ?? scheme.primary;
    final current = themeProvider.themeMode;

    const choices = <({settings.ThemeMode mode, String label, Color? swatch})>[
      (mode: settings.ThemeMode.oled, label: '纯黑', swatch: Color(0xFF000000)),
      (mode: settings.ThemeMode.dark, label: '深色', swatch: Color(0xFF0E1015)),
      (mode: settings.ThemeMode.light, label: '浅色', swatch: Color(0xFFF7F7F8)),
      (mode: settings.ThemeMode.system, label: '系统', swatch: null),
    ];

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 10),
      child: Container(
        key: const Key('phone_settings_quick_theme_card'),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        decoration: BoxDecoration(
          color: th?.surface ?? scheme.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: th?.outline ?? scheme.outlineVariant),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                AppIcon(Symbols.palette_rounded, size: 16, color: accent),
                const SizedBox(width: 6),
                Text(
                  '界面主题配色',
                  style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700),
                ),
                const Spacer(),
                Text(
                  '仅本机生效',
                  style: theme.textTheme.labelSmall?.copyWith(color: th?.textMuted ?? scheme.onSurfaceVariant),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                for (int i = 0; i < choices.length; i++) ...[
                  if (i > 0) const SizedBox(width: 6),
                  Expanded(
                    child: Material(
                      color: current == choices[i].mode
                          ? (th?.accentSoft ?? accent.withValues(alpha: 0.14))
                          : (th?.surfaceElevated ?? scheme.surfaceContainerHigh),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                        side: BorderSide(
                          color: current == choices[i].mode
                              ? (th?.accentBorder ?? accent)
                              : (th?.outline ?? scheme.outlineVariant),
                        ),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => unawaited(
                          const SettingsMutationService().write(
                            context,
                            settings.SettingsService.themeMode,
                            choices[i].mode,
                          ),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              if (choices[i].swatch != null) ...[
                                Container(
                                  width: 11,
                                  height: 11,
                                  decoration: BoxDecoration(
                                    color: choices[i].swatch,
                                    shape: BoxShape.circle,
                                    border: Border.all(color: th?.outlineStrong ?? scheme.outline),
                                  ),
                                ),
                                const SizedBox(width: 5),
                              ] else ...[
                                AppIcon(
                                  Symbols.brightness_auto_rounded,
                                  size: 13,
                                  color: current == choices[i].mode ? accent : (th?.textMuted ?? scheme.onSurfaceVariant),
                                ),
                                const SizedBox(width: 4),
                              ],
                              Flexible(
                                child: Text(
                                  choices[i].label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.labelMedium?.copyWith(
                                    fontWeight: current == choices[i].mode ? FontWeight.w700 : FontWeight.w600,
                                    color: current == choices[i].mode ? accent : scheme.onSurface,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAccountCard(BuildContext context) {
    final controller = maybeWatchAppSession(context);
    final session = controller?.selfHostedSession;
    final binder = maybeWatchTtplayBinder(context);
    final conflict = binder?.lastMatchConflict;
    final name = session?.nickname?.trim();
    final th = maybeTokens(context);
    final scheme = Theme.of(context).colorScheme;
    final syncing = binder?.isCloudProjectionSyncing == true;
    final needsReauth = binder?.needsReauthentication == true;
    final needsKey = binder?.needsLibraryKey == true;
    final hasSyncError = binder?.hasSyncError == true;
    final hasAwaitingSync = binder?.hasAwaitingSync == true;
    final awaitingInitialSync = binder != null && !binder.hasCompletedSync;
    final statusLabel = syncing
        ? '同步中…'
        : (needsReauth
              ? '需重登'
              : (needsKey
                    ? '待解锁'
                    : (conflict != null
                          ? '待处理'
                          : (hasSyncError
                                ? '待重试'
                                : (hasAwaitingSync ? '有待传' : (awaitingInitialSync ? '待同步' : '云端已对齐'))))));
    final statusColor = syncing
        ? (th?.info ?? scheme.primary)
        : (needsReauth || needsKey || conflict != null || hasSyncError || hasAwaitingSync
              ? (th?.warn ?? Colors.amber)
              : (awaitingInitialSync ? (th?.info ?? scheme.primary) : (th?.good ?? Colors.green)));
    return SettingsGroup(
      children: [
        FocusableListTile(
          focusNode: _focusTracker.get(_topTileKey),
          leading: AccountAvatar(session: session),
          title: Text(
            session == null ? controller?.renewalName ?? '未登录' : (name?.isNotEmpty == true ? name! : session.username),
          ),
          subtitle: session == null
              ? (controller?.renewalName == null ? null : const Text('需要重新登录'))
              : Text(conflict != null ? '有人工匹配冲突，点击查看' : binder?.syncStatus ?? '账号与同步'),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (session != null)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: V3StatusPill(label: statusLabel, color: statusColor),
                ),
              const AppIcon(Symbols.chevron_right_rounded),
            ],
          ),
          onTap: controller == null || controller.isBusy
              ? null
              : () async {
                  if (session == null) {
                    final ok = await openAccountLogin(context);
                    if (ok == true) await binder?.syncFromSession(awaitCloudSync: false);
                    return;
                  }
                  await _openAccountDialog(
                    context,
                    controller: controller,
                    session: session,
                    binder: binder,
                    conflict: conflict,
                  );
                },
        ),
        if (PlatformDetector.isMobile(context) && PhoneAccountQrScreen.canAuthorize(session))
          SettingNavigationTile(
            icon: Symbols.qr_code_scanner_rounded,
            title: PhoneAccountQrScreen.menuLabel,
            onTap: () => PhoneAccountQrScreen.open(context),
          ),
      ],
    );
  }

  Future<void> _openAccountDialog(
    BuildContext context, {
    required AppSessionController controller,
    required SelfHostedSession session,
    required TtplaySessionBinder? binder,
    required String? conflict,
  }) async {
    final summary = await binder?.pendingSummary();
    final pending = (summary?.records ?? 0) + (summary?.mounts ?? 0);
    if (!context.mounted || controller.selfHostedSession?.accessToken != session.accessToken) return;
    final action = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('账号与同步'),
        content: Text(
          '${session.username}\n${binder?.syncStatus ?? ''}\n${conflict == null ? '' : '$conflict\n'}待传个人记录 ${summary?.records ?? 0} 条，待同步媒体源 ${summary?.mounts ?? 0} 个。${(summary?.rejected ?? 0) > 0 ? '\n其中 ${summary!.rejected} 条被服务端拒绝，请检查账号权限或修改对应项目。' : ''}',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(t.common.cancel)),
          if (binder?.needsReauthentication == true || binder?.needsLibraryKey == true)
            TextButton(onPressed: () => Navigator.pop(context, 'renew'), child: const Text('重新登录')),
          TextButton(
            onPressed: () => Navigator.pop(context, 'logout'),
            child: Text(pending > 0 ? '立即退出' : '退出账号'),
          ),
          if (pending > 0)
            TextButton(onPressed: () => Navigator.pop(context, 'syncLogout'), child: const Text('同步后退出')),
          FilledButton(onPressed: () => Navigator.pop(context, 'sync'), child: const Text('立即同步')),
        ],
      ),
    );
    if (!context.mounted || controller.selfHostedSession?.accessToken != session.accessToken) return;
    if (conflict != null) binder?.dismissMatchConflict(conflict);
    try {
      if (action == 'renew') {
        final ok = await openAccountLogin(context);
        if (ok == true) await binder?.syncFromSession(awaitCloudSync: false);
      } else if (action == 'logout' || action == 'syncLogout') {
        final nickname = session.nickname?.trim();
        final accountLabel = nickname?.isNotEmpty == true ? nickname! : session.username;
        final confirmed = await confirmCloudAccountSignOut(
          context,
          accountLabel: accountLabel,
          pendingRecords: summary?.records ?? 0,
          pendingMounts: summary?.mounts ?? 0,
          syncBeforeSignOut: action == 'syncLogout',
        );
        if (!confirmed || !context.mounted || controller.selfHostedSession?.accessToken != session.accessToken) {
          return;
        }
        if (action == 'syncLogout') {
          await binder?.syncCloudProjection();
          if ((await binder?.pendingMutationCount() ?? 0) > 0) throw StateError('仍有记录待同步');
        }
        await controller.selectOfflineMode();
        await binder?.syncFromSession();
      } else if (action == 'sync') {
        await binder?.syncCloudProjection(refreshConfig: true);
      }
    } catch (error) {
      if (context.mounted) showErrorSnackBar(context, error.toString());
    }
  }

  Widget _buildTvAccountHeroCard(BuildContext context, {required bool hasLibraries}) {
    final th = maybeTokens(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final accent = th?.accent ?? scheme.primary;
    final controller = maybeWatchAppSession(context);
    final session = controller?.selfHostedSession;
    final binder = maybeWatchTtplayBinder(context);
    final conflict = binder?.lastMatchConflict;
    final needsRenew = binder?.needsReauthentication == true || binder?.needsLibraryKey == true;
    int libCount = 0;
    try {
      libCount = context.select<LibrariesProvider, int>((p) => p.libraries.length);
    } on ProviderNotFoundException {
      libCount = 0;
    }

    final nickname = session?.nickname?.trim();
    final displayName = session == null
        ? (controller?.renewalName ?? '未登录云端账号')
        : (nickname?.isNotEmpty == true ? nickname! : session.username);
    final serverLabel = session == null
        ? null
        : (session.serverName?.isNotEmpty == true
              ? session.serverName!
              : (Uri.tryParse(session.serverUrl)?.host ?? session.serverUrl));
    final showHandle = session != null && nickname != null && nickname.isNotEmpty && nickname != session.username;
    final identityLine = session == null
        ? null
        : (showHandle ? '@${session.username} · $serverLabel' : serverLabel);
    final syncLine = session == null
        ? (controller?.renewalName != null
              ? '当前账号会话已失效，请重新扫码登录恢复云端同步'
              : '手机扫码登录即可同步跨端观看记录、网盘片源与媒体库')
        : (conflict != null ? '有人工匹配冲突，请点击账号管理查看' : (binder?.syncStatus ?? '云端同步已就绪'));
    final busy = controller == null || controller.isBusy;

    final String statusLabel;
    final Color statusColor;
    final bool showStatusDot;
    if (session != null) {
      if (conflict != null) {
        statusLabel = '待处理';
        statusColor = th?.warn ?? Colors.amber;
        showStatusDot = true;
      } else if (needsRenew) {
        statusLabel = '需重新登录';
        statusColor = th?.warn ?? Colors.amber;
        showStatusDot = true;
      } else {
        statusLabel = '已同步';
        statusColor = th?.good ?? Colors.green;
        showStatusDot = true;
      }
    } else if (controller?.renewalName != null) {
      statusLabel = '已过期';
      statusColor = th?.warn ?? Colors.amber;
      showStatusDot = true;
    } else {
      statusLabel = '本机模式';
      statusColor = th?.textMuted ?? scheme.onSurfaceVariant;
      showStatusDot = false;
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: th?.surface ?? scheme.surface,
          gradient: session != null
              ? LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [accent.withValues(alpha: 0.10), Colors.transparent],
                )
              : null,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: session != null ? accent.withValues(alpha: 0.28) : (th?.outline ?? scheme.outlineVariant),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Container(
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: (session != null ? accent : (th?.outline ?? scheme.outlineVariant)).withValues(alpha: 0.5),
                      width: 1.5,
                    ),
                  ),
                  child: AccountAvatar(session: session, radius: 28),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleLarge?.copyWith(fontSize: 20, fontWeight: FontWeight.w800),
                      ),
                      if (identityLine != null && identityLine.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          identityLine,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontSize: 13,
                            color: th?.textMuted ?? scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                      const SizedBox(height: 4),
                      Text(
                        syncLine,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontSize: 12.5,
                          color: conflict != null ? (th?.warn ?? Colors.amber) : (th?.textMuted ?? scheme.onSurfaceVariant),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    V3StatusPill(label: statusLabel, color: statusColor, showDot: showStatusDot),
                    if (libCount > 0 || hasLibraries) ...[
                      const SizedBox(height: 6),
                      V3StatusPill(
                        label: '$libCount 个媒体库',
                        color: th?.textMuted ?? scheme.onSurfaceVariant,
                        backgroundColor: th?.surfaceElevated ?? scheme.surfaceContainerHigh,
                        borderColor: th?.outline ?? scheme.outlineVariant,
                        showDot: false,
                      ),
                    ],
                  ],
                ),
              ],
            ),
            const SizedBox(height: 16),
            Divider(height: 1, color: th?.outline ?? scheme.outlineVariant),
            const SizedBox(height: 14),
            Row(
              children: [
                if (session != null) ...[
                  _buildTvAccountActionButton(
                    context,
                    focusNode: _focusTracker.get(_topTileKey),
                    icon: Symbols.sync_rounded,
                    label: '立即同步',
                    primary: true,
                    onPressed: busy
                        ? null
                        : () async {
                            try {
                              await binder?.syncCloudProjection(refreshConfig: true);
                            } catch (error) {
                              if (context.mounted) showErrorSnackBar(context, error.toString());
                            }
                          },
                    onNavigateLeft: () => _navFocusTracker.get(_activeDualPaneCategoryKey).requestFocus(),
                    onNavigateRight: () => _focusTracker.get(_kAccountManage).requestFocus(),
                    onBack: () => _navFocusTracker.get(_activeDualPaneCategoryKey).requestFocus(),
                  ),
                  const SizedBox(width: 10),
                  _buildTvAccountActionButton(
                    context,
                    focusNode: _focusTracker.get(_kAccountManage),
                    icon: Symbols.manage_accounts_rounded,
                    label: needsRenew ? '重新登录 / 管理' : '账号管理与退出',
                    primary: false,
                    onPressed: busy
                        ? null
                        : () => unawaited(
                              _openAccountDialog(
                                context,
                                controller: controller,
                                session: session,
                                binder: binder,
                                conflict: conflict,
                              ),
                            ),
                    onNavigateLeft: () => _focusTracker.get(_topTileKey).requestFocus(),
                    onBack: () => _navFocusTracker.get(_activeDualPaneCategoryKey).requestFocus(),
                  ),
                ] else
                  _buildTvAccountActionButton(
                    context,
                    focusNode: _focusTracker.get(_topTileKey),
                    icon: Symbols.qr_code_2_rounded,
                    label: controller?.renewalName != null ? '重新扫码登录' : '手机扫码登录',
                    primary: true,
                    onPressed: busy
                        ? null
                        : () async {
                            final ok = await openAccountLogin(context);
                            if (ok == true) await binder?.syncFromSession(awaitCloudSync: false);
                          },
                    onNavigateLeft: () => _navFocusTracker.get(_activeDualPaneCategoryKey).requestFocus(),
                    onBack: () => _navFocusTracker.get(_activeDualPaneCategoryKey).requestFocus(),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTvAccountActionButton(
    BuildContext context, {
    required FocusNode focusNode,
    required IconData icon,
    required String label,
    required bool primary,
    required VoidCallback? onPressed,
    VoidCallback? onNavigateLeft,
    VoidCallback? onNavigateRight,
    VoidCallback? onBack,
  }) {
    final th = maybeTokens(context);
    final scheme = Theme.of(context).colorScheme;
    final accent = th?.accent ?? scheme.primary;
    final enabled = onPressed != null;

    return FocusableWrapper(
      focusNode: focusNode,
      borderRadius: 12,
      disableScale: true,
      descendantsAreFocusable: false,
      semanticLabel: label,
      onSelect: onPressed,
      onNavigateLeft: onNavigateLeft,
      onNavigateRight: onNavigateRight,
      onBack: onBack,
      child: Opacity(
        opacity: enabled ? 1.0 : 0.55,
        child: Material(
          color: primary ? (th?.accentSoft ?? accent.withValues(alpha: 0.14)) : (th?.surfaceElevated ?? scheme.surfaceContainerHigh),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(
              color: primary ? (th?.accentBorder ?? accent.withValues(alpha: 0.45)) : (th?.outline ?? scheme.outlineVariant),
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            canRequestFocus: false,
            onTap: onPressed,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AppIcon(icon, size: 18, color: primary ? accent : scheme.onSurface),
                  const SizedBox(width: 8),
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: primary ? accent : scheme.onSurface,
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

  Widget _buildDesktopOverviewCard(BuildContext context, {required bool hasLibraries}) {
    final th = maybeTokens(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final controller = maybeWatchAppSession(context);
    final session = controller?.selfHostedSession;
    final binder = maybeWatchTtplayBinder(context);
    final syncStatus = binder?.syncStatus.trim();
    int libCount = 0;
    try {
      libCount = context.select<LibrariesProvider, int>((p) => p.libraries.length);
    } on ProviderNotFoundException {
      libCount = 0;
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: th?.surface ?? scheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: th?.outline ?? scheme.outlineVariant),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text('工作区概览', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(width: 8),
                V3StatusPill(
                  label: '$libCount 个媒体库',
                  color: th?.textMuted ?? scheme.onSurfaceVariant,
                  backgroundColor: th?.surfaceElevated ?? scheme.surfaceContainerHigh,
                  borderColor: th?.outline ?? scheme.outlineVariant,
                  showDot: false,
                ),
                if (syncStatus != null && syncStatus.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      syncStatus,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(color: th?.textMuted ?? scheme.onSurfaceVariant),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (session != null)
                  FilledButton.tonalIcon(
                    onPressed: controller == null || controller.isBusy
                        ? null
                        : () => unawaited(binder?.syncCloudProjection(refreshConfig: true)),
                    icon: const AppIcon(Symbols.sync_rounded, size: 16),
                    label: const Text('立即同步'),
                  ),
                OutlinedButton.icon(
                  onPressed: () {
                    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const DesktopSourcesHubScreen()));
                  },
                  icon: const AppIcon(Symbols.dns_rounded, size: 16),
                  label: const Text('片源与服务器'),
                ),
                if (hasLibraries)
                  OutlinedButton.icon(
                    onPressed: () => showLibraryManagementSheet(context),
                    icon: const AppIcon(Symbols.video_library_rounded, size: 16),
                    label: Text(t.libraries.manageLibraries),
                  ),
                if (session != null && controller != null)
                  OutlinedButton.icon(
                    onPressed: controller.isBusy
                        ? null
                        : () async {
                            final summary = await binder?.pendingSummary();
                            if (!context.mounted || controller.selfHostedSession?.accessToken != session.accessToken) {
                              return;
                            }
                            final nickname = session.nickname?.trim();
                            final accountLabel = nickname?.isNotEmpty == true ? nickname! : session.username;
                            final confirmed = await confirmCloudAccountSignOut(
                              context,
                              accountLabel: accountLabel,
                              pendingRecords: summary?.records ?? 0,
                              pendingMounts: summary?.mounts ?? 0,
                            );
                            if (!confirmed ||
                                !context.mounted ||
                                controller.selfHostedSession?.accessToken != session.accessToken) {
                              return;
                            }
                            await controller.selectOfflineMode();
                            await binder?.syncFromSession();
                          },
                    style: OutlinedButton.styleFrom(
                      foregroundColor: th?.danger ?? scheme.error,
                      side: BorderSide(color: (th?.danger ?? scheme.error).withValues(alpha: 0.45)),
                    ),
                    icon: const AppIcon(Symbols.logout_rounded, size: 16),
                    label: const Text('退出当前云账号'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildGeneralTile() {
    return SettingNavigationTile(
      focusNode: _focusTracker.get(_kGeneral),
      icon: Symbols.settings_rounded,
      title: t.settings.general,
      subtitle: t.settings.generalDescription,
      destinationBuilder: (context) => const GeneralSettingsScreen(),
    );
  }

  Widget _buildDonateTile() {
    return SettingNavigationTile(
      focusNode: _focusTracker.get(_kDonate),
      icon: Symbols.favorite_rounded,
      title: t.settings.supportDeveloper,
      subtitle: t.settings.supportDeveloperDescription,
      trailingIcon: Symbols.open_in_new_rounded,
      onTap: () async {
        final url = Uri.parse(DonationService.donationUrl);
        if (await canLaunchUrl(url)) {
          await launchUrl(url, mode: LaunchMode.externalApplication);
        }
      },
    );
  }

  Widget _buildAppearanceTile() {
    return Consumer<ThemeProvider>(
      builder: (context, themeProvider, _) => SettingValueBuilder<int>(
        pref: settings.SettingsService.libraryDensity,
        builder: (context, libraryDensity, _) {
          final summary = '${themeModeLabel(themeProvider.themeMode)} · ${t.settings.libraryDensity} $libraryDensity';
          return SettingNavigationTile(
            focusNode: _focusTracker.get(_kAppearance),
            icon: Symbols.palette_rounded,
            title: t.settings.appearance,
            subtitle: summary,
            destinationBuilder: (context) => const AppearanceSettingsScreen(),
          );
        },
      ),
    );
  }

  Widget _buildPlaybackTile() {
    return SettingNavigationTile(
      focusNode: _focusTracker.get(_kPlayback),
      icon: Symbols.play_circle_rounded,
      title: t.settings.videoPlayback,
      subtitle: t.settings.videoPlaybackDescription,
      destinationBuilder: (context) => const PlaybackSettingsScreen(),
    );
  }

  Widget _buildManageLibrariesTile(BuildContext context) {
    return SettingNavigationTile(
      focusNode: _focusTracker.get(_kManageLibraries),
      icon: Symbols.video_library_rounded,
      title: t.libraries.manageLibraries,
      subtitle: t.settings.manageLibrariesDescription,
      onTap: () => showLibraryManagementSheet(context),
    );
  }

  Widget _buildServicesTile() {
    // The tracker account providers are watched through [TrackerServiceInfo].
    return Consumer<SeerrAccountProvider>(
      builder: (context, seerr, _) {
        final connectedNames = <String>[
          for (final info in TrackerServiceInfo.all)
            if (info.isConnected(context)) info.displayName,
          if (seerr.isConnected) t.services.names.seerr,
        ];
        final subtitle = connectedNames.isEmpty ? t.settings.servicesDescription : connectedNames.join(' · ');
        return SettingNavigationTile(
          focusNode: _focusTracker.get(_kServices),
          icon: Symbols.sync_rounded,
          title: t.settings.services,
          subtitle: subtitle,
          destinationBuilder: (_) => const ServicesSettingsScreen(),
        );
      },
    );
  }

  Widget _buildLanDevicesTile() {
    return SettingNavigationTile(
      icon: Symbols.devices_rounded,
      title: t.sync.lanDevicesTitle,
      subtitle: t.sync.remoteDevicesSubtitle,
      destinationBuilder: (_) => const LanDevicesScreen(),
    );
  }

  Widget _buildMediaSourcesSection(BuildContext context) {
    return SettingsGroup(
      title: t.storage.mediaSources,
      children: [
        SettingNavigationTile(
          focusNode: _focusTracker.get(_kStorageMounts),
          icon: Symbols.folder_rounded,
          title: t.storage.title,
          subtitle: t.storage.description,
          destinationBuilder: (_) => const MountsScreen(),
        ),
        SettingNavigationTile(
          focusNode: _focusTracker.get(_kMediaBrowserSources),
          icon: Symbols.dns_rounded,
          title: '添加外部服务器',
          subtitle: '管理 Emby / Jellyfin 外部媒体服务器',
          destinationBuilder: (_) => const ServerConnectionsScreen(),
        ),
        SettingNavigationTile(
          focusNode: _focusTracker.get(_kIptvSources),
          icon: Symbols.live_tv_rounded,
          title: 'IPTV 直播源',
          subtitle: '管理本地 M3U / TXT 直播源和 EPG 节目单',
          destinationBuilder: (_) => const IptvSourcesScreen(),
        ),
        SettingNavigationTile(
          focusNode: _focusTracker.get(_kAggregatorSources),
          icon: Symbols.movie_filter_rounded,
          title: '聚合源（点播与多仓）',
          subtitle: '管理 TVBox 多仓 / 单仓与标准采集点播源（独立于媒体库）',
          destinationBuilder: (_) => const AggregatorSourcesScreen(),
        ),
      ],
    );
  }

  Widget _buildConnectionsSection(BuildContext context) {
    final hasAccounts = context.select<AccountPreferencesController, bool>((c) => c.accounts.isNotEmpty);
    if (!hasAccounts) return const SizedBox.shrink();
    return SettingsGroup(title: t.connections.sectionTitle, children: [_buildAccountPreferencesTile(context)]);
  }

  /// Server-stored preferences for the accounts the active profile signed in
  /// with. Hidden when no account is reachable — an empty picker is noise.
  Widget _buildAccountPreferencesTile(BuildContext context) {
    final accounts = context.select<AccountPreferencesController, List<AccountPreferenceAccount>>((c) => c.accounts);
    final subtitle = accounts.length == 1
        ? t.accountPreferences.hubSubtitleSingle(account: accounts.single.target.label)
        : t.accountPreferences.hubSubtitleMultiple(count: accounts.length);
    return SettingNavigationTile(
      focusNode: _focusTracker.get(_kAccountPreferences),
      icon: Symbols.manage_accounts_rounded,
      title: t.accountPreferences.sectionTitle,
      subtitle: subtitle,
      destinationBuilder: (context) =>
          AccountPreferencesScreen(targets: [for (final account in accounts) account.target]),
    );
  }

  Widget _buildDownloadsSection() {
    final storageService = DownloadStorageService.instance;
    final isCustom = storageService.isUsingCustomPath();

    return SettingsGroup(
      title: t.settings.downloads,
      children: [
        if (!Platform.isIOS)
          FutureBuilder<String>(
            future: storageService.getCurrentDownloadPathDisplay(),
            builder: (context, snapshot) {
              final currentPath = snapshot.data ?? '...';
              return FocusableListTile(
                focusNode: _focusTracker.get(_kDownloadLocation),
                leading: const AppIcon(Symbols.folder_rounded, fill: 1),
                title: Text(isCustom ? t.settings.downloadLocationCustom : t.settings.downloadLocationDefault),
                subtitle: Text(currentPath, maxLines: 2, overflow: .ellipsis),
                trailing: const AppIcon(Symbols.chevron_right_rounded, fill: 1),
                onTap: () => _showDownloadLocationDialog(),
              );
            },
          ),
        SettingSwitchTile(
          focusNode: _focusTracker.get(_kDownloadOnWifiOnly),
          pref: settings.SettingsService.downloadOnWifiOnly,
          icon: Symbols.wifi_rounded,
          title: t.settings.downloadOnWifiOnly,
          subtitle: t.settings.downloadOnWifiOnlyDescription,
        ),
        SettingSwitchTile(
          focusNode: _focusTracker.get(_kAutoRemoveWatchedDownloads),
          pref: settings.SettingsService.autoRemoveWatchedDownloads,
          icon: Symbols.delete_sweep_rounded,
          title: t.settings.autoRemoveWatchedDownloads,
          subtitle: t.settings.autoRemoveWatchedDownloadsDescription,
        ),
        if (_backgroundWorkDiagnostics.isSupported) _buildBackgroundDownloadsTile(),
        // TODO: "Remove orphaned downloads" toggle (#1413) goes here, next to
        // autoRemoveWatchedDownloads.
      ],
    );
  }

  /// Standing answer to "why do my downloads stop when I leave the app" — also
  /// what support can ask a user to read out without needing a log upload.
  Widget _buildBackgroundDownloadsTile() {
    final diagnostics = _backgroundWorkDiagnostics;
    return ListenableBuilder(
      listenable: diagnostics,
      builder: (context, _) {
        final status = diagnostics.status;
        final scheme = Theme.of(context).colorScheme;
        final (icon, color, summary) = switch (status) {
          _ when !status.probed => (Symbols.help_rounded, null, t.downloads.backgroundWarning.statusUnknown),
          _ when status.isBlocked => (
            Symbols.battery_alert_rounded,
            scheme.error,
            t.downloads.backgroundWarning.statusBlocked,
          ),
          _ when !status.isHealthy => (
            Symbols.info_rounded,
            scheme.tertiary,
            t.downloads.backgroundWarning.statusDegraded,
          ),
          _ => (Symbols.check_circle_rounded, null, t.downloads.backgroundWarning.statusOk),
        };
        return FocusableListTile(
          focusNode: _focusTracker.get(_kBackgroundDownloads),
          leading: AppIcon(icon, fill: 1, color: color),
          title: Text(t.downloads.backgroundWarning.statusTile),
          subtitle: Text(summary),
          trailing: const AppIcon(Symbols.chevron_right_rounded, fill: 1),
          onTap: () async {
            await diagnostics.refresh();
            if (!context.mounted) return;
            if (diagnostics.status.isHealthy) {
              showAppSnackBar(context, t.downloads.backgroundWarning.statusOk);
              return;
            }
            await showBackgroundDownloadWarningDialog(context, service: diagnostics);
          },
        );
      },
    );
  }

  /// Input devices: keyboard shortcuts on platforms with a physical keyboard,
  /// and the companion-remote host toggle on all surfaces.
  Widget _buildControlsSection() {
    final children = <Widget>[
      if (_keyboardService != null) ...[
        SettingNavigationTile(
          focusNode: _focusTracker.get(_kVideoPlayerControls),
          icon: Symbols.keyboard_rounded,
          title: t.settings.videoPlayerControls,
          subtitle: t.settings.keyboardShortcutsDescription,
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(builder: (context) => KeyboardShortcutsScreen(keyboardService: _keyboardService!)),
            );
          },
        ),
        SettingSwitchTile(
          focusNode: _focusTracker.get(_kVideoPlayerNavigation),
          pref: settings.SettingsService.videoPlayerNavigationEnabled,
          icon: Symbols.gamepad_rounded,
          title: t.settings.videoPlayerNavigation,
          subtitle: t.settings.videoPlayerNavigationDescription,
        ),
      ],
      SettingSwitchTile(
        focusNode: _focusTracker.get(_kCompanionRemoteServer),
        pref: settings.SettingsService.enableCompanionRemoteServer,
        icon: Symbols.phone_android_rounded,
        title: t.settings.companionRemoteServer,
        subtitle: t.settings.companionRemoteServerDescription,
      ),
      if (widget.dlnaSupportedOverride ?? DlnaReceiverService.isPlatformSupported()) _buildDlnaReceiverTile(context),
    ];
    return SettingsGroup(title: t.settings.controls, children: children);
  }

  DlnaReceiverService? _maybeWatchDlna(BuildContext context) {
    try {
      return Provider.of<DlnaReceiverService>(context);
    } on ProviderNotFoundException {
      return null;
    }
  }

  Widget _buildDlnaReceiverTile(BuildContext context) {
    final dlna = _maybeWatchDlna(context);
    final friendlyName = dlna?.friendlyName;
    final subtitle = (dlna != null && dlna.isRunning && friendlyName != null && friendlyName.isNotEmpty)
        ? '允许手机 App（斗鱼、B站等）投屏到此电视 · 设备名：$friendlyName'
        : '允许手机 App（斗鱼、B站等）投屏到此电视';
    return SettingSwitchTile(
      focusNode: _focusTracker.get(_kDlnaReceiver),
      pref: settings.SettingsService.enableDlnaReceiver,
      icon: Symbols.cast_rounded,
      title: 'DLNA 投屏接收',
      subtitle: subtitle,
    );
  }

  Widget _buildAdvancedSection() {
    return SettingsGroup(
      title: t.settings.advanced,
      children: [
        SettingSwitchTile(
          focusNode: _focusTracker.get(_kCrashReporting),
          pref: settings.SettingsService.crashReporting,
          icon: Symbols.monitoring_rounded,
          title: t.settings.crashReporting,
          subtitle: t.settings.crashReportingDescription,
        ),
        SettingSwitchTile(
          focusNode: _focusTracker.get(_kDebugLogging),
          pref: settings.SettingsService.enableDebugLogging,
          icon: Symbols.bug_report_rounded,
          title: t.settings.debugLogging,
          subtitle: t.settings.debugLoggingDescription,
        ),
        SettingSwitchTile(
          focusNode: _focusTracker.get(_kAutoHidePerformanceOverlay),
          pref: settings.SettingsService.autoHidePerformanceOverlay,
          icon: Symbols.speed_rounded,
          title: t.settings.autoHidePerformanceOverlay,
          subtitle: t.settings.autoHidePerformanceOverlayDescription,
        ),
        SettingNavigationTile(
          focusNode: _focusTracker.get(_kViewLogs),
          icon: Symbols.article_rounded,
          title: t.settings.viewLogs,
          subtitle: t.settings.viewLogsDescription,
          destinationBuilder: (context) => const LogsScreen(),
        ),
        SettingNavigationTile(
          focusNode: _focusTracker.get(_kClearImageCache),
          icon: Symbols.cleaning_services_rounded,
          title: t.settings.clearImageCache,
          subtitle: t.settings.clearImageCacheDescription,
          onTap: () => _showClearImageCacheDialog(),
        ),
        SettingNavigationTile(
          focusNode: _focusTracker.get(_kResetSettings),
          icon: Symbols.restore_rounded,
          title: t.settings.resetSettings,
          subtitle: t.settings.resetSettingsDescription,
          onTap: () => _showResetSettingsDialog(),
        ),
        if (kDebugMode)
          SettingNavigationTile(
            icon: Symbols.error_rounded,
            title: 'Test Sentry',
            subtitle: 'Send a test error',
            onTap: () {
              throw Exception("Example exception");
            },
          ),
        if (kDebugMode)
          SettingNavigationTile(
            icon: Symbols.timer_rounded,
            title: 'Test ANR',
            subtitle: 'Block the main thread for 10 seconds',
            onTap: () {
              showSnackBar(context, 'Blocking main thread...');
              final end = DateTime.now().add(const Duration(seconds: 10));
              while (DateTime.now().isBefore(end)) {}
            },
          ),
      ],
    );
  }

  Widget _buildBackupSection() {
    return SettingsGroup(
      title: t.settings.backup,
      children: [
        SettingNavigationTile(
          focusNode: _focusTracker.get(_kExportSettings),
          icon: Symbols.upload_rounded,
          title: t.settings.exportSettings,
          subtitle: t.settings.exportSettingsDescription,
          onTap: _handleExportSettings,
        ),
        SettingNavigationTile(
          focusNode: _focusTracker.get(_kImportSettings),
          icon: Symbols.download_rounded,
          title: t.settings.importSettings,
          subtitle: t.settings.importSettingsDescription,
          onTap: _showImportSettingsDialog,
        ),
        // TODO: Cloud settings sync/backup (#1795, #1979) goes here once a
        // sync backend exists (iCloud on Apple platforms, or the relay).
      ],
    );
  }

  Widget _buildAutoCheckUpdatesOnStartupTile() => SettingSwitchTile(
    focusNode: _focusTracker.get(_kAutoCheckUpdatesOnStartup),
    pref: settings.SettingsService.autoCheckUpdatesOnStartup,
    icon: Symbols.notifications_active_rounded,
    title: t.settings.autoCheckUpdatesOnStartup,
    subtitle: t.settings.autoCheckUpdatesOnStartupDescription,
  );

  Widget _buildAutoDownloadUpdatesTile() => SettingSwitchTile(
    focusNode: _focusTracker.get(_kAutoDownloadUpdates),
    pref: settings.SettingsService.autoDownloadUpdates,
    icon: Symbols.cloud_download_rounded,
    title: t.settings.autoDownloadUpdates,
    subtitle: t.settings.autoDownloadUpdatesDescription,
  );

  Widget _buildDesktopBackgroundUpdateSection(UpdateProvider updateProvider) {
    final theme = Theme.of(context);
    final phase = updateProvider.phase;
    final latestVersion = (updateProvider.updateInfo?['latestVersion'] as String?) ?? '';

    Widget leading;
    Widget title;
    Widget? subtitle;
    Widget? trailing;
    VoidCallback? onTap;

    switch (phase) {
      case UpdatePhase.readyToRestart:
        final readyVersion = updateProvider.readyVersion ?? latestVersion;
        leading = AppIcon(Symbols.restart_alt_rounded, fill: 1, color: theme.colorScheme.primary);
        title = Text(t.update.restartToUpdate);
        subtitle = Text(t.update.readyToRestart(version: readyVersion));
        trailing = const AppIcon(Symbols.chevron_right_rounded, fill: 1);
        onTap = () => unawaited(showRestartToUpdateDialog(context, updateProvider));

      case UpdatePhase.restarting:
        leading = AppIcon(Symbols.restart_alt_rounded, fill: 1, color: theme.colorScheme.primary);
        title = Text(t.update.restarting);
        trailing = const LoadingIndicatorBox(size: 24);

      case UpdatePhase.downloading:
        final progress = updateProvider.downloadProgress;
        final received = ByteFormatter.formatBytes(updateProvider.receivedBytes);
        final total = updateProvider.totalBytes;
        final progressLabel = (total != null && total > 0 && progress != null)
            ? '$received / ${ByteFormatter.formatBytes(total)} (${(progress * 100).round()}%)'
            : (updateProvider.receivedBytes > 0 ? received : '');
        leading = const AppIcon(Symbols.downloading_rounded, fill: 1);
        title = Text(t.update.downloading);
        subtitle = Column(
          crossAxisAlignment: .start,
          mainAxisSize: .min,
          children: [
            const SizedBox(height: 6),
            LinearProgressIndicator(value: progress),
            if (progressLabel.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(progressLabel, style: theme.textTheme.bodySmall),
            ],
          ],
        );
        trailing = IconButton(
          tooltip: t.common.cancel,
          icon: const AppIcon(Symbols.close_rounded, fill: 1),
          onPressed: updateProvider.cancelDownload,
        );

      case UpdatePhase.extracting:
        leading = const AppIcon(Symbols.folder_zip_rounded, fill: 1);
        title = Text(t.update.preparingUpdate);
        trailing = const LoadingIndicatorBox(size: 24);

      case UpdatePhase.checking:
        leading = const AppIcon(Symbols.system_update_rounded, fill: 1);
        title = Text(t.settings.checkForUpdates);
        trailing = const LoadingIndicatorBox(size: 24);

      case UpdatePhase.available:
        leading = const AppIcon(Symbols.system_update_rounded, fill: 1, color: Colors.orange);
        title = Text(t.settings.updateAvailable);
        if (updateProvider.desktopAsset != null) {
          subtitle = Text('${t.update.versionAvailable(version: latestVersion)} · ${t.update.downloadInBackground}');
          trailing = const AppIcon(Symbols.download_rounded, fill: 1);
          onTap = () => unawaited(updateProvider.startBackgroundDownload());
        } else {
          subtitle = Text(t.update.versionAvailable(version: latestVersion));
          trailing = const AppIcon(Symbols.chevron_right_rounded, fill: 1);
          onTap = () {
            final info = updateProvider.updateInfo;
            if (info != null) {
              unawaited(
                showUpdateAvailableDialog(
                  context,
                  info,
                  title: t.settings.updateAvailable,
                  dismissLabel: t.common.close,
                ),
              );
            }
          };
        }

      case UpdatePhase.error:
        leading = AppIcon(Symbols.error_rounded, fill: 1, color: theme.colorScheme.error);
        title = Text(t.update.retry);
        subtitle = Text(
          updateProvider.errorMessage ?? t.update.checkFailed,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        );
        trailing = const AppIcon(Symbols.chevron_right_rounded, fill: 1);
        onTap = updateProvider.desktopAsset != null
            ? () => unawaited(updateProvider.startBackgroundDownload())
            : () => unawaited(_checkForDesktopUpdates(updateProvider));

      case UpdatePhase.idle:
        leading = const AppIcon(Symbols.check_circle_rounded, fill: 1);
        title = Text(t.settings.checkForUpdates);
        trailing = const AppIcon(Symbols.chevron_right_rounded, fill: 1);
        onTap = () => unawaited(_checkForDesktopUpdates(updateProvider));
    }

    return SettingsGroup(
      title: t.settings.updates,
      children: [
        FocusableListTile(
          focusNode: _focusTracker.get(_kCheckForUpdates),
          leading: leading,
          title: title,
          subtitle: subtitle,
          trailing: trailing,
          onTap: onTap,
        ),
        _buildAutoCheckUpdatesOnStartupTile(),
        _buildAutoDownloadUpdatesTile(),
      ],
    );
  }

  Future<void> _checkForDesktopUpdates(UpdateProvider updateProvider) async {
    try {
      final settingsService = await settings.SettingsService.getInstance();
      final autoDownload = settingsService.read(settings.SettingsService.autoDownloadUpdates);
      final hasUpdate = await updateProvider.checkForUpdatesManually(autoDownload: autoDownload);
      if (!mounted) return;
      if (!hasUpdate) {
        showAppSnackBar(context, t.update.latestVersion);
      } else if (updateProvider.desktopAsset == null && updateProvider.updateInfo != null) {
        unawaited(
          showUpdateAvailableDialog(
            context,
            updateProvider.updateInfo!,
            title: t.settings.updateAvailable,
            dismissLabel: t.common.close,
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        showErrorSnackBar(context, t.update.checkFailed);
      }
    }
  }

  Widget _buildUpdateSection() {
    final updateProvider = Provider.of<UpdateProvider?>(context);
    if (updateProvider != null && updateProvider.isDesktopBackgroundUpdateSupported) {
      return _buildDesktopBackgroundUpdateSection(updateProvider);
    }

    if (UpdateService.useNativeUpdater) {
      return SettingsGroup(
        title: t.settings.updates,
        children: [
          SettingNavigationTile(
            focusNode: _focusTracker.get(_kCheckForUpdates),
            icon: Symbols.system_update_rounded,
            title: t.settings.checkForUpdates,
            onTap: () => UpdateService.checkForUpdatesNative(inBackground: false),
          ),
          _buildAutoCheckUpdatesOnStartupTile(),
        ],
      );
    }

    final hasUpdate = _updateInfo != null && _updateInfo!['hasUpdate'] == true;

    return SettingsGroup(
      title: t.settings.updates,
      children: [
        FocusableListTile(
          focusNode: _focusTracker.get(_kCheckForUpdates),
          leading: AppIcon(
            hasUpdate ? Symbols.system_update_rounded : Symbols.check_circle_rounded,
            fill: 1,
            color: hasUpdate ? Colors.orange : null,
          ),
          title: Text(hasUpdate ? t.settings.updateAvailable : t.settings.checkForUpdates),
          subtitle: hasUpdate ? Text(t.update.versionAvailable(version: _updateInfo!['latestVersion'])) : null,
          trailing: _isCheckingForUpdate
              ? const LoadingIndicatorBox(size: 24)
              : const AppIcon(Symbols.chevron_right_rounded, fill: 1),
          onTap: _isCheckingForUpdate
              ? null
              : () {
                  if (hasUpdate) {
                    _showUpdateDialog();
                  } else {
                    _checkForUpdates();
                  }
                },
        ),
        _buildAutoCheckUpdatesOnStartupTile(),
      ],
    );
  }

  Future<void> _showDownloadLocationDialog() async {
    final storageService = DownloadStorageService.instance;
    final isCustom = storageService.isUsingCustomPath();

    await showScopedDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(t.settings.downloads),
        content: Column(
          mainAxisSize: .min,
          crossAxisAlignment: .start,
          children: [
            Text(t.settings.downloadLocationDescription),
            const SizedBox(height: 16),
            FutureBuilder<String>(
              future: storageService.getCurrentDownloadPathDisplay(),
              builder: (context, snapshot) {
                return Text(
                  t.settings.currentPath(path: snapshot.data ?? '...'),
                  style: Theme.of(context).textTheme.bodySmall,
                );
              },
            ),
          ],
        ),
        actions: [
          if (isCustom)
            DialogActionButton(
              onPressed: () async {
                // Run the async work first, then pop — popping first leaves
                // setState inside _resetDownloadLocation racing against the
                // already-dismissed dialog (and any re-opened instance).
                await _resetDownloadLocation();
                if (dialogContext.mounted) Navigator.pop(dialogContext);
              },
              label: t.settings.resetToDefault,
            ),
          DialogActionButton(onPressed: () => Navigator.pop(dialogContext), label: t.common.cancel),
          DialogActionButton(
            onPressed: () async {
              final changed = await _selectDownloadLocation();
              if (changed && dialogContext.mounted) Navigator.pop(dialogContext);
            },
            label: t.settings.selectFolder,
            isPrimary: true,
          ),
        ],
      ),
    );
  }

  Future<bool> _selectDownloadLocation() async {
    final changed = await guardSettingsOperation<bool, DownloadStorageException>(
      context,
      operation: 'Download directory selection',
      body: () async {
        String? selectedPath;
        String pathType = 'file';

        if (Platform.isAndroid) {
          final safStorage = SafStorageService.instance;
          if (!safStorage.supportsDirectoryPicker) {
            showErrorSnackBar(context, t.settings.downloadLocationPickerUnavailable);
            return false;
          }
          selectedPath = await safStorage.pickDirectory();
          if (!mounted) return false;
          if (selectedPath != null) pathType = 'saf';
        } else {
          selectedPath = await FilePickerService.instance.getDirectoryPath(dialogTitle: t.settings.selectFolder);
          if (!mounted) return false;
        }
        if (selectedPath == null) return false;

        final writableChecker = widget.downloadDirectoryWritableChecker;
        if (pathType == 'file' && writableChecker != null) {
          final isWritable = await writableChecker(Directory(selectedPath));
          if (!mounted) return false;
          if (!isWritable) {
            showErrorSnackBar(context, t.settings.downloadLocationInvalid);
            return false;
          }
        }

        await context.read<DownloadProvider>().setDownloadLocation(path: selectedPath, pathType: pathType);
        if (!mounted) return false;

        // ignore: no-empty-block - setState triggers rebuild to reflect new download path
        setState(() {});
        showSuccessSnackBar(context, t.settings.downloadLocationChanged);
        return true;
      },
    );
    return changed ?? false;
  }

  Future<void> _resetDownloadLocation() async {
    await context.read<DownloadProvider>().resetDownloadLocation();

    if (mounted) {
      // ignore: no-empty-block - setState triggers rebuild to reflect reset path
      setState(() {});
      showAppSnackBar(context, t.settings.downloadLocationReset);
    }
  }

  Future<void> _showClearImageCacheDialog() async {
    final confirmed = await showConfirmDialog(
      context,
      title: t.settings.clearImageCache,
      message: t.settings.clearImageCacheDescription,
      confirmText: t.common.clear,
    );
    if (!confirmed) return;
    await _settingsService.clearImageCache();
    if (mounted) showSuccessSnackBar(context, t.settings.clearImageCacheSuccess);
  }

  Future<void> _showResetSettingsDialog() async {
    final confirmed = await showConfirmDialog(
      context,
      title: t.settings.resetSettings,
      message: t.settings.resetSettingsDescription,
      confirmText: t.common.reset,
      isDestructive: true,
    );
    if (!mounted || !confirmed) return;
    final previousRootConfiguration = SettingsMutationService.captureRootConfiguration();
    await context.read<DownloadProvider>().resetDownloadLocation();
    await _settingsService.resetAllSettings();
    if (!mounted) return;
    final failures = await const SettingsMutationService().applyStoredEffects(
      context,
      previousRootConfiguration: previousRootConfiguration,
    );
    if (!mounted) return;
    // Every pref is reset either way; only some runtime effect declined, so the
    // reset itself is not a failure — name what did not take.
    if (failures.isEmpty) {
      showSuccessSnackBar(context, t.settings.resetSettingsSuccess);
    } else {
      showErrorSnackBar(context, failures.first.display);
    }
  }

  Future<void> _handleExportSettings() async {
    await guardSettingsOperation<void, SettingsExportException>(
      context,
      operation: 'Settings export',
      body: () async {
        final path = await (widget.settingsExporter ?? SettingsExportService.exportToFile)();
        if (!mounted || path == null) return;
        showSuccessSnackBar(context, t.settings.exportSettingsSuccess);
      },
    );
  }

  Future<void> _showImportSettingsDialog() async {
    final confirmed = await showConfirmDialog(
      context,
      title: t.settings.importSettings,
      message: t.settings.importSettingsConfirm,
      confirmText: t.settings.importSettings,
    );
    if (!mounted || !confirmed) return;
    await _handleImportSettings();
  }

  Future<void> _handleImportSettings() async {
    await guardSettingsOperation<void, SettingsExportException>(
      context,
      operation: 'Settings import',
      body: () async {
        // The two typed import failures carry their own message, so they are
        // handled here instead of falling through to the generic guard.
        try {
          final previousRootConfiguration = SettingsMutationService.captureRootConfiguration();
          final result = await (widget.settingsImporter ?? SettingsExportService.importFromFile)();
          if (!mounted) return;
          if (result == null) return; // user cancelled file picker

          final hiddenLibrariesProvider = context.read<HiddenLibrariesProvider>();
          final librariesProvider = context.read<LibrariesProvider>();

          // Import wrote directly to SharedPreferences, bypassing `write`. Push
          // fresh values into active listenables before providers re-read settings.
          _settingsService.refreshListenables();
          await hiddenLibrariesProvider.refresh();
          unawaited(librariesProvider.refresh());
          if (!mounted) return;
          final failures = await const SettingsMutationService().applyStoredEffects(
            context,
            previousRootConfiguration: previousRootConfiguration,
          );

          if (!mounted) return;
          if (failures.isEmpty) {
            showSuccessSnackBar(context, t.settings.importSettingsSuccess);
          } else {
            showErrorSnackBar(context, failures.first.display);
          }
        } on NoUserSignedInException {
          if (mounted) showErrorSnackBar(context, t.settings.importSettingsNoUser);
        } on InvalidExportFileException {
          if (mounted) showErrorSnackBar(context, t.settings.importSettingsInvalidFile);
        }
      },
    );
  }

  Future<void> _checkForUpdates() async {
    setState(() => _isCheckingForUpdate = true);

    try {
      final updateInfo = await UpdateService.checkForUpdates();

      if (mounted) {
        setState(() {
          _updateInfo = updateInfo;
          _isCheckingForUpdate = false;
        });

        if (updateInfo == null || updateInfo['hasUpdate'] != true) {
          showAppSnackBar(context, t.update.latestVersion);
        } else {
          Provider.of<UpdateProvider?>(context, listen: false)?.recordDiscoveredUpdate(updateInfo);
          _showUpdateDialog();
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isCheckingForUpdate = false);
        showErrorSnackBar(context, t.update.checkFailed);
      }
    }
  }

  void _showUpdateDialog() {
    final updateInfo = _updateInfo;
    if (updateInfo == null) return;
    unawaited(
      showUpdateAvailableDialog(context, updateInfo, title: t.settings.updateAvailable, dismissLabel: t.common.close),
    );
  }
}
