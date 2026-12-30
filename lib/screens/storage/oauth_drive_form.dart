import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../focus/focusable_button.dart';
import '../../focus/focusable_text_field.dart';
import '../../i18n/strings.g.dart';
import '../../library/deterministic_keys.dart';
import '../../library/library_scan_service.dart';
import '../../library_cloud/cloud_api_client.dart';
import '../../session/app_session_controller.dart';
import '../../storage/drivers/oauth_drive_grant.dart';
import '../../storage/mount_manager.dart';
import '../../storage/oauth_drive_provider.dart';
import '../../storage/storage_mount.dart';
import '../../storage/storage_path.dart';
import '../../ttplay/ttplay_session_binder.dart';
import '../../utils/snackbar_helper.dart';
import '../../widgets/app_icon.dart';
import '../auth/device_login_screen.dart';
import 'mount_form_widgets.dart';
import 'oauth_drive_auth_dialog.dart';
import 'oplist_webview_auth.dart';
import 'pan189_qr_login_dialog.dart';
import 'storage_folder_picker.dart';
import 'storage_visuals.dart';

typedef OAuthDriveFormSnapshot = ({bool canSave, bool busy, String? error});

class OAuthDriveForm extends StatefulWidget {
  const OAuthDriveForm({
    super.key,
    required this.provider,
    this.mount,
    required this.onSaved,
    this.onSavingChanged,
    this.onStateChanged,
    this.externalSubmit = false,
    this.onSwitchToQuarkPc,
  });

  final OAuthDriveProvider provider;
  final StorageMount? mount;
  final VoidCallback onSaved;
  final ValueChanged<bool>? onSavingChanged;
  final ValueChanged<OAuthDriveFormSnapshot>? onStateChanged;

  /// When true, the enclosing scaffold renders the fixed bottom action bar and
  /// triggers [OAuthDriveFormState.submit] via key.
  final bool externalSubmit;

  /// Optional shortcut shown in the unauthenticated card when desktop Quark
  /// allows switching to offline PC QR login.
  final VoidCallback? onSwitchToQuarkPc;

  @override
  State<OAuthDriveForm> createState() => OAuthDriveFormState();
}

class OAuthDriveFormState extends State<OAuthDriveForm> {
  String get _provider => widget.provider.id;
  OAuthDriveGrant? _grant;
  String? _account;
  String? _accountLabel;
  String? _driveServer;
  late String _root, _folder;
  late List<String> _includes;
  late List<String> _musicIncludes;
  final _name = TextEditingController();
  bool _busy = false;
  String? _error;
  CloudApiClient? _api;
  int _job = 0;

  @override
  void initState() {
    super.initState();
    final m = widget.mount;
    _grant = OAuthDriveGrant.tryParseJson(m?.secret(MountKeys.secretOAuthGrant));
    _account = _grant?.subject.isNotEmpty == true ? _grant!.subject : m?.configString(MountKeys.driveAccount);
    _accountLabel = _grant?.label.isNotEmpty == true ? _grant!.label : m?.configString(MountKeys.driveAccountLabel);
    _driveServer = m?.configString(MountKeys.driveServer);
    _root = m?.configString(MountKeys.driveRoot) ?? 'root';
    _folder = m?.configString(MountKeys.driveFolder) ?? '/';
    _includes = List<String>.from(m?.folderSelection['includes'] as List? ?? []);
    _musicIncludes = List<String>.from(m?.folderSelection['musicIncludes'] as List? ?? []);
    _name.text = m?.displayName ?? '';
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final binder = _readBinder();
    final api = binder?.cloudApiClient;
    if (!identical(api, _api)) {
      _job++;
      _busy = false;
      _error = null;
      _api = api;
      _notifyParentState();
    }
  }

  TtplaySessionBinder? _readBinder() {
    try {
      return context.watch<TtplaySessionBinder?>();
    } on ProviderNotFoundException {
      return null;
    }
  }

  T? _readOptional<T>() {
    try {
      return context.read<T?>();
    } on ProviderNotFoundException {
      return null;
    }
  }

  bool get _isBound => _grant != null && (_account?.isNotEmpty ?? false);

  bool get canSubmit => _isBound && !_busy;

  bool _usesOplistWebView(BuildContext context) {
    return shouldUseOplistWebViewAuth(widget.provider, Theme.of(context).platform);
  }

  bool _usesQrAuth() => widget.provider.usesQrLoginAuth;

  bool _usesSelfAuth(BuildContext context) => _usesQrAuth() || _usesOplistWebView(context);

  void _notifyParentState() {
    final cb = widget.onStateChanged;
    if (cb == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) cb((canSave: canSubmit, busy: _busy, error: _error));
    });
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _clearAuth() {
    _grant = null;
    _account = null;
    _accountLabel = null;
    _driveServer = null;
    _root = 'root';
    _folder = '/';
    _includes = [];
    _musicIncludes = [];
    _error = null;
  }

  Future<void> _run(Future<void> Function() work) async {
    if (_busy) return;
    final job = ++_job;
    setState(() {
      _busy = true;
      _error = null;
    });
    _notifyParentState();
    try {
      await work();
    } catch (e) {
      if (mounted && job == _job) {
        setState(() => _error = formatDriveUiError(e));
      }
    } finally {
      if (mounted && job == _job) {
        setState(() => _busy = false);
      }
      _notifyParentState();
    }
  }

  Future<void> _authorize() async {
    final usesQr = _usesQrAuth();
    final usesOplist = !usesQr && _usesOplistWebView(context);
    final apiSnapshot = _api;
    final expectedAccount = widget.mount?.configString(MountKeys.driveAccount);
    final OAuthDriveGrant? nextGrant;
    if (usesQr) {
      nextGrant = await showPan189QrLoginDialog(context, expectedAccountId: expectedAccount);
      if (nextGrant == null || !mounted || !identical(apiSnapshot, _api)) return;
    } else if (usesOplist) {
      nextGrant = await showOplistWebViewAuth(
        context,
        provider: widget.provider,
        expectedAccountId: expectedAccount,
        forceFreshSession: _isBound || widget.mount != null,
      );
      if (nextGrant == null || !mounted || !identical(apiSnapshot, _api)) return;
    } else {
      final api = apiSnapshot;
      if (api == null) {
        throw StateError('请先登录 TTPlay 账号后再进行浏览器验证');
      }
      nextGrant = await showOAuthDriveAuthDialog(
        context,
        api: api,
        provider: widget.provider,
        expectedAccountId: expectedAccount,
      );
      if (nextGrant == null || !mounted || !identical(api, _api)) return;
    }

    final grant = nextGrant;
    if (widget.mount != null && expectedAccount != null && grant.subject != expectedAccount) {
      throw StateError('请选择原挂载绑定的网盘账号');
    }

    if (widget.mount == null) {
      final manager = _readOptional<MountManager>();
      if (manager != null) {
        final candidate = StorageMount(
          id: '',
          kind: StorageKind.oauthDrive,
          displayName: widget.provider.label,
          config: {MountKeys.driveProvider: _provider, MountKeys.driveAccount: grant.subject},
        );
        final duplicate = await manager.registry.findDuplicate(candidate);
        if (duplicate != null) {
          throw StateError(t.storage.duplicateMount(name: duplicate.displayName));
        }
      }
    }
    if (!mounted || !identical(apiSnapshot, _api)) return;

    setState(() {
      final isNewAccount = widget.mount == null && grant.subject != _account;
      _grant = grant;
      _account = grant.subject;
      _accountLabel = grant.label.isNotEmpty ? grant.label : grant.subject;
      _driveServer = _api?.baseUrl;
      _error = null;
      if (isNewAccount) {
        _root = 'root';
        _folder = '/';
        _includes = [];
        _musicIncludes = [];
      }
    });
    _notifyParentState();
  }

  String _defaultDisplayName() => widget.provider.label;

  StorageMount _draft() {
    final grant = _grant!;
    final server = _api?.baseUrl ?? _driveServer;
    final label = (_accountLabel != null && _accountLabel!.isNotEmpty)
        ? _accountLabel!
        : (grant.label.isNotEmpty ? grant.label : grant.subject);
    final config = <String, Object?>{
      for (final entry in (widget.mount?.config ?? const <String, Object?>{}).entries)
        if (entry.key != MountKeys.musicIncludePaths) entry.key: entry.value,
      MountKeys.includePaths: _includes,
      if (_musicIncludes.isNotEmpty) MountKeys.musicIncludePaths: _musicIncludes,
      if (server != null && server.isNotEmpty) MountKeys.driveServer: server,
      MountKeys.driveProvider: _provider,
      MountKeys.driveAccount: _account ?? grant.subject,
      MountKeys.driveAccountLabel: label,
      MountKeys.driveRoot: _root,
      MountKeys.driveFolder: _folder,
    };
    final secrets = <String, String>{...?(widget.mount?.secrets), MountKeys.secretOAuthGrant: grant.toJsonString()};
    final title = _name.text.trim();
    final draft = StorageMount(
      id: '',
      kind: StorageKind.oauthDrive,
      displayName: title.isNotEmpty ? title : _defaultDisplayName(),
      config: config,
      secrets: secrets,
    );
    return StorageMount(
      id: widget.mount?.id ?? DeterministicKeys.deterministicSourceId(draft),
      kind: draft.kind,
      displayName: draft.displayName,
      config: config,
      secrets: secrets,
      createdAt: widget.mount?.createdAt,
    );
  }

  Future<void> _pickScanFolder({bool isMusic = false}) async {
    final driver = context.read<MountManager>().createDriver(_draft());
    try {
      final folder = await showStorageFolderPicker(context, driver: driver);
      if (mounted && folder != null) {
        final norm = StoragePath.normalize(folder.path);
        if (isMusic) {
          if (norm == StoragePath.root) {
            setState(() => _error = '音乐目录请选择具体的子文件夹（不支持根目录）');
            return;
          }
          final nextMusic = _musicIncludes.contains(norm) ? _musicIncludes : [..._musicIncludes, norm];
          final overlap = StorageMount.validateFolderOverlap(_includes, nextMusic);
          if (overlap != null) {
            setState(() => _error = overlap);
            return;
          }
          setState(() {
            _musicIncludes = nextMusic;
            _error = null;
          });
          return;
        }
        final nextVideo = norm == StoragePath.root
            ? <String>[]
            : (_includes.contains(norm) ? _includes : [..._includes, norm]);
        final overlap = StorageMount.validateFolderOverlap(nextVideo, _musicIncludes);
        if (overlap != null) {
          setState(() => _error = overlap);
          return;
        }
        setState(() {
          _includes = nextVideo;
          _error = null;
        });
      }
    } finally {
      await driver.close();
    }
  }

  /// Validates, checks connectivity, and saves the OAuth drive mount.
  Future<void> submit() async {
    if (!canSubmit) return;
    await _run(_save);
  }

  Future<void> _save() async {
    widget.onSavingChanged?.call(true);
    try {
      await _saveMount();
    } finally {
      if (mounted) widget.onSavingChanged?.call(false);
    }
  }

  Future<void> _saveMount() async {
    final manager = context.read<MountManager>();
    final binder = _readOptional<TtplaySessionBinder>();
    final scans = _readOptional<LibraryScanService>();
    final mount = _draft();
    final duplicate = await manager.registry.findDuplicate(mount, ignoreId: widget.mount?.id);
    if (duplicate != null) {
      throw StateError(t.storage.duplicateMount(name: duplicate.displayName));
    }
    final driver = manager.createDriver(mount);
    try {
      await driver.check();
    } finally {
      await driver.close();
    }
    if (!mounted) return;
    if (scans != null) await scans.cancelAndAwaitMount(mount.id);
    if (!mounted) return;
    await manager.save(mount);
    await manager.applyProbeStatus(mount.id, MountOnlineStatus.onlinePrimary, kind: mount.kind);
    if (binder != null) unawaited(binder.syncCloudProjection().catchError((Object _) => null));
    if (!mounted) return;
    widget.onSaved();
  }

  Future<void> _signInTtplay() async {
    final session = _readOptional<AppSessionController>();
    final binder = _readOptional<TtplaySessionBinder>();
    if (session == null) return;
    final ok = await openAccountLogin(context);
    if (ok == true && mounted) {
      await binder?.syncFromSession(awaitCloudSync: false);
    }
  }

  Widget _buildSignInPrompt(BuildContext context) {
    final theme = Theme.of(context);
    final colors = storageThemeColors(context);
    final hasSessionController = _readOptional<AppSessionController>() != null;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border.all(color: colors.outline),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                AppIcon(Symbols.account_circle_rounded, size: 32, color: theme.colorScheme.primary),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('需要先登录 TTPlay 账号', style: theme.textTheme.titleMedium),
                      const SizedBox(height: 2),
                      Text(
                        '通过 TTPlay 完成${widget.provider.label}浏览器验证，授权凭据仅在本机加密保存并端到端同步至你的其他设备。',
                        style: theme.textTheme.bodySmall?.copyWith(color: colors.textMuted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (hasSessionController) ...[
              const SizedBox(height: 16),
              FocusableButton(
                useBackgroundFocus: true,
                onPressed: _signInTtplay,
                child: FilledButton.icon(
                  onPressed: _signInTtplay,
                  icon: const AppIcon(Symbols.login_rounded, size: 18),
                  label: const Text('登录 TTPlay 账号'),
                ),
              ),
            ],
            if (widget.onSwitchToQuarkPc != null) ...[
              const SizedBox(height: 8),
              FocusableButton(
                onPressed: widget.onSwitchToQuarkPc,
                child: TextButton(onPressed: widget.onSwitchToQuarkPc, child: const Text('或切换至 PC 客户端扫码登录（支持离线使用）')),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildAccountCard(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = storageThemeColors(context);
    final saved = widget.mount;
    final bound = _isBound;
    final missingSavedAccount = saved != null && !bound;
    final hasApi = _api != null;
    final usesQr = _usesQrAuth();
    final usesOplist = !usesQr && _usesOplistWebView(context);
    final canAuth = usesQr || usesOplist || hasApi;

    final (IconData icon, Color iconColor, String title, String subtitle) = switch ((bound, missingSavedAccount)) {
      (true, _) => (
        Symbols.check_circle_rounded,
        scheme.primary,
        (_accountLabel != null && _accountLabel!.isNotEmpty) ? _accountLabel! : (_account ?? '已授权账号'),
        saved != null ? '授权凭据已在本机加密保存，并端到端同步' : '已在本机完成验证，点击下方保存后生效并加密同步',
      ),
      (false, true) => (
        Symbols.warning_rounded,
        scheme.error,
        '缺少本机网盘授权凭据',
        canAuth ? '请重新授权原${widget.provider.label}账号以恢复访问' : '请先登录 TTPlay 账号后重新验证原网盘账号',
      ),
      (false, false) => (
        Symbols.link_off_rounded,
        colors.textMuted,
        '尚未验证${widget.provider.label}账号',
        usesQr
            ? '点击右侧按钮使用${widget.provider.label}手机 App 扫码登录，保存前不会留存任何记录'
            : usesOplist
            ? '点击右侧按钮在内置窗口中完成${widget.provider.label}授权登录，保存前不会留存任何记录'
            : '点击右侧按钮在浏览器中完成授权验证，保存前不会留存任何记录',
      ),
    };

    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border.all(color: missingSavedAccount ? scheme.error.withValues(alpha: 0.6) : colors.outline),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            AppIcon(icon, color: iconColor, size: 28),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: theme.textTheme.titleSmall?.copyWith(color: missingSavedAccount ? scheme.error : null),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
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
            const SizedBox(width: 8),
            if (bound) ...[
              FocusableButton(
                onPressed: _busy || !canAuth ? null : () => _run(_authorize),
                child: OutlinedButton.icon(
                  onPressed: _busy || !canAuth ? null : () => _run(_authorize),
                  icon: const AppIcon(Symbols.open_in_new_rounded, size: 17),
                  label: Text(saved != null ? '重新授权' : '更换账号'),
                ),
              ),
              if (saved == null)
                PopupMenuButton<String>(
                  tooltip: t.common.options,
                  enabled: !_busy,
                  icon: const AppIcon(Symbols.more_vert_rounded),
                  onSelected: (value) {
                    if (value == 'clear') {
                      setState(_clearAuth);
                      _notifyParentState();
                    }
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem<String>(
                      value: 'clear',
                      child: Row(
                        children: [
                          AppIcon(Symbols.link_off_rounded, size: 18, color: scheme.error),
                          const SizedBox(width: 10),
                          Text('清除本次授权', style: TextStyle(color: scheme.error)),
                        ],
                      ),
                    ),
                  ],
                ),
            ] else
              FocusableButton(
                onPressed: _busy || !canAuth ? null : () => _run(_authorize),
                child: FilledButton.icon(
                  onPressed: _busy || !canAuth ? null : () => _run(_authorize),
                  icon: AppIcon(usesQr ? Symbols.qr_code_scanner_rounded : Symbols.open_in_new_rounded, size: 18),
                  label: Text(
                    saved != null
                        ? '重新授权原账号'
                        : usesQr
                        ? '扫码登录'
                        : usesOplist
                        ? '授权登录'
                        : '浏览器验证登录',
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildLegacyRootBanner(BuildContext context) {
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
        child: Row(
          children: [
            AppIcon(Symbols.folder_rounded, color: colors.textMuted, size: 22),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('挂载根目录', style: theme.textTheme.bodySmall?.copyWith(color: colors.textMuted)),
                  const SizedBox(height: 2),
                  Text(_folder, style: theme.textTheme.titleSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final api = _api;
    final bound = _isBound;
    final usesSelfAuth = _usesSelfAuth(context);
    final hasLegacyFolder = widget.mount != null && _folder.trim().isNotEmpty && _folder != '/';
    if (!usesSelfAuth && api == null && !bound) {
      if (widget.mount == null) {
        return _buildSignInPrompt(context);
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildSignInPrompt(context),
          const MountSectionTitle('扫描目录'),
          if (hasLegacyFolder) ...[_buildLegacyRootBanner(context), const SizedBox(height: 12)],
          if (_includes.isNotEmpty)
            MountFoldersCard(title: '扫描目录', emptyText: '扫描整个网盘', paths: _includes, addLabel: t.storage.addScanFolder),
        ],
      );
    }

    final saved = widget.mount;
    final canScanSaved = saved != null && saved.canScanOnDevice && !_busy;

    Future<void> scanFolderNow(String path, {required bool isMusic}) async {
      if (saved == null) return;
      final configured = isMusic ? saved.musicIncludePaths : saved.configStringList(MountKeys.includePaths);
      if (!configured.contains(path)) {
        showAppSnackBar(context, '请先保存挂载配置后再扫描此目录');
        return;
      }
      final scans = context.read<LibraryScanService>();
      final res = await scans.scanDirectory(saved, path, isMusic: isMusic);
      if (!mounted) return;
      if (!res.started) {
        showErrorSnackBar(this.context, '当前已有扫描任务正在运行或目录不可扫描');
      } else {
        showAppSnackBar(this.context, '正在按${isMusic ? '音乐' : '影视'}目录扫描「$path」');
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const MountSectionTitle('网盘账号', topPadding: 8),
        _buildAccountCard(context),
        const MountSectionTitle('扫描目录'),
        if (hasLegacyFolder) ...[_buildLegacyRootBanner(context), const SizedBox(height: 12)],
        MountFoldersCard(
          title: '影视目录',
          emptyText: _musicIncludes.isEmpty ? '扫描整个网盘' : '未启用影视扫描（仅扫描音乐目录）',
          paths: _includes,
          addLabel: '添加影视目录',
          onAdd: bound && !_busy ? () => _run(_pickScanFolder) : null,
          onRemove: _busy ? null : (path) => setState(() => _includes.remove(path)),
          onScanDir: canScanSaved ? (path) => unawaited(scanFolderNow(path, isMusic: false)) : null,
        ),
        const SizedBox(height: 12),
        MountFoldersCard(
          title: '音乐目录（仅手动全量扫描，不参与自动增量）',
          emptyText: '未添加音乐目录',
          paths: _musicIncludes,
          addLabel: '添加音乐目录',
          icon: Symbols.library_music_rounded,
          onAdd: bound && !_busy ? () => _run(() => _pickScanFolder(isMusic: true)) : null,
          onRemove: _busy ? null : (path) => setState(() => _musicIncludes.remove(path)),
          onScanDir: canScanSaved ? (path) => unawaited(scanFolderNow(path, isMusic: true)) : null,
        ),
        MountSectionTitle(t.storage.sectionLibrary),
        FocusableTextFormField(
          tvTextInputAutoOpenBehavior: TvTextInputAutoOpenBehavior.never,
          controller: _name,
          enabled: !_busy,
          decoration: InputDecoration(
            labelText: t.storage.fieldName,
            hintText: _defaultDisplayName(),
            helperText: t.storage.nameHint,
            helperMaxLines: 2,
            border: const OutlineInputBorder(),
          ),
        ),
        if (!widget.externalSubmit) ...[
          const SizedBox(height: 20),
          if (_error != null && _error!.isNotEmpty) ...[MountErrorBanner(message: _error!), const SizedBox(height: 12)],
          FocusableButton(
            useBackgroundFocus: true,
            onPressed: canSubmit ? () => unawaited(submit()) : null,
            child: FilledButton(
              onPressed: canSubmit ? () => unawaited(submit()) : null,
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
              child: _busy
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                        const SizedBox(width: 12),
                        Text(t.storage.connecting),
                      ],
                    )
                  : Text(t.storage.testAndSave),
            ),
          ),
        ],
      ],
    );
  }
}
