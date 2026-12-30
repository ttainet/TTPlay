import 'dart:async';
import 'dart:io';

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../focus/focusable_button.dart';
import '../../focus/focusable_text_field.dart';
import '../../i18n/strings.g.dart';
import '../../library/deterministic_keys.dart';
import '../../library/library_scan_service.dart';
import '../../services/file_picker_service.dart';
import '../../storage/drivers/quark_pc_session.dart';
import '../../storage/drivers/quark_storage_driver.dart';
import '../../storage/drivers/smb_storage_driver.dart';
import '../../storage/drivers/webdav_storage_driver.dart';
import '../../storage/mount_manager.dart';
import '../../storage/oauth_drive_provider.dart';
import '../../storage/storage_driver.dart';
import '../../storage/storage_mount.dart';
import '../../storage/storage_path.dart';
import '../../ttplay/ttplay_session_binder.dart';
import '../../utils/platform_detector.dart';
import '../../utils/snackbar_helper.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/desktop_top_bar.dart';
import '../../widgets/focusable_list_tile.dart';
import '../../widgets/settings_section.dart';
import 'drive_mount_settings_page.dart';
import 'mount_form_widgets.dart';
import 'mounts_screen.dart';
import 'oauth_drive_form.dart';
import 'quark_account_details.dart';
import 'quark_device_limit_dialog.dart';
import 'quark_mode_picker.dart';
import 'quark_qr_login_dialog.dart';
import 'storage_folder_picker.dart';
import 'storage_visuals.dart';

/// Adds a mount or edits an existing one.
///
/// A new mount starts on a type picker and then shows that type's form.
/// Saving first connects with the entered settings, so a mount that cannot be
/// reached is never stored.
class MountEditScreen extends StatefulWidget {
  const MountEditScreen({super.key, this.mount}) : _fromHome = false;
  const MountEditScreen.fromHome({super.key}) : mount = null, _fromHome = true;

  final StorageMount? mount;
  final bool _fromHome;

  @override
  State<MountEditScreen> createState() => _MountEditScreenState();
}

class _MountEditScreenState extends State<MountEditScreen> {
  static const double _fieldGap = 14;

  final _formKey = GlobalKey<FormState>();
  final _oauthFormKey = GlobalKey<OAuthDriveFormState>();

  /// Null while a new mount is still on the type picker.
  StorageKind? _kind;
  bool _quarkFn = false;
  OAuthDriveFormSnapshot _oauthSnapshot = (canSave: false, busy: false, error: null);

  late bool _allowInsecureTls;
  late bool _autoIncrementalScan;
  late final TextEditingController _name;
  late final TextEditingController _rootPath;
  late final TextEditingController _baseUrl;
  late final TextEditingController _fallbackUrls;
  late final TextEditingController _username;
  late final TextEditingController _password;
  late final TextEditingController _cookie;
  late final TextEditingController _includePaths;
  late final TextEditingController _excludePaths;

  /// Scan root subfolders stored in `MountKeys.includePaths`.
  late List<String> _selectedDirs;
  late List<String> _selectedMusicDirs;
  late String _localContentType;
  late QuarkMode _quarkMode;
  String? _verifiedCookie, _verifiedUid;
  StorageMount? _initialQuarkMount;
  late final TextEditingController _requestInterval;
  late final TextEditingController _host;
  late final TextEditingController _share;
  late final TextEditingController _domain;

  bool _saving = false;
  String? _error;
  String? _deviceLimitDetail;

  final _firstFocus = FocusNode(debugLabel: 'mount-form-first');

  bool get _editing => widget.mount != null;

  bool _canUseQuarkPc(BuildContext context) => !PlatformDetector.isTV() && PlatformDetector.isDesktop(context);

  @override
  void initState() {
    super.initState();
    final mount = widget.mount;
    _quarkFn =
        mount?.kind == StorageKind.oauthDrive && mount?.configString('driveProvider') == OAuthDriveProvider.quarkFn.id;
    _kind = _quarkFn ? StorageKind.quark : mount?.kind;
    _allowInsecureTls = mount?.configBool(MountKeys.allowInsecureTls) ?? false;
    _autoIncrementalScan = mount?.configBool(MountKeys.autoIncrementalScan) ?? false;
    _name = TextEditingController(text: mount?.displayName ?? '');
    _rootPath = TextEditingController(
      text: mount?.kind == StorageKind.local ? mount?.configString(MountKeys.rootPath) ?? '' : '',
    );
    _baseUrl = TextEditingController(text: mount?.configString(MountKeys.baseUrl) ?? '');
    _fallbackUrls = TextEditingController(text: mount?.fallbackAddresses.join('\n') ?? '');
    _username = TextEditingController(text: mount?.configString(MountKeys.username) ?? '');
    _password = TextEditingController(text: mount?.secret(MountKeys.secretPassword) ?? '');
    _cookie = TextEditingController(text: mount?.secret(MountKeys.secretCookie) ?? '');
    _verifiedCookie = _cookie.text;
    _verifiedUid = mount?.secret('verifiedAccountUid');
    final initialIncludes = [
      for (final p in mount?.configStringList(MountKeys.includePaths) ?? const <String>[]) StoragePath.normalize(p),
    ];
    if (mount?.kind == StorageKind.quark) {
      final savedFolderId = mount?.configString(MountKeys.rootFolderId) ?? QuarkStorageDriver.defaultRootFolderId;
      final savedFolderPath = StoragePath.normalize(mount?.configString(MountKeys.rootFolderPath) ?? StoragePath.root);
      if (savedFolderId != QuarkStorageDriver.defaultRootFolderId) {
        if (initialIncludes.isEmpty && savedFolderPath != StoragePath.root) {
          initialIncludes.add(savedFolderPath);
        }
      }
    }
    final smbLegacySubfolder = mount?.kind == StorageKind.smb
        ? (mount?.configString(MountKeys.rootPath)?.trim() ?? '')
        : '';
    if (smbLegacySubfolder.isNotEmpty) {
      final norm = StoragePath.normalize(smbLegacySubfolder);
      if (initialIncludes.isEmpty && norm != StoragePath.root) {
        initialIncludes.add(norm);
      }
    }
    _selectedDirs = [
      for (final p in initialIncludes)
        if (p != StoragePath.root) p,
    ];
    _selectedMusicDirs = [
      for (final p in mount?.musicIncludePaths ?? const <String>[])
        if (StoragePath.normalize(p) != StoragePath.root) StoragePath.normalize(p),
    ];
    _localContentType = mount?.localContentType ?? MountContentTypes.video;
    _includePaths = TextEditingController(text: _selectedDirs.join('\n'));
    _excludePaths = TextEditingController(text: mount?.configStringList(MountKeys.excludePaths).join('\n') ?? '');
    _host = TextEditingController(text: mount?.configString(MountKeys.host) ?? '');
    _share = TextEditingController(text: mount?.configString(MountKeys.share) ?? '');
    _domain = TextEditingController(text: mount?.configString(MountKeys.domain) ?? '');
    final parsedMode = QuarkMode.parse(mount?.configString(MountKeys.quarkMode));
    final unsupportedQuarkMode = mount?.kind == StorageKind.quark && !QuarkMode.supported.contains(parsedMode);
    _quarkMode = QuarkMode.supported.contains(parsedMode) ? parsedMode : QuarkMode.pc;
    if (unsupportedQuarkMode) {
      _cookie.clear();
      _verifiedCookie = '';
      _verifiedUid = null;
      _error = '网页版已停用，请点击使用 PC 客户端重新扫码登录。';
    }
    _requestInterval = TextEditingController(
      text:
          '${mount?.configInt(MountKeys.requestIntervalMs) ?? QuarkStorageDriver.defaultRequestInterval.inMilliseconds}',
    );
    if (_kind == StorageKind.quark && !_quarkFn) {
      _initialQuarkMount = _buildMount(StorageKind.quark);
    }
  }

  void _chooseKind(StorageKind kind) {
    setState(() {
      _kind = kind;
      _error = null;
      _deviceLimitDetail = null;
      if (kind == StorageKind.quark) {
        // Default to FN OAuth on both Desktop and Mobile; Desktop can switch to PC QR login.
        _quarkFn = true;
      } else {
        _quarkFn = false;
      }
    });
  }

  @override
  void dispose() {
    _firstFocus.dispose();
    for (final controller in [
      _name,
      _rootPath,
      _baseUrl,
      _fallbackUrls,
      _username,
      _password,
      _cookie,
      _includePaths,
      _excludePaths,
      _requestInterval,
      _host,
      _share,
      _domain,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  static List<String> _parsePaths(String raw) {
    final paths = <String>[];
    for (final segment in raw.split(RegExp(r'[\r\n,]+'))) {
      final trimmed = segment.trim();
      if (trimmed.isEmpty) continue;
      final normalized = StoragePath.normalize(trimmed);
      if (normalized == StoragePath.root) continue;
      if (!paths.contains(normalized)) paths.add(normalized);
    }
    return paths;
  }

  static List<String> _parseFallbackAddresses(String raw) => [
    ...{
      for (final value in raw.split(RegExp(r'[\r\n]+')))
        if (value.trim().isNotEmpty) value.trim(),
    },
  ];

  static bool _validWebDavAddress(String raw) {
    final uri = Uri.tryParse(raw.trim());
    return uri != null && (uri.scheme == 'http' || uri.scheme == 'https') && uri.host.isNotEmpty;
  }

  static String? _extractPcUid(String raw) {
    final session = QuarkPcSession.parse(raw.trim());
    if (!session.isValid) return null;
    final uid = session.uid.trim();
    return uid.isEmpty || uid == '0' ? null : uid;
  }

  StorageMount _buildMount(StorageKind kind) {
    final fallbacks = _parseFallbackAddresses(_fallbackUrls.text);
    final includes = _parsePaths(_includePaths.text);
    final musicIncludes = [
      for (final p in _selectedMusicDirs)
        if (p.trim().isNotEmpty && StoragePath.normalize(p) != StoragePath.root) StoragePath.normalize(p),
    ];
    final excludes = _parsePaths(_excludePaths.text);
    final filterConfig = <String, Object?>{
      if (includes.isNotEmpty) MountKeys.includePaths: includes,
      if (musicIncludes.isNotEmpty) MountKeys.musicIncludePaths: musicIncludes,
      if (excludes.isNotEmpty) MountKeys.excludePaths: excludes,
    };
    final (Map<String, Object?> config, Map<String, String> secrets) = switch (kind) {
      StorageKind.oauthDrive => throw StateError("OAuthDriveForm owns this mount"),
      StorageKind.local => (
        {
          MountKeys.rootPath: _rootPath.text.trim(),
          MountKeys.localContentType: _localContentType,
          MountKeys.autoIncrementalScan: _localContentType == MountContentTypes.music ? false : _autoIncrementalScan,
        },
        const <String, String>{},
      ),
      StorageKind.webdav => (
        {
          MountKeys.baseUrl: _baseUrl.text.trim(),
          if (fallbacks.isNotEmpty) MountKeys.fallbackUrls: fallbacks,
          MountKeys.username: _username.text.trim(),
          MountKeys.allowInsecureTls: _allowInsecureTls,
          ...filterConfig,
        },
        {if (_password.text.isNotEmpty) MountKeys.secretPassword: _password.text},
      ),
      StorageKind.quark => (() {
        final trimmed = _cookie.text.trim();
        final pcUid = _extractPcUid(trimmed);
        final verifiedUid = trimmed == _verifiedCookie ? (_verifiedUid ?? pcUid) : pcUid;
        return (
          {
            MountKeys.quarkMode: _quarkMode.name,
            MountKeys.autoIncrementalScan: _autoIncrementalScan,
            MountKeys.rootFolderId: QuarkStorageDriver.defaultRootFolderId,
            MountKeys.rootFolderPath: StoragePath.root,
            MountKeys.requestIntervalMs:
                int.tryParse(_requestInterval.text.trim()) ?? QuarkStorageDriver.defaultRequestInterval.inMilliseconds,
            ...filterConfig,
          },
          {MountKeys.secretCookie: trimmed, 'verifiedAccountUid': ?verifiedUid},
        );
      })(),
      StorageKind.smb => (
        (() {
          final address = SmbShareAddress.parse(host: _host.text, share: _share.text);
          final smbIncludes = <String>{
            ...includes,
            if (address.rootPath.isNotEmpty) StoragePath.normalize(address.rootPath),
          }.toList();
          return {
            MountKeys.host: address.host,
            if (fallbacks.isNotEmpty) MountKeys.fallbackUrls: fallbacks,
            MountKeys.share: address.share,
            MountKeys.username: _username.text.trim(),
            MountKeys.domain: _domain.text.trim(),
            ...filterConfig,
            if (smbIncludes.isNotEmpty) MountKeys.includePaths: smbIncludes,
          };
        })(),
        {if (_password.text.isNotEmpty) MountKeys.secretPassword: _password.text},
      ),
    };
    final name = _name.text.trim();
    final draft = StorageMount(
      id: widget.mount?.id ?? '',
      kind: kind,
      displayName: name.isEmpty ? storageKindLabel(kind) : name,
      config: config,
      secrets: secrets,
      createdAt: widget.mount?.createdAt,
    );
    final previous = widget.mount;
    final newSource =
        previous != null &&
        draft.kind != StorageKind.quark &&
        draft.hasPortableCredentials &&
        DeterministicKeys.canonicalSourceKey(draft) != DeterministicKeys.canonicalSourceKey(previous);
    return StorageMount(
      id: previous == null || newSource ? DeterministicKeys.deterministicSourceId(draft) : previous.id,
      kind: kind,
      displayName: draft.displayName,
      config: {
        ...config,
        if (!newSource)
          for (final k in ['linkedQuarkUid', 'originDevice', 'originalMountId', 'accountSourceKey'])
            k: ?widget.mount?.config[k],
      },
      secrets: secrets,
      createdAt: widget.mount?.createdAt,
    );
  }

  Future<void> _save() async {
    final kind = _kind;
    if (kind == null) return;
    if (kind == StorageKind.quark && _quarkFn) {
      await _oauthFormKey.currentState?.submit();
      return;
    }
    if (_saving || !(_formKey.currentState?.validate() ?? false)) return;
    if (kind != StorageKind.local) {
      final overlapError = StorageMount.validateFolderOverlap(_parsePaths(_includePaths.text), _selectedMusicDirs);
      if (overlapError != null) {
        setState(() => _error = overlapError);
        return;
      }
    }
    if (kind == StorageKind.quark) {
      final cookie = _cookie.text.trim();
      if (cookie.isEmpty) {
        setState(() => _error = t.storage.quarkLoginRequired);
        return;
      }
      final pcUid = _extractPcUid(cookie);
      if (pcUid == null) {
        setState(() => _error = '请输入有效的夸克 PC 会话凭据或使用扫码登录。');
        return;
      }
      final existing = widget.mount;
      final existingSupported =
          existing != null && QuarkMode.supported.contains(QuarkMode.parse(existing.configString(MountKeys.quarkMode)));
      if (existingSupported) {
        final expectedUid = DeterministicKeys.extractQuarkUid(existing);
        if (expectedUid != null && expectedUid != pcUid) {
          setState(() => _error = '当前授权的夸克账号与这个挂载不一致，请使用原网盘账号。');
          return;
        }
      }
    }
    final manager = context.read<MountManager>();
    final scans = context.read<LibraryScanService>();
    TtplaySessionBinder? binder;
    try {
      binder = context.read<TtplaySessionBinder?>();
    } on ProviderNotFoundException {
      binder = null;
    }
    final route = ModalRoute.of(context)!;
    setState(() {
      _saving = true;
      _error = null;
      _deviceLimitDetail = null;
    });

    String? error;
    String? deviceLimitDetail;
    try {
      final mount = _buildMount(kind);
      final duplicate = await manager.registry.findDuplicate(mount, ignoreId: widget.mount?.id);
      if (duplicate != null) {
        error = t.storage.duplicateMount(name: duplicate.displayName);
      } else if (_onlyQuarkOptionsChanged(mount)) {
        await manager.saveQuarkOptions(mount.id, autoIncrementalScan: _autoIncrementalScan);
        if (binder != null) {
          unawaited(binder.syncCloudProjection().catchError((Object _) => null));
        }
      } else {
        final resolved = await _probeOnSave(manager, mount);
        await scans.cancelAndAwaitMount(mount.id);
        await manager.save(kind == StorageKind.quark ? _buildMount(kind) : mount);
        await manager.applyProbeStatus(
          mount.id,
          resolved.status,
          kind: mount.kind,
          endpointIndex: resolved.endpointIndex,
        );
        if (mount.kind == StorageKind.quark) {
          unawaited(
            manager.probeMount(mount).then((status) => manager.applyProbeStatus(mount.id, status, kind: mount.kind)),
          );
        }
        if (binder != null) {
          unawaited(binder.syncCloudProjection().catchError((Object _) => null));
        }
      }
    } on QuarkDeviceLimitException catch (e) {
      error = e.message;
      deviceLimitDetail = e.rawDetail;
    } on StorageException catch (e) {
      error = e.message;
      if (QuarkStorageDriver.isDeviceLimitError(e)) {
        deviceLimitDetail = e.message;
      }
    } catch (e) {
      error = formatDriveUiError(e);
    }

    if (!mounted) return;
    if (error == null) {
      _finishSave(route);
    } else {
      setState(() {
        _saving = false;
        _error = error;
        _deviceLimitDetail = deviceLimitDetail;
      });
      if (deviceLimitDetail != null) {
        await _showQuarkDeviceLimitDialog(rawDetail: deviceLimitDetail);
      }
    }
  }

  Future<void> _showQuarkDeviceLimitDialog({String? rawDetail}) async {
    final allowSwitchToFn = !_editing && _kind == StorageKind.quark && !_quarkFn;
    final switchToFn = await showQuarkDeviceLimitDialog(
      context,
      rawDetail: rawDetail ?? _deviceLimitDetail,
      allowSwitchToFn: allowSwitchToFn,
    );
    if (switchToFn && mounted && allowSwitchToFn) {
      setState(() {
        _quarkFn = true;
        _error = null;
        _deviceLimitDetail = null;
      });
    }
  }

  void _finishSave(ModalRoute<dynamic> editor) {
    if (!editor.isActive) return;
    final navigator = editor.navigator!;
    if (widget._fromHome) {
      final list = MaterialPageRoute<void>(
        settings: RouteSettings(name: t.storage.title),
        builder: (_) => const MountsScreen(),
      );
      if (editor.isCurrent) {
        navigator.pushReplacement(list);
      } else {
        navigator.replace(oldRoute: editor, newRoute: list);
      }
    } else if (editor.isCurrent) {
      navigator.pop();
    } else {
      navigator.removeRoute(editor);
    }
  }

  Future<({MountOnlineStatus status, int endpointIndex})> _probeOnSave(MountManager manager, StorageMount mount) async {
    final primary = manager.createDriver(mount, useFallback: false);
    try {
      await primary.check();
      if (primary is QuarkStorageDriver) {
        final restored = mount.id.startsWith('member:');
        final expected = mount.configString('linkedQuarkUid') ?? DeterministicKeys.extractQuarkUid(mount);
        final cookie = _cookie.text.trim();
        var uid = _extractPcUid(cookie) ?? (_verifiedCookie == cookie ? _verifiedUid : null);
        if (uid == null) {
          try {
            uid = (await primary.accountInfo()).uid;
          } on StorageException {
            if (restored) rethrow;
          }
        }
        if (restored && expected != null && (uid == null || uid != expected)) {
          throw const StorageException(StorageErrorKind.other, '当前授权的夸克账号与这个挂载不一致，请使用原网盘账号。');
        }
        _verifiedCookie = cookie;
        _verifiedUid = uid == null || uid.trim().isEmpty || uid == '0' ? null : uid;
      }
      return (status: MountOnlineStatus.onlinePrimary, endpointIndex: 0);
    } on StorageException {
      final fallbacks = mount.fallbackAddresses;
      if (fallbacks.isEmpty || (mount.kind != StorageKind.webdav && mount.kind != StorageKind.smb)) {
        rethrow;
      }
      Object? lastError;
      for (var index = 1; index <= fallbacks.length; index++) {
        final fallback = manager.createDriver(mount, endpointIndex: index);
        try {
          await fallback.check();
          return (status: MountOnlineStatus.onlineFallback, endpointIndex: index);
        } catch (error) {
          lastError = error;
        } finally {
          await fallback.close();
        }
      }
      if (lastError is StorageException) throw lastError;
      rethrow;
    } finally {
      await primary.close();
    }
  }

  bool _onlyQuarkOptionsChanged(StorageMount mount) {
    final initial = _initialQuarkMount;
    if (initial == null || mount.kind != StorageKind.quark) return false;
    return initial.displayName == mount.displayName &&
        mapEquals(initial.secrets, mount.secrets) &&
        initial.configBool(MountKeys.autoIncrementalScan) != _autoIncrementalScan &&
        const DeepCollectionEquality().equals(mount.config, {
          ...initial.config,
          MountKeys.autoIncrementalScan: _autoIncrementalScan,
        });
  }

  Future<void> _pickFolder() async {
    final path = await FilePickerService.instance.getDirectoryPath(dialogTitle: t.storage.selectFolder);
    if (path != null && mounted) setState(() => _rootPath.text = path);
  }

  Future<void> _scanQuark() async {
    final device = _quarkMode == QuarkMode.pc ? QuarkPcSession.tryParseDevice(_cookie.text.trim()) : null;
    final registry = context.read<MountManager>().registry;
    final cookie = await showQuarkQrLoginDialog(context, mode: _quarkMode, device: device);
    if (cookie == null || !mounted) return;
    final scannedUid = _extractPcUid(cookie);
    if (scannedUid == null) {
      setState(() => _error = '夸克 PC 会话缺少有效账号标识，请重新扫码。');
      return;
    }
    final existing = widget.mount;
    final existingSupported =
        existing != null && QuarkMode.supported.contains(QuarkMode.parse(existing.configString(MountKeys.quarkMode)));
    if (existingSupported) {
      final expectedUid = DeterministicKeys.extractQuarkUid(existing);
      if (expectedUid != null && expectedUid != scannedUid) {
        setState(() => _error = '当前扫码的夸克账号与这个挂载不一致，请使用原网盘账号。');
        return;
      }
    }
    final candidate = StorageMount(
      id: existing?.id ?? '',
      kind: StorageKind.quark,
      displayName: '',
      config: {MountKeys.quarkMode: _quarkMode.name, 'originalMountId': ?existing?.configString('originalMountId')},
      secrets: {MountKeys.secretCookie: cookie, 'verifiedAccountUid': scannedUid},
    );
    final duplicate = await registry.findDuplicate(candidate, ignoreId: existing?.id);
    if (!mounted) return;
    if (duplicate != null) {
      setState(() => _error = t.storage.duplicateMount(name: duplicate.displayName));
      return;
    }
    setState(() {
      _cookie.text = cookie;
      _verifiedCookie = cookie;
      _verifiedUid = scannedUid;
      _error = null;
      _deviceLimitDetail = null;
    });
  }

  Future<void> _addScanFolder(StorageKind kind, {bool isMusic = false}) async {
    StorageDriver driver;
    switch (kind) {
      case StorageKind.quark:
        final cookie = _cookie.text.trim();
        if (cookie.isEmpty) {
          setState(() => _error = t.storage.quarkFolderNeedsLogin);
          return;
        }
        driver = QuarkStorageDriver(
          cookie: cookie,
          mode: _quarkMode,
          requestInterval: const Duration(milliseconds: 300),
        );
      case StorageKind.smb:
        if (_host.text.trim().isEmpty) {
          setState(() => _error = t.storage.smbFolderNeedsServer);
          return;
        }
        final whole = _buildMount(StorageKind.smb);
        try {
          driver = SmbStorageDriver.fromMount(whole);
        } on StorageException catch (e) {
          setState(() => _error = e.message);
          return;
        }
      case StorageKind.webdav:
        final whole = _buildMount(StorageKind.webdav);
        try {
          driver = WebDavStorageDriver.fromMount(whole);
        } on StorageException catch (e) {
          setState(() => _error = e.message);
          return;
        }
      case StorageKind.oauthDrive:
      case StorageKind.local:
        return;
    }
    try {
      final picked = await showStorageFolderPicker(context, driver: driver);
      if (picked == null || !mounted) return;
      final norm = StoragePath.normalize(picked.path);
      if (isMusic) {
        if (norm == StoragePath.root) {
          setState(() => _error = '音乐目录请选择具体的子文件夹（不支持根目录）');
          return;
        }
        final candidateMusic = _selectedMusicDirs.contains(norm) ? _selectedMusicDirs : [..._selectedMusicDirs, norm];
        final overlap = StorageMount.validateFolderOverlap(_selectedDirs, candidateMusic);
        if (overlap != null) {
          setState(() => _error = overlap);
          return;
        }
        setState(() {
          _selectedMusicDirs = candidateMusic;
          _error = null;
          _deviceLimitDetail = null;
        });
        return;
      }
      final candidateVideo = norm == StoragePath.root
          ? <String>[]
          : (_selectedDirs.contains(norm) ? _selectedDirs : [..._selectedDirs, norm]);
      final overlap = StorageMount.validateFolderOverlap(candidateVideo, _selectedMusicDirs);
      if (overlap != null) {
        setState(() => _error = overlap);
        return;
      }
      setState(() {
        _selectedDirs = candidateVideo;
        _includePaths.text = _selectedDirs.join('\n');
        _error = null;
        _deviceLimitDetail = null;
      });
    } finally {
      await driver.close();
    }
  }

  void _removeScanFolder(String path) {
    setState(() {
      _selectedDirs = [
        for (final dir in _selectedDirs)
          if (dir != path) dir,
      ];
      _includePaths.text = _selectedDirs.join('\n');
    });
  }

  void _removeMusicFolder(String path) {
    setState(() {
      _selectedMusicDirs = [
        for (final dir in _selectedMusicDirs)
          if (dir != path) dir,
      ];
    });
  }

  Future<void> _scanFolderNow(String path, {required bool isMusic}) async {
    final saved = widget.mount;
    if (saved == null || !saved.canScanOnDevice) return;
    final configured = isMusic ? saved.musicIncludePaths : saved.configStringList(MountKeys.includePaths);
    if (!configured.contains(path)) {
      showAppSnackBar(context, '请先保存挂载配置后再扫描此目录');
      return;
    }
    final scans = context.read<LibraryScanService>();
    final res = await scans.scanDirectory(saved, path, isMusic: isMusic);
    if (!mounted) return;
    if (!res.started) {
      showErrorSnackBar(context, '当前已有扫描任务正在运行或目录不可扫描');
    } else {
      showAppSnackBar(context, '正在按${isMusic ? '音乐' : '影视'}目录扫描「$path」');
    }
  }

  Widget _scanFoldersTile(StorageKind kind) {
    final canScanSaved = widget.mount != null && widget.mount!.canScanOnDevice && !_saving;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MountFoldersCard(
          title: '影视目录',
          emptyText: _selectedMusicDirs.isEmpty ? t.storage.allFolders : '未启用影视扫描（仅扫描音乐目录）',
          paths: _selectedDirs,
          addLabel: '添加影视目录',
          onAdd: _saving ? null : () => _addScanFolder(kind),
          onRemove: _saving ? null : _removeScanFolder,
          onScanDir: canScanSaved ? (path) => unawaited(_scanFolderNow(path, isMusic: false)) : null,
        ),
        const SizedBox(height: _fieldGap),
        MountFoldersCard(
          title: '音乐目录（仅手动全量扫描，不参与自动增量）',
          emptyText: '未添加音乐目录',
          paths: _selectedMusicDirs,
          addLabel: '添加音乐目录',
          icon: Symbols.library_music_rounded,
          onAdd: _saving ? null : () => _addScanFolder(kind, isMusic: true),
          onRemove: _saving ? null : _removeMusicFolder,
          onScanDir: canScanSaved ? (path) => unawaited(_scanFolderNow(path, isMusic: true)) : null,
        ),
      ],
    );
  }

  static String? _required(String? value) => (value == null || value.trim().isEmpty) ? t.storage.required : null;

  static InputDecoration _decoration(String label, {String? hint, String? helper, Widget? suffixIcon}) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      helperText: helper,
      helperMaxLines: 2,
      suffixIcon: suffixIcon,
      border: const OutlineInputBorder(),
    );
  }

  Widget _credentials() {
    return Column(
      children: [
        FocusableTextFormField(
          controller: _username,
          tvTextInputAutoOpenBehavior: TvTextInputAutoOpenBehavior.never,
          decoration: _decoration(t.storage.username),
          autocorrect: false,
        ),
        const SizedBox(height: _fieldGap),
        FocusableTextFormField(
          tvTextInputAutoOpenBehavior: TvTextInputAutoOpenBehavior.never,
          controller: _password,
          decoration: _decoration(t.storage.password),
          obscureText: true,
          autocorrect: false,
          enableSuggestions: false,
        ),
      ],
    );
  }

  List<Widget> _connectionFields(StorageKind kind) {
    switch (kind) {
      case StorageKind.local:
        final canBrowse = Platform.isWindows || Platform.isMacOS || Platform.isLinux;
        return [
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: MountContentTypes.video, icon: AppIcon(Symbols.movie_rounded, size: 18), label: Text('影视目录')),
              ButtonSegment(value: MountContentTypes.music, icon: AppIcon(Symbols.library_music_rounded, size: 18), label: Text('音乐目录')),
            ],
            selected: {_localContentType},
            onSelectionChanged: _saving ? null : (sel) => setState(() => _localContentType = sel.first),
          ),
          const SizedBox(height: _fieldGap),
          FocusableTextFormField(
            tvTextInputAutoOpenBehavior: TvTextInputAutoOpenBehavior.never,
            controller: _rootPath,
            focusNode: _firstFocus,
            decoration: _decoration(
              t.storage.folderPath,
              suffixIcon: canBrowse
                  ? IconButton(
                      tooltip: t.storage.browse,
                      icon: const AppIcon(Symbols.folder_open_rounded),
                      onPressed: _pickFolder,
                    )
                  : null,
            ),
            validator: _required,
          ),
          if (_localContentType != MountContentTypes.music) ...[
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('自动增量扫描'),
              subtitle: const Text('仅在完成至少一次手动扫描后自动增量检查影视变更'),
              value: _autoIncrementalScan,
              onChanged: _saving ? null : (v) => setState(() => _autoIncrementalScan = v),
            ),
          ] else ...[
            const SizedBox(height: 8),
            const Text('音乐目录仅支持在「音乐」页签或存储源中手动执行全量扫描', style: TextStyle(fontSize: 12)),
          ],
        ];
      case StorageKind.webdav:
        return [
          FocusableTextFormField(
            tvTextInputAutoOpenBehavior: TvTextInputAutoOpenBehavior.never,
            controller: _baseUrl,
            focusNode: _firstFocus,
            decoration: _decoration(t.storage.url, hint: 'https://nas.example/dav/media'),
            keyboardType: TextInputType.url,
            autocorrect: false,
            validator: (value) {
              return _validWebDavAddress(value ?? '') ? null : t.storage.urlInvalid;
            },
          ),
          const SizedBox(height: _fieldGap),
          FocusableTextFormField(
            tvTextInputAutoOpenBehavior: TvTextInputAutoOpenBehavior.never,
            controller: _fallbackUrls,
            maxLines: 3,
            decoration: _decoration(
              t.storage.fallbackUrl,
              hint: 'https://ddns.example:5244/dav/media',
              helper: t.storage.fallbackUrlHelp,
            ),
            keyboardType: TextInputType.multiline,
            autocorrect: false,
            validator: (value) {
              final addresses = _parseFallbackAddresses(value ?? '');
              return addresses.every(_validWebDavAddress) ? null : t.storage.urlInvalid;
            },
          ),
          const SizedBox(height: _fieldGap),
          _credentials(),
          const SizedBox(height: _fieldGap),
          _scanFoldersTile(StorageKind.webdav),
        ];
      case StorageKind.smb:
        return [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 3,
                child: FocusableTextFormField(
                  tvTextInputAutoOpenBehavior: TvTextInputAutoOpenBehavior.never,
                  controller: _host,
                  focusNode: _firstFocus,
                  decoration: _decoration(t.storage.smbHost, hint: '192.168.1.10'),
                  autocorrect: false,
                  validator: _required,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 2,
                child: FocusableTextFormField(
                  tvTextInputAutoOpenBehavior: TvTextInputAutoOpenBehavior.never,
                  controller: _share,
                  decoration: _decoration(t.storage.smbShare),
                  autocorrect: false,
                  validator: (value) {
                    if ((value ?? '').trim().isNotEmpty) return null;
                    return SmbShareAddress.parse(host: _host.text).isValid ? null : _required(value);
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: _fieldGap),
          FocusableTextFormField(
            tvTextInputAutoOpenBehavior: TvTextInputAutoOpenBehavior.never,
            controller: _fallbackUrls,
            maxLines: 3,
            decoration: _decoration(
              t.storage.smbFallbackHost,
              hint: 'ddns.example.com',
              helper: t.storage.fallbackUrlHelp,
            ),
            autocorrect: false,
          ),
          const SizedBox(height: _fieldGap),
          _credentials(),
          const SizedBox(height: _fieldGap),
          _scanFoldersTile(StorageKind.smb),
        ];
      case StorageKind.oauthDrive:
        return const [];
      case StorageKind.quark:
        final allowPc = _canUseQuarkPc(context);
        final showModePicker = (!_editing && allowPc) || (_editing && _quarkFn && allowPc);
        return [
          if (showModePicker) ...[
            QuarkModePicker(
              mode: _quarkMode,
              fnSelected: _quarkFn,
              onSelectFn: _editing || _saving
                  ? null
                  : () => setState(() {
                      _quarkFn = true;
                      _error = null;
                      _deviceLimitDetail = null;
                    }),
              firstFocus: _firstFocus,
              onChanged: _saving || (_editing && _quarkFn)
                  ? null
                  : (mode) => setState(() {
                      _quarkFn = false;
                      _error = null;
                      _deviceLimitDetail = null;
                      if (_quarkMode != mode) {
                        _quarkMode = mode;
                        _cookie.clear();
                      }
                    }),
            ),
            const SizedBox(height: _fieldGap),
          ],
          if (_quarkFn)
            OAuthDriveForm(
              key: _oauthFormKey,
              provider: OAuthDriveProvider.quarkFn,
              mount: widget.mount,
              externalSubmit: true,
              onStateChanged: (next) {
                if (mounted) setState(() => _oauthSnapshot = next);
              },
              onSavingChanged: (saving) => setState(() => _saving = saving),
              onSwitchToQuarkPc: !_editing && allowPc ? () => setState(() => _quarkFn = false) : null,
              onSaved: () => _finishSave(ModalRoute.of(context)!),
            )
          else
            _quarkLoginFields(allowPcQr: allowPc),
        ];
    }
  }

  Widget _quarkLoginFields({required bool allowPcQr}) {
    final cookie = _cookie.text.trim();
    final saved = widget.mount;
    final usesSavedLogin =
        saved != null &&
        cookie == saved.secret(MountKeys.secretCookie)?.trim() &&
        _quarkMode == QuarkMode.parse(saved.configString(MountKeys.quarkMode));

    Widget fields([AsyncSnapshot<QuarkAccountInfo?>? snapshot]) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _QuarkLoginTile(
            signedIn: cookie.isNotEmpty,
            onScan: _saving || !allowPcQr ? null : _scanQuark,
            allowPcQr: allowPcQr,
            snapshot: snapshot,
          ),
          const SizedBox(height: _fieldGap),
          _scanFoldersTile(StorageKind.quark),
          const SizedBox(height: _fieldGap),
          Material(
            color: storageThemeColors(context).surface,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              side: BorderSide(color: storageThemeColors(context).outline),
              borderRadius: BorderRadius.circular(14),
            ),
            child: FocusableSwitchListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
              dense: false,
              title: const Text('自动增量扫描（仅影视目录）'),
              subtitle: Text(
                _selectedDirs.isEmpty && _selectedMusicDirs.isNotEmpty
                    ? '当前未配置影视目录，增量扫描不会检查音乐目录。'
                    : '完成首次扫描后定时检查夸克影视文件变更。音乐目录仅支持全量扫描。',
              ),
              value: _autoIncrementalScan,
              onChanged: _saving ? null : (value) => setState(() => _autoIncrementalScan = value),
            ),
          ),
        ],
      );
    }

    return cookie.isEmpty
        ? fields()
        : QuarkAccountLoader(
            mount: usesSavedLogin ? saved : _buildMount(StorageKind.quark),
            draft: !usesSavedLogin,
            builder: (_, snapshot) => fields(snapshot),
          );
  }

  List<Widget> _pathFilterFields() {
    return [
      FocusableTextFormField(
        tvTextInputAutoOpenBehavior: TvTextInputAutoOpenBehavior.never,
        controller: _includePaths,
        decoration: _decoration(t.storage.includePaths, hint: '/Movies, /Anime', helper: t.storage.includePathsHelp),
        minLines: 1,
        maxLines: 3,
        autocorrect: false,
        onChanged: (value) {
          final parsed = _parsePaths(value);
          setState(() => _selectedDirs = parsed);
        },
      ),
      const SizedBox(height: _fieldGap),
      FocusableTextFormField(
        tvTextInputAutoOpenBehavior: TvTextInputAutoOpenBehavior.never,
        controller: _excludePaths,
        decoration: _decoration(
          t.storage.excludePaths,
          hint: '/Photos, /Recordings',
          helper: t.storage.excludePathsHelp,
        ),
        minLines: 1,
        maxLines: 3,
        autocorrect: false,
      ),
    ];
  }

  List<Widget> _advancedFields(StorageKind kind) {
    switch (kind) {
      case StorageKind.oauthDrive:
      case StorageKind.local:
        return const [];
      case StorageKind.webdav:
        return [
          FocusableSwitchListTile(
            contentPadding: EdgeInsets.zero,
            dense: false,
            title: Text(t.storage.allowSelfSigned),
            value: _allowInsecureTls,
            onChanged: (value) => setState(() => _allowInsecureTls = value),
          ),
          const SizedBox(height: _fieldGap),
          ..._pathFilterFields(),
        ];
      case StorageKind.smb:
        return [
          FocusableTextFormField(
            controller: _domain,
            tvTextInputAutoOpenBehavior: TvTextInputAutoOpenBehavior.never,
            decoration: _decoration(t.storage.smbDomain),
            autocorrect: false,
          ),
          const SizedBox(height: _fieldGap),
          ..._pathFilterFields(),
        ];
      case StorageKind.quark:
        return [
          ..._pathFilterFields(),
          const SizedBox(height: _fieldGap),
          FocusableTextFormField(
            tvTextInputAutoOpenBehavior: TvTextInputAutoOpenBehavior.never,
            controller: _requestInterval,
            decoration: _decoration(
              t.storage.requestInterval,
              helper: t.storage.requestIntervalHelp(min: QuarkStorageDriver.minRequestIntervalMs),
            ),
            keyboardType: TextInputType.number,
            validator: (value) {
              final parsed = int.tryParse(value?.trim() ?? '');
              return parsed != null && parsed >= QuarkStorageDriver.minRequestIntervalMs
                  ? null
                  : t.storage.requestIntervalInvalid(min: QuarkStorageDriver.minRequestIntervalMs);
            },
          ),
          const SizedBox(height: _fieldGap),
          FocusableTextFormField(
            tvTextInputAutoOpenBehavior: TvTextInputAutoOpenBehavior.never,
            controller: _cookie,
            decoration: _decoration(t.storage.quarkCookieManual),
            minLines: 1,
            maxLines: 3,
            autocorrect: false,
            enableSuggestions: false,
            onChanged: (_) => setState(() {}),
          ),
        ];
    }
  }

  Future<void> _openDriveSettings(OAuthDriveProvider provider) async {
    final route = ModalRoute.of(context)!;
    final saved = await DriveMountSettingsPage.open(context, provider);
    if (mounted && saved == true) _finishSave(route);
  }

  bool _hasTtplayAccount(BuildContext context) {
    try {
      return context.watch<TtplaySessionBinder?>()?.cloudApiClient != null;
    } on ProviderNotFoundException {
      return false;
    }
  }

  Widget _picker() {
    final phone = PlatformDetector.isPhone(context);
    final allowPc = _canUseQuarkPc(context);
    final signedIn = _hasTtplayAccount(context);
    final colors = storageThemeColors(context);
    final theme = Theme.of(context);

    Widget phoneTile(StorageKind kind, {OAuthDriveProvider? provider, bool autofocus = false}) {
      return FocusableListTile(
        autofocus: autofocus,
        dense: false,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        leading: StorageKindBadge(kind: kind, provider: provider, size: 40),
        title: Text(storageKindLabel(kind, provider: provider)),
        subtitle: Text(
          storageSourceDescription(kind, provider: provider, allowQuarkPc: allowPc),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: const AppIcon(Symbols.chevron_right_rounded),
        onTap: provider == null ? () => _chooseKind(kind) : () => _openDriveSettings(provider),
      );
    }

    Widget desktopCard(StorageKind kind, {OAuthDriveProvider? provider, bool autofocus = false}) {
      return DecoratedBox(
        decoration: BoxDecoration(
          color: colors.surface,
          border: Border.all(color: colors.outline),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(14),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            autofocus: autofocus,
            onTap: provider == null ? () => _chooseKind(kind) : () => _openDriveSettings(provider),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
              child: Row(
                children: [
                  StorageKindBadge(kind: kind, provider: provider, size: 44),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          storageKindLabel(kind, provider: provider),
                          style: theme.textTheme.titleSmall,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 3),
                        Text(
                          storageSourceDescription(kind, provider: provider, allowQuarkPc: allowPc),
                          style: theme.textTheme.bodySmall?.copyWith(color: colors.textMuted),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  AppIcon(Symbols.chevron_right_rounded, size: 20, color: colors.textMuted),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final cloudProviders = [
      for (final provider in OAuthDriveProvider.values)
        if (provider != OAuthDriveProvider.quarkFn && (!provider.isDesktopOnlyMount || allowPc)) provider,
    ];

    if (phone) {
      return ListView(
        padding: const EdgeInsets.only(top: 4, bottom: 24),
        children: [
          SettingsGroup(title: '本地存储', children: [phoneTile(StorageKind.local, autofocus: true)]),
          SettingsGroup(title: '网络存储', children: [phoneTile(StorageKind.smb), phoneTile(StorageKind.webdav)]),
          SettingsGroup(
            title: '云盘存储',
            children: [
              phoneTile(StorageKind.quark),
              for (final provider in cloudProviders) phoneTile(StorageKind.oauthDrive, provider: provider),
            ],
          ),
        ],
      );
    }

    Widget groupHeader(String title, {String? badge}) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(4, 20, 4, 10),
        child: Row(
          children: [
            Text(
              title,
              style: theme.textTheme.labelLarge?.copyWith(color: colors.textMuted, fontWeight: FontWeight.w600),
            ),
            if (badge != null) ...[
              const SizedBox(width: 8),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.text.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  child: Text(badge, style: theme.textTheme.labelSmall?.copyWith(color: colors.textMuted)),
                ),
              ),
            ],
          ],
        ),
      );
    }

    Widget grid(List<Widget> cards) {
      return LayoutBuilder(
        builder: (context, constraints) {
          final twoColumns = constraints.maxWidth >= 500;
          if (!twoColumns) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < cards.length; i++) ...[if (i > 0) const SizedBox(height: 10), cards[i]],
              ],
            );
          }
          const gap = 10.0;
          final rows = <Widget>[];
          for (var i = 0; i < cards.length; i += 2) {
            final first = cards[i];
            final second = i + 1 < cards.length ? cards[i + 1] : null;
            rows.add(
              Padding(
                padding: EdgeInsets.only(top: i == 0 ? 0 : gap),
                child: IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: first),
                      const SizedBox(width: gap),
                      Expanded(child: second ?? const SizedBox.shrink()),
                    ],
                  ),
                ),
              ),
            );
          }
          return Column(children: rows);
        },
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
      children: [
        groupHeader('本地与局域网存储'),
        grid([
          desktopCard(StorageKind.local, autofocus: true),
          desktopCard(StorageKind.smb),
          desktopCard(StorageKind.webdav),
        ]),
        groupHeader('云盘存储', badge: signedIn ? null : '网盘授权需登录 TTPlay'),
        grid([
          desktopCard(StorageKind.quark),
          for (final provider in cloudProviders) desktopCard(StorageKind.oauthDrive, provider: provider),
        ]),
      ],
    );
  }

  void _changeType() => setState(() {
    _kind = null;
    _quarkFn = false;
    _error = null;
    _deviceLimitDetail = null;
  });

  Widget _form(StorageKind kind) {
    final theme = Theme.of(context);
    final allowPc = _canUseQuarkPc(context);
    final advanced = _quarkFn ? const <Widget>[] : _advancedFields(kind);
    final headerProvider = (kind == StorageKind.quark && _quarkFn) ? OAuthDriveProvider.quarkFn : null;
    final headerKind = (kind == StorageKind.quark && _quarkFn) ? StorageKind.oauthDrive : kind;
    return Form(
      key: _formKey,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          MountHeaderCard(
            kind: headerKind,
            provider: headerProvider,
            title: storageKindLabel(kind),
            subtitle: storageSourceDescription(kind, provider: headerProvider, allowQuarkPc: allowPc),
            onChangeType: !_editing && !_saving ? _changeType : null,
          ),
          MountSectionTitle(t.storage.sectionConnection),
          ..._connectionFields(kind),
          if (!_quarkFn) ...[
            MountSectionTitle(t.storage.sectionLibrary),
            FocusableTextFormField(
              tvTextInputAutoOpenBehavior: TvTextInputAutoOpenBehavior.never,
              controller: _name,
              decoration: _decoration(t.storage.fieldName, hint: storageKindLabel(kind), helper: t.storage.nameHint),
            ),
          ],
          if (advanced.isNotEmpty) ...[
            const SizedBox(height: 12),
            Theme(
              data: theme.copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                tilePadding: EdgeInsets.zero,
                childrenPadding: const EdgeInsets.only(top: 6, bottom: 8),
                maintainState: true,
                title: Text(t.storage.sectionAdvanced, style: theme.textTheme.titleSmall),
                children: advanced,
              ),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (PlatformDetector.isTV()) {
      return buildTvMountReadOnlyScaffold(context, title: _editing ? t.storage.editMount : t.storage.addMount);
    }
    if (!_canUseQuarkPc(context) && _editing && _kind == StorageKind.quark && !_quarkFn) {
      return buildDesktopOnlyQuarkPcReadOnlyScaffold(context, title: t.storage.editMount);
    }

    final kind = _kind;
    if (kind == StorageKind.oauthDrive) {
      final provider = OAuthDriveProvider.fromId(widget.mount?.configString('driveProvider'));
      if (provider == null) {
        return Scaffold(
          appBar: DesktopTopBarScope.isActive(context) ? null : AppBar(title: Text(t.storage.editMount)),
          body: const Center(child: Text('此网盘类型暂不支持编辑')),
        );
      }
      return DriveMountSettingsPage.forProvider(
        provider,
        mount: widget.mount,
        onSaved: () => _finishSave(ModalRoute.of(context)!),
      );
    }

    final isOAuthQuark = kind == StorageKind.quark && _quarkFn;
    final effectiveSaving = isOAuthQuark ? _oauthSnapshot.busy : _saving;
    final effectiveError = isOAuthQuark ? _oauthSnapshot.error : _error;
    final effectiveEnabled = !isOAuthQuark || _oauthSnapshot.canSave;
    final showTypePickerOnBack = !_editing && kind != null;

    return PopScope(
      canPop: !effectiveSaving && !showTypePickerOnBack,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !effectiveSaving && showTypePickerOnBack) _changeType();
      },
      child: Scaffold(
        appBar: DesktopTopBarScope.isActive(context)
            ? null
            : AppBar(
                title: Text(
                  _editing ? t.storage.editMount : (kind == null ? t.storage.chooseType : t.storage.addMount),
                ),
                leading: showTypePickerOnBack
                    ? IconButton(
                        tooltip: t.common.back,
                        icon: const AppIcon(Symbols.arrow_back_rounded),
                        onPressed: effectiveSaving ? null : _changeType,
                      )
                    : null,
              ),
        body: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: storageContentMaxWidth),
            child: kind == null ? _picker() : _form(kind),
          ),
        ),
        bottomNavigationBar: kind == null
            ? null
            : MountBottomActionBar(
                saving: effectiveSaving,
                enabled: effectiveEnabled,
                error: effectiveError,
                errorActionLabel: !isOAuthQuark && _deviceLimitDetail != null ? '查看原因' : null,
                onErrorAction: !isOAuthQuark && _deviceLimitDetail != null
                    ? () => unawaited(_showQuarkDeviceLimitDialog())
                    : null,
                onPressed: _save,
              ),
      ),
    );
  }
}

/// Sign-in state for a Quark PC-protocol mount with the button that starts a QR login.
class _QuarkLoginTile extends StatelessWidget {
  const _QuarkLoginTile({required this.signedIn, required this.onScan, required this.allowPcQr, this.snapshot});

  final bool signedIn;
  final VoidCallback? onScan;
  final bool allowPcQr;
  final AsyncSnapshot<QuarkAccountInfo?>? snapshot;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = storageThemeColors(context);
    final errorLabel = quarkAccountErrorLabel(snapshot);
    final (title, icon, iconColor) = switch (errorLabel) {
      final error? => (error, Symbols.error_rounded, scheme.error),
      _ when signedIn => (t.storage.quarkSignedIn, Symbols.check_circle_rounded, scheme.primary),
      _ => (t.storage.quarkSignedOut, Symbols.account_circle_rounded, colors.textMuted),
    };
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border.all(color: errorLabel != null ? scheme.error.withValues(alpha: 0.6) : colors.outline),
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
                    style: theme.textTheme.titleSmall?.copyWith(color: errorLabel != null ? scheme.error : null),
                  ),
                  if (errorLabel == null && snapshot != null) ...[
                    const SizedBox(height: 4),
                    QuarkAccountDetails(snapshot: snapshot!),
                  ],
                  if (!allowPcQr) ...[
                    const SizedBox(height: 4),
                    Text('PC 客户端扫码登录仅支持在电脑端操作', style: theme.textTheme.bodySmall?.copyWith(color: colors.textMuted)),
                  ],
                ],
              ),
            ),
            if (allowPcQr)
              FocusableButton(
                autofocus: !signedIn,
                onPressed: onScan,
                child: signedIn
                    ? OutlinedButton.icon(
                        onPressed: onScan,
                        icon: const AppIcon(Symbols.qr_code_scanner_rounded, size: 18),
                        label: Text(t.storage.quarkRescan),
                      )
                    : FilledButton.icon(
                        onPressed: onScan,
                        icon: const AppIcon(Symbols.qr_code_scanner_rounded, size: 18),
                        label: Text(t.storage.quarkScan),
                      ),
              ),
          ],
        ),
      ),
    );
  }
}
