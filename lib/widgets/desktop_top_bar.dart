import 'dart:async' show unawaited;
import 'dart:io' show Platform;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../i18n/strings.g.dart';
import '../providers/companion_remote_provider.dart';
import '../screens/auth/account_qr_screen.dart';
import '../screens/ttplay_admin/ttplay_admin_guard.dart';
import '../services/device_performance.dart';
import '../services/music/music_playback_service.dart';
import '../theme/mono_tokens.dart';
import '../utils/platform_detector.dart';
import 'app_icon.dart';
import 'companion_remote/remote_device_menu.dart';
import 'library_status_indicator.dart';

/// Marks subtrees hosted inside [MainScreen]'s Desktop unified top bar so child
/// tabs can omit duplicate title-only AppBars while remaining self-contained in
/// standalone widget tests or pushed routes.
class DesktopTopBarScope extends InheritedWidget {
  const DesktopTopBarScope({super.key, required this.hasTopBar, required super.child});

  final bool hasTopBar;

  static bool of(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<DesktopTopBarScope>()?.hasTopBar ?? false;
  }

  static bool isActive(BuildContext context) => PlatformDetector.isDesktopNonTv(context) && of(context);

  @override
  bool updateShouldNotify(DesktopTopBarScope oldWidget) => oldWidget.hasTopBar != hasTopBar;
}

/// Unified translucent Desktop command/header bar shown above the content
/// stack in [MainScreen] (matching `desktop-tv-v3-cn` `.d-win-bar`).
class DesktopTopBar extends StatelessWidget {
  const DesktopTopBar({
    super.key,
    required this.title,
    this.parentTitle,
    this.showBack = false,
    this.onBack,
    this.showSearchPill = true,
    required this.onOpenSearch,
    required this.onRefresh,
    this.onOpenMounts,
    this.onOpenQrScanner,
    this.onOpenMusic,
    this.onToggleFullscreen,
    this.isFullscreen = false,
    this.isMusicTab = false,
  });

  final String title;
  final String? parentTitle;
  final bool showBack;
  final VoidCallback? onBack;
  final bool showSearchPill;
  final VoidCallback onOpenSearch;
  final VoidCallback onRefresh;
  final VoidCallback? onOpenMounts;
  final VoidCallback? onOpenQrScanner;
  final VoidCallback? onOpenMusic;
  final VoidCallback? onToggleFullscreen;
  final bool isFullscreen;
  final bool isMusicTab;

  @override
  Widget build(BuildContext context) {
    final tTokens = maybeTokens(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final binder = maybeWatchTtplayBinder(context);
    final syncing = binder?.isCloudProjectionSyncing == true;
    final isTouchChrome = !PlatformDetector.isDesktopOS() && PlatformDetector.isMobile(context);
    final topInset = PlatformDetector.isDesktopOS() ? 0.0 : MediaQuery.paddingOf(context).top;
    final barContentHeight = isTouchChrome ? 48.0 : 44.0;
    final buttonExtent = isTouchChrome ? 34.0 : 30.0;
    final iconSize = isTouchChrome ? 18.0 : 16.0;

    MusicPlaybackService? musicService;
    try {
      musicService = context.watch<MusicPlaybackService?>();
    } on ProviderNotFoundException {
      musicService = null;
    }
    final hasMusic = musicService?.currentTrack != null && onOpenMusic != null;

    CompanionRemoteProvider? companionRemote;
    try {
      companionRemote = context.watch<CompanionRemoteProvider?>();
    } on ProviderNotFoundException {
      companionRemote = null;
    }
    final showRemoteButton = PlatformDetector.supportsRemoteControllerUI() && companionRemote != null;
    final hasActiveRemoteLink = companionRemote?.hasActiveControlLink ?? false;

    final titleWidget = showBack && parentTitle != null && parentTitle!.isNotEmpty && parentTitle != title
        ? Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  parentTitle!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: tTokens?.textMuted ?? scheme.onSurfaceVariant,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Text(
                  '/',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontSize: 12,
                    color: (tTokens?.textMuted ?? scheme.onSurfaceVariant).withValues(alpha: 0.55),
                  ),
                ),
              ),
              Flexible(
                flex: 2,
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(fontSize: 14, fontWeight: FontWeight.w800),
                ),
              ),
            ],
          )
        : Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleSmall?.copyWith(fontSize: 14, fontWeight: FontWeight.w800),
          );

    final leftSlot = Row(
      children: [
        if (showBack && onBack != null) ...[
          _BarIconButton(
            icon: Symbols.arrow_back_rounded,
            tooltip: '返回',
            extent: buttonExtent,
            iconSize: iconSize,
            onPressed: onBack!,
          ),
          const SizedBox(width: 10),
        ],
        Flexible(child: titleWidget),
        const SizedBox(width: 8),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 150),
          child: LibraryStatusIndicator(
            domain: isMusicTab ? LibraryStatusDomain.videoOnly : LibraryStatusDomain.all,
          ),
        ),
      ],
    );

    final rightSlot = Row(
      mainAxisAlignment: MainAxisAlignment.end,
      mainAxisSize: showSearchPill ? MainAxisSize.max : MainAxisSize.min,
      children: [
        if (isMusicTab)
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 190),
            child: const LibraryStatusIndicator(
              domain: LibraryStatusDomain.musicOnly,
              allowMusicCancel: true,
            ),
          ),
        _BarIconButton(
          icon: Symbols.refresh_rounded,
          tooltip: isMusicTab ? (syncing ? '同步中…' : '刷新音乐页面') : (syncing ? '同步中…' : t.common.refresh),
          enabled: !syncing,
          spinning: syncing,
          extent: buttonExtent,
          iconSize: iconSize,
          onPressed: onRefresh,
        ),
        if (showRemoteButton) ...[
          const SizedBox(width: 6),
          Builder(
            builder: (remoteBtnContext) => _BarIconButton(
              icon: hasActiveRemoteLink ? Symbols.cast_connected_rounded : Symbols.devices_rounded,
              tooltip: t.companionRemote.remoteDevices,
              iconFill: hasActiveRemoteLink ? 1 : 0,
              iconColor: hasActiveRemoteLink ? (tTokens?.accent ?? scheme.primary) : null,
              showBadgeDot: hasActiveRemoteLink,
              badgeKey: const Key('desktop_top_bar_remote_badge'),
              extent: buttonExtent,
              iconSize: iconSize,
              onPressed: () => unawaited(showRemoteDevicesStatusMenu(remoteBtnContext)),
            ),
          ),
        ],
        if (onOpenMounts != null) ...[
          const SizedBox(width: 6),
          _BarIconButton(
            icon: Symbols.dns_rounded,
            tooltip: LocaleSettings.currentLocale.languageCode == 'zh' ? '片源与服务器' : 'Sources & Servers',
            extent: buttonExtent,
            iconSize: iconSize,
            onPressed: onOpenMounts!,
          ),
        ],
        if (onOpenQrScanner != null) ...[
          const SizedBox(width: 6),
          _BarIconButton(
            icon: Symbols.qr_code_scanner_rounded,
            tooltip: PhoneAccountQrScreen.menuLabel,
            extent: buttonExtent,
            iconSize: iconSize,
            onPressed: onOpenQrScanner!,
          ),
        ],
        if (hasMusic) ...[
          const SizedBox(width: 6),
          _BarIconButton(
            icon: Symbols.music_note_rounded,
            tooltip: '音频正在播放',
            extent: buttonExtent,
            iconSize: iconSize,
            onPressed: onOpenMusic!,
          ),
        ],
        if (onToggleFullscreen != null) ...[
          const SizedBox(width: 6),
          _BarIconButton(
            icon: isFullscreen ? Symbols.fullscreen_exit_rounded : Symbols.fullscreen_rounded,
            tooltip: isFullscreen ? t.common.exitFullscreen : '${t.common.fullscreen} (F11)',
            extent: buttonExtent,
            iconSize: iconSize,
            onPressed: onToggleFullscreen!,
          ),
        ],
      ],
    );

    final bar = Container(
      height: barContentHeight + topInset,
      padding: EdgeInsets.only(top: topInset),
      decoration: BoxDecoration(
        color: tTokens?.glass ?? scheme.surface.withValues(alpha: 0.86),
        border: Border(bottom: BorderSide(color: tTokens?.outline ?? scheme.outlineVariant)),
      ),
      child: ExcludeFocus(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final compact = constraints.maxWidth < 680;
            final horizontalPad = compact ? 14.0 : 20.0;
            final innerWidth = (constraints.maxWidth - horizontalPad * 2).clamp(0.0, double.infinity);
            if (!showSearchPill) {
              return Padding(
                padding: EdgeInsets.symmetric(horizontal: horizontalPad),
                child: Row(
                  children: [
                    Expanded(child: leftSlot),
                    const SizedBox(width: 12),
                    rightSlot,
                  ],
                ),
              );
            }
            final searchWidth = (innerWidth - 420).clamp(compact ? 160.0 : 180.0, 320.0);
            return Padding(
              padding: EdgeInsets.symmetric(horizontal: horizontalPad),
              child: Row(
                children: [
                  Expanded(child: leftSlot),
                  const SizedBox(width: 12),
                  _SearchPillButton(
                    key: const Key('desktop_top_bar_search'),
                    onTap: onOpenSearch,
                    width: searchWidth,
                    height: isTouchChrome ? 34.0 : 31.0,
                    showShortcutBadge: PlatformDetector.isDesktopOS(),
                  ),
                  const SizedBox(width: 12),
                  Expanded(child: rightSlot),
                ],
              ),
            );
          },
        ),
      ),
    );

    if (DevicePerformance.isReduced) return bar;
    return ClipRect(
      child: BackdropFilter(filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16), child: bar),
    );
  }
}

class _SearchPillButton extends StatefulWidget {
  const _SearchPillButton({
    super.key,
    required this.onTap,
    this.width = 280,
    this.height = 31,
    this.showShortcutBadge = true,
  });

  final VoidCallback onTap;
  final double width;
  final double height;
  final bool showShortcutBadge;

  @override
  State<_SearchPillButton> createState() => _SearchPillButtonState();
}

class _SearchPillButtonState extends State<_SearchPillButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tTokens = maybeTokens(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final borderColor = _hovered
        ? (tTokens?.outlineStrong ?? scheme.outline)
        : (tTokens?.outline ?? scheme.outlineVariant);
    final shortcutLabel = Platform.isMacOS ? '⌘ K' : 'Ctrl K';
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Material(
        color: tTokens?.surface ?? scheme.surface,
        shape: StadiumBorder(side: BorderSide(color: borderColor)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: widget.onTap,
          child: Container(
            width: widget.width,
            height: widget.height,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                AppIcon(Symbols.search_rounded, size: 15, color: tTokens?.textMuted ?? scheme.onSurfaceVariant),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    '搜索片名、演员或片源…',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontSize: 12,
                      color: tTokens?.textMuted ?? scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                if (widget.showShortcutBadge)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                    decoration: BoxDecoration(
                      color: (tTokens?.text ?? scheme.onSurface).withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      shortcutLabel,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: tTokens?.textMuted ?? scheme.onSurfaceVariant,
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

class _BarIconButton extends StatefulWidget {
  const _BarIconButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.enabled = true,
    this.spinning = false,
    this.iconColor,
    this.iconFill = 0,
    this.showBadgeDot = false,
    this.badgeKey,
    this.extent = 30,
    this.iconSize = 16,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  final bool enabled;
  final bool spinning;
  final Color? iconColor;
  final double iconFill;
  final bool showBadgeDot;
  final Key? badgeKey;
  final double extent;
  final double iconSize;

  @override
  State<_BarIconButton> createState() => _BarIconButtonState();
}

class _BarIconButtonState extends State<_BarIconButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tTokens = maybeTokens(context);
    final scheme = Theme.of(context).colorScheme;
    final bgColor = _hovered && widget.enabled
        ? (tTokens?.surface ?? scheme.surfaceContainerHigh)
        : (tTokens?.surfaceElevated ?? scheme.surfaceContainerHighest);
    final borderColor = _hovered && widget.enabled
        ? (tTokens?.outlineStrong ?? scheme.outline)
        : (tTokens?.outline ?? scheme.outlineVariant);
    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        cursor: widget.enabled ? SystemMouseCursors.click : SystemMouseCursors.wait,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: Material(
          color: bgColor,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
            side: BorderSide(color: borderColor),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: widget.enabled ? widget.onPressed : null,
            child: SizedBox(
              width: widget.extent,
              height: widget.extent,
              child: Stack(
                children: [
                  Center(
                    child: widget.spinning
                        ? SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                              strokeWidth: 1.8,
                              color: tTokens?.accent ?? scheme.primary,
                            ),
                          )
                        : AppIcon(widget.icon, size: widget.iconSize, fill: widget.iconFill, color: widget.iconColor),
                  ),
                  if (widget.showBadgeDot)
                    Positioned(
                      key: widget.badgeKey,
                      top: 4,
                      right: 4,
                      child: IgnorePointer(
                        child: Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: Colors.green,
                            shape: BoxShape.circle,
                            border: Border.all(color: bgColor, width: 1),
                          ),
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
