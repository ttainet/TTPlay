// Phase-1 scaffolding for the local media library: lets a mount be added,
// browsed and played before the scanner and library UI exist.
import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../focus/focusable_wrapper.dart';
import '../../i18n/strings.g.dart';
import '../../library/library_scan_service.dart';
import '../../library_cloud/cloud_mount_mirror.dart';
import '../../storage/drivers/oauth_drive_grant.dart';
import '../../storage/drivers/quark_storage_driver.dart';
import '../../storage/mount_manager.dart';
import '../../storage/oauth_drive_provider.dart';
import '../../storage/storage_driver.dart';
import '../../storage/storage_mount.dart';
import '../../storage/storage_path.dart';
import '../../theme/mono_tokens.dart';
import '../../theme/v3_surfaces.dart';
import '../../ttplay/ttplay_session_binder.dart';
import '../../utils/dialogs.dart';
import '../../utils/platform_detector.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/library_scan_controls.dart';
import '../../widgets/source_settings_page.dart';
import 'mount_edit_screen.dart';
import 'quark_account_details.dart';
import 'storage_browser_screen.dart';
import 'storage_visuals.dart';

export 'storage_visuals.dart' show StorageKindBadge;

/// Widest the mount screens let their content grow on large windows.
const double storageContentMaxWidth = SourceSettingsPage.contentMaxWidth;

String storageKindLabel(StorageKind kind, {OAuthDriveProvider? provider}) => switch (kind) {
  StorageKind.oauthDrive => provider?.label ?? '网盘',
  StorageKind.local => t.storage.kind.local,
  StorageKind.webdav => t.storage.kind.webdav,
  StorageKind.quark => t.storage.kind.quark,
  StorageKind.smb => t.storage.kind.smb,
};

String storageKindDescription(StorageKind kind) => storageSourceDescription(kind);

IconData storageKindIcon(StorageKind kind) => switch (kind) {
  StorageKind.oauthDrive => Symbols.cloud_rounded,
  StorageKind.local => Symbols.folder_rounded,
  StorageKind.webdav => Symbols.dns_rounded,
  StorageKind.quark => Symbols.cloud_rounded,
  StorageKind.smb => Symbols.lan_rounded,
};

/// Where a mount points, in one line, without credentials.
String? mountLocationSummary(StorageMount mount) {
  switch (mount.kind) {
    case StorageKind.oauthDrive:
      final accountLabel = mount.configString(MountKeys.driveAccountLabel);
      final legacyFolder = mount.configString(MountKeys.driveFolder);
      if (legacyFolder != null && legacyFolder != '/' && legacyFolder.trim().isNotEmpty) {
        return accountLabel != null ? '$accountLabel · $legacyFolder' : legacyFolder;
      }
      return accountLabel;
    case StorageKind.local:
      return mount.configString(MountKeys.rootPath);
    case StorageKind.webdav:
      final uri = Uri.tryParse(mount.configString(MountKeys.baseUrl) ?? '');
      return uri == null || uri.host.isEmpty ? null : '${uri.host}${uri.path}';
    case StorageKind.smb:
      final host = mount.configString(MountKeys.host);
      final share = mount.configString(MountKeys.share);
      if (host == null || share == null) return null;
      final sub = StoragePath.normalize(mount.configString(MountKeys.rootPath) ?? '');
      return '$host/$share${sub == StoragePath.root ? '' : sub}';
    case StorageKind.quark:
      return null;
  }
}

enum _MountAction { browse, incrementalScan, scan, refreshToken, remove }

class MountsScreen extends StatefulWidget {
  const MountsScreen({super.key, this.embedded = false, this.desktopTwoColumn = false});

  final bool embedded;
  final bool desktopTwoColumn;

  @override
  State<MountsScreen> createState() => _MountsScreenState();
}

class _MountsScreenState extends State<MountsScreen> {
  final Set<String> _refreshingMountIds = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      TtplaySessionBinder? binder;
      try {
        binder = context.read<TtplaySessionBinder?>();
      } on ProviderNotFoundException {
        binder = null;
      }
      if (binder != null && binder.isMediaLibraryV1Active) {
        unawaited(binder.syncCloudProjection(refreshConfig: true).catchError((Object _) => null));
      }
    });
  }

  Future<void> _edit(BuildContext context, [StorageMount? mount]) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: RouteSettings(name: mount == null ? t.storage.addMount : mount.displayName),
        builder: (_) => MountEditScreen(mount: mount),
      ),
    );
  }

  Future<void> _refreshToken(BuildContext context, StorageMount mount) async {
    if (_refreshingMountIds.contains(mount.id)) return;
    final manager = context.read<MountManager>();
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() => _refreshingMountIds.add(mount.id));
    try {
      final grant = await manager.refreshOAuthToken(mount.id);
      if (!mounted) return;
      final expiry = grant.expiresAt > 0 ? '，有效至 ${_formatExpiryDateTime(grant.expiresAt)}' : '';
      messenger?.showSnackBar(SnackBar(content: Text('令牌已刷新$expiry')));
    } on StorageException catch (e) {
      if (!mounted) return;
      messenger?.showSnackBar(SnackBar(content: Text('刷新令牌失败：${e.message}')));
    } catch (e) {
      if (!mounted) return;
      messenger?.showSnackBar(SnackBar(content: Text('刷新令牌失败：$e')));
    } finally {
      if (mounted) {
        setState(() => _refreshingMountIds.remove(mount.id));
      }
    }
  }

  Future<void> _confirmRemove(BuildContext context, StorageMount mount) async {
    final manager = context.read<MountManager>();
    final scans = context.read<LibraryScanService>();
    final confirmed = await showScopedDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(t.storage.removeMountTitle),
        content: Text(t.storage.removeMountMessage(name: mount.displayName)),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(t.common.cancel)),
          FilledButton(onPressed: () => Navigator.of(context).pop(true), child: Text(t.storage.remove)),
        ],
      ),
    );
    if (confirmed != true) return;
    scans.cancel(mount.id);
    await manager.remove(mount.id);
    // The mount's files went with it; drop the titles that leaves empty.
    await scans.repository.pruneEmptyTitles();
    scans.notifyLibraryChanged();
  }

  @override
  Widget build(BuildContext context) {
    final manager = context.read<MountManager>();
    final isTv = PlatformDetector.isTV();
    final isDesktop = !isTv && PlatformDetector.isDesktop(context);
    return StreamBuilder<List<StorageMount>>(
      stream: manager.registry.watch(),
      builder: (context, snapshot) {
        final allMounts = snapshot.data ?? const <StorageMount>[];
        final originals = allMounts.where((m) => !m.id.startsWith('member:')).map((m) => m.id).toSet();
        final mounts = allMounts
            .where(
              (m) =>
                  !(m.id.startsWith('member:') && m.kind == StorageKind.local) &&
                  !CloudMountMirror.isCloudMountId(m.id) &&
                  !originals.contains(m.configString('originalMountId')),
            )
            .toList(growable: false);
        return SourceSettingsPage(
          title: t.storage.title,
          embedded: widget.embedded,
          desktopTwoColumn: widget.desktopTwoColumn || PlatformDetector.isDesktopNonTv(context) || isTv,
          emptyIcon: Symbols.hard_drive_rounded,
          emptyTitle: t.storage.emptyTitle,
          emptyDescription: isTv ? '还没有已同步的存储挂载。请在电脑或手机端登录同一账号添加后自动同步。' : t.storage.empty,
          addLabel: t.storage.addMount,
          onAdd: isTv ? null : () => _edit(context),
          isLoading: !snapshot.hasData,
          itemCount: mounts.length,
          itemBuilder: (context, index) => _buildMountCard(
            context,
            mount: mounts[index],
            index: index,
            totalCount: mounts.length,
            isTv: isTv,
            isDesktop: isDesktop,
          ),
        );
      },
    );
  }

  Widget _buildMountCard(
    BuildContext context, {
    required StorageMount mount,
    required int index,
    required int totalCount,
    required bool isTv,
    required bool isDesktop,
  }) {
    final desktopOnlyQuarkPc = !isTv && !isDesktop && mount.kind == StorageKind.quark;
    final provider = OAuthDriveProvider.fromId(mount.configString(MountKeys.driveProvider));
    final desktopOnlyPan189 =
        !isTv && !isDesktop && mount.kind == StorageKind.oauthDrive && provider == OAuthDriveProvider.pan189;
    return _MountCard(
      key: ValueKey(mount.id),
      mount: mount,
      readOnly: isTv || desktopOnlyQuarkPc || desktopOnlyPan189,
      readOnlyHint: desktopOnlyQuarkPc
          ? '夸克 PC 挂载仅支持在电脑端管理'
          : desktopOnlyPan189
          ? '天翼云盘仅支持在电脑端扫码挂载与管理'
          : null,
      autofocus: index == 0,
      refreshingToken: _refreshingMountIds.contains(mount.id),
      onBrowse: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          settings: RouteSettings(name: mount.displayName),
          builder: (_) => StorageBrowserScreen(mount: mount, path: StoragePath.root),
        ),
      ),
      onIncrementalScan: () {
        final scans = context.read<LibraryScanService>();
        unawaited(triggerMountIncrementalScanWithFeedback(context, scans, mount));
      },
      onScan: () {
        final scans = context.read<LibraryScanService>();
        final job = scans.update;
        if (scans.scanningMusicMountIds.contains(mount.id)) {
          scans.cancelMusicScan();
        } else if (job != null && !job.isBackground) {
          if (job.mountIds.contains(mount.id)) {
            unawaited(confirmCancelLibraryUpdate(context, scans, job));
          }
        } else if (job == null && scans.isScanning(mount.id)) {
          scans.cancel(mount.id);
        } else {
          unawaited(confirmFullLibraryScan(context, scans, mount));
        }
      },
      onRefreshToken: () => _refreshToken(context, mount),
      onEdit: () => _edit(context, mount),
      onRemove: () => _confirmRemove(context, mount),
      showDesktopActions: PlatformDetector.isDesktopNonTv(context),
    );
  }
}

class _MountCard extends StatefulWidget {
  const _MountCard({
    super.key,
    required this.mount,
    required this.readOnly,
    this.readOnlyHint,
    required this.onBrowse,
    required this.onIncrementalScan,
    required this.onScan,
    required this.onRefreshToken,
    required this.onEdit,
    required this.onRemove,
    this.refreshingToken = false,
    this.autofocus = false,
    this.showDesktopActions = false,
  });

  final StorageMount mount;
  final bool readOnly;
  final String? readOnlyHint;
  final VoidCallback onBrowse;
  final VoidCallback onIncrementalScan;
  final VoidCallback onScan;
  final VoidCallback onRefreshToken;
  final VoidCallback onEdit;
  final VoidCallback onRemove;
  final bool refreshingToken;
  final bool autofocus;
  final bool showDesktopActions;

  @override
  State<_MountCard> createState() => _MountCardState();
}

class _MountCardState extends State<_MountCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final mount = widget.mount;
    final readOnly = widget.readOnly;
    final readOnlyHint = widget.readOnlyHint;
    final onBrowse = widget.onBrowse;
    final onIncrementalScan = widget.onIncrementalScan;
    final onScan = widget.onScan;
    final onRefreshToken = widget.onRefreshToken;
    final onEdit = widget.onEdit;
    final onRemove = widget.onRemove;
    final refreshingToken = widget.refreshingToken;
    final autofocus = widget.autofocus;
    final showDesktopActions = widget.showDesktopActions;
    final theme = Theme.of(context);
    final colors = storageThemeColors(context);
    final muted = theme.textTheme.bodySmall?.copyWith(color: colors.textMuted);
    final remote = mount.id.startsWith('member:');
    final unsupportedQuark =
        mount.kind == StorageKind.quark &&
        !QuarkMode.supported.contains(QuarkMode.parse(mount.configString(MountKeys.quarkMode)));
    final oauthGrant = mount.kind == StorageKind.oauthDrive
        ? OAuthDriveGrant.tryParseJson(mount.secret(MountKeys.secretOAuthGrant))
        : null;
    final location = unsupportedQuark
        ? '网页版已停用，请点击使用 PC 客户端重新扫码登录'
        : remote && mount.kind == StorageKind.local && mount.configString(MountKeys.rootPath) == null
        ? '来自其他设备 · 需在本机选择目录'
        : remote && mount.kind == StorageKind.quark && mount.secret(MountKeys.secretCookie) == null
        ? '已同步片库 · 点击在本机授权网盘'
        : remote && mount.kind == StorageKind.oauthDrive && mount.secret(MountKeys.secretOAuthGrant) == null
        ? '已同步片库 · 点击在本机授权网盘'
        : mountLocationSummary(mount);
    final provider = OAuthDriveProvider.fromId(mount.configString('driveProvider'));
    final kindLabel = storageKindLabel(mount.kind, provider: provider);
    final showQuarkAccount =
        !unsupportedQuark &&
        mount.kind == StorageKind.quark &&
        mount.secret(MountKeys.secretCookie)?.isNotEmpty == true;
    final showOAuthAccount = mount.kind == StorageKind.oauthDrive && oauthGrant != null;
    final canRefreshToken = !readOnly && showOAuthAccount && oauthGrant.refreshToken.isNotEmpty;
    final now = clock.now();
    final isTokenExpired = showOAuthAccount && oauthGrant.isExpired(now: now);
    final isTokenExpiringSoon = showOAuthAccount && oauthGrant.isExpiringSoon(now: now);
    final scans = context.watch<LibraryScanService>();
    final status = scans.statusOf(mount.id);
    final update = scans.update;
    final participating = update != null && !update.isBackground && update.mountIds.contains(mount.id);
    final isScanningMusic = scans.scanningMusicMountIds.contains(mount.id);
    final isScanning = participating || status.isRunning || isScanningMusic;
    final canScan = isScanningMusic || update == null || update.isBackground || participating;
    final supportsIncremental = LibraryScanService.supportsIncremental(mount);
    final tTokens = maybeTokens(context);
    final warnColor = tTokens?.warn ?? const Color(0xFFF59E0B);
    final needsAttention = unsupportedQuark || isTokenExpired || isTokenExpiringSoon;
    final borderColor = needsAttention
        ? warnColor.withValues(alpha: _hovered ? 0.85 : 0.55)
        : _hovered
        ? (tTokens?.outlineStrong ?? theme.colorScheme.outline)
        : (tTokens?.glassBorder ?? colors.outline);
    final card = MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        color: needsAttention
            ? warnColor.withValues(alpha: 0.05)
            : _hovered
            ? (tTokens?.surfaceElevated ?? theme.colorScheme.surfaceContainerHigh)
            : null,
        shape: RoundedRectangleBorder(
          side: BorderSide(color: borderColor),
          borderRadius: const BorderRadius.all(Radius.circular(16)),
        ),
        child: InkWell(
          canRequestFocus: !PlatformDetector.isTV(),
          autofocus: !PlatformDetector.isTV() && autofocus,
          onTap: readOnly ? onBrowse : onEdit,
          child: Padding(
            padding: EdgeInsets.fromLTRB(16, 14, readOnly ? 14 : 6, 14),
            child: Row(
              children: [
                StorageKindBadge(kind: mount.kind, provider: provider),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              mount.displayName,
                              style: theme.textTheme.titleMedium,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          _MountReachabilityBadge(mountId: mount.id, isTokenExpired: isTokenExpired),
                        ],
                      ),
                      const SizedBox(height: 3),
                      if (mount.displayName != kindLabel) Text(kindLabel, style: muted),
                      if (showQuarkAccount)
                        QuarkAccountLoader(
                          mount: mount,
                          builder: (_, snapshot) => QuarkAccountDetails(snapshot: snapshot),
                        ),
                      if (showOAuthAccount) DriveAccountLoader(mount: mount, provider: provider),
                      if (location != null)
                        Tooltip(
                          message: location,
                          child: Text(
                            location,
                            style: muted?.copyWith(fontFamily: 'Consolas', fontSize: 11.5),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      if (showOAuthAccount)
                        _OAuthTokenExpiryLine(mountId: mount.id, grant: oauthGrant, refreshing: refreshingToken),
                      if ((isTokenExpired || isTokenExpiringSoon) && canRefreshToken)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: OutlinedButton.icon(
                            onPressed: refreshingToken ? null : onRefreshToken,
                            icon: const AppIcon(Symbols.autorenew_rounded, size: 15),
                            label: Text(refreshingToken ? '正在刷新…' : '立即刷新授权'),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: warnColor,
                              side: BorderSide(color: warnColor.withValues(alpha: 0.5)),
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            ),
                          ),
                        ),
                      if (readOnlyHint != null)
                        Text(readOnlyHint, style: muted, maxLines: 1, overflow: TextOverflow.ellipsis),
                      const SizedBox(height: 6),
                      _ScanLine(mountId: mount.id, status: status),
                      if (PlatformDetector.isTV()) ...[
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            V3StatusPill(
                              label: kindLabel,
                              color: colors.textMuted,
                              backgroundColor: tTokens?.surfaceElevated ?? theme.colorScheme.surfaceContainerHigh,
                              borderColor: tTokens?.outline ?? theme.colorScheme.outlineVariant,
                              showDot: false,
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              fontSize: 10.5,
                            ),
                            const Spacer(),
                            Text(
                              '确认键浏览 ›',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: tTokens?.accent ?? theme.colorScheme.primary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ],
                      if (showDesktopActions) ...[
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            OutlinedButton.icon(
                              onPressed: onBrowse,
                              icon: const AppIcon(Symbols.folder_open_rounded, size: 16),
                              label: const Text('浏览文件'),
                              style: OutlinedButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                              ),
                            ),
                            if (!readOnly) ...[
                              if (isScanning)
                                OutlinedButton.icon(
                                  onPressed: canScan ? onScan : null,
                                  icon: const AppIcon(Symbols.stop_circle_rounded, size: 16),
                                  label: Text(t.storage.scanStop),
                                  style: OutlinedButton.styleFrom(
                                    visualDensity: VisualDensity.compact,
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                  ),
                                )
                              else ...[
                                if (supportsIncremental)
                                  OutlinedButton.icon(
                                    onPressed: canScan ? onIncrementalScan : null,
                                    icon: const AppIcon(Symbols.sync_rounded, size: 16),
                                    label: const Text('增量扫描'),
                                    style: OutlinedButton.styleFrom(
                                      visualDensity: VisualDensity.compact,
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                    ),
                                  ),
                                OutlinedButton.icon(
                                  onPressed: canScan ? onScan : null,
                                  icon: const AppIcon(Symbols.manage_search_rounded, size: 16),
                                  label: Text(t.storage.fullUpdate),
                                  style: OutlinedButton.styleFrom(
                                    visualDensity: VisualDensity.compact,
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                  ),
                                ),
                              ],
                              IconButton.outlined(
                                tooltip: '编辑',
                                onPressed: onEdit,
                                visualDensity: VisualDensity.compact,
                                icon: const AppIcon(Symbols.edit_rounded, size: 17),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                if (readOnly)
                  AppIcon(Symbols.chevron_right_rounded, color: colors.textMuted)
                else
                  PopupMenuButton<_MountAction>(
                    tooltip: t.common.options,
                    icon: const AppIcon(Symbols.more_vert_rounded),
                    onSelected: (action) => switch (action) {
                      _MountAction.browse => onBrowse(),
                      _MountAction.incrementalScan => onIncrementalScan(),
                      _MountAction.scan => onScan(),
                      _MountAction.refreshToken => onRefreshToken(),
                      _MountAction.remove => onRemove(),
                    },
                    itemBuilder: (context) => [
                      PopupMenuItem(
                        value: _MountAction.browse,
                        child: Row(
                          children: [
                            const AppIcon(Symbols.folder_open_rounded, size: 18),
                            const SizedBox(width: 10),
                            Text(t.storage.browseFiles),
                          ],
                        ),
                      ),
                      if (supportsIncremental && !isScanning)
                        PopupMenuItem(
                          value: _MountAction.incrementalScan,
                          enabled: canScan,
                          child: const Row(
                            children: [AppIcon(Symbols.sync_rounded, size: 18), SizedBox(width: 10), Text('增量扫描')],
                          ),
                        ),
                      PopupMenuItem(
                        value: _MountAction.scan,
                        enabled: canScan,
                        child: Row(
                          children: [
                            AppIcon(isScanning ? Symbols.stop_circle_rounded : Symbols.manage_search_rounded, size: 18),
                            const SizedBox(width: 10),
                            Text(isScanning ? t.storage.scanStop : t.storage.fullUpdate),
                          ],
                        ),
                      ),
                      if (canRefreshToken)
                        PopupMenuItem(
                          value: _MountAction.refreshToken,
                          enabled: !refreshingToken,
                          child: Row(
                            children: [
                              refreshingToken
                                  ? const SizedBox.square(
                                      dimension: 18,
                                      child: CircularProgressIndicator(strokeWidth: 2),
                                    )
                                  : const AppIcon(Symbols.autorenew_rounded, size: 18),
                              const SizedBox(width: 10),
                              Text(refreshingToken ? '正在刷新令牌…' : '刷新令牌'),
                            ],
                          ),
                        ),
                      PopupMenuItem(
                        value: _MountAction.remove,
                        child: Row(
                          children: [
                            AppIcon(Symbols.delete_outline_rounded, size: 18, color: theme.colorScheme.error),
                            const SizedBox(width: 10),
                            Text(t.storage.remove, style: TextStyle(color: theme.colorScheme.error)),
                          ],
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    if (PlatformDetector.isTV()) {
      return FocusableWrapper(
        autofocus: autofocus,
        borderRadius: 16,
        descendantsAreFocusable: false,
        semanticLabel: mount.displayName,
        onSelect: readOnly ? onBrowse : onEdit,
        child: card,
      );
    }
    return card;
  }
}

String _formatExpiryDateTime(int unixSeconds) {
  final dt = DateTime.fromMillisecondsSinceEpoch(unixSeconds * 1000).toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${dt.year}-${two(dt.month)}-${two(dt.day)} ${two(dt.hour)}:${two(dt.minute)}';
}

String _formatRemainingDuration(int remainingSeconds) {
  if (remainingSeconds <= 0) return '已过期';
  if (remainingSeconds < 60) return '即将过期';
  final minutes = remainingSeconds ~/ 60;
  if (minutes < 60) return '剩余 $minutes 分钟';
  final hours = remainingSeconds ~/ 3600;
  if (hours < 24) return '剩余 $hours 小时';
  final days = remainingSeconds ~/ 86400;
  final remHours = (remainingSeconds % 86400) ~/ 3600;
  return remHours > 0 && days < 3 ? '剩余 $days 天 $remHours 小时' : '剩余 $days 天';
}

class _OAuthTokenExpiryLine extends StatelessWidget {
  const _OAuthTokenExpiryLine({required this.mountId, required this.grant, required this.refreshing});

  final String mountId;
  final OAuthDriveGrant grant;
  final bool refreshing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = storageThemeColors(context);
    final style = theme.textTheme.bodySmall;
    if (refreshing) {
      return Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Row(
          children: [
            const SizedBox.square(dimension: 11, child: CircularProgressIndicator(strokeWidth: 1.8)),
            const SizedBox(width: 6),
            Text('正在刷新令牌…', style: style?.copyWith(color: theme.colorScheme.primary)),
          ],
        ),
      );
    }
    final manager = context.read<MountManager>();
    final isDark = theme.brightness == Brightness.dark;
    final okColor = isDark ? const Color(0xFF4ADE80) : const Color(0xFF15803D);
    final warnColor = isDark ? const Color(0xFFFBBF24) : const Color(0xFFB45309);
    final errorColor = isDark ? const Color(0xFFF87171) : const Color(0xFFDC2626);
    return ValueListenableBuilder<Map<String, MountOnlineStatus>>(
      valueListenable: manager.onlineStatuses,
      builder: (context, statuses, _) {
        final onlineStatus = statuses[mountId] ?? MountOnlineStatus.unknown;
        final isAuthExpired = onlineStatus == MountOnlineStatus.authExpired;
        final now = clock.now();
        final nowUnix = now.millisecondsSinceEpoch ~/ 1000;
        if (grant.expiresAt > 0) {
          final formatted = _formatExpiryDateTime(grant.expiresAt);
          final remaining = grant.expiresAt - nowUnix;
          if (remaining <= 0) {
            return Text(
              '令牌已过期 · $formatted',
              style: style?.copyWith(color: errorColor),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            );
          }
          if (isAuthExpired) {
            return Text(
              '授权已失效 · 原有效期至 $formatted',
              style: style?.copyWith(color: errorColor),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            );
          }
          final remText = _formatRemainingDuration(remaining);
          final statusColor = grant.isExpiringSoon(now: now) ? warnColor : okColor;
          return Text(
            '令牌有效至 $formatted（$remText）',
            style: style?.copyWith(color: statusColor),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          );
        }
        if (isAuthExpired) {
          return Text(
            '授权已失效 · 请刷新令牌或重新授权',
            style: style?.copyWith(color: errorColor),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          );
        }
        if (grant.refreshToken.isNotEmpty) {
          return Text(
            '令牌有效期未返回 · 支持刷新',
            style: style?.copyWith(color: colors.textMuted),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          );
        }
        return const SizedBox.shrink();
      },
    );
  }
}

/// Displays the current reachability badge for a mount when probed.
class _MountReachabilityBadge extends StatelessWidget {
  const _MountReachabilityBadge({required this.mountId, this.isTokenExpired = false});

  final String mountId;
  final bool isTokenExpired;

  @override
  Widget build(BuildContext context) {
    final manager = context.read<MountManager>();
    final scheme = Theme.of(context).colorScheme;
    final tTokens = maybeTokens(context);
    return ValueListenableBuilder<Map<String, MountOnlineStatus>>(
      valueListenable: manager.onlineStatuses,
      builder: (context, statuses, _) {
        var status = statuses[mountId] ?? MountOnlineStatus.unknown;
        if (isTokenExpired &&
            (status == MountOnlineStatus.unknown ||
                status == MountOnlineStatus.onlinePrimary ||
                status == MountOnlineStatus.onlineFallback)) {
          status = MountOnlineStatus.authExpired;
        }
        final (String? label, Color? pillColor) = switch (status) {
          MountOnlineStatus.onlinePrimary => (t.storage.statusOnline, tTokens?.good ?? scheme.primary),
          MountOnlineStatus.onlineFallback => (t.storage.statusFallback, tTokens?.info ?? scheme.secondary),
          MountOnlineStatus.offline => (t.storage.statusOffline, tTokens?.danger ?? scheme.error),
          MountOnlineStatus.probeFailed => (t.storage.statusProbeFailed, tTokens?.danger ?? scheme.error),
          MountOnlineStatus.authExpired => (t.storage.statusAuthExpired, tTokens?.danger ?? scheme.error),
          MountOnlineStatus.unknown || MountOnlineStatus.probing => (null, null),
        };
        if (label == null || pillColor == null) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(left: 8),
          child: V3StatusPill(label: label, color: pillColor),
        );
      },
    );
  }
}

/// One line under a mount: scan progress, the last failure, or what the
/// library holds from it.
class _ScanLine extends StatelessWidget {
  const _ScanLine({required this.mountId, required this.status});

  final String mountId;
  final MountScanStatus status;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodySmall;
    final scans = context.read<LibraryScanService>();
    final update = scans.update;
    final participating = update != null && !update.isBackground && update.mountIds.contains(mountId);
    final isScanningMusic = scans.scanningMusicMountIds.contains(mountId);
    final progress = status.progress;
    final active = participating && (status.error == null || progress != null);
    if (isScanningMusic) {
      final mp = scans.musicScanProgress;
      final message = mp == null ? '正在扫描音乐目录…' : '音乐扫描中 · 已发现 ${mp.filesSeen} 个文件';
      return Row(
        children: [
          const SizedBox.square(dimension: 12, child: CircularProgressIndicator(strokeWidth: 2)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: style?.copyWith(color: theme.colorScheme.primary),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      );
    }
    if (progress != null || active) {
      final String message;
      if (active && update.cancel.isCancelled) {
        message = t.storage.cancellingUpdate;
      } else if (progress != null) {
        final scanning = t.storage.scanning(files: progress.filesSeen);
        final base = active ? '${t.storage.fullUpdate} · $scanning' : scanning;
        if (active && update.scraping) {
          final scrape = scans.scrapeStatus;
          final scraping = scrape.total == 0
              ? t.storage.scraping
              : t.storage.scrapingProgress(done: scrape.done, total: scrape.total);
          message = '$base · $scraping';
        } else {
          message = base;
        }
      } else if (active && update.scraping && update.scrapingMounts.contains(mountId)) {
        final scrape = scans.scrapeStatus;
        message = scrape.total == 0
            ? t.storage.scraping
            : t.storage.scrapingProgress(done: scrape.done, total: scrape.total);
      } else {
        final label = t.storage.fullUpdate;
        message = update!.scrapingMounts.contains(mountId)
            ? t.storage.waitingToScrape
            : t.storage.waitingToUpdate(mode: label);
      }
      return Row(
        children: [
          const SizedBox.square(dimension: 12, child: CircularProgressIndicator(strokeWidth: 2)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: style?.copyWith(color: theme.colorScheme.primary),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      );
    }
    final error = status.error;
    if (error != null) {
      return Text(
        t.storage.scanFailed(message: error),
        style: style?.copyWith(color: theme.colorScheme.error),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      );
    }
    return FutureBuilder(
      // Keyed on the last result so the counts refresh when a scan ends.
      key: ValueKey(status.lastResult),
      future: scans.repository.mountSummary(mountId),
      builder: (context, snapshot) {
        final summary = snapshot.data;
        final muted = style?.copyWith(color: storageThemeColors(context).textMuted);
        if (summary == null) return Text('', style: muted);
        if (summary.videos == 0) return Text(t.storage.scanNever, style: muted);
        return Text(
          summary.unidentified == 0
              ? t.storage.scanSummary(videos: summary.videos)
              : t.storage.scanSummaryUnidentified(videos: summary.videos, unidentified: summary.unidentified),
          style: muted,
        );
      },
    );
  }
}
