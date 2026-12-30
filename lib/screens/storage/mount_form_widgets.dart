import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../focus/focusable_button.dart';
import '../../i18n/strings.g.dart';
import '../../storage/oauth_drive_provider.dart';
import '../../storage/storage_mount.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/desktop_top_bar.dart';
import 'mounts_screen.dart' show storageContentMaxWidth;
import 'storage_visuals.dart';

/// Header card shown at the top of a mount configuration form.
class MountHeaderCard extends StatelessWidget {
  const MountHeaderCard({
    super.key,
    required this.kind,
    required this.title,
    required this.subtitle,
    this.provider,
    this.onChangeType,
  });

  final StorageKind kind;
  final OAuthDriveProvider? provider;
  final String title;
  final String subtitle;
  final VoidCallback? onChangeType;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = storageThemeColors(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border.all(color: colors.outline),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            StorageKindBadge(kind: kind, provider: provider, size: 46),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: theme.textTheme.titleMedium),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: theme.textTheme.bodySmall?.copyWith(color: colors.textMuted),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            if (onChangeType != null) ...[
              const SizedBox(width: 8),
              FocusableButton(
                onPressed: onChangeType,
                child: TextButton(onPressed: onChangeType, child: Text(t.storage.changeType)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Section heading used inside mount configuration forms.
class MountSectionTitle extends StatelessWidget {
  const MountSectionTitle(this.text, {super.key, this.topPadding = 24});

  final String text;
  final double topPadding;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.only(top: topPadding, bottom: 10),
      child: Text(
        text,
        style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.primary, fontWeight: FontWeight.w600),
      ),
    );
  }
}

/// Inline rounded error banner used across mount forms and auth dialogs.
class MountErrorBanner extends StatelessWidget {
  const MountErrorBanner({super.key, required this.message, this.actionLabel, this.onAction});

  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final hasAction = actionLabel != null && actionLabel!.isNotEmpty && onAction != null;
    return DecoratedBox(
      decoration: BoxDecoration(color: scheme.errorContainer, borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            AppIcon(Symbols.error_rounded, size: 18, color: scheme.onErrorContainer),
            const SizedBox(width: 10),
            Expanded(
              child: Text(message, style: TextStyle(color: scheme.onErrorContainer)),
            ),
            if (hasAction) ...[
              const SizedBox(width: 8),
              FocusableButton(
                onPressed: onAction,
                child: TextButton(
                  onPressed: onAction,
                  style: TextButton.styleFrom(
                    foregroundColor: scheme.onErrorContainer,
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: Text(actionLabel!),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Fixed bottom action bar with optional error banner and primary save button.
class MountBottomActionBar extends StatelessWidget {
  const MountBottomActionBar({
    super.key,
    required this.saving,
    required this.onPressed,
    this.label,
    this.savingLabel,
    this.error,
    this.errorActionLabel,
    this.onErrorAction,
    this.enabled = true,
  });

  final bool saving;
  final bool enabled;
  final VoidCallback? onPressed;
  final String? label;
  final String? savingLabel;
  final String? error;
  final String? errorActionLabel;
  final VoidCallback? onErrorAction;

  @override
  Widget build(BuildContext context) {
    final canTap = enabled && !saving && onPressed != null;
    final buttonLabel = label ?? t.storage.testAndSave;
    final busyLabel = savingLabel ?? t.storage.connecting;
    return SafeArea(
      child: Align(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: storageContentMaxWidth),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (error != null && error!.isNotEmpty) ...[
                  MountErrorBanner(message: error!, actionLabel: errorActionLabel, onAction: onErrorAction),
                  const SizedBox(height: 12),
                ],
                FocusableButton(
                  useBackgroundFocus: true,
                  onPressed: canTap ? onPressed : null,
                  child: FilledButton(
                    onPressed: canTap ? onPressed : null,
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                    child: saving
                        ? Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                              const SizedBox(width: 12),
                              Text(busyLabel),
                            ],
                          )
                        : Text(buttonLabel),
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

/// Visual folder selector card shared by Local/SMB/WebDAV/Quark and OAuth drives.
class MountFoldersCard extends StatelessWidget {
  const MountFoldersCard({
    super.key,
    required this.title,
    required this.emptyText,
    required this.paths,
    required this.addLabel,
    this.onAdd,
    this.onRemove,
    this.onScanDir,
    this.icon = Symbols.folder_rounded,
  });

  final String title;
  final String emptyText;
  final List<String> paths;
  final String addLabel;
  final VoidCallback? onAdd;
  final void Function(String path)? onRemove;
  final void Function(String path)? onScanDir;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = storageThemeColors(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border.all(color: colors.outline),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                AppIcon(icon, color: colors.textMuted, size: 24),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: theme.textTheme.bodySmall?.copyWith(color: colors.textMuted)),
                      if (paths.isEmpty) ...[
                        const SizedBox(height: 2),
                        Text(emptyText, style: theme.textTheme.titleSmall),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                FocusableButton(
                  onPressed: onAdd,
                  child: OutlinedButton.icon(
                    onPressed: onAdd,
                    icon: const AppIcon(Symbols.add_rounded, size: 18),
                    label: Text(addLabel),
                  ),
                ),
              ],
            ),
            if (paths.isNotEmpty) ...[
              const SizedBox(height: 10),
              for (final dir in paths)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: colors.text.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      child: Row(
                        children: [
                          AppIcon(Symbols.subdirectory_arrow_right_rounded, size: 16, color: colors.textMuted),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              dir,
                              style: theme.textTheme.bodyMedium,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (onScanDir != null)
                            FocusableButton(
                              onPressed: () => onScanDir!(dir),
                              child: IconButton(
                                tooltip: '扫描此目录',
                                visualDensity: VisualDensity.compact,
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                                icon: const AppIcon(Symbols.sync_rounded, size: 17),
                                onPressed: () => onScanDir!(dir),
                              ),
                            ),
                          FocusableButton(
                            onPressed: onRemove == null ? null : () => onRemove!(dir),
                            child: IconButton(
                              tooltip: t.storage.remove,
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                              icon: const AppIcon(Symbols.close_rounded, size: 18),
                              onPressed: onRemove == null ? null : () => onRemove!(dir),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Unified read-only guard screen when a mount edit/add route is opened on TV.
Widget buildTvMountReadOnlyScaffold(BuildContext context, {required String title}) => _buildReadOnlyGuardScaffold(
  context,
  title: title,
  icon: Symbols.tv_rounded,
  heading: '电视端仅支持查看与播放',
  description: '请在电脑或手机端登录同一 TTPlay 账号添加或修改存储挂载，保存后将自动同步到电视。',
);

/// Unified read-only guard screen when a Quark PC mount route is opened outside desktop.
Widget buildDesktopOnlyQuarkPcReadOnlyScaffold(BuildContext context, {required String title}) =>
    _buildReadOnlyGuardScaffold(
      context,
      title: title,
      icon: Symbols.desktop_windows_rounded,
      heading: '仅支持在电脑端管理',
      description: '夸克 PC 客户端挂载仅支持在电脑端新增和管理，手机端可查看与播放已同步片库。',
    );

Widget _buildReadOnlyGuardScaffold(
  BuildContext context, {
  required String title,
  required IconData icon,
  required String heading,
  required String description,
}) {
  final theme = Theme.of(context);
  final colors = storageThemeColors(context);
  return Scaffold(
    appBar: DesktopTopBarScope.isActive(context) ? null : AppBar(title: Text(title)),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: colors.surface,
              border: Border.all(color: colors.outline),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AppIcon(icon, size: 48, color: theme.colorScheme.primary),
                  const SizedBox(height: 16),
                  Text(heading, style: theme.textTheme.titleMedium, textAlign: TextAlign.center),
                  const SizedBox(height: 8),
                  Text(
                    description,
                    style: theme.textTheme.bodyMedium?.copyWith(color: colors.textMuted),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 20),
                  FocusableButton(
                    autofocus: true,
                    onPressed: () => Navigator.of(context).maybePop(),
                    child: FilledButton(onPressed: () => Navigator.of(context).maybePop(), child: Text(t.common.back)),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
