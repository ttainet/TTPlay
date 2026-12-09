import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../i18n/strings.g.dart';
import '../../storage/drivers/quark_storage_driver.dart';
import '../../storage/mount_manager.dart';
import '../../storage/oauth_drive_provider.dart';
import '../../storage/storage_driver.dart';
import '../../storage/storage_mount.dart';
import '../../utils/formatters.dart';
import '../../widgets/app_icon.dart';

class QuarkAccountLoader extends StatefulWidget {
  const QuarkAccountLoader({super.key, required this.mount, this.draft = false, required this.builder});

  final StorageMount mount;
  final bool draft;
  final AsyncWidgetBuilder<QuarkAccountInfo?> builder;

  @override
  State<QuarkAccountLoader> createState() => _QuarkAccountLoaderState();
}

class _QuarkAccountLoaderState extends State<QuarkAccountLoader> {
  late Future<QuarkAccountInfo?> _account;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _account = _loadAccount();
  }

  @override
  void didUpdateWidget(QuarkAccountLoader oldWidget) {
    super.didUpdateWidget(oldWidget);
    final old = oldWidget.mount;
    final current = widget.mount;
    if (oldWidget.draft != widget.draft ||
        (!widget.draft && old.id != current.id) ||
        old.configString(MountKeys.quarkMode) != current.configString(MountKeys.quarkMode) ||
        old.secret(MountKeys.secretCookie) != current.secret(MountKeys.secretCookie)) {
      _account = _loadAccount();
    }
  }

  Future<QuarkAccountInfo?> _loadAccount() async {
    final request = ++_request;
    final mount = widget.mount;
    if (!widget.draft) {
      final driver = context.read<MountManager>().driverFor(mount);
      return driver is QuarkStorageDriver ? driver.accountInfo() : null;
    }

    // A manually entered cookie can change as the user types. Keep unsaved
    // credentials out of the shared mount driver.
    await Future<void>.delayed(const Duration(milliseconds: 500));
    if (!mounted || request != _request) return null;
    final driver = QuarkStorageDriver.fromMount(mount);
    try {
      return await driver.accountInfo();
    } finally {
      await driver.close();
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<QuarkAccountInfo?>(future: _account, builder: widget.builder);
}

String? quarkAccountErrorLabel(AsyncSnapshot<QuarkAccountInfo?>? snapshot) {
  if (snapshot == null || snapshot.connectionState != ConnectionState.done || !snapshot.hasError) return null;
  return switch (snapshot.error) {
    StorageException(kind: StorageErrorKind.unauthorized) => t.storage.statusAuthExpired,
    _ => t.storage.statusProbeFailed,
  };
}

class QuarkAccountDetails extends StatelessWidget {
  const QuarkAccountDetails({super.key, required this.snapshot});

  final AsyncSnapshot<QuarkAccountInfo?> snapshot;

  String _formatCapacity(int bytes) {
    const bytesPerTb = 1024 * 1024 * 1024 * 1024;
    return bytes >= bytesPerTb ? '${(bytes / bytesPerTb).toStringAsFixed(2)} TB' : ByteFormatter.formatBytes(bytes);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    if (snapshot.connectionState != ConnectionState.done) {
      return Text(t.storage.quarkAccountLoading, style: style);
    }
    final account = snapshot.data;
    final memberType = account?.memberType;
    final tier = switch (memberType) {
      'NORMAL' => t.storage.quarkMemberNormal,
      'VIP' => t.storage.quarkMemberVip,
      'SUPER_VIP' || 'SVIP' || 'Z_VIP' || 'EXP_SVIP' => t.storage.quarkMemberSuperVip,
      final other => other,
    };
    final isVip = switch (memberType) {
      'VIP' || 'SUPER_VIP' || 'SVIP' || 'MINI_VIP' || 'Z_VIP' || 'EXP_SVIP' => true,
      _ => false,
    };
    final vipColor = theme.brightness == Brightness.dark ? const Color(0xFFF3C875) : const Color(0xFF815300);
    final used = account?.usedBytes;
    final total = account?.totalBytes;
    final hasQuota = used != null && total != null && total > 0;
    if (tier == null && !hasQuota) {
      return Text(t.storage.quarkAccountUnavailable, style: style);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (tier != null)
          Row(
            children: [
              if (isVip) ...[AppIcon(Symbols.diamond_rounded, size: 15, color: vipColor), const SizedBox(width: 4)],
              Flexible(
                child: Text(tier, style: isVip ? style?.copyWith(color: vipColor) : style),
              ),
            ],
          ),
        if (hasQuota) ...[
          if (tier != null) const SizedBox(height: 2),
          Text(
            t.storage.quarkAccountCapacity(used: _formatCapacity(used), total: _formatCapacity(total)),
            style: style,
          ),
          const SizedBox(height: 5),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 240),
            child: LinearProgressIndicator(
              value: (used / total).clamp(0.0, 1.0),
              backgroundColor: theme.colorScheme.onSurface.withValues(alpha: 0.22),
              minHeight: 5,
              borderRadius: const BorderRadius.all(Radius.circular(3)),
              trackGap: 0,
              stopIndicatorRadius: 0,
            ),
          ),
        ],
      ],
    );
  }
}

/// Loads and listens for VIP tier / quota snapshots of an OAuth cloud drive mount.
class DriveAccountLoader extends StatefulWidget {
  const DriveAccountLoader({super.key, required this.mount, this.provider});

  final StorageMount mount;
  final OAuthDriveProvider? provider;

  @override
  State<DriveAccountLoader> createState() => _DriveAccountLoaderState();
}

class _DriveAccountLoaderState extends State<DriveAccountLoader> {
  Future<DriveAccountSnapshot?>? _future;

  @override
  void initState() {
    super.initState();
    _future = _loadAccount();
  }

  @override
  void didUpdateWidget(DriveAccountLoader oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.mount.id != widget.mount.id ||
        oldWidget.mount.secret(MountKeys.secretOAuthGrant) != widget.mount.secret(MountKeys.secretOAuthGrant)) {
      _future = _loadAccount();
    }
  }

  Future<DriveAccountSnapshot?> _loadAccount() async {
    await Future<void>.microtask(() {});
    if (!mounted) return null;
    final manager = context.read<MountManager>();
    final mount = widget.mount;
    final driver = manager.driverFor(mount);
    if (driver is! AccountProbeSource) {
      return manager.accountSnapshotOf(mount.id);
    }
    try {
      final snapshot = await (driver as AccountProbeSource).probeAccount();
      manager.recordAccountSnapshot(mount.id, snapshot);
      final current = manager.statusOf(mount.id);
      if (current == MountOnlineStatus.unknown ||
          current == MountOnlineStatus.probing ||
          current == MountOnlineStatus.authExpired ||
          current == MountOnlineStatus.probeFailed) {
        unawaited(manager.applyProbeStatus(mount.id, MountOnlineStatus.onlinePrimary, kind: mount.kind));
      }
      return snapshot;
    } on StorageException catch (e) {
      if (e.kind == StorageErrorKind.unauthorized) {
        unawaited(manager.applyProbeStatus(mount.id, MountOnlineStatus.authExpired, kind: mount.kind));
      }
      return null;
    } catch (_) {
      return manager.accountSnapshotOf(mount.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final manager = context.read<MountManager>();
    return FutureBuilder<DriveAccountSnapshot?>(
      future: _future,
      initialData: manager.accountSnapshotOf(widget.mount.id),
      builder: (context, asyncSnapshot) => ValueListenableBuilder<Map<String, DriveAccountSnapshot>>(
        valueListenable: manager.accountSnapshots,
        builder: (context, snapshots, _) {
          final effective = snapshots[widget.mount.id] ?? asyncSnapshot.data;
          return DriveAccountDetails(snapshot: effective, provider: widget.provider);
        },
      ),
    );
  }
}

/// Renders VIP membership tier and used/total capacity bar for cloud drive mounts.
class DriveAccountDetails extends StatelessWidget {
  const DriveAccountDetails({super.key, required this.snapshot, this.provider});

  final DriveAccountSnapshot? snapshot;
  final OAuthDriveProvider? provider;

  String _formatCapacity(int bytes) {
    const bytesPerTb = 1024 * 1024 * 1024 * 1024;
    return bytes >= bytesPerTb ? '${(bytes / bytesPerTb).toStringAsFixed(2)} TB' : ByteFormatter.formatBytes(bytes);
  }

  String? _resolveTierLabel(String? memberType) {
    final raw = memberType?.trim();
    if (raw == null || raw.isEmpty) return null;
    final isQuark = provider == null || provider == OAuthDriveProvider.quarkFn;
    return switch (raw) {
      'NORMAL' => t.storage.quarkMemberNormal,
      'VIP' => isQuark ? t.storage.quarkMemberVip : '会员',
      'SUPER_VIP' || 'SVIP' || 'Z_VIP' || 'EXP_SVIP' => isQuark ? t.storage.quarkMemberSuperVip : '超级会员',
      _ => raw,
    };
  }

  bool _isVipTier(String raw, String displayTier) {
    return raw != 'NORMAL' && raw != '普通用户' && raw != '非会员' && displayTier != t.storage.quarkMemberNormal;
  }

  @override
  Widget build(BuildContext context) {
    final account = snapshot;
    final rawTier = account?.memberTier?.trim();
    final tier = _resolveTierLabel(rawTier);
    final used = account?.usedBytes;
    final total = account?.totalBytes;
    final hasQuota = used != null && total != null && total > 0;
    if (tier == null && !hasQuota) {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    final style = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final isVip = tier != null && rawTier != null && _isVipTier(rawTier, tier);
    final vipColor = theme.brightness == Brightness.dark ? const Color(0xFFF3C875) : const Color(0xFF815300);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (tier != null)
          Row(
            children: [
              if (isVip) ...[AppIcon(Symbols.diamond_rounded, size: 15, color: vipColor), const SizedBox(width: 4)],
              Flexible(
                child: Text(tier, style: isVip ? style?.copyWith(color: vipColor) : style),
              ),
            ],
          ),
        if (hasQuota) ...[
          if (tier != null) const SizedBox(height: 2),
          Text(
            t.storage.quarkAccountCapacity(used: _formatCapacity(used), total: _formatCapacity(total)),
            style: style,
          ),
          const SizedBox(height: 5),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 240),
            child: LinearProgressIndicator(
              value: (used / total).clamp(0.0, 1.0),
              backgroundColor: theme.colorScheme.onSurface.withValues(alpha: 0.22),
              minHeight: 5,
              borderRadius: const BorderRadius.all(Radius.circular(3)),
              trackGap: 0,
              stopIndicatorRadius: 0,
            ),
          ),
        ],
      ],
    );
  }
}
