import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../focus/locked_hub_controller.dart';
import '../../i18n/strings.g.dart';
import '../../library/local_library_client.dart';
import '../../media/ids.dart';
import '../../media/media_hub.dart';
import '../../media/media_item.dart';
import '../../media/media_kind.dart';
import '../../media/media_library.dart';
import '../../media/media_server_client.dart';
import '../../mixins/mounted_set_state_mixin.dart';
import '../../mixins/refreshable.dart';
import '../../mixins/tab_visibility_aware.dart';
import '../../providers/companion_remote_provider.dart';
import '../../providers/discover_provider.dart';
import '../../providers/hidden_libraries_provider.dart';
import '../../providers/libraries_provider.dart';
import '../../providers/multi_server_provider.dart';
import '../../providers/update_provider.dart';
import '../../providers/watch_state_store.dart';
import '../../services/companion_remote/lan_pairing_service.dart';
import '../../services/settings_service.dart';
import '../../session/app_session_controller.dart';
import '../../storage/mount_manager.dart';
import '../../storage/storage_mount.dart';
import '../../theme/mono_motion.dart';
import '../../theme/mono_tokens.dart';
import '../../theme/v3_surfaces.dart';
import '../../ttplay/ttplay_server_client.dart';
import '../../ttplay/ttplay_session_binder.dart';
import '../../utils/formatters.dart';
import '../../utils/hub_icons.dart';
import '../../utils/media_image_helper.dart';
import '../../utils/provider_extensions.dart';
import '../../utils/snackbar_helper.dart';
import '../../utils/update_dialog.dart';
import '../../utils/video_player_navigation.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/account_avatar.dart';
import '../../widgets/app_menu.dart';
import '../../widgets/companion_remote/remote_device_menu.dart';
import '../../widgets/hub_section.dart';
import '../../widgets/library_management_sheet.dart';
import '../../widgets/library_scan_controls.dart';
import '../../widgets/library_status_indicator.dart';
import '../../widgets/optimized_media_image.dart';
import '../../widgets/settings_builder.dart';
import '../auth/device_login_screen.dart';
import '../auth/account_qr_screen.dart';
import '../downloads/downloads_screen.dart';
import '../libraries/content_state_builder.dart';
import '../libraries/tabs/library_browse_tab.dart';
import '../main_screen.dart';
import '../media_detail_screen.dart';
import '../music/music_screen.dart';
import '../settings/settings_utils.dart';
import '../storage/lan_devices_screen.dart';
import '../storage/mount_edit_screen.dart';
import '../storage/mounts_screen.dart';

/// Returns true when [serverId] belongs to the primary local/cloud library
/// rather than an external media server (Emby / Jellyfin / Plex).
bool isPrimaryLibraryServerId(String? serverId) =>
    serverId == null || serverId == LocalLibraryClient.localServerId || serverId == TtplayServerClient.primaryServerId;

/// Phone-only primary library & discovery screen (`媒体库` tab).
class PhoneLibraryScreen extends StatefulWidget {
  const PhoneLibraryScreen({super.key});

  @override
  State<PhoneLibraryScreen> createState() => _PhoneLibraryScreenState();
}

class _PhoneLibraryScreenState extends State<PhoneLibraryScreen>
    with
        Refreshable,
        ManualRefreshable,
        FullRefreshable,
        TabVisibilityAware,
        FocusableTab,
        LibraryLoadable,
        MountedSetStateMixin {
  DiscoverProvider? _discover;
  MountManager? _mountManager;
  StreamSubscription<List<StorageMount>>? _mountsSub;
  List<StorageMount> _mounts = const [];
  bool _mountsLoaded = false;

  String? _selectedLibraryGlobalKey;
  bool _browseFiltersActive = false;
  bool _isManualRefreshing = false;
  bool _showingMusic = false;

  final GlobalKey _browseTabKey = GlobalKey();
  final GlobalKey _remoteMenuButtonKey = GlobalKey();
  final GlobalKey<AppMenuButtonState<String>> _moreMenuKey = GlobalKey();
  final HubFocusMemory _hubFocusMemory = HubFocusMemory();
  final PageController _continueController = PageController(viewportFraction: 1.0);
  int _continuePageIndex = 0;

  @override
  void initState() {
    super.initState();
    try {
      _discover = context.read<DiscoverProvider>();
      _discover?.addListener(_onDiscoverChanged);
      if (_discover != null && !_discover!.isLoadInFlight && _discover!.loadGeneration == 0) {
        unawaited(_discover!.load());
      }
    } on ProviderNotFoundException {
      _discover = null;
    }

    try {
      _mountManager = context.read<MountManager>();
      unawaited(_loadInitialMounts());
      _mountsSub = _mountManager!.registry.watch().listen((list) {
        if (!mounted) return;
        setState(() {
          _mounts = list;
          _mountsLoaded = true;
        });
      });
    } on ProviderNotFoundException {
      _mountManager = null;
      _mountsLoaded = true;
    }
  }

  Future<void> _loadInitialMounts() async {
    final manager = _mountManager;
    if (manager == null) return;
    try {
      final list = await manager.registry.list();
      if (!mounted) return;
      setState(() {
        _mounts = list;
        _mountsLoaded = true;
      });
    } catch (_) {
      if (mounted) setState(() => _mountsLoaded = true);
    }
  }

  @override
  void dispose() {
    _discover?.removeListener(_onDiscoverChanged);
    unawaited(_mountsSub?.cancel());
    _continueController.dispose();
    super.dispose();
  }

  void _onDiscoverChanged() {
    if (!mounted) return;
    setState(() {
      final onDeckLen = _primaryOnDeck().length;
      if (_continuePageIndex >= onDeckLen) {
        _continuePageIndex = 0;
      }
    });
  }

  @override
  void refresh() {
    final discover = _discover;
    if (discover == null) return;
    if (discover.refreshIfStale()) return;
    unawaited(discover.refreshContinueWatching());
  }

  @override
  Future<void> manualRefresh() async {
    if (_isManualRefreshing) return;
    setState(() => _isManualRefreshing = true);
    unawaited(triggerLocalToolbarIncrementalRefresh(context, source: '手机首页', syncCloudFirst: true));
    try {
      final librariesProvider = context.read<LibrariesProvider>();
      final discover = _discover;
      await Future.wait([librariesProvider.refresh(), if (discover != null) discover.load()]);
      if (!mounted) return;
      if (_browseTabKey.currentState case final Refreshable browse) {
        browse.refresh();
      }
    } finally {
      setStateIfMounted(() => _isManualRefreshing = false);
    }
  }

  @override
  void fullRefresh() {
    final discover = _discover;
    if (discover != null) {
      unawaited(discover.load());
    }
  }

  @override
  void primeRefresh() {
    final discover = _discover;
    if (discover == null || discover.isLoadInFlight) return;
    fullRefresh();
  }

  @override
  void onTabShown() {
    refresh();
  }

  @override
  void onTabHidden() {}

  @override
  void focusActiveTabIfReady() {}

  @override
  void loadLibraryByKey(String libraryGlobalKey) {
    if (!mounted) return;
    setState(() {
      _selectedLibraryGlobalKey = libraryGlobalKey;
      _browseFiltersActive = false;
    });
  }

  List<MediaItem> _primaryOnDeck() {
    final items = _discover?.onDeck ?? const [];
    return [
      for (final item in items)
        if (isPrimaryLibraryServerId(item.serverId)) item,
    ];
  }

  List<MediaHub> _primaryHubs() {
    final hubs = _discover?.hubs ?? const [];
    return [
      for (final hub in hubs)
        if (hub.items.isNotEmpty && isPrimaryLibraryServerId(hub.serverId)) hub,
    ];
  }

  bool _hasNoFileMounts({
    required bool isSelfHosted,
    required bool isCloudSyncing,
    required bool isLibrariesLoading,
    required List<MediaLibrary> visiblePrimaryLibraries,
  }) {
    if (_mountManager == null) return false;
    if (!_mountsLoaded) return false;
    if (isSelfHosted && (isCloudSyncing || isLibrariesLoading)) return false;
    return _mounts.isEmpty && (!isSelfHosted || visiblePrimaryLibraries.isEmpty);
  }

  Future<void> _openAddMediaSource() async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const MountEditScreen()));
  }

  Future<void> _openManageSources() async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const MountsScreen()));
  }

  MediaServerClient? _clientForItem(MediaItem item) {
    final serverId = item.serverId;
    if (serverId == null) return context.tryGetMediaClientForServer(null);
    return context.tryGetMediaClientForServer(ServerId(serverId));
  }

  Future<void> _handleLogout() async {
    final session = context.read<AppSessionController?>();
    final binder = context.read<TtplaySessionBinder?>();
    final selfHosted = session?.selfHostedSession;
    if (selfHosted == null) return;
    final summary = await binder?.pendingSummary();
    if (!mounted || session?.selfHostedSession?.accessToken != selfHosted.accessToken) return;
    final nick = selfHosted.nickname?.trim();
    final accountLabel = nick?.isNotEmpty == true ? nick! : selfHosted.username;
    final confirmed = await confirmCloudAccountSignOut(
      context,
      accountLabel: accountLabel,
      pendingRecords: summary?.records ?? 0,
      pendingMounts: summary?.mounts ?? 0,
    );
    if (!confirmed || !mounted || session?.selfHostedSession?.accessToken != selfHosted.accessToken) return;
    await session?.selectOfflineMode();
    await binder?.syncFromSession();
  }

  Future<void> _handleUpdateAction(UpdateProvider updateProvider) async {
    switch (updateProvider.phase) {
      case UpdatePhase.readyToRestart:
        await showRestartToUpdateDialog(context, updateProvider);
      case UpdatePhase.restarting:
        return;
      case UpdatePhase.downloading || UpdatePhase.extracting:
        MainScreenFocusScope.of(context, listen: false)?.openSettings?.call();
      case UpdatePhase.available || UpdatePhase.error:
        if (updateProvider.isDesktopBackgroundUpdateSupported && updateProvider.desktopAsset != null) {
          unawaited(updateProvider.startBackgroundDownload());
          if (mounted) showAppSnackBar(context, t.update.downloading);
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

  AppMenuItem<String>? _buildUpdateMenuItem(BuildContext context, UpdateProvider? updateProvider) {
    if (updateProvider == null || !updateProvider.hasVisibleUpdateEntry) return null;
    final colorScheme = Theme.of(context).colorScheme;
    final version = updateProvider.availableVersion;
    final versionLabel = (version != null && version.isNotEmpty) ? 'v$version' : null;
    return switch (updateProvider.phase) {
      UpdatePhase.readyToRestart => AppMenuItem<String>(
        value: 'app_update',
        icon: Symbols.restart_alt_rounded,
        foregroundColor: colorScheme.primary,
        label: t.update.restartToUpdate,
        subtitle: versionLabel,
      ),
      UpdatePhase.restarting => AppMenuItem<String>(
        value: 'app_update',
        icon: Symbols.restart_alt_rounded,
        label: t.update.restarting,
        enabled: false,
      ),
      UpdatePhase.downloading => AppMenuItem<String>(
        value: 'app_update',
        icon: Symbols.downloading_rounded,
        foregroundColor: colorScheme.primary,
        label: t.update.downloading,
        subtitle: updateProvider.downloadProgress != null
            ? '${(updateProvider.downloadProgress! * 100).round()}%'
            : versionLabel,
      ),
      UpdatePhase.extracting => AppMenuItem<String>(
        value: 'app_update',
        icon: Symbols.folder_zip_rounded,
        label: t.update.preparingUpdate,
        subtitle: versionLabel,
      ),
      UpdatePhase.available || UpdatePhase.error => AppMenuItem<String>(
        value: 'app_update',
        icon: Symbols.system_update_rounded,
        foregroundColor: colorScheme.primary,
        label: t.update.installUpdate,
        subtitle: versionLabel,
      ),
      UpdatePhase.idle || UpdatePhase.checking => null,
    };
  }

  List<AppMenuEntry<String>> _moreMenuEntries(BuildContext menuContext) {
    AppSessionController? appSession;
    LanPairingService? lan;
    UpdateProvider? updateProvider;
    CompanionRemoteProvider? companionRemote;
    try {
      appSession = Provider.of<AppSessionController?>(menuContext, listen: false);
    } on ProviderNotFoundException {
      appSession = null;
    }
    try {
      lan = Provider.of<LanPairingService?>(menuContext, listen: false);
    } on ProviderNotFoundException {
      lan = null;
    }
    try {
      updateProvider = Provider.of<UpdateProvider?>(menuContext, listen: false);
    } on ProviderNotFoundException {
      updateProvider = null;
    }
    try {
      companionRemote = Provider.of<CompanionRemoteProvider?>(menuContext, listen: false);
    } on ProviderNotFoundException {
      companionRemote = null;
    }

    final selfHosted = appSession?.selfHostedSession;
    final requestCount = lan?.incomingPairRequests.length ?? 0;
    final updateItem = _buildUpdateMenuItem(menuContext, updateProvider);

    return [
      if (selfHosted != null)
        AppMenuHeader<String>(
          icon: Symbols.dns_rounded,
          label: selfHosted.nickname ?? selfHosted.username,
          subtitle: t.session.menuModeSelfHostedSubtitle(
            user: selfHosted.username,
            server: (selfHosted.serverName?.isNotEmpty == true)
                ? selfHosted.serverName!
                : (Uri.tryParse(selfHosted.serverUrl)?.host ?? selfHosted.serverUrl),
          ),
        )
      else
        AppMenuHeader<String>(
          icon: Symbols.devices_rounded,
          label: '未登录',
          subtitle: t.session.menuModeOfflineSubtitle(device: lan?.deviceName ?? 'TTPlay'),
        ),
      const AppMenuDivider<String>(),
      if (PhoneAccountQrScreen.canAuthorize(selfHosted))
        const AppMenuItem<String>(
          value: 'scan_tv',
          icon: Symbols.qr_code_scanner_rounded,
          label: PhoneAccountQrScreen.menuLabel,
        )
      else if (selfHosted == null && appSession != null)
        const AppMenuItem<String>(value: 'self_hosted_login', icon: Symbols.login_rounded, label: '登录并同步'),
      ?updateItem,
      AppMenuItem<String>(value: 'refresh', icon: Symbols.refresh_rounded, label: t.common.refresh),
      AppMenuItem<String>(value: 'manage_sources', icon: Symbols.folder_rounded, label: '媒体源管理'),
      AppMenuItem<String>(
        value: 'manage_libraries',
        icon: Symbols.video_library_rounded,
        label: t.libraries.manageLibraries,
      ),
      if (companionRemote != null)
        AppMenuItem<String>(
          value: 'remote_devices',
          icon: companionRemote.hasActiveControlLink ? Symbols.cast_connected_rounded : Symbols.devices_rounded,
          label: t.companionRemote.remoteDevices,
        ),
      if (lan != null)
        AppMenuItem<String>(
          value: 'lan_devices',
          icon: Symbols.devices_other_rounded,
          label: t.sync.lanDevicesTitle,
          subtitle: requestCount > 0 ? t.sync.lanPairRequestBadge(count: requestCount) : null,
        ),
      if (selfHosted != null) ...[
        const AppMenuDivider<String>(),
        AppMenuItem<String>(value: 'logout', icon: Symbols.logout_rounded, label: t.common.logout),
      ],
    ];
  }

  Future<void> _handleMoreMenuAction(String value) async {
    switch (value) {
      case 'scan_tv':
        await PhoneAccountQrScreen.open(context);
      case 'app_update':
        UpdateProvider? updateProvider;
        try {
          updateProvider = context.read<UpdateProvider?>();
        } on ProviderNotFoundException {
          updateProvider = null;
        }
        if (updateProvider != null) {
          await _handleUpdateAction(updateProvider);
        }
      case 'refresh':
        await manualRefresh();
      case 'manage_sources':
        await _openManageSources();
      case 'manage_libraries':
        await showLibraryManagementSheet(context);
      case 'remote_devices':
        final btnCtx = _remoteMenuButtonKey.currentContext ?? context;
        await showRemoteDevicesStatusMenu(btnCtx);
      case 'lan_devices':
        await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const LanDevicesScreen()));
      case 'logout':
        await _handleLogout();
      case 'self_hosted_login':
        AppSessionController? appSession;
        TtplaySessionBinder? binder;
        try {
          appSession = context.read<AppSessionController?>();
        } on ProviderNotFoundException {
          appSession = null;
        }
        try {
          binder = context.read<TtplaySessionBinder?>();
        } on ProviderNotFoundException {
          binder = null;
        }
        final signedIn = await openAccountLogin(context);
        if (!mounted) return;
        if (signedIn == true || appSession?.isSelfHosted == true) {
          await binder?.syncFromSession(refreshExternalServers: true);
        }
    }
  }

  void _showBrowseOptions() {
    final tabState = _browseTabKey.currentState;
    if (tabState == null) return;
    (tabState as dynamic).showBrowseOptionsSheet();
  }

  @override
  Widget build(BuildContext context) {
    return SettingValueBuilder<bool>(
      pref: SettingsService.showHeroSection,
      builder: (context, _, _) => _buildScreen(context),
    );
  }

  Widget _buildScreen(BuildContext context) {
    final librariesProvider = context.watch<LibrariesProvider>();
    final hiddenLibrariesProvider = context.watch<HiddenLibrariesProvider>();
    final hiddenKeys = hiddenLibrariesProvider.hiddenLibraryKeys;

    AppSessionController? appSession;
    TtplaySessionBinder? binder;
    try {
      appSession = context.watch<AppSessionController?>();
    } on ProviderNotFoundException {
      appSession = null;
    }
    try {
      binder = context.watch<TtplaySessionBinder?>();
    } on ProviderNotFoundException {
      binder = null;
    }

    final isSelfHosted = appSession?.isSelfHosted == true;
    final isCloudSyncing = binder?.isCloudProjectionSyncing == true;
    final visiblePrimaryLibraries = librariesProvider.libraries
        .where((lib) => isPrimaryLibraryServerId(lib.serverId) && !hiddenKeys.contains(lib.globalKey))
        .toList(growable: false);

    final selectedLibrary = _selectedLibraryGlobalKey == null
        ? null
        : visiblePrimaryLibraries.where((lib) => lib.globalKey == _selectedLibraryGlobalKey).firstOrNull;
    if (_selectedLibraryGlobalKey != null && selectedLibrary == null && !librariesProvider.isLoading) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _selectedLibraryGlobalKey != null) {
          setState(() {
            _selectedLibraryGlobalKey = null;
            _browseFiltersActive = false;
          });
        }
      });
    }

    final noMounts = _hasNoFileMounts(
      isSelfHosted: isSelfHosted,
      isCloudSyncing: isCloudSyncing,
      isLibrariesLoading: librariesProvider.isLoading,
      visiblePrimaryLibraries: visiblePrimaryLibraries,
    );

    final showMusicTab = SettingsService.instanceOrNull?.read(SettingsService.showMusicTab) ?? true;
    if (showMusicTab && _showingMusic) {
      return Scaffold(
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              _buildTopBar(context, showStatus: false, showDownloads: true, selectedLibrary: null),
              const Expanded(child: MusicScreen(embedded: true)),
            ],
          ),
        ),
      );
    }

    if (noMounts) {
      return Scaffold(
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              _buildTopBar(context, showStatus: false, showDownloads: false, selectedLibrary: null),
              Expanded(child: _buildNoMountsEmptyState(context)),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _buildTopBar(context, showStatus: true, showDownloads: true, selectedLibrary: selectedLibrary),
            if (selectedLibrary != null) ...[
              if (visiblePrimaryLibraries.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2, bottom: 8),
                  child: _buildCategoryChipsRow(context, visiblePrimaryLibraries, selectedLibrary),
                ),
              Expanded(child: _buildSelectedCategoryBody(context, selectedLibrary)),
            ] else
              Expanded(
                child: _buildAllHomeBody(
                  context,
                  visiblePrimaryLibraries: visiblePrimaryLibraries,
                  isLibrariesLoading: librariesProvider.isLoading,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildTopBar(
    BuildContext context, {
    required bool showStatus,
    required bool showDownloads,
    required MediaLibrary? selectedLibrary,
  }) {
    final theme = Theme.of(context);
    final isPending =
        selectedLibrary != null &&
        (LocalLibraryClient.isPendingLibrary(selectedLibrary) || TtplayServerClient.isPendingLibrary(selectedLibrary));

    final showMusicToggle = SettingsService.instanceOrNull?.read(SettingsService.showMusicTab) ?? true;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
      child: Row(
        children: [
          Text('TTPlay', style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.3)),
          if (showMusicToggle) ...[
            const SizedBox(width: 10),
            Container(
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                color: tokens(context).surfaceElevated,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: tokens(context).outline),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final entry in [(label: '影视', music: false), (label: '音乐', music: true)])
                    GestureDetector(
                      onTap: () => setState(() => _showingMusic = entry.music),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: _showingMusic == entry.music ? theme.colorScheme.primary : Colors.transparent,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          entry.label,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: _showingMusic == entry.music ? theme.colorScheme.onPrimary : tokens(context).textMuted,
                            fontWeight: _showingMusic == entry.music ? FontWeight.w600 : FontWeight.w500,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(width: 8),
          Expanded(
            child: showStatus
                ? const Align(alignment: AlignmentDirectional.centerStart, child: LibraryStatusIndicator())
                : const SizedBox.shrink(),
          ),
          if (selectedLibrary != null && !isPending) ...[
            _TopAction(
              tooltip: t.libraries.libraryOptions,
              onPressed: _showBrowseOptions,
              badgeDot: _browseFiltersActive,
              child: const AppIcon(Symbols.tune_rounded, size: 20),
            ),
          ],
          if (showDownloads) ...[
            _TopAction(
              tooltip: t.navigation.downloads,
              onPressed: () =>
                  Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const DownloadsScreen())),
              child: const AppIcon(Symbols.download_rounded, size: 20),
            ),
          ],
          SizedBox.square(
            key: _remoteMenuButtonKey,
            dimension: 48,
            child: AppMenuButton<String>(
              key: _moreMenuKey,
              tooltip: '账号菜单',
              adaptiveSheet: true,
              anchorAlignment: AppMenuAnchorAlignment.end,
              icon: AccountAvatar(session: context.watch<AppSessionController?>()?.selfHostedSession, radius: 16),
              onSelected: (value) => unawaited(_handleMoreMenuAction(value)),
              entriesBuilder: _moreMenuEntries,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNoMountsEmptyState(BuildContext context) {
    final theme = Theme.of(context);
    final tTokens = tokens(context);
    return Stack(
      children: [
        const Positioned.fill(child: V3AmbientGlow(alignment: Alignment(0, -0.35), radius: 0.9, opacity: 0.14)),
        Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: tTokens.surface,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: tTokens.accentBorder),
                    boxShadow: [
                      BoxShadow(color: tTokens.accent.withValues(alpha: 0.22), blurRadius: 24, spreadRadius: 1),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: Image.asset(
                      'assets/ttplay_icon.png',
                      width: 72,
                      height: 72,
                      errorBuilder: (_, _, _) => Container(
                        width: 72,
                        height: 72,
                        decoration: BoxDecoration(
                          color: tTokens.surfaceElevated,
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Center(
                          child: AppIcon(Symbols.play_arrow_rounded, size: 40, fill: 1, color: tTokens.accent),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                Text(
                  '欢迎使用 TTPlay',
                  style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(
                  '暂未挂载任何文件源，添加后即可自动生成海报墙',
                  style: theme.textTheme.bodyMedium?.copyWith(color: tTokens.textMuted),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    for (final label in const ['本地/SMB', 'WebDAV', '网盘挂载'])
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: tTokens.surface,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: tTokens.outline),
                        ),
                        child: Text(label, style: theme.textTheme.labelSmall?.copyWith(color: tTokens.textMuted)),
                      ),
                  ],
                ),
                const SizedBox(height: 24),
                FilledButton.icon(
                  onPressed: () => unawaited(_openAddMediaSource()),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 14),
                    shape: const StadiumBorder(),
                  ),
                  icon: const AppIcon(Symbols.add_rounded, size: 20),
                  label: const Text('添加媒体源'),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildCategoryChipsRow(BuildContext context, List<MediaLibrary> libraries, MediaLibrary? selectedLibrary) {
    final theme = Theme.of(context);
    final tTokens = tokens(context);
    final scheme = theme.colorScheme;

    Widget chip({required String label, required bool selected, required VoidCallback onTap}) {
      return AnimatedContainer(
        duration: MonoMotion.fill(context),
        curve: MonoMotion.standard,
        decoration: ShapeDecoration(
          color: selected ? scheme.primary : tTokens.surface,
          shape: StadiumBorder(side: BorderSide(color: selected ? scheme.primary : tTokens.outline, width: 0.9)),
        ),
        clipBehavior: Clip.antiAlias,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
              child: Text(
                label,
                style: theme.textTheme.labelLarge?.copyWith(
                  color: selected ? scheme.onPrimary : tTokens.text,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return SizedBox(
      height: 36,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: [
          chip(
            label: '全部',
            selected: selectedLibrary == null,
            onTap: () {
              if (_selectedLibraryGlobalKey == null) return;
              setState(() {
                _selectedLibraryGlobalKey = null;
                _browseFiltersActive = false;
              });
            },
          ),
          for (final lib in libraries) ...[
            const SizedBox(width: 8),
            chip(
              label: lib.title,
              selected: selectedLibrary?.globalKey == lib.globalKey,
              onTap: () {
                if (_selectedLibraryGlobalKey == lib.globalKey) return;
                setState(() {
                  _selectedLibraryGlobalKey = lib.globalKey;
                  _browseFiltersActive = false;
                });
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildAllHomeBody(
    BuildContext context, {
    required List<MediaLibrary> visiblePrimaryLibraries,
    required bool isLibrariesLoading,
  }) {
    final onDeck = _primaryOnDeck();
    final hubs = _primaryHubs();
    final isLoading = (_discover?.isLoading ?? false) || isLibrariesLoading;
    final areHubsLoading = _discover?.areHubsLoading ?? false;
    final errorMessage = _discover?.errorMessage;
    final showHero = onDeck.isNotEmpty && context.settingsRead(SettingsService.showHeroSection);
    final bottomPadding = MediaQuery.paddingOf(context).bottom;

    return RefreshIndicator(
      onRefresh: manualRefresh,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          if (showHero)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: _buildContinueWatchingBanner(context, onDeck),
              ),
            ),
          if (visiblePrimaryLibraries.isNotEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.only(top: 2, bottom: 10),
                child: _buildCategoryChipsRow(context, visiblePrimaryLibraries, null),
              ),
            ),
          if (isLoading && onDeck.isEmpty && hubs.isEmpty)
            const SliverFillRemaining(hasScrollBody: false, child: Center(child: CircularProgressIndicator()))
          else if (errorMessage != null && onDeck.isEmpty && hubs.isEmpty)
            SliverErrorState(message: errorMessage, onRetry: () => unawaited(manualRefresh()))
          else ...[
            for (final hub in hubs)
              SliverToBoxAdapter(
                child: HubSection(
                  key: ValueKey('phone_hub_${hub.serverId ?? ''}_${hub.identifier ?? hub.id}'),
                  hub: hub,
                  focusMemory: _hubFocusMemory,
                  icon: hubIconFor(hub),
                  onRefresh: _discover?.updateItem,
                ),
              ),
            if (areHubsLoading && hubs.isEmpty)
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: Center(child: CircularProgressIndicator()),
                ),
              ),
            if (onDeck.isEmpty && hubs.isEmpty && !areHubsLoading)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AppIcon(Symbols.movie_rounded, size: 48, color: tokens(context).textMuted),
                        const SizedBox(height: 12),
                        Text(t.discover.noContentAvailable, style: Theme.of(context).textTheme.titleMedium),
                        const SizedBox(height: 6),
                        Text(
                          t.discover.addMediaToLibraries,
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: tokens(context).textMuted),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 16),
                        Wrap(
                          spacing: 12,
                          children: [
                            OutlinedButton.icon(
                              onPressed: () => unawaited(_openManageSources()),
                              icon: const AppIcon(Symbols.folder_rounded, size: 18),
                              label: const Text('管理媒体源'),
                            ),
                            FilledButton.tonalIcon(
                              onPressed: () => unawaited(manualRefresh()),
                              icon: const AppIcon(Symbols.refresh_rounded, size: 18),
                              label: Text(t.common.refresh),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
          SliverToBoxAdapter(child: SizedBox(height: 24 + bottomPadding)),
        ],
      ),
    );
  }

  Widget _buildContinueWatchingBanner(BuildContext context, List<MediaItem> onDeck) {
    final tTokens = tokens(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(tTokens.radiusLg),
          child: SizedBox(
            height: 190,
            child: PageView.builder(
              controller: _continueController,
              itemCount: onDeck.length,
              onPageChanged: (index) {
                if (!mounted) return;
                setState(() => _continuePageIndex = index);
              },
              itemBuilder: (context, index) => _buildContinueCard(context, onDeck[index]),
            ),
          ),
        ),
        if (onDeck.length > 1) ...[
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (int i = 0; i < onDeck.length.clamp(0, 8); i++)
                AnimatedContainer(
                  duration: tTokens.fast,
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  width: i == _continuePageIndex ? 16 : 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: i == _continuePageIndex ? Theme.of(context).colorScheme.primary : tTokens.outline,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildContinueCard(BuildContext context, MediaItem rawItem) {
    final item = context.withFreshWatchState(rawItem);
    final theme = Theme.of(context);
    final tTokens = tokens(context);
    final client = _clientForItem(item);
    final artPath = item.artPath ?? item.thumbPath;
    final isEpisode = item.kind == MediaKind.episode;
    final titleText = isEpisode ? (item.grandparentTitle ?? item.displayTitle) : item.displayTitle;
    final episodeSubtitle = (isEpisode && item.parentIndex != null && item.index != null)
        ? 'S${item.parentIndex}E${item.index} · ${item.title}'
        : null;
    final durationMs = item.durationMs ?? 0;
    final offsetMs = item.viewOffsetMs ?? 0;
    final progress = durationMs > 0 ? (offsetMs / durationMs).clamp(0.0, 1.0) : 0.0;
    final timeLabel = durationMs > 0
        ? '${formatDurationTimestamp(Duration(milliseconds: offsetMs))} / ${formatDurationTimestamp(Duration(milliseconds: durationMs))}'
        : null;

    return GestureDetector(
      onTap: () =>
          Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => MediaDetailScreen(metadata: item))),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Container(color: tTokens.surface),
          if (artPath != null && artPath.isNotEmpty)
            OptimizedMediaImage(
              client: client,
              imagePath: artPath,
              imageType: item.artPath != null ? ImageType.art : ImageType.poster,
              fit: BoxFit.cover,
            ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0x55000000), Color(0x33000000), Color(0xDD000000)],
                stops: [0.0, 0.45, 1.0],
              ),
            ),
          ),
          Positioned(
            top: 12,
            left: 14,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0x9E0E1015),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: const Color(0x2EFFFFFF), width: 0.8),
              ),
              child: Text(
                t.discover.continueWatching,
                style: theme.textTheme.labelSmall?.copyWith(color: Colors.white, fontWeight: FontWeight.w600),
              ),
            ),
          ),
          Positioned(
            left: 14,
            right: 70,
            bottom: 16,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  titleText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(color: Colors.white, fontWeight: FontWeight.w700),
                ),
                if (episodeSubtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    episodeSubtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(color: Colors.white70),
                  ),
                ],
                if (timeLabel != null) ...[
                  const SizedBox(height: 4),
                  Text(timeLabel, style: theme.textTheme.labelSmall?.copyWith(color: Colors.white70)),
                ],
              ],
            ),
          ),
          Positioned(
            right: 14,
            bottom: 18,
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                boxShadow: [BoxShadow(color: theme.colorScheme.primary.withValues(alpha: 0.42), blurRadius: 16)],
              ),
              child: Material(
                color: theme.colorScheme.primary,
                shape: const CircleBorder(),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => unawaited(navigateToVideoPlayer(context, metadata: item)),
                  child: SizedBox(
                    width: 44,
                    height: 44,
                    child: Center(
                      child: AppIcon(Symbols.play_arrow_rounded, fill: 1, size: 25, color: theme.colorScheme.onPrimary),
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (progress > 0)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 3.5,
                backgroundColor: Colors.white24,
                valueColor: AlwaysStoppedAnimation<Color>(theme.colorScheme.primary),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSelectedCategoryBody(BuildContext context, MediaLibrary selectedLibrary) {
    final canGroupByFolders = context.select<MultiServerProvider, bool>((provider) {
      if (selectedLibrary.isShared) return false;
      final serverId = serverIdOrNull(selectedLibrary.serverId);
      if (serverId == null) return false;
      return provider.getClientForServer(serverId)?.capabilities.folderGrouping ?? false;
    });

    return ClipRect(
      child: PrimaryScrollController.none(
        child: ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
          child: LibraryBrowseTab(
            key: _browseTabKey,
            library: selectedLibrary,
            canGroupByFolders: canGroupByFolders,
            isActive: true,
            suppressAutoFocus: true,
            onFiltersActiveChanged: (active) {
              if (_browseFiltersActive == active || !mounted) return;
              setState(() => _browseFiltersActive = active);
            },
          ),
        ),
      ),
    );
  }
}

class _TopAction extends StatelessWidget {
  const _TopAction({required this.tooltip, required this.onPressed, required this.child, this.badgeDot = false});

  final String tooltip;
  final VoidCallback onPressed;
  final Widget child;
  final bool badgeDot;

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        IconButton(
          tooltip: tooltip,
          onPressed: onPressed,
          icon: child,
          constraints: const BoxConstraints.tightFor(width: 48, height: 48),
          padding: EdgeInsets.zero,
        ),
        if (badgeDot)
          Positioned(
            top: 8,
            right: 8,
            child: IgnorePointer(
              child: Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(color: Theme.of(context).colorScheme.primary, shape: BoxShape.circle),
              ),
            ),
          ),
      ],
    );
  }
}
