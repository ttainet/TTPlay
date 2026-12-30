import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../i18n/strings.g.dart';
import '../../iptv/iptv_provider.dart';
import '../../library/library_repository.dart';
import '../../library/library_scan_service.dart';
import '../../library/library_settings.dart';
import '../../library/local_library_client.dart';
import '../../library_cloud/cloud_mount_mirror.dart';
import '../../media/stream_quality.dart';
import '../../navigation/navigation_tabs.dart';
import '../../profiles/active_profile_provider.dart';
import '../../providers/account_preferences_controller.dart';
import '../../providers/libraries_provider.dart';
import '../../providers/multi_server_provider.dart';
import '../../providers/theme_provider.dart';
import '../../providers/update_provider.dart';
import '../../services/background_work_diagnostics_service.dart';
import '../../services/dlna/dlna_receiver_service.dart';
import '../../services/donation_service.dart';
import '../../services/download_storage_service.dart';
import '../../services/keyboard_shortcuts_service.dart';
import '../../services/settings_mutation_service.dart';
import '../../services/settings_service.dart' as settings;
import '../../services/supporter/supporter_mode.dart';
import '../../services/supporter/supporter_service.dart';
import '../../services/update_service.dart';
import '../../storage/mount_manager.dart';
import '../../storage/storage_mount.dart';
import '../../theme/mono_tokens.dart';
import '../../theme/v3_surfaces.dart';
import '../../ttplay/ttplay_server_client.dart';
import '../../utils/formatters.dart';
import '../../utils/platform_detector.dart';
import '../../utils/quality_preset_labels.dart';
import '../../utils/snackbar_helper.dart';
import '../../utils/update_dialog.dart';
import '../../widgets/account_avatar.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/settings_builder.dart';
import '../auth/account_qr_screen.dart';
import '../auth/device_login_screen.dart';
import '../downloads/downloads_screen.dart';
import '../../aggregator/aggregator_provider.dart';
import '../aggregator/aggregator_sources_screen.dart';
import '../iptv/iptv_sources_screen.dart';
import '../profile/profile_detail_screen.dart';
import '../storage/desktop_sources_hub_screen.dart';
import '../storage/lan_devices_screen.dart';
import '../storage/library_preview_screen.dart';
import '../storage/mount_edit_screen.dart';
import '../storage/mounts_screen.dart';
import '../storage/scraper_settings_screen.dart';
import '../ttplay_admin/ttplay_admin_guard.dart';
import 'about_screen.dart';
import 'account_preferences_screen.dart';
import 'add_connection_screen.dart';
import 'appearance_settings_screen.dart';
import 'external_player_screen.dart';
import 'keyboard_shortcuts_screen.dart';
import 'logs_screen.dart';
import 'mpv_config_screen.dart';
import 'playback_settings_screen.dart';
import 'services_settings_screen.dart';
import 'settings_utils.dart';
import 'subtitle_styling_screen.dart';
import 'supporter_settings_tile.dart';
import 'theme_settings_screen.dart';

class _FlatSectionSpec {
  const _FlatSectionSpec({
    required this.id,
    required this.anchorLabel,
    required this.title,
    required this.icon,
    required this.items,
  });

  final String id;
  final String anchorLabel;
  final String title;
  final IconData icon;
  final List<_FlatItemSpec> items;
}

class _FlatItemSpec {
  const _FlatItemSpec({required this.keywords, required this.builder, this.isCustomCard = false});

  final String keywords;
  final Widget Function(BuildContext context) builder;
  final bool isCustomCard;
}

/// Flattened single-page desktop settings stream with sticky filter bar,
/// live match count, section scroll anchors with scrollspy, and whole-row toggles.
class DesktopFlatSettingsView extends StatefulWidget {
  const DesktopFlatSettingsView({
    super.key,
    required this.hasLibraries,
    required this.hasServerConnections,
    required this.keyboardService,
    required this.dlnaSupportedOverride,
    required this.backgroundWorkDiagnostics,
    required this.onChangeDownloadLocation,
    required this.onClearImageCache,
    required this.onResetSettings,
    required this.onExportSettings,
    required this.onImportSettings,
    required this.onOpenManageLibraries,
    required this.onOpenBackgroundDiagnostics,
    this.showUpdates = false,
    this.isCheckingForUpdate = false,
    this.updateInfo,
    this.onCheckForUpdates,
    this.onShowUpdateDialog,
    this.onCheckForDesktopUpdates,
  });

  final bool hasLibraries;
  final bool hasServerConnections;
  final KeyboardShortcutsService? keyboardService;
  final bool? dlnaSupportedOverride;
  final BackgroundWorkDiagnosticsService backgroundWorkDiagnostics;
  final VoidCallback onChangeDownloadLocation;
  final VoidCallback onClearImageCache;
  final VoidCallback onResetSettings;
  final VoidCallback onExportSettings;
  final VoidCallback onImportSettings;
  final VoidCallback onOpenManageLibraries;
  final Future<void> Function(BuildContext context) onOpenBackgroundDiagnostics;
  final bool showUpdates;
  final bool isCheckingForUpdate;
  final Map<String, dynamic>? updateInfo;
  final VoidCallback? onCheckForUpdates;
  final VoidCallback? onShowUpdateDialog;
  final Future<void> Function(UpdateProvider updateProvider)? onCheckForDesktopUpdates;

  @override
  State<DesktopFlatSettingsView> createState() => _DesktopFlatSettingsViewState();
}

class _DesktopFlatSettingsViewState extends State<DesktopFlatSettingsView> {
  static const List<String> _scraperLanguages = ['zh-CN', 'zh-TW', 'zh-HK', 'en-US', 'ja-JP', 'ko-KR'];

  final ScrollController _scrollController = ScrollController();
  final TextEditingController _filterController = TextEditingController();
  final GlobalKey _scrollViewportKey = GlobalKey();

  final Map<String, GlobalKey> _sectionKeys = {
    'account': GlobalKey(),
    'sources': GlobalKey(),
    'playback': GlobalKey(),
    'appearance': GlobalKey(),
    'scraper': GlobalKey(),
    'downloads': GlobalKey(),
    'diagnostics': GlobalKey(),
    'controls': GlobalKey(),
  };

  String _query = '';
  String _activeAnchorId = 'account';
  bool _programmaticScroll = false;

  String _scraperLang = ScraperSettings.defaultLanguage;
  int _unmatchedCount = 0;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _filterController.addListener(() {
      final next = _filterController.text;
      if (next != _query && mounted) {
        setState(() => _query = next);
      }
    });
    unawaited(_loadScraperAndCounts());
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _filterController.dispose();
    super.dispose();
  }

  T? _maybeRead<T>() {
    try {
      return Provider.of<T?>(context, listen: false);
    } on ProviderNotFoundException {
      return null;
    }
  }

  Future<void> _loadScraperAndCounts() async {
    final store = _maybeRead<LibrarySettingsStore>();
    final repo = _maybeRead<LibraryRepository>();
    String? loadedLang;
    int? loadedUnmatched;
    if (store != null) {
      try {
        final cfg = await store.loadScraper();
        loadedLang = cfg.language;
      } catch (_) {}
    }
    if (repo != null) {
      try {
        final counts = await repo.pendingCounts();
        loadedUnmatched = counts.unmatched;
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() {
      if (loadedLang != null) _scraperLang = loadedLang;
      if (loadedUnmatched != null) _unmatchedCount = loadedUnmatched;
    });
  }

  void _onScroll() {
    if (_programmaticScroll || !_scrollController.hasClients) return;
    final pos = _scrollController.position;
    if (pos.pixels >= pos.maxScrollExtent - 8) {
      for (final id in _sectionKeys.keys.toList().reversed) {
        if (_sectionKeys[id]?.currentContext != null) {
          if (_activeAnchorId != id && mounted) {
            setState(() => _activeAnchorId = id);
          }
          return;
        }
      }
    }

    final viewportBox =
        (_scrollViewportKey.currentContext?.findRenderObject() as RenderBox?) ??
        (context.findRenderObject() as RenderBox?);
    if (viewportBox == null || !viewportBox.attached) return;
    final viewportTop = viewportBox.localToGlobal(Offset.zero).dy + 32;

    String? bestId;
    for (final id in _sectionKeys.keys) {
      final ctx = _sectionKeys[id]?.currentContext;
      if (ctx == null) continue;
      final rb = ctx.findRenderObject() as RenderBox?;
      if (rb == null || !rb.attached) continue;
      final top = rb.localToGlobal(Offset.zero).dy;
      if (top <= viewportTop) {
        bestId = id;
      } else {
        bestId ??= id;
      }
    }
    if (bestId != null && bestId != _activeAnchorId && mounted) {
      setState(() => _activeAnchorId = bestId!);
    }
  }

  Future<void> _scrollToSection(String id) async {
    final key = _sectionKeys[id];
    final targetCtx = key?.currentContext;
    if (targetCtx == null) return;
    setState(() {
      _activeAnchorId = id;
      _programmaticScroll = true;
    });
    await Scrollable.ensureVisible(
      targetCtx,
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
      alignment: 0.02,
    );
    if (mounted) {
      setState(() => _programmaticScroll = false);
    }
  }

  void _pushPage(BuildContext context, {required String title, required WidgetBuilder builder}) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: RouteSettings(name: title),
        builder: builder,
      ),
    );
  }

  Future<void> _cycleScraperLanguage() async {
    final idx = _scraperLanguages.indexOf(_scraperLang);
    final next = _scraperLanguages[(idx + 1) % _scraperLanguages.length];
    final store = _maybeRead<LibrarySettingsStore>();
    final scans = _maybeRead<LibraryScanService>();
    if (store != null) {
      await store.setScraperLanguage(next);
      unawaited(scans?.scrapeLibrary(retryUnmatched: true, restart: true));
    }
    if (!mounted) return;
    setState(() => _scraperLang = next);
    showSuccessSnackBar(context, '首选刮削语言已切换为 ${_scraperLangLabel(next)}');
  }

  static String _scraperLangLabel(String code) => switch (code) {
    'zh-CN' => '简体中文 (zh-CN)',
    'zh-TW' => '繁體中文 (zh-TW)',
    'zh-HK' => '香港繁體 (zh-HK)',
    'en-US' => 'English (en-US)',
    'ja-JP' => '日本語 (ja-JP)',
    'ko-KR' => '한국어 (ko-KR)',
    _ => code,
  };

  static String _localeDisplayName(AppLocale locale) => switch (locale) {
    AppLocale.en => 'English',
    AppLocale.sv => 'Svenska',
    AppLocale.fr => 'Français',
    AppLocale.it => 'Italiano',
    AppLocale.nl => 'Nederlands',
    AppLocale.de => 'Deutsch',
    AppLocale.hu => 'Magyar',
    AppLocale.zh => '简体中文',
    AppLocale.zhHant => '繁體中文',
    AppLocale.ko => '한국어',
    AppLocale.es => 'Español',
    AppLocale.pt => 'Português',
    AppLocale.ja => '日本語',
    AppLocale.ru => 'Русский',
    AppLocale.pl => 'Polski',
    AppLocale.da => 'Dansk',
    AppLocale.nb => 'Norsk bokmål',
    AppLocale.bg => 'Български',
    AppLocale.tr => 'Türkçe',
    AppLocale.az => 'Azərbaycanca',
    AppLocale.kk => 'Қазақша',
    AppLocale.uz => 'Oʻzbekcha',
  };

  static String _subtitleLanguageLabel(settings.PreferredSubtitleLanguage pref) => switch (pref) {
    settings.PreferredSubtitleLanguage.auto => '自动',
    settings.PreferredSubtitleLanguage.zhHans => '简体中文',
    settings.PreferredSubtitleLanguage.zhHant => '繁体中文',
    settings.PreferredSubtitleLanguage.zh => '中文',
    settings.PreferredSubtitleLanguage.en => '英文',
    settings.PreferredSubtitleLanguage.ja => '日文',
    settings.PreferredSubtitleLanguage.off => '默认关闭',
  };

  List<_FlatSectionSpec> _buildSectionSpecs(BuildContext context) {
    final hasAccounts = _hasAccountPreferences(context);
    final storageService = DownloadStorageService.instance;
    final supporter = _maybeWatch<SupporterService>(context);
    final showThemeEditorLink =
        (supporterBuildMode != SupporterMode.off || !kReleaseMode) && (supporter?.isAvailable ?? false);

    return [
      _FlatSectionSpec(
        id: 'account',
        anchorLabel: '账号与同步',
        title: '账号与工作区概览',
        icon: Symbols.account_circle_rounded,
        items: [
          _FlatItemSpec(
            keywords: '账号 同步 登录 云端 工作区 扫码 片源 媒体库 退出',
            isCustomCard: true,
            builder: (ctx) => _buildAccountWorkspaceCard(ctx),
          ),
          if (supporterBuildMode == SupporterMode.iap)
            _FlatItemSpec(keywords: '支持者 会员 主题 supporter', builder: (_) => const SupporterSettingsTile())
          else if (DonationService.isEnabled)
            _FlatItemSpec(
              keywords: '赞赏 支持 开发者 donate',
              builder: (ctx) => _DesktopActionRow(
                icon: Symbols.favorite_rounded,
                title: t.settings.supportDeveloper,
                subtitle: t.settings.supportDeveloperDescription,
                actionLabel: '前往支持',
                onPressed: () async {
                  final url = Uri.parse(DonationService.donationUrl);
                  if (await canLaunchUrl(url)) {
                    await launchUrl(url, mode: LaunchMode.externalApplication);
                  }
                },
              ),
            ),
          if (widget.hasServerConnections)
            _FlatItemSpec(
              keywords: '服务 trakt seerr plex 连接 同步 services',
              builder: (ctx) => _DesktopActionRow(
                icon: Symbols.sync_rounded,
                title: t.settings.services,
                subtitle: t.settings.servicesDescription,
                actionLabel: '管理服务',
                onPressed: () =>
                    _pushPage(ctx, title: t.settings.services, builder: (_) => const ServicesSettingsScreen()),
              ),
            ),
          if (widget.hasServerConnections && hasAccounts)
            _FlatItemSpec(
              keywords: '账号偏好 连接 account preferences',
              builder: (ctx) {
                final accounts = ctx.select<AccountPreferencesController, List<dynamic>>((c) => c.accounts);
                return _DesktopActionRow(
                  icon: Symbols.manage_accounts_rounded,
                  title: t.accountPreferences.sectionTitle,
                  subtitle: accounts.length == 1
                      ? t.accountPreferences.hubSubtitleSingle(account: accounts.single.target.label)
                      : t.accountPreferences.hubSubtitleMultiple(count: accounts.length),
                  actionLabel: '查看设置',
                  onPressed: () => _pushPage(
                    ctx,
                    title: t.accountPreferences.sectionTitle,
                    builder: (_) => AccountPreferencesScreen(targets: [for (final a in accounts) a.target]),
                  ),
                );
              },
            ),
        ],
      ),
      _FlatSectionSpec(
        id: 'sources',
        anchorLabel: '片源与服务器',
        title: '片源与服务器',
        icon: Symbols.dns_rounded,
        items: [
          _FlatItemSpec(
            keywords: '片源 存储 挂载 网盘 夸克 阿里 115 123 smb webdav nas 本地',
            builder: (ctx) {
              final mountManager = _maybeRead<MountManager>();
              Widget buildRow(String subtitle) => _DesktopControlRow(
                icon: Symbols.hard_drive_rounded,
                title: '存储挂载（网盘 / NAS / 本地目录）',
                subtitle: subtitle,
                trailing: Wrap(
                  spacing: 6,
                  children: [
                    _DesktopPillButton(
                      label: '管理挂载',
                      onPressed: () => _pushPage(ctx, title: t.storage.title, builder: (_) => const MountsScreen()),
                    ),
                    _DesktopPillButton(
                      label: t.storage.addMount,
                      active: true,
                      onPressed: () =>
                          _pushPage(ctx, title: t.storage.addMount, builder: (_) => const MountEditScreen()),
                    ),
                  ],
                ),
              );
              if (mountManager == null) return buildRow(t.storage.description);
              return StreamBuilder<List<StorageMount>>(
                stream: mountManager.registry.watch(),
                builder: (context, snapshot) {
                  final allMounts = snapshot.data ?? const <StorageMount>[];
                  final originals = allMounts.where((m) => !m.id.startsWith('member:')).map((m) => m.id).toSet();
                  final visibleCount = allMounts
                      .where(
                        (m) =>
                            !(m.id.startsWith('member:') && m.kind == StorageKind.local) &&
                            !CloudMountMirror.isCloudMountId(m.id) &&
                            !originals.contains(m.configString('originalMountId')),
                      )
                      .length;
                  final sub = !snapshot.hasData
                      ? t.storage.description
                      : visibleCount > 0
                      ? '已挂载 $visibleCount 个存储源，支持网盘、SMB / WebDAV 与本地目录'
                      : '尚未添加存储挂载，支持网盘、SMB / WebDAV 与本地目录';
                  return buildRow(sub);
                },
              );
            },
          ),
          _FlatItemSpec(
            keywords: '外部服务器 emby jellyfin media server 连接 服务器',
            builder: (ctx) {
              final serverCount =
                  _maybeWatch<MultiServerProvider>(ctx)?.serverIds
                      .where((id) => id != LocalLibraryClient.localServerId && id != TtplayServerClient.primaryServerId)
                      .length ??
                  0;
              final sub = serverCount > 0
                  ? '已连接 $serverCount 台外部 Emby / Jellyfin 媒体服务器'
                  : '添加与管理外部 Emby / Jellyfin 媒体服务器连接';
              return _DesktopControlRow(
                icon: Symbols.dns_rounded,
                title: '外部媒体服务器（Emby / Jellyfin）',
                subtitle: sub,
                trailing: Wrap(
                  spacing: 6,
                  children: [
                    _DesktopPillButton(
                      label: '管理服务器',
                      onPressed: () =>
                          _pushPage(ctx, title: '添加外部服务器', builder: (_) => const ServerConnectionsScreen()),
                    ),
                    _DesktopPillButton(
                      label: t.connections.addConnection,
                      onPressed: () {
                        final profile = _maybeRead<ActiveProfileProvider>()?.active;
                        _pushPage(
                          ctx,
                          title: t.connections.addConnection,
                          builder: (_) => AddConnectionScreen(targetProfile: profile, mediaBrowserOnly: true),
                        );
                      },
                    ),
                  ],
                ),
              );
            },
          ),
          _FlatItemSpec(
            keywords: 'iptv 直播源 m3u txt epg 电视直播 频道',
            builder: (ctx) {
              final iptvCount = _maybeWatch<IptvProvider>(ctx)?.sources.length ?? 0;
              final sub = iptvCount > 0 ? '已配置 $iptvCount 个 IPTV 直播订阅源与节目单' : '管理本地或远程 M3U / TXT 直播源和 EPG 节目单';
              return _DesktopActionRow(
                icon: Symbols.live_tv_rounded,
                title: 'IPTV 直播源与 EPG',
                subtitle: sub,
                actionLabel: '管理直播源',
                onPressed: () => _pushPage(ctx, title: 'IPTV 直播源', builder: (_) => const IptvSourcesScreen()),
              );
            },
          ),
          _FlatItemSpec(
            keywords: '聚合源 点播 tvbox 多仓 单仓 采集 影视仓',
            builder: (ctx) {
              final aggCount = _maybeWatch<AggregatorProvider>(ctx)?.enabledSources.length ?? 0;
              final sub = aggCount > 0
                  ? '已启用 $aggCount 个聚合点播源（独立于媒体库，配置云端同步）'
                  : '管理 TVBox 多仓 / 单仓与标准采集点播源';
              return _DesktopActionRow(
                icon: Symbols.movie_filter_rounded,
                title: '聚合点播源（TVBox 多仓 / 采集接口）',
                subtitle: sub,
                actionLabel: '管理聚合源',
                onPressed: () => _pushPage(ctx, title: '管理聚合源', builder: (_) => const AggregatorSourcesScreen()),
              );
            },
          ),
          _FlatItemSpec(
            keywords: '片源 服务器 总览 工作台 hub',
            builder: (ctx) => _DesktopActionRow(
              icon: Symbols.hub_rounded,
              title: '片源与服务器总览工作台',
              subtitle: '在一个双标签总览页集中查看存储挂载、外部服务器与未匹配待纠偏数',
              actionLabel: '打开总览',
              onPressed: () => _pushPage(ctx, title: '片源与服务器', builder: (_) => const DesktopSourcesHubScreen()),
            ),
          ),
        ],
      ),
      _FlatSectionSpec(
        id: 'playback',
        anchorLabel: '播放与解码',
        title: '视频播放与解码',
        icon: Symbols.play_circle_rounded,
        items: [
          _FlatItemSpec(
            keywords: 'mpv hwdec d3d11 硬解 硬件解码 加速 解码 播放',
            builder: (_) => _DesktopSwitchRow(
              pref: settings.SettingsService.enableHardwareDecoding,
              icon: Symbols.hardware_rounded,
              title: t.settings.hardwareDecoding,
              subtitle: t.settings.hardwareDecodingDescription,
            ),
          ),
          if (Platform.isWindows)
            _FlatItemSpec(
              keywords: 'hdr 杜比视界 动态范围 色彩 映射 dolby vision',
              builder: (_) => _DesktopSwitchRow(
                pref: settings.SettingsService.matchDynamicRange,
                icon: Symbols.hdr_on_rounded,
                title: t.settings.matchDynamicRange,
                subtitle: t.settings.matchDynamicRangeDescription,
              ),
            ),
          if (Platform.isWindows || Platform.isMacOS)
            _FlatItemSpec(
              keywords: '帧率 刷新率 自适应 匹配 fps',
              builder: (_) => _DesktopSwitchRow(
                pref: settings.SettingsService.matchRefreshRate,
                icon: Symbols.display_settings_rounded,
                title: t.settings.matchRefreshRate,
                subtitle: t.settings.matchRefreshRateDescription,
              ),
            ),
          _FlatItemSpec(
            keywords: '画质 原画 4k 2k 超清 码率 清晰度 quality',
            builder: (ctx) => SettingValueBuilder<String>(
              pref: settings.SettingsService.streamQuality,
              builder: (ctx, quality, _) {
                const quickValues = [StreamQuality.original, '4k', 'super'];
                final isQuick = quickValues.contains(quality);
                return _DesktopControlRow(
                  icon: Symbols.high_quality_rounded,
                  title: t.streamQuality.localPreference,
                  subtitle: '当前偏好：${streamQualityName(quality)}',
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _DesktopSegmentedPills<String>(
                        selected: isQuick ? quality : '',
                        options: [for (final q in quickValues) (value: q, label: streamQualityName(q))],
                        onChanged: (v) => unawaited(
                          const SettingsMutationService().write(ctx, settings.SettingsService.streamQuality, v),
                        ),
                      ),
                      const SizedBox(width: 6),
                      _DesktopPillButton(
                        label: isQuick ? '更多' : streamQualityName(quality),
                        active: !isQuick,
                        onPressed: () async {
                          final picked = await showSelectionDialog<String>(
                            context: ctx,
                            title: t.streamQuality.localPreference,
                            currentValue: quality,
                            options: [
                              for (final id in [StreamQuality.original, ...StreamQuality.renditionOrder])
                                DialogOption(value: id, title: streamQualityName(id)),
                            ],
                          );
                          if (picked != null && ctx.mounted) {
                            await const SettingsMutationService().write(
                              ctx,
                              settings.SettingsService.streamQuality,
                              picked.value,
                            );
                          }
                        },
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
          if (PlatformDetector.supportsAudioPassthrough())
            _FlatItemSpec(
              keywords: '音频 源码 直通 dolby dts passthrough 功放',
              builder: (_) => _DesktopSwitchRow(
                pref: settings.SettingsService.audioPassthrough,
                icon: Symbols.surround_sound_rounded,
                title: t.settings.audioPassthrough,
                subtitle: t.settings.audioPassthroughDescription,
              ),
            ),
          _FlatItemSpec(
            keywords: '字幕 语言 首选 英文 中文 日文 subtitle language',
            builder: (ctx) => SettingValueBuilder<settings.PreferredSubtitleLanguage>(
              pref: settings.SettingsService.preferredSubtitleLanguage,
              builder: (ctx, prefLang, _) => _DesktopActionRow(
                icon: Symbols.translate_rounded,
                title: '首选字幕语言',
                subtitle: '当前：${_subtitleLanguageLabel(prefLang)}',
                actionLabel: _subtitleLanguageLabel(prefLang),
                onPressed: () async {
                  final picked = await showSelectionDialog<settings.PreferredSubtitleLanguage>(
                    context: ctx,
                    title: '首选字幕语言',
                    currentValue: prefLang,
                    options: [
                      for (final v in settings.PreferredSubtitleLanguage.values)
                        DialogOption(value: v, title: _subtitleLanguageLabel(v)),
                    ],
                  );
                  if (picked != null && ctx.mounted) {
                    await const SettingsMutationService().write(
                      ctx,
                      settings.SettingsService.preferredSubtitleLanguage,
                      picked.value,
                    );
                  }
                },
              ),
            ),
          ),
          _FlatItemSpec(
            keywords: '字幕 样式 字号 颜色 描边 位置 背景 预览 subtitle styling',
            builder: (ctx) => _DesktopActionRow(
              icon: Symbols.subtitles_rounded,
              title: t.settings.subtitleStyling,
              subtitle: '在剧照画面上实时调整字号、颜色、描边、位置与底色透明度',
              actionLabel: '字幕预览',
              accent: true,
              onPressed: () =>
                  _pushPage(ctx, title: t.screens.subtitleStyling, builder: (_) => const SubtitleStylingScreen()),
            ),
          ),
          _FlatItemSpec(
            keywords: 'mpv conf 外置播放器 高级 播放设置 跳过 片头 片尾',
            builder: (ctx) => _DesktopControlRow(
              icon: Symbols.tune_rounded,
              title: 'MPV 参数、外置播放器与高级播放选项',
              subtitle: '编辑 mpv.conf、第三方播放器、自动跳过片头片尾及音频同步配置',
              trailing: Wrap(
                spacing: 6,
                children: [
                  _DesktopPillButton(
                    label: 'MPV 配置',
                    onPressed: () => _pushPage(ctx, title: 'MPV 配置', builder: (_) => const MpvConfigScreen()),
                  ),
                  if (PlatformDetector.supportsExternalPlayers())
                    _DesktopPillButton(
                      label: '外置播放器',
                      onPressed: () => _pushPage(ctx, title: '外置播放器', builder: (_) => const ExternalPlayerScreen()),
                    ),
                  _DesktopPillButton(
                    label: '全部播放项',
                    onPressed: () =>
                        _pushPage(ctx, title: t.settings.videoPlayback, builder: (_) => const PlaybackSettingsScreen()),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
      _FlatSectionSpec(
        id: 'appearance',
        anchorLabel: '外观与常规',
        title: '外观、视图与常规',
        icon: Symbols.palette_rounded,
        items: [
          _FlatItemSpec(
            keywords: '主题 配色 影院深色 oled 清透浅色 跟随系统 皮肤 theme',
            builder: (ctx) {
              final themeProvider = _maybeWatch<ThemeProvider>(ctx);
              final mode = themeProvider?.themeMode ?? settings.ThemeMode.dark;
              return _DesktopControlRow(
                icon: Symbols.palette_rounded,
                title: '界面主题配色',
                subtitle: '即点即换全局主题，无需离开设置页',
                trailing: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _DesktopSegmentedPills<settings.ThemeMode>(
                      selected: mode,
                      options: const [
                        (value: settings.ThemeMode.oled, label: 'OLED 纯黑'),
                        (value: settings.ThemeMode.dark, label: '影院深色'),
                        (value: settings.ThemeMode.light, label: '清透浅色'),
                        (value: settings.ThemeMode.system, label: '系统'),
                      ],
                      onChanged: (m) =>
                          unawaited(const SettingsMutationService().write(ctx, settings.SettingsService.themeMode, m)),
                    ),
                    if (showThemeEditorLink)
                      _DesktopPillButton(
                        label: '更多',
                        onPressed: () =>
                            _pushPage(ctx, title: t.settings.theme, builder: (_) => const ThemeSettingsScreen()),
                      ),
                  ],
                ),
              );
            },
          ),
          _FlatItemSpec(
            keywords: '媒体库 视图 海报墙 详情列表 view mode grid list',
            builder: (ctx) => SettingValueBuilder<settings.ViewMode>(
              pref: settings.SettingsService.viewMode,
              builder: (ctx, viewMode, _) => _DesktopControlRow(
                icon: Symbols.view_list_rounded,
                title: t.settings.viewMode,
                subtitle: '控制媒体库浏览页默认采用海报墙还是双列详情列表',
                trailing: _DesktopSegmentedPills<settings.ViewMode>(
                  selected: viewMode,
                  options: [
                    (value: settings.ViewMode.grid, label: t.settings.gridView),
                    (value: settings.ViewMode.list, label: t.settings.listView),
                  ],
                  onChanged: (v) =>
                      unawaited(const SettingsMutationService().write(ctx, settings.SettingsService.viewMode, v)),
                ),
              ),
            ),
          ),
          _FlatItemSpec(
            keywords: '密度 网格 大小 海报数量 library density',
            builder: (ctx) => SettingValueBuilder<int>(
              pref: settings.SettingsService.libraryDensity,
              builder: (ctx, density, _) => _DesktopControlRow(
                icon: Symbols.grid_view_rounded,
                title: t.settings.libraryDensity,
                subtitle:
                    '当前档位：$density / 5（${density <= 2 ? t.settings.compact : (density >= 4 ? t.settings.comfortable : '均衡')}）',
                trailing: SizedBox(
                  width: 190,
                  child: Slider(
                    value: density.toDouble(),
                    min: 1,
                    max: 5,
                    divisions: 4,
                    onChanged: (v) =>
                        settings.SettingsService.instance.write(settings.SettingsService.libraryDensity, v.round()),
                  ),
                ),
              ),
            ),
          ),
          _FlatItemSpec(
            keywords: '防剧透 模糊 未看 剧照 spoiler',
            builder: (_) => _DesktopSwitchRow(
              pref: settings.SettingsService.hideSpoilers,
              icon: Symbols.visibility_off_rounded,
              title: t.settings.hideSpoilers,
              subtitle: t.settings.hideSpoilersDescription,
            ),
          ),
          _FlatItemSpec(
            keywords: '已看 标记 角标 watched indicator',
            builder: (_) => _DesktopSwitchRow(
              pref: settings.SettingsService.showWatchedIndicators,
              icon: Symbols.check_circle_rounded,
              title: t.settings.showWatchedIndicators,
              subtitle: t.settings.showWatchedIndicatorsDescription,
            ),
          ),
          _FlatItemSpec(
            keywords: '侧栏 固定 展开 sidebar open',
            builder: (_) => _DesktopSwitchRow(
              pref: settings.SettingsService.alwaysKeepSidebarOpen,
              icon: Symbols.dock_to_left_rounded,
              title: t.settings.alwaysKeepSidebarOpen,
              subtitle: t.settings.alwaysKeepSidebarOpenDescription,
            ),
          ),
          if (PlatformDetector.isDesktopOS())
            _FlatItemSpec(
              keywords: '全屏 启动 窗口 fullscreen',
              builder: (_) => _DesktopSwitchRow(
                pref: settings.SettingsService.startInFullscreen,
                icon: Symbols.fullscreen_rounded,
                title: t.settings.startInFullscreen,
                subtitle: t.settings.startInFullscreenDescription,
              ),
            ),
          _FlatItemSpec(
            keywords: '启动 默认页 语言 简体中文 常规 更多外观 startup locale',
            builder: (ctx) => SettingValueBuilder<NavigationTabId>(
              pref: settings.SettingsService.startupSection,
              builder: (ctx, startupId, _) {
                final tabLabel = allNavigationTabs.firstWhere((e) => e.id == startupId).getLabel();
                final localeName = _localeDisplayName(LocaleSettings.currentLocale);
                return _DesktopControlRow(
                  icon: Symbols.language_rounded,
                  title: '启动默认页、界面语言与更多外观',
                  subtitle: '启动首屏：$tabLabel · 界面语言：$localeName',
                  trailing: Wrap(
                    spacing: 6,
                    children: [
                      _DesktopPillButton(
                        label: tabLabel,
                        onPressed: () async {
                          final picked = await showSelectionDialog<NavigationTabId>(
                            context: ctx,
                            title: t.settings.startupSection,
                            currentValue: startupId,
                            options: [
                              for (final id in startupSectionTabs)
                                DialogOption(
                                  value: id,
                                  title: allNavigationTabs.firstWhere((e) => e.id == id).getLabel(),
                                ),
                            ],
                          );
                          if (picked != null && ctx.mounted) {
                            await const SettingsMutationService().write(
                              ctx,
                              settings.SettingsService.startupSection,
                              picked.value,
                            );
                          }
                        },
                      ),
                      _DesktopPillButton(
                        label: localeName,
                        onPressed: () async {
                          final picked = await showSelectionDialog<AppLocale>(
                            context: ctx,
                            title: t.settings.language,
                            currentValue: LocaleSettings.currentLocale,
                            options: [
                              for (final l in AppLocale.values) DialogOption(value: l, title: _localeDisplayName(l)),
                            ],
                          );
                          if (picked != null && ctx.mounted) {
                            await const SettingsMutationService().write(
                              ctx,
                              settings.SettingsService.appLocale,
                              picked.value,
                            );
                          }
                        },
                      ),
                      _DesktopPillButton(
                        label: '更多',
                        onPressed: () => _pushPage(
                          ctx,
                          title: t.settings.appearance,
                          builder: (_) => const AppearanceSettingsScreen(),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
      _FlatSectionSpec(
        id: 'scraper',
        anchorLabel: '刮削与元数据',
        title: '刮削与元数据',
        icon: Symbols.travel_explore_rounded,
        items: [
          _FlatItemSpec(
            keywords: '刮削 语言 首选 tmdb 元数据 scraper language',
            builder: (_) => _DesktopActionRow(
              icon: Symbols.translate_rounded,
              title: '首选刮削语言',
              subtitle: '优先拉取对应语言片名与海报元数据，切换后自动重刮未匹配条目',
              actionLabel: _scraperLangLabel(_scraperLang),
              onPressed: _cycleScraperLanguage,
            ),
          ),
          _FlatItemSpec(
            keywords: '未匹配 手动 纠偏 刮削 网关 api key unmatched',
            builder: (ctx) => _DesktopControlRow(
              icon: Symbols.travel_explore_rounded,
              title: '未自动匹配文件纠偏与刮削配置',
              subtitle: _unmatchedCount > 0
                  ? '当前有 $_unmatchedCount 个文件待手动指定片名与海报'
                  : t.storage.scraperSettingsDescription,
              trailing: Wrap(
                spacing: 6,
                children: [
                  if (_maybeRead<LibraryRepository>() != null)
                    _DesktopPillButton(
                      label: _unmatchedCount > 0 ? '去处理 ($_unmatchedCount)' : '人工纠偏',
                      active: _unmatchedCount > 0,
                      onPressed: () => _pushPage(
                        ctx,
                        title: t.storage.scanResults,
                        builder: (_) => LibraryPreviewScreen(initialTab: LibraryPreviewScreen.unmatchedTab),
                      ),
                    ),
                  _DesktopPillButton(
                    label: '刮削高级配置',
                    onPressed: () =>
                        _pushPage(ctx, title: t.storage.scraperSettings, builder: (_) => const ScraperSettingsScreen()),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
      _FlatSectionSpec(
        id: 'downloads',
        anchorLabel: '下载与互联',
        title: '离线下载与局域网互联',
        icon: Symbols.download_rounded,
        items: [
          if (!Platform.isIOS)
            _FlatItemSpec(
              keywords: '下载 目录 缓存 路径 位置 download location',
              builder: (ctx) => FutureBuilder<String>(
                future: storageService.getCurrentDownloadPathDisplay(),
                builder: (ctx, snap) => _DesktopControlRow(
                  icon: Symbols.folder_rounded,
                  title: storageService.isUsingCustomPath()
                      ? t.settings.downloadLocationCustom
                      : t.settings.downloadLocationDefault,
                  subtitle: snap.data ?? '...',
                  monospaceSubtitle: true,
                  trailing: Wrap(
                    spacing: 6,
                    children: [
                      _DesktopPillButton(
                        label: '管理下载',
                        onPressed: () =>
                            _pushPage(ctx, title: t.navigation.downloads, builder: (_) => const DownloadsScreen()),
                      ),
                      _DesktopPillButton(label: '更改目录', onPressed: widget.onChangeDownloadLocation),
                    ],
                  ),
                ),
              ),
            ),
          _FlatItemSpec(
            keywords: 'wifi 下载 限制 download wifi',
            builder: (_) => _DesktopSwitchRow(
              pref: settings.SettingsService.downloadOnWifiOnly,
              icon: Symbols.wifi_rounded,
              title: t.settings.downloadOnWifiOnly,
              subtitle: t.settings.downloadOnWifiOnlyDescription,
            ),
          ),
          _FlatItemSpec(
            keywords: '自动清理 已看 下载 remove watched',
            builder: (_) => _DesktopSwitchRow(
              pref: settings.SettingsService.autoRemoveWatchedDownloads,
              icon: Symbols.delete_sweep_rounded,
              title: t.settings.autoRemoveWatchedDownloads,
              subtitle: t.settings.autoRemoveWatchedDownloadsDescription,
            ),
          ),
          if (widget.backgroundWorkDiagnostics.isSupported)
            _FlatItemSpec(
              keywords: '后台 下载 诊断 权限 background',
              builder: (ctx) => ListenableBuilder(
                listenable: widget.backgroundWorkDiagnostics,
                builder: (ctx, _) => _DesktopActionRow(
                  icon: Symbols.info_rounded,
                  title: t.downloads.backgroundWarning.statusTile,
                  subtitle: widget.backgroundWorkDiagnostics.status.isHealthy
                      ? t.downloads.backgroundWarning.statusOk
                      : t.downloads.backgroundWarning.statusDegraded,
                  actionLabel: '检查状态',
                  onPressed: () => unawaited(widget.onOpenBackgroundDiagnostics(ctx)),
                ),
              ),
            ),
          _FlatItemSpec(
            keywords: '局域网 遥控 手机 推片 互联 companion remote lan',
            builder: (ctx) => SettingValueBuilder<bool>(
              pref: settings.SettingsService.enableCompanionRemoteServer,
              builder: (ctx, enabled, _) => _DesktopControlRow(
                icon: Symbols.phone_android_rounded,
                title: t.settings.companionRemoteServer,
                subtitle: t.settings.companionRemoteServerDescription,
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _DesktopPillButton(
                      label: t.sync.lanDevicesTitle,
                      onPressed: () =>
                          _pushPage(ctx, title: t.sync.lanDevicesTitle, builder: (_) => const LanDevicesScreen()),
                    ),
                    const SizedBox(width: 8),
                    Switch.adaptive(
                      value: enabled,
                      onChanged: (v) => unawaited(
                        const SettingsMutationService().write(
                          ctx,
                          settings.SettingsService.enableCompanionRemoteServer,
                          v,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (widget.dlnaSupportedOverride ?? DlnaReceiverService.isPlatformSupported())
            _FlatItemSpec(
              keywords: 'dlna 投屏 接收 手机 app',
              builder: (ctx) {
                final dlna = _maybeWatch<DlnaReceiverService>(ctx);
                final name = dlna?.friendlyName;
                final sub = (dlna != null && dlna.isRunning && name != null && name.isNotEmpty)
                    ? '允许手机 App（斗鱼、B站等）投屏到本设备 · 设备名：$name'
                    : '允许手机 App（斗鱼、B站等）投屏到本设备';
                return _DesktopSwitchRow(
                  pref: settings.SettingsService.enableDlnaReceiver,
                  icon: Symbols.cast_rounded,
                  title: 'DLNA 投屏接收',
                  subtitle: sub,
                );
              },
            ),
        ],
      ),
      _FlatSectionSpec(
        id: 'diagnostics',
        anchorLabel: '日志与调试',
        title: '日志与调试',
        icon: Symbols.bug_report_rounded,
        items: [
          _FlatItemSpec(
            keywords: '日志 运行日志 查看 诊断 导出 logs view',
            builder: (ctx) => _DesktopActionRow(
              icon: Symbols.article_rounded,
              title: t.settings.viewLogs,
              subtitle: t.settings.viewLogsDescription,
              actionLabel: '查看日志',
              onPressed: () => _pushPage(ctx, title: t.settings.viewLogs, builder: (_) => const LogsScreen()),
            ),
          ),
          _FlatItemSpec(
            keywords: '调试 日志 debug logging',
            builder: (_) => _DesktopSwitchRow(
              pref: settings.SettingsService.enableDebugLogging,
              icon: Symbols.bug_report_rounded,
              title: t.settings.debugLogging,
              subtitle: t.settings.debugLoggingDescription,
            ),
          ),
          _FlatItemSpec(
            keywords: '崩溃 上报 异常 crash reporting',
            builder: (_) => _DesktopSwitchRow(
              pref: settings.SettingsService.crashReporting,
              icon: Symbols.monitoring_rounded,
              title: t.settings.crashReporting,
              subtitle: t.settings.crashReportingDescription,
            ),
          ),
          _FlatItemSpec(
            keywords: '性能 监控 浮窗 帧率 overlay performance',
            builder: (_) => _DesktopSwitchRow(
              pref: settings.SettingsService.autoHidePerformanceOverlay,
              icon: Symbols.speed_rounded,
              title: t.settings.autoHidePerformanceOverlay,
              subtitle: t.settings.autoHidePerformanceOverlayDescription,
            ),
          ),
        ],
      ),
      _FlatSectionSpec(
        id: 'controls',
        anchorLabel: '控制与关于',
        title: '控制、更新与关于',
        icon: Symbols.tune_rounded,
        items: [
          if (widget.keyboardService != null)
            _FlatItemSpec(
              keywords: '快捷键 热键 键盘 keyboard shortcuts',
              builder: (ctx) => _DesktopActionRow(
                icon: Symbols.keyboard_rounded,
                title: t.settings.videoPlayerControls,
                subtitle: t.settings.keyboardShortcutsDescription,
                actionLabel: '编辑快捷键',
                onPressed: () => _pushPage(
                  ctx,
                  title: t.settings.videoPlayerControls,
                  builder: (_) => KeyboardShortcutsScreen(keyboardService: widget.keyboardService!),
                ),
              ),
            ),
          if (widget.keyboardService != null)
            _FlatItemSpec(
              keywords: '方向键 遥控 导航 播放器 navigation',
              builder: (_) => _DesktopSwitchRow(
                pref: settings.SettingsService.videoPlayerNavigationEnabled,
                icon: Symbols.gamepad_rounded,
                title: t.settings.videoPlayerNavigation,
                subtitle: t.settings.videoPlayerNavigationDescription,
              ),
            ),
          if (!PlatformDetector.isTVDevice())
            _FlatItemSpec(
              keywords: 'tv 电视 强制 模式 遥控 客厅 force tv mode',
              builder: (_) => _DesktopSwitchRow(
                pref: settings.SettingsService.forceTvMode,
                icon: Symbols.tv_rounded,
                title: t.settings.forceTvMode,
                subtitle: t.settings.forceTvModeDescription,
              ),
            ),
          _FlatItemSpec(
            keywords: '导出 导入 备份 恢复 json',
            builder: (_) => _DesktopControlRow(
              icon: Symbols.backup_rounded,
              title: '配置导出与备份恢复',
              subtitle: '将偏好设置保存为 JSON 备份或从本地恢复',
              trailing: Wrap(
                spacing: 6,
                children: [
                  _DesktopPillButton(label: '导出', onPressed: widget.onExportSettings),
                  _DesktopPillButton(label: '导入', onPressed: widget.onImportSettings),
                ],
              ),
            ),
          ),
          _FlatItemSpec(
            keywords: '清理 图片缓存 重置 reset cache',
            builder: (_) => _DesktopControlRow(
              icon: Symbols.cleaning_services_rounded,
              title: '缓存清理与重置',
              subtitle: '清理海报缓存或将全部设置恢复出厂默认值',
              trailing: Wrap(
                spacing: 6,
                children: [
                  _DesktopPillButton(label: '清理缓存', onPressed: widget.onClearImageCache),
                  _DesktopPillButton(label: '重置设置', onPressed: widget.onResetSettings),
                ],
              ),
            ),
          ),
          ..._buildDesktopUpdateItems(context),
          _FlatItemSpec(
            keywords: '关于 版本 ttplay about',
            builder: (ctx) => _DesktopActionRow(
              icon: Symbols.info_rounded,
              title: t.settings.about,
              subtitle: t.settings.aboutDescription,
              actionLabel: '查看详情',
              onPressed: () => _pushPage(ctx, title: t.settings.about, builder: (_) => const AboutScreen()),
            ),
          ),
        ],
      ),
    ];
  }

  List<_FlatItemSpec> _buildDesktopUpdateItems(BuildContext context) {
    if (!widget.showUpdates) return const [];
    final updateProvider = _maybeWatch<UpdateProvider>(context);

    if (updateProvider != null && updateProvider.isDesktopBackgroundUpdateSupported) {
      return [
        _FlatItemSpec(
          keywords: '更新 检查 版本 下载 重启 update check',
          builder: (ctx) => _buildDesktopBackgroundUpdateRow(ctx, updateProvider),
        ),
        _FlatItemSpec(
          keywords: '更新 自动 检查 启动 通知 auto update',
          builder: (_) => _DesktopSwitchRow(
            pref: settings.SettingsService.autoCheckUpdatesOnStartup,
            icon: Symbols.notifications_active_rounded,
            title: t.settings.autoCheckUpdatesOnStartup,
            subtitle: t.settings.autoCheckUpdatesOnStartupDescription,
          ),
        ),
        _FlatItemSpec(
          keywords: '更新 自动 后台 下载 download update',
          builder: (_) => _DesktopSwitchRow(
            pref: settings.SettingsService.autoDownloadUpdates,
            icon: Symbols.cloud_download_rounded,
            title: t.settings.autoDownloadUpdates,
            subtitle: t.settings.autoDownloadUpdatesDescription,
          ),
        ),
      ];
    }

    if (UpdateService.useNativeUpdater) {
      return [
        _FlatItemSpec(
          keywords: '更新 检查 版本 update check',
          builder: (_) => _DesktopActionRow(
            icon: Symbols.system_update_rounded,
            title: t.settings.checkForUpdates,
            subtitle: '通过系统更新组件检查最新版本',
            actionLabel: t.settings.checkForUpdates,
            onPressed: () => UpdateService.checkForUpdatesNative(inBackground: false),
          ),
        ),
        _FlatItemSpec(
          keywords: '更新 自动 检查 启动 通知 auto update',
          builder: (_) => _DesktopSwitchRow(
            pref: settings.SettingsService.autoCheckUpdatesOnStartup,
            icon: Symbols.notifications_active_rounded,
            title: t.settings.autoCheckUpdatesOnStartup,
            subtitle: t.settings.autoCheckUpdatesOnStartupDescription,
          ),
        ),
      ];
    }

    final hasUpdate = widget.updateInfo != null && widget.updateInfo!['hasUpdate'] == true;
    final latestVersion = (widget.updateInfo?['latestVersion'] as String?) ?? '';
    return [
      _FlatItemSpec(
        keywords: '更新 检查 版本 update check',
        builder: (_) => _DesktopControlRow(
          icon: hasUpdate ? Symbols.system_update_rounded : Symbols.check_circle_rounded,
          iconColor: hasUpdate ? Colors.orange : null,
          title: hasUpdate ? t.settings.updateAvailable : t.settings.checkForUpdates,
          subtitle: hasUpdate ? t.update.versionAvailable(version: latestVersion) : '检查是否有新的客户端版本可用',
          trailing: _DesktopPillButton(
            label: hasUpdate ? t.update.viewRelease : t.settings.checkForUpdates,
            active: hasUpdate,
            loading: widget.isCheckingForUpdate,
            enabled: !widget.isCheckingForUpdate,
            onPressed: () {
              if (hasUpdate) {
                widget.onShowUpdateDialog?.call();
              } else {
                widget.onCheckForUpdates?.call();
              }
            },
          ),
        ),
      ),
      _FlatItemSpec(
        keywords: '更新 自动 检查 启动 通知 auto update',
        builder: (_) => _DesktopSwitchRow(
          pref: settings.SettingsService.autoCheckUpdatesOnStartup,
          icon: Symbols.notifications_active_rounded,
          title: t.settings.autoCheckUpdatesOnStartup,
          subtitle: t.settings.autoCheckUpdatesOnStartupDescription,
        ),
      ),
    ];
  }

  Widget _buildDesktopBackgroundUpdateRow(BuildContext context, UpdateProvider updateProvider) {
    final th = maybeTokens(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final phase = updateProvider.phase;
    final latestVersion = (updateProvider.updateInfo?['latestVersion'] as String?) ?? '';

    switch (phase) {
      case UpdatePhase.readyToRestart:
        final readyVersion = updateProvider.readyVersion ?? latestVersion;
        return _DesktopControlRow(
          icon: Symbols.restart_alt_rounded,
          iconColor: theme.colorScheme.primary,
          title: t.update.restartToUpdate,
          subtitle: t.update.readyToRestart(version: readyVersion),
          trailing: _DesktopPillButton(
            label: t.update.restartToUpdate,
            active: true,
            onPressed: () => unawaited(showRestartToUpdateDialog(context, updateProvider)),
          ),
        );

      case UpdatePhase.restarting:
        return _DesktopControlRow(
          icon: Symbols.restart_alt_rounded,
          iconColor: theme.colorScheme.primary,
          title: t.update.restarting,
          subtitle: t.update.preparingUpdate,
          trailing: _DesktopPillButton(label: t.update.restarting, loading: true, enabled: false, onPressed: () {}),
        );

      case UpdatePhase.downloading:
        final progress = updateProvider.downloadProgress;
        final received = ByteFormatter.formatBytes(updateProvider.receivedBytes);
        final total = updateProvider.totalBytes;
        final progressLabel = (total != null && total > 0 && progress != null)
            ? '$received / ${ByteFormatter.formatBytes(total)} (${(progress * 100).round()}%)'
            : (updateProvider.receivedBytes > 0 ? received : '');
        return _DesktopControlRow(
          icon: Symbols.downloading_rounded,
          title: t.update.downloading,
          subtitle: '',
          subtitleWidget: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(value: progress, minHeight: 5),
              ),
              if (progressLabel.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  progressLabel,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontSize: 11.5,
                    color: th?.textMuted ?? scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
          trailing: _DesktopPillButton(label: t.common.cancel, onPressed: updateProvider.cancelDownload),
        );

      case UpdatePhase.extracting:
        return _DesktopControlRow(
          icon: Symbols.folder_zip_rounded,
          title: t.update.preparingUpdate,
          subtitle: latestVersion.isNotEmpty ? t.update.versionAvailable(version: latestVersion) : t.update.extracting,
          trailing: _DesktopPillButton(label: t.update.preparingUpdate, loading: true, enabled: false, onPressed: () {}),
        );

      case UpdatePhase.checking:
        return _DesktopControlRow(
          icon: Symbols.system_update_rounded,
          title: t.settings.checkForUpdates,
          subtitle: '正在检查是否有新的客户端版本…',
          trailing: _DesktopPillButton(
            label: t.settings.checkForUpdates,
            loading: true,
            enabled: false,
            onPressed: () {},
          ),
        );

      case UpdatePhase.available:
        final hasAsset = updateProvider.desktopAsset != null;
        return _DesktopControlRow(
          icon: Symbols.system_update_rounded,
          iconColor: Colors.orange,
          title: t.settings.updateAvailable,
          subtitle: hasAsset
              ? '${t.update.versionAvailable(version: latestVersion)} · ${t.update.downloadInBackground}'
              : t.update.versionAvailable(version: latestVersion),
          trailing: _DesktopPillButton(
            label: hasAsset ? t.update.downloadInBackground : t.update.viewRelease,
            active: true,
            onPressed: () {
              if (hasAsset) {
                unawaited(updateProvider.startBackgroundDownload());
              } else {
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
              }
            },
          ),
        );

      case UpdatePhase.error:
        return _DesktopControlRow(
          icon: Symbols.error_rounded,
          iconColor: theme.colorScheme.error,
          title: t.update.retry,
          subtitle: updateProvider.errorMessage ?? t.update.checkFailed,
          trailing: _DesktopPillButton(
            label: t.update.retry,
            danger: true,
            onPressed: () {
              if (updateProvider.desktopAsset != null) {
                unawaited(updateProvider.startBackgroundDownload());
              } else if (widget.onCheckForDesktopUpdates != null) {
                unawaited(widget.onCheckForDesktopUpdates!(updateProvider));
              }
            },
          ),
        );

      case UpdatePhase.idle:
        return _DesktopControlRow(
          icon: Symbols.check_circle_rounded,
          title: t.settings.checkForUpdates,
          subtitle: '检查是否有新的客户端版本可用',
          trailing: _DesktopPillButton(
            label: t.settings.checkForUpdates,
            onPressed: () {
              if (widget.onCheckForDesktopUpdates != null) {
                unawaited(widget.onCheckForDesktopUpdates!(updateProvider));
              }
            },
          ),
        );
    }
  }

  bool _hasAccountPreferences(BuildContext context) {
    try {
      return context.select<AccountPreferencesController, bool>((c) => c.accounts.isNotEmpty);
    } on ProviderNotFoundException {
      return false;
    }
  }

  T? _maybeWatch<T>(BuildContext context) {
    try {
      return context.watch<T?>();
    } on ProviderNotFoundException {
      return null;
    }
  }

  Widget _buildAccountWorkspaceCard(BuildContext context) {
    final th = maybeTokens(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final controller = maybeWatchAppSession(context);
    final session = controller?.selfHostedSession;
    final binder = maybeWatchTtplayBinder(context);
    final syncing = binder?.isCloudProjectionSyncing == true;
    final conflict = binder?.lastMatchConflict;
    final name = session?.nickname?.trim();
    int libCount = 0;
    try {
      libCount = context.select<LibrariesProvider, int>((p) => p.libraries.length);
    } on ProviderNotFoundException {
      libCount = 0;
    }

    final displayName = session == null
        ? (controller?.renewalName ?? '当前为本地免登录模式')
        : (name?.isNotEmpty == true ? name! : session.username);
    final statusLabel = syncing
        ? '同步中…'
        : (session == null ? '本地模式' : (conflict != null ? '待处理 · $libCount 个媒体库' : '已同步 · $libCount 个媒体库'));
    final statusColor = syncing
        ? (th?.info ?? scheme.primary)
        : (session == null
              ? (th?.textMuted ?? scheme.onSurfaceVariant)
              : (conflict != null ? (th?.warn ?? Colors.amber) : (th?.good ?? Colors.green)));

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: th?.surface ?? scheme.surface,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: th?.outline ?? scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              AccountAvatar(session: session, radius: 21),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          displayName,
                          style: theme.textTheme.titleSmall?.copyWith(fontSize: 15.5, fontWeight: FontWeight.w700),
                        ),
                        V3StatusPill(label: statusLabel, color: statusColor),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      session == null
                          ? '无需强制登录即可管理本地与网盘媒体库；登录云端可跨设备对齐进度'
                          : (conflict ?? binder?.syncStatus ?? session.username),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(color: th?.textMuted ?? scheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              if (session != null) ...[
                const SizedBox(width: 12),
                _DesktopPillButton(
                  icon: Symbols.sync_rounded,
                  label: syncing ? '同步中…' : '立即同步',
                  active: true,
                  loading: syncing,
                  enabled: !syncing && controller?.isBusy != true,
                  onPressed: () => unawaited(binder?.syncCloudProjection(refreshConfig: true)),
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          Divider(height: 1, color: th?.outline ?? scheme.outlineVariant),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (session == null || binder?.needsReauthentication == true || binder?.needsLibraryKey == true)
                      _DesktopPillButton(
                        icon: Symbols.qr_code_scanner_rounded,
                        label: session == null ? '登录 / 扫码授权' : '重新扫码授权',
                        active: session == null,
                        onPressed: () async {
                          final ok = await openAccountLogin(context);
                          if (ok == true) await binder?.syncFromSession(awaitCloudSync: false);
                        },
                      ),
                    if (PlatformDetector.isMobile(context) && PhoneAccountQrScreen.canAuthorize(session))
                      _DesktopPillButton(
                        icon: Symbols.qr_code_scanner_rounded,
                        label: '扫一扫授权大屏',
                        onPressed: () => unawaited(PhoneAccountQrScreen.open(context)),
                      ),
                    _DesktopPillButton(
                      icon: Symbols.dns_rounded,
                      label: '片源与服务器',
                      onPressed: () =>
                          _pushPage(context, title: '片源与服务器', builder: (_) => const DesktopSourcesHubScreen()),
                    ),
                    if (widget.hasLibraries)
                      _DesktopPillButton(
                        icon: Symbols.video_library_rounded,
                        label: t.libraries.manageLibraries,
                        onPressed: widget.onOpenManageLibraries,
                      ),
                  ],
                ),
              ),
              if (session != null && controller != null) ...[
                const SizedBox(width: 8),
                _DesktopPillButton(
                  icon: Symbols.logout_rounded,
                  label: '退出当前云账号',
                  danger: true,
                  enabled: !controller.isBusy,
                  onPressed: () async {
                    final summary = await binder?.pendingSummary();
                    if (!context.mounted || controller.selfHostedSession?.accessToken != session.accessToken) return;
                    final confirmed = await confirmCloudAccountSignOut(
                      context,
                      accountLabel: displayName,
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
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final th = maybeTokens(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final allSections = _buildSectionSpecs(context);
    final q = _query.trim().toLowerCase();

    final visibleSections = <_FlatSectionSpec>[];
    final visibleById = <String, _FlatSectionSpec>{};
    final matchedSectionIds = <String>{};
    var totalMatchedItems = 0;

    for (final sec in allSections) {
      final matched = q.isEmpty
          ? sec.items
          : sec.items
                .where((item) => ('${item.keywords} ${sec.title} ${sec.anchorLabel}').toLowerCase().contains(q))
                .toList();
      if (matched.isNotEmpty) {
        matchedSectionIds.add(sec.id);
        totalMatchedItems += matched.length;
        final spec = _FlatSectionSpec(
          id: sec.id,
          anchorLabel: sec.anchorLabel,
          title: sec.title,
          icon: sec.icon,
          items: matched,
        );
        visibleSections.add(spec);
        visibleById[sec.id] = spec;
      }
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 880) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                key: const Key('desktop_settings_left_toc'),
                width: 228,
                decoration: BoxDecoration(
                  border: Border(right: BorderSide(color: th?.outline ?? scheme.outlineVariant)),
                ),
                padding: const EdgeInsets.fromLTRB(16, 18, 16, 24),
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildFilterField(context, query: q, pillShape: false),
                      if (q.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Align(alignment: Alignment.centerLeft, child: _buildMatchCountPill(context, totalMatchedItems)),
                      ],
                      const SizedBox(height: 10),
                      for (final sec in allSections) ...[
                        _SidebarAnchorItem(
                          key: Key('desktop_settings_toc_${sec.id}'),
                          icon: sec.icon,
                          label: sec.anchorLabel,
                          count: q.isEmpty ? sec.items.length : (visibleById[sec.id]?.items.length ?? 0),
                          active: _activeAnchorId == sec.id && (q.isEmpty || matchedSectionIds.contains(sec.id)),
                          dimmed: q.isNotEmpty && !matchedSectionIds.contains(sec.id),
                          onTap: q.isNotEmpty && !matchedSectionIds.contains(sec.id)
                              ? null
                              : () => unawaited(_scrollToSection(sec.id)),
                        ),
                        const SizedBox(height: 4),
                      ],
                    ],
                  ),
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  key: _scrollViewportKey,
                  controller: _scrollController,
                  padding: const EdgeInsets.fromLTRB(28, 18, 28, 40),
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 920),
                      child: _buildSettingsStream(context, visibleSections),
                    ),
                  ),
                ),
              ),
            ],
          );
        }

        // Narrow window fallback: top filter & pill anchors.
        return Column(
          children: [
            Container(
              key: const Key('desktop_settings_top_toolbar'),
              width: double.infinity,
              decoration: BoxDecoration(
                color: th?.glassStrong ?? scheme.surface.withValues(alpha: 0.94),
                border: Border(bottom: BorderSide(color: th?.outline ?? scheme.outlineVariant)),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 10),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 880),
                  child: Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      SizedBox(width: 228, child: _buildFilterField(context, query: q, pillShape: true)),
                      if (q.isNotEmpty) _buildMatchCountPill(context, totalMatchedItems),
                      for (final sec in allSections)
                        _AnchorPill(
                          label: sec.anchorLabel,
                          active: _activeAnchorId == sec.id && (q.isEmpty || matchedSectionIds.contains(sec.id)),
                          dimmed: q.isNotEmpty && !matchedSectionIds.contains(sec.id),
                          onTap: q.isNotEmpty && !matchedSectionIds.contains(sec.id)
                              ? null
                              : () => unawaited(_scrollToSection(sec.id)),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                key: _scrollViewportKey,
                controller: _scrollController,
                padding: const EdgeInsets.fromLTRB(24, 18, 24, 40),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 880),
                    child: _buildSettingsStream(context, visibleSections),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildFilterField(BuildContext context, {required String query, required bool pillShape}) {
    final th = maybeTokens(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final radius = pillShape ? 999.0 : 10.0;

    return SizedBox(
      height: pillShape ? 32 : 34,
      child: TextField(
        controller: _filterController,
        style: theme.textTheme.bodySmall?.copyWith(fontSize: 12.5),
        decoration: InputDecoration(
          hintText: '过滤设置项…',
          hintStyle: theme.textTheme.bodySmall?.copyWith(
            fontSize: 12.5,
            color: th?.textMuted ?? scheme.onSurfaceVariant,
          ),
          prefixIcon: const Padding(
            padding: EdgeInsets.only(left: 10, right: 6),
            child: AppIcon(Symbols.search_rounded, size: 15),
          ),
          prefixIconConstraints: const BoxConstraints(minWidth: 30, minHeight: 32),
          suffixIcon: query.isNotEmpty
              ? IconButton(
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(width: 26, height: 26),
                  icon: const AppIcon(Symbols.close_rounded, size: 14),
                  onPressed: () => _filterController.clear(),
                )
              : null,
          filled: true,
          fillColor: th?.surface ?? scheme.surface,
          contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          isDense: true,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(radius),
            borderSide: BorderSide(color: th?.outline ?? scheme.outlineVariant),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(radius),
            borderSide: BorderSide(color: th?.outline ?? scheme.outlineVariant),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(radius),
            borderSide: BorderSide(color: th?.accent ?? scheme.primary),
          ),
        ),
      ),
    );
  }

  Widget _buildMatchCountPill(BuildContext context, int totalMatchedItems) {
    final th = maybeTokens(context);
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: th?.accentSoft ?? scheme.primary.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        '找到 $totalMatchedItems 项',
        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: th?.accent ?? scheme.primary),
      ),
    );
  }

  Widget _buildSettingsStream(BuildContext context, List<_FlatSectionSpec> visibleSections) {
    final th = maybeTokens(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    if (visibleSections.isEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 36),
        decoration: BoxDecoration(
          color: th?.surface ?? scheme.surface,
          borderRadius: BorderRadius.circular(15),
          border: Border.all(color: th?.outline ?? scheme.outlineVariant),
        ),
        child: Column(
          children: [
            Text('未找到匹配的设置项', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Text(
              '试试搜索“硬解”“字幕”“主题”或“刮削”',
              style: theme.textTheme.bodySmall?.copyWith(color: th?.textMuted ?? scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 14),
            _DesktopPillButton(label: '清空筛选条件', active: true, onPressed: () => _filterController.clear()),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < visibleSections.length; i++) ...[
          if (i > 0) const SizedBox(height: 22),
          _buildSectionBlock(context, visibleSections[i]),
        ],
      ],
    );
  }

  Widget _buildSectionBlock(BuildContext context, _FlatSectionSpec sec) {
    final th = maybeTokens(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final customWidgets = <Widget>[];
    final standardWidgets = <Widget>[];
    for (final item in sec.items) {
      if (item.isCustomCard) {
        customWidgets.add(item.builder(context));
      } else {
        standardWidgets.add(item.builder(context));
      }
    }

    return Column(
      key: _sectionKeys[sec.id],
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: Row(
            children: [
              Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  color: th?.accentSoft ?? scheme.primary.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(7),
                ),
                alignment: Alignment.center,
                child: AppIcon(sec.icon, size: 14, color: th?.accent ?? scheme.primary),
              ),
              const SizedBox(width: 8),
              Text(sec.title, style: theme.textTheme.titleSmall?.copyWith(fontSize: 13.5, fontWeight: FontWeight.w700)),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: (th?.text ?? scheme.onSurface).withValues(alpha: 0.07),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '${sec.items.length} 项',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: th?.textMuted ?? scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        ...customWidgets,
        if (standardWidgets.isNotEmpty) ...[
          if (customWidgets.isNotEmpty) const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: th?.surface ?? scheme.surface,
              borderRadius: BorderRadius.circular(15),
              border: Border.all(color: th?.outline ?? scheme.outlineVariant),
            ),
            child: Column(
              children: [
                for (var i = 0; i < standardWidgets.length; i++) ...[
                  if (i > 0)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Divider(height: 1, color: th?.outline ?? scheme.outlineVariant),
                    ),
                  standardWidgets[i],
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _AnchorPill extends StatefulWidget {
  const _AnchorPill({required this.label, required this.active, required this.dimmed, required this.onTap});

  final String label;
  final bool active;
  final bool dimmed;
  final VoidCallback? onTap;

  @override
  State<_AnchorPill> createState() => _AnchorPillState();
}

class _AnchorPillState extends State<_AnchorPill> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final th = maybeTokens(context);
    final scheme = Theme.of(context).colorScheme;
    final accent = th?.accent ?? scheme.primary;
    final bg = widget.active
        ? (th?.accentSoft ?? accent.withValues(alpha: 0.16))
        : (_hovered && !widget.dimmed
              ? (th?.surfaceElevated ?? scheme.surfaceContainerHigh)
              : (th?.text ?? scheme.onSurface).withValues(alpha: 0.07));
    final fg = widget.active
        ? accent
        : (_hovered && !widget.dimmed ? (th?.text ?? scheme.onSurface) : (th?.textMuted ?? scheme.onSurfaceVariant));
    final border = widget.active ? (th?.accentBorder ?? accent.withValues(alpha: 0.4)) : Colors.transparent;

    return Opacity(
      opacity: widget.dimmed ? 0.36 : 1.0,
      child: MouseRegion(
        cursor: widget.dimmed ? SystemMouseCursors.basic : SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: Material(
          color: bg,
          shape: StadiumBorder(side: BorderSide(color: border)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: widget.onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
              child: Text(
                widget.label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: widget.active ? FontWeight.w700 : FontWeight.w600,
                  color: fg,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SidebarAnchorItem extends StatefulWidget {
  const _SidebarAnchorItem({
    super.key,
    required this.icon,
    required this.label,
    required this.count,
    required this.active,
    required this.dimmed,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final int count;
  final bool active;
  final bool dimmed;
  final VoidCallback? onTap;

  @override
  State<_SidebarAnchorItem> createState() => _SidebarAnchorItemState();
}

class _SidebarAnchorItemState extends State<_SidebarAnchorItem> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final th = maybeTokens(context);
    final scheme = Theme.of(context).colorScheme;
    final accent = th?.accent ?? scheme.primary;
    final bg = widget.active
        ? (th?.accentSoft ?? accent.withValues(alpha: 0.16))
        : (_hovered && !widget.dimmed ? (th?.surfaceElevated ?? scheme.surfaceContainerHigh) : Colors.transparent);
    final fg = widget.active
        ? accent
        : (_hovered && !widget.dimmed ? (th?.text ?? scheme.onSurface) : (th?.textMuted ?? scheme.onSurfaceVariant));
    final border = widget.active ? (th?.accentBorder ?? accent.withValues(alpha: 0.4)) : Colors.transparent;

    return Opacity(
      opacity: widget.dimmed ? 0.36 : 1.0,
      child: MouseRegion(
        cursor: widget.dimmed ? SystemMouseCursors.basic : SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: Material(
          color: bg,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(color: border),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: widget.onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Row(
                children: [
                  AppIcon(widget.icon, size: 16, color: fg),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      widget.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: widget.active ? FontWeight.w700 : FontWeight.w600,
                        color: fg,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '${widget.count}',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: widget.active ? accent : (th?.textMuted ?? scheme.onSurfaceVariant),
                      fontFeatures: const [FontFeature.tabularFigures()],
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

class _DesktopSwitchRow extends StatefulWidget {
  const _DesktopSwitchRow({required this.pref, required this.icon, required this.title, required this.subtitle});

  final settings.Pref<bool> pref;
  final IconData icon;
  final String title;
  final String subtitle;

  @override
  State<_DesktopSwitchRow> createState() => _DesktopSwitchRowState();
}

class _DesktopSwitchRowState extends State<_DesktopSwitchRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final th = maybeTokens(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return ValueListenableBuilder<bool>(
      valueListenable: settings.SettingsService.instance.listenable(widget.pref),
      builder: (context, value, _) {
        return Semantics(
          toggled: value,
          label: widget.title,
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            onEnter: (_) => setState(() => _hovered = true),
            onExit: (_) => setState(() => _hovered = false),
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              hoverColor: (th?.text ?? scheme.onSurface).withValues(alpha: 0.04),
              onTap: () => unawaited(const SettingsMutationService().write(context, widget.pref, !value)),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 120),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                decoration: BoxDecoration(
                  color: _hovered ? (th?.text ?? scheme.onSurface).withValues(alpha: 0.03) : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    AppIcon(widget.icon, size: 18, color: th?.textMuted ?? scheme.onSurfaceVariant),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.title,
                            style: theme.textTheme.bodyMedium?.copyWith(fontSize: 13.5, fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            widget.subtitle,
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontSize: 11.5,
                              color: th?.textMuted ?? scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    ExcludeFocus(
                      child: Switch.adaptive(
                        value: value,
                        onChanged: (v) => unawaited(const SettingsMutationService().write(context, widget.pref, v)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _DesktopActionRow extends StatelessWidget {
  const _DesktopActionRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.actionLabel,
    required this.onPressed,
    this.accent = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String actionLabel;
  final VoidCallback onPressed;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    return _DesktopControlRow(
      icon: icon,
      title: title,
      subtitle: subtitle,
      trailing: _DesktopPillButton(label: actionLabel, active: accent, onPressed: onPressed),
    );
  }
}

class _DesktopControlRow extends StatelessWidget {
  const _DesktopControlRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.trailing,
    this.monospaceSubtitle = false,
    this.iconColor,
    this.subtitleWidget,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Widget trailing;
  final bool monospaceSubtitle;
  final Color? iconColor;
  final Widget? subtitleWidget;

  @override
  Widget build(BuildContext context) {
    final th = maybeTokens(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
      child: Row(
        children: [
          AppIcon(icon, size: 18, color: iconColor ?? th?.textMuted ?? scheme.onSurfaceVariant),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.bodyMedium?.copyWith(fontSize: 13.5, fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                subtitleWidget ??
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontSize: 11.5,
                        fontFamily: monospaceSubtitle ? 'Consolas' : null,
                        color: th?.textMuted ?? scheme.onSurfaceVariant,
                      ),
                    ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          trailing,
        ],
      ),
    );
  }
}

class _DesktopSegmentedPills<T> extends StatelessWidget {
  const _DesktopSegmentedPills({required this.selected, required this.options, required this.onChanged});

  final T selected;
  final List<({T value, String label})> options;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final th = maybeTokens(context);
    final scheme = Theme.of(context).colorScheme;
    final accent = th?.accent ?? scheme.primary;
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: th?.surfaceElevated ?? scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: th?.outline ?? scheme.outlineVariant),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final opt in options)
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => onChanged(opt.value),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: selected == opt.value
                      ? (th?.accentSoft ?? accent.withValues(alpha: 0.16))
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  opt.label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: selected == opt.value ? FontWeight.w700 : FontWeight.w600,
                    color: selected == opt.value ? accent : (th?.textMuted ?? scheme.onSurfaceVariant),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _DesktopPillButton extends StatefulWidget {
  const _DesktopPillButton({
    required this.label,
    required this.onPressed,
    this.icon,
    this.active = false,
    this.danger = false,
    this.loading = false,
    this.enabled = true,
  });

  final IconData? icon;
  final String label;
  final VoidCallback onPressed;
  final bool active;
  final bool danger;
  final bool loading;
  final bool enabled;

  @override
  State<_DesktopPillButton> createState() => _DesktopPillButtonState();
}

class _DesktopPillButtonState extends State<_DesktopPillButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final th = maybeTokens(context);
    final scheme = Theme.of(context).colorScheme;
    final accent = th?.accent ?? scheme.primary;
    final dangerColor = th?.danger ?? scheme.error;

    final Color bg;
    final Color border;
    final Color fg;
    if (widget.danger) {
      bg = _hovered ? dangerColor.withValues(alpha: 0.14) : (th?.surface ?? scheme.surface);
      border = dangerColor.withValues(alpha: _hovered ? 0.65 : 0.35);
      fg = dangerColor;
    } else if (widget.active) {
      bg = th?.accentSoft ?? accent.withValues(alpha: 0.16);
      border = th?.accentBorder ?? accent.withValues(alpha: 0.45);
      fg = accent;
    } else {
      bg = _hovered ? (th?.surfaceElevated ?? scheme.surfaceContainerHigh) : (th?.surface ?? scheme.surface);
      border = _hovered ? (th?.outlineStrong ?? scheme.outline) : (th?.outline ?? scheme.outlineVariant);
      fg = _hovered ? (th?.text ?? scheme.onSurface) : (th?.textMuted ?? scheme.onSurfaceVariant);
    }

    return Opacity(
      opacity: widget.enabled ? 1.0 : 0.68,
      child: MouseRegion(
        cursor: widget.loading
            ? SystemMouseCursors.wait
            : (widget.enabled ? SystemMouseCursors.click : SystemMouseCursors.basic),
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: Material(
          color: bg,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(9),
            side: BorderSide(color: border),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: widget.enabled && !widget.loading ? widget.onPressed : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (widget.loading) ...[
                    SizedBox(width: 13, height: 13, child: CircularProgressIndicator(strokeWidth: 1.8, color: fg)),
                    const SizedBox(width: 5),
                  ] else if (widget.icon != null) ...[
                    AppIcon(widget.icon!, size: 14, color: fg),
                    const SizedBox(width: 5),
                  ],
                  Text(
                    widget.label,
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: fg),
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
