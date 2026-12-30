import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../focus/focusable_wrapper.dart';
import '../../focus/key_event_utils.dart';
import '../../i18n/strings.g.dart';
import '../../library/library_scan_service.dart';
import '../../utils/platform_detector.dart';
import '../../storage/mount_manager.dart';
import '../../storage/oauth_drive_provider.dart';
import '../../storage/storage_driver.dart';
import '../../storage/storage_mount.dart';
import '../../storage/storage_path.dart';
import '../../theme/mono_tokens.dart';
import '../../theme/v3_surfaces.dart';
import '../../utils/formatters.dart';
import '../../utils/snackbar_helper.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/desktop_top_bar.dart';
import '../../widgets/tv_remote_hint_bar.dart';
import 'storage_preview_screen.dart';
import 'storage_visuals.dart';

enum _EntryCategory {
  folder,
  video,
  audio,
  subtitle,
  image,
  other;

  bool get isPlayable => this == video || this == audio;
}

enum _BrowserSortMode {
  name('名称'),
  size('大小'),
  modified('时间');

  const _BrowserSortMode(this.label);
  final String label;

  _BrowserSortMode get next => switch (this) {
    _BrowserSortMode.name => _BrowserSortMode.size,
    _BrowserSortMode.size => _BrowserSortMode.modified,
    _BrowserSortMode.modified => _BrowserSortMode.name,
  };
}

enum _BrowserViewMode { list, grid }

class _DirLevel {
  const _DirLevel({required this.path, this.directory});

  final String path;
  final StorageEntry? directory;
}

/// Lists directories and files of a mount with Desktop detail table and TV
/// 10-foot card grid layouts, clickable breadcrumbs, inline filtering, and
/// single-level back navigation.
class StorageBrowserScreen extends StatefulWidget {
  const StorageBrowserScreen({super.key, required this.mount, required this.path, this.directory});

  final StorageMount mount;
  final String path;

  /// The entry for [path] when the parent listing already produced it, so
  /// id-addressed drivers skip resolving the path again.
  final StorageEntry? directory;

  @override
  State<StorageBrowserScreen> createState() => _StorageBrowserScreenState();
}

class _StorageBrowserScreenState extends State<StorageBrowserScreen> {
  static const Set<String> _videoExts = {
    'mkv',
    'mp4',
    'm4v',
    'mov',
    'avi',
    'webm',
    'ts',
    'm2ts',
    'mts',
    'wmv',
    'flv',
    'mpg',
    'mpeg',
    'rmvb',
    'rm',
  };
  static const Set<String> _audioExts = {'mp3', 'flac', 'm4a', 'aac', 'ogg', 'opus', 'wav'};
  static const Set<String> _subtitleExts = {'srt', 'ass', 'ssa', 'vtt', 'sub', 'idx'};
  static const Set<String> _imageExts = {'jpg', 'jpeg', 'png', 'webp', 'gif', 'bmp'};

  static final RegExp _tag4k = RegExp(
    r'(^|[\s.\-_\[(\u3010])(4k|2160p)($|[\s.\-_\])\u3011])',
    caseSensitive: false,
  );
  static final RegExp _tagDv = RegExp(
    r'(^|[\s.\-_\[(\u3010])(dolby[\s.\-_]?vision|dovi|dv)($|[\s.\-_\])\u3011])',
    caseSensitive: false,
  );
  static final RegExp _tagHdr = RegExp(
    r'(^|[\s.\-_\[(\u3010])(hdr10\+?|hdr)($|[\s.\-_\])\u3011])',
    caseSensitive: false,
  );
  static final RegExp _tag1080p = RegExp(
    r'(^|[\s.\-_\[(\u3010])1080p($|[\s.\-_\])\u3011])',
    caseSensitive: false,
  );

  late final List<_DirLevel> _stack;
  final Map<String, List<StorageEntry>> _cache = {};
  final TextEditingController _filterController = TextEditingController();

  List<StorageEntry> _allEntries = const [];
  Object? _error;
  bool _loading = true;
  int _loadGeneration = 0;

  String _filterQuery = '';
  bool _mediaOnly = false;
  _BrowserSortMode _sortMode = _BrowserSortMode.name;
  late _BrowserViewMode _viewMode;

  _DirLevel get _current => _stack.last;
  String get _currentPath => _current.path;

  @override
  void initState() {
    super.initState();
    _stack = [_DirLevel(path: StoragePath.normalize(widget.path), directory: widget.directory)];
    _viewMode = TvDetectionService.isTVSync() ? _BrowserViewMode.grid : _BrowserViewMode.list;
    _loadCurrent(forceRefresh: false);
  }

  @override
  void dispose() {
    _filterController.dispose();
    super.dispose();
  }

  Future<void> _loadCurrent({required bool forceRefresh}) async {
    final target = _current;
    if (!forceRefresh) {
      final cached = _cache[target.path];
      if (cached != null) {
        setState(() {
          _allEntries = cached;
          _error = null;
          _loading = false;
        });
        return;
      }
    }

    final gen = ++_loadGeneration;
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final driver = context.read<MountManager>().driverFor(widget.mount);
      final entries = List<StorageEntry>.of(await driver.list(target.path, parent: target.directory));
      if (!mounted || gen != _loadGeneration || _current.path != target.path) return;
      _cache[target.path] = entries;
      setState(() {
        _allEntries = entries;
        _error = null;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || gen != _loadGeneration || _current.path != target.path) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  void _clearFilter() {
    if (_filterQuery.isEmpty && _filterController.text.isEmpty) return;
    _filterController.clear();
    _filterQuery = '';
  }

  void _pushDirectory(StorageEntry dir) {
    final nextPath = StoragePath.normalize(dir.path);
    _clearFilter();
    setState(() {
      _stack.add(_DirLevel(path: nextPath, directory: dir));
    });
    _loadCurrent(forceRefresh: false);
  }

  void _navigateUp() {
    if (_stack.length <= 1) return;
    _clearFilter();
    setState(() {
      _stack.removeLast();
    });
    _loadCurrent(forceRefresh: false);
  }

  void _navigateToDepth(int index) {
    if (index < 0 || index >= _stack.length - 1) return;
    _clearFilter();
    setState(() {
      _stack.removeRange(index + 1, _stack.length);
    });
    _loadCurrent(forceRefresh: false);
  }

  void _handleBackButton() {
    if (_stack.length > 1) {
      _navigateUp();
    } else {
      Navigator.of(context).maybePop();
    }
  }

  void _open(StorageEntry entry) {
    if (entry.isDirectory) {
      _pushDirectory(entry);
      return;
    }
    final category = _classifyEntry(entry);
    if (category.isPlayable) {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          settings: RouteSettings(name: entry.name),
          builder: (_) => StoragePreviewScreen(mount: widget.mount, entry: entry),
        ),
      );
    }
  }

  static _EntryCategory _classifyEntry(StorageEntry entry) {
    if (entry.isDirectory) return _EntryCategory.folder;
    final ext = StoragePath.extension(entry.name);
    if (_videoExts.contains(ext)) return _EntryCategory.video;
    if (_audioExts.contains(ext)) return _EntryCategory.audio;
    if (_subtitleExts.contains(ext)) return _EntryCategory.subtitle;
    if (_imageExts.contains(ext)) return _EntryCategory.image;
    return _EntryCategory.other;
  }

  static List<String> _extractQualityTags(String name) {
    final tags = <String>[];
    if (_tag4k.hasMatch(name)) tags.add('4K');
    if (_tagDv.hasMatch(name)) tags.add('DV');
    if (_tagHdr.hasMatch(name)) tags.add('HDR');
    if (tags.isEmpty && _tag1080p.hasMatch(name)) tags.add('1080P');
    return tags.take(2).toList(growable: false);
  }

  static String _twoDigits(int value) => value.toString().padLeft(2, '0');

  static String _formatTimestamp(DateTime? dt) {
    if (dt == null) return '—';
    final local = dt.toLocal();
    return '${local.year}-${_twoDigits(local.month)}-${_twoDigits(local.day)} '
        '${_twoDigits(local.hour)}:${_twoDigits(local.minute)}';
  }

  static String _formatTypeLabel(StorageEntry entry, _EntryCategory category) {
    if (category == _EntryCategory.folder) return '文件夹';
    final ext = StoragePath.extension(entry.name);
    if (ext.isNotEmpty) return ext.toUpperCase();
    return '文件';
  }

  List<StorageEntry> _computeVisibleEntries() {
    final query = _filterQuery.trim().toLowerCase();
    final filtered = _allEntries.where((entry) {
      if (_mediaOnly) {
        final category = _classifyEntry(entry);
        if (!entry.isDirectory && !category.isPlayable) return false;
      }
      if (query.isNotEmpty && !entry.name.toLowerCase().contains(query)) {
        return false;
      }
      return true;
    }).toList();

    filtered.sort((a, b) {
      if (a.isDirectory != b.isDirectory) return a.isDirectory ? -1 : 1;
      switch (_sortMode) {
        case _BrowserSortMode.name:
          return a.name.toLowerCase().compareTo(b.name.toLowerCase());
        case _BrowserSortMode.size:
          final cmp = (b.size ?? -1).compareTo(a.size ?? -1);
          return cmp != 0 ? cmp : a.name.toLowerCase().compareTo(b.name.toLowerCase());
        case _BrowserSortMode.modified:
          final aMs = a.modifiedAt?.millisecondsSinceEpoch ?? -1;
          final bMs = b.modifiedAt?.millisecondsSinceEpoch ?? -1;
          final cmp = bMs.compareTo(aMs);
          return cmp != 0 ? cmp : a.name.toLowerCase().compareTo(b.name.toLowerCase());
      }
    });
    return filtered;
  }

  @override
  Widget build(BuildContext context) {
    final isTv = TvDetectionService.isTVSync();
    final colors = storageThemeColors(context);
    final th = maybeTokens(context);
    final accent = th?.accent ?? Theme.of(context).colorScheme.primary;
    final visibleEntries = _computeVisibleEntries();
    final folderCount = _allEntries.where((e) => e.isDirectory).length;
    final fileCount = _allEntries.length - folderCount;
    final width = MediaQuery.sizeOf(context).width;
    final horizontalPadding = isTv ? 32.0 : (width >= 720 ? 24.0 : 16.0);
    final maxWidth = isTv ? 1360.0 : 1160.0;

    return PopScope(
      canPop: _stack.length <= 1,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _stack.length > 1) {
          _navigateUp();
        }
      },
      child: Focus(
        onKeyEvent: (node, event) {
          if (isTextEditingFocused()) return KeyEventResult.ignored;
          if (_stack.length > 1) {
            return handleBackKeyAction(event, _navigateUp);
          }
          return handleBackKeyNavigation(context, event);
        },
        child: Scaffold(
          backgroundColor: colors.bg,
          body: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: maxWidth),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(horizontalPadding, isTv ? 18 : 14, horizontalPadding, isTv ? 10 : 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildHeader(
                        context: context,
                        isTv: isTv,
                        colors: colors,
                        accent: accent,
                        folderCount: folderCount,
                        fileCount: fileCount,
                      ),
                      SizedBox(height: isTv ? 12 : 14),
                      _buildToolbar(
                        context: context,
                        isTv: isTv,
                        colors: colors,
                        accent: accent,
                      ),
                      SizedBox(height: isTv ? 14 : 12),
                      Expanded(
                        child: _buildBody(
                          context: context,
                          isTv: isTv,
                          colors: colors,
                          accent: accent,
                          visibleEntries: visibleEntries,
                          width: width - horizontalPadding * 2,
                        ),
                      ),
                      if (isTv) ...[
                        const SizedBox(height: 10),
                        Center(
                          child: TvRemoteHintBar(
                            extraHint: _stack.length > 1 ? 'OK 进入/播放 · 返回上一级' : 'OK 进入/播放',
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader({
    required BuildContext context,
    required bool isTv,
    required ({Color bg, Color outline, Color surface, Color text, Color textMuted}) colors,
    required Color accent,
    required int folderCount,
    required int fileCount,
  }) {
    final provider = OAuthDriveProvider.fromId(widget.mount.configString('driveProvider'));
    final currentTitle = _currentPath == StoragePath.root
        ? widget.mount.displayName
        : StoragePath.name(_currentPath);
    final summaryText = _loading
        ? '读取目录中…'
        : _error != null
        ? '读取异常'
        : '$folderCount 个目录 · $fileCount 个文件';
    final summaryColor = _error != null ? Theme.of(context).colorScheme.error : accent;

    final backButton = Tooltip(
      message: t.common.back,
      child: _maybeTvFocusable(
        isTv: isTv,
        borderRadius: 12,
        semanticLabel: t.common.back,
        onSelect: _handleBackButton,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: _handleBackButton,
          child: _BrowserIconButton(
            icon: Symbols.arrow_back_rounded,
            colors: colors,
            size: isTv ? 40 : 36,
          ),
        ),
      ),
    );

    final refreshButton = Tooltip(
      message: t.common.refresh,
      child: _maybeTvFocusable(
        isTv: isTv,
        borderRadius: 12,
        semanticLabel: t.common.refresh,
        onSelect: () => _loadCurrent(forceRefresh: true),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => _loadCurrent(forceRefresh: true),
          child: _BrowserIconButton(
            icon: Symbols.refresh_rounded,
            colors: colors,
            size: isTv ? 40 : 36,
          ),
        ),
      ),
    );

    final showInnerBack = isTv || !DesktopTopBarScope.isActive(context);
    final normDir = StoragePath.normalize(_currentPath);
    final probeFile = StoragePath.join(normDir, '__probe__');
    final canScanMusicDir =
        widget.mount.canScanOnDevice &&
        widget.mount.hasMusicScope &&
        (widget.mount.kind == StorageKind.local || widget.mount.isMusicFileAllowed(probeFile));
    final canScanVideoDir =
        widget.mount.canScanOnDevice &&
        widget.mount.hasVideoScope &&
        (widget.mount.kind == StorageKind.local || widget.mount.isVideoFileAllowed(probeFile));
    final canScanHere = canScanMusicDir || canScanVideoDir;

    Future<void> triggerDirScan() async {
      final scans = context.read<LibraryScanService?>();
      if (scans == null) return;
      final res = await scans.scanDirectory(
        widget.mount,
        normDir,
        directoryEntry: _stack.last.directory,
      );
      if (!mounted) return;
      if (!res.started) {
        showErrorSnackBar(this.context, '当前已有扫描任务正在运行或目录不在扫描范围内');
      } else {
        showAppSnackBar(this.context, '正在按${res.isMusic ? '音乐' : '影视'}目录扫描「$normDir」');
      }
    }

    final scanDirButton = !canScanHere
        ? null
        : Tooltip(
            message: canScanMusicDir && !canScanVideoDir ? '按音乐目录扫描此文件夹' : '按影视目录扫描此文件夹',
            child: _maybeTvFocusable(
              isTv: isTv,
              borderRadius: 12,
              semanticLabel: '扫描此目录',
              onSelect: triggerDirScan,
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: triggerDirScan,
                child: _BrowserIconButton(
                  icon: Symbols.sync_rounded,
                  colors: colors,
                  size: isTv ? 40 : 36,
                ),
              ),
            ),
          );

    return Row(
      children: [
        if (showInnerBack) ...[
          backButton,
          const SizedBox(width: 12),
        ],
        StorageKindBadge(kind: widget.mount.kind, provider: provider, size: isTv ? 40 : 36),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      currentTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: isTv ? 22 : 19,
                        fontWeight: FontWeight.w700,
                        color: colors.text,
                        letterSpacing: -0.2,
                      ),
                    ),
                  ),
                  if (_stack.length > 1) ...[
                    const SizedBox(width: 10),
                    Text(
                      widget.mount.displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: colors.textMuted),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 3),
              _buildBreadcrumbs(colors: colors, accent: accent, isTv: isTv),
            ],
          ),
        ),
        const SizedBox(width: 12),
        V3StatusPill(
          label: summaryText,
          color: summaryColor,
          showDot: !_loading,
          padding: EdgeInsets.symmetric(horizontal: isTv ? 12 : 10, vertical: isTv ? 5 : 4),
          fontSize: isTv ? 12 : 11.5,
        ),
        if (scanDirButton != null) ...[
          const SizedBox(width: 10),
          scanDirButton,
        ],
        const SizedBox(width: 10),
        refreshButton,
      ],
    );
  }

  Widget _buildBreadcrumbs({
    required ({Color bg, Color outline, Color surface, Color text, Color textMuted}) colors,
    required Color accent,
    required bool isTv,
  }) {
    final fontSize = isTv ? 13.0 : 12.5;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (var i = 0; i < _stack.length; i++) ...[
            if (i > 0)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 5),
                child: AppIcon(Symbols.chevron_right_rounded, size: 15, color: colors.textMuted),
              ),
            _BreadcrumbCrumb(
              label: i == 0 ? widget.mount.displayName : StoragePath.name(_stack[i].path),
              isCurrent: i == _stack.length - 1,
              fontSize: fontSize,
              colors: colors,
              accent: accent,
              isTv: isTv,
              onTap: i == _stack.length - 1 ? null : () => _navigateToDepth(i),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildToolbar({
    required BuildContext context,
    required bool isTv,
    required ({Color bg, Color outline, Color surface, Color text, Color textMuted}) colors,
    required Color accent,
  }) {
    final mediaOnlyButton = _BrowserToolbarPill(
      icon: Symbols.movie_rounded,
      label: '仅看影音',
      selected: _mediaOnly,
      isTv: isTv,
      colors: colors,
      accent: accent,
      onTap: () => setState(() => _mediaOnly = !_mediaOnly),
    );

    final sortButton = _BrowserToolbarPill(
      icon: Symbols.swap_vert_rounded,
      label: '排序: ${_sortMode.label}',
      selected: _sortMode != _BrowserSortMode.name,
      isTv: isTv,
      colors: colors,
      accent: accent,
      onTap: () => setState(() => _sortMode = _sortMode.next),
    );

    final listToggle = _BrowserToolbarPill(
      icon: Symbols.view_list_rounded,
      label: '列表',
      selected: _viewMode == _BrowserViewMode.list,
      isTv: isTv,
      colors: colors,
      accent: accent,
      onTap: () => setState(() => _viewMode = _BrowserViewMode.list),
    );

    final gridToggle = _BrowserToolbarPill(
      icon: Symbols.grid_view_rounded,
      label: '网格',
      selected: _viewMode == _BrowserViewMode.grid,
      isTv: isTv,
      colors: colors,
      accent: accent,
      onTap: () => setState(() => _viewMode = _BrowserViewMode.grid),
    );

    if (isTv) {
      return Wrap(
        spacing: 10,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (_stack.length > 1)
            _BrowserToolbarPill(
              icon: Symbols.drive_folder_upload_rounded,
              label: '返回上级',
              selected: false,
              isTv: true,
              colors: colors,
              accent: accent,
              onTap: _navigateUp,
            ),
          mediaOnlyButton,
          sortButton,
          listToggle,
          gridToggle,
        ],
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 680;
        final filterField = SizedBox(
          height: 36,
          child: TextField(
            controller: _filterController,
            onChanged: (value) => setState(() => _filterQuery = value),
            style: TextStyle(fontSize: 13, color: colors.text),
            decoration: InputDecoration(
              hintText: '过滤当前目录…',
              hintStyle: TextStyle(fontSize: 13, color: colors.textMuted),
              prefixIcon: Padding(
                padding: const EdgeInsets.only(left: 10, right: 6),
                child: AppIcon(Symbols.search_rounded, size: 17, color: colors.textMuted),
              ),
              prefixIconConstraints: const BoxConstraints(minWidth: 32, minHeight: 32),
              suffixIcon: _filterQuery.isEmpty
                  ? null
                  : IconButton(
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                      icon: AppIcon(Symbols.close_rounded, size: 16, color: colors.textMuted),
                      onPressed: () => setState(_clearFilter),
                    ),
              filled: true,
              fillColor: colors.surface,
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(color: colors.outline),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(color: colors.outline),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(color: accent, width: 1.4),
              ),
            ),
          ),
        );

        final controls = Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (_stack.length > 1)
              _BrowserToolbarPill(
                icon: Symbols.arrow_upward_rounded,
                label: '上级',
                selected: false,
                isTv: false,
                colors: colors,
                accent: accent,
                onTap: _navigateUp,
              ),
            mediaOnlyButton,
            sortButton,
            listToggle,
            gridToggle,
          ],
        );

        if (compact) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              filterField,
              const SizedBox(height: 8),
              controls,
            ],
          );
        }

        return Row(
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 320, minWidth: 200),
              child: filterField,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Align(alignment: Alignment.centerRight, child: controls),
            ),
          ],
        );
      },
    );
  }

  Widget _buildBody({
    required BuildContext context,
    required bool isTv,
    required ({Color bg, Color outline, Color surface, Color text, Color textMuted}) colors,
    required Color accent,
    required List<StorageEntry> visibleEntries,
    required double width,
  }) {
    if (_loading) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 28,
              height: 28,
              child: CircularProgressIndicator(strokeWidth: 2.6, color: accent),
            ),
            const SizedBox(height: 12),
            Text('正在加载目录内容…', style: TextStyle(fontSize: 13.5, color: colors.textMuted)),
          ],
        ),
      );
    }

    final error = _error;
    if (error != null) {
      return Center(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 440),
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: colors.outline),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppIcon(Symbols.cloud_off_rounded, size: 36, color: Theme.of(context).colorScheme.error),
              const SizedBox(height: 12),
              Text(
                formatDriveUiError(error),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 14, color: colors.text, height: 1.4),
              ),
              const SizedBox(height: 16),
              _BrowserToolbarPill(
                icon: Symbols.refresh_rounded,
                label: '重新加载',
                selected: true,
                isTv: isTv,
                colors: colors,
                accent: accent,
                onTap: () => _loadCurrent(forceRefresh: true),
              ),
            ],
          ),
        ),
      );
    }

    if (_allEntries.isEmpty) {
      return _buildEmptyCard(
        colors: colors,
        icon: Symbols.folder_open_rounded,
        title: t.storage.emptyFolder,
        subtitle: _stack.length > 1 ? '当前子目录没有内容，可返回上级目录继续浏览。' : null,
      );
    }

    if (visibleEntries.isEmpty) {
      return _buildEmptyCard(
        colors: colors,
        icon: Symbols.filter_alt_off_rounded,
        title: '没有匹配的文件或文件夹',
        subtitle: '调整搜索关键词或关闭“仅看影音”筛选即可恢复全部条目。',
        action: _BrowserToolbarPill(
          icon: Symbols.restart_alt_rounded,
          label: '重置筛选',
          selected: true,
          isTv: isTv,
          colors: colors,
          accent: accent,
          onTap: () => setState(() {
            _clearFilter();
            _mediaOnly = false;
          }),
        ),
      );
    }

    if (_viewMode == _BrowserViewMode.grid) {
      return _buildGridView(
        context: context,
        isTv: isTv,
        colors: colors,
        accent: accent,
        entries: visibleEntries,
        width: width,
      );
    }

    if (!isTv && width < 680) {
      return _buildCompactListView(
        context: context,
        colors: colors,
        accent: accent,
        entries: visibleEntries,
      );
    }

    return _buildDesktopTableView(
      context: context,
      isTv: isTv,
      colors: colors,
      accent: accent,
      entries: visibleEntries,
    );
  }

  Widget _buildEmptyCard({
    required ({Color bg, Color outline, Color surface, Color text, Color textMuted}) colors,
    required IconData icon,
    required String title,
    String? subtitle,
    Widget? action,
  }) {
    return Center(
      child: Container(
        constraints: const BoxConstraints(maxWidth: 420),
        padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 28),
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: colors.outline),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppIcon(icon, size: 36, color: colors.textMuted),
            const SizedBox(height: 12),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: colors.text),
            ),
            if (subtitle != null) ...[
              const SizedBox(height: 6),
              Text(
                subtitle,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12.5, color: colors.textMuted, height: 1.4),
              ),
            ],
            if (action != null) ...[
              const SizedBox(height: 16),
              action,
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildDesktopTableView({
    required BuildContext context,
    required bool isTv,
    required ({Color bg, Color outline, Color surface, Color text, Color textMuted}) colors,
    required Color accent,
    required List<StorageEntry> entries,
  }) {
    final th = maybeTokens(context);
    final headerBg = th?.surfaceElevated ?? colors.surface;
    final headerTextStyle = TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: colors.textMuted);

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.outline),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(
              color: headerBg,
              border: Border(bottom: BorderSide(color: colors.outline)),
            ),
            child: Row(
              children: [
                Expanded(child: Text('名称', style: headerTextStyle)),
                const SizedBox(width: 12),
                SizedBox(width: 82, child: Text('类型', style: headerTextStyle)),
                const SizedBox(width: 12),
                SizedBox(
                  width: 96,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: Text('大小', style: headerTextStyle),
                  ),
                ),
                const SizedBox(width: 16),
                SizedBox(
                  width: 136,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: Text('修改时间', style: headerTextStyle),
                  ),
                ),
                const SizedBox(width: 30),
              ],
            ),
          ),
          Expanded(
            child: ListView.separated(
              itemCount: entries.length,
              separatorBuilder: (_, _) => Divider(height: 1, thickness: 1, color: colors.outline.withValues(alpha: 0.65)),
              itemBuilder: (context, index) {
                final entry = entries[index];
                final category = _classifyEntry(entry);
                final canOpen = entry.isDirectory || category.isPlayable;
                return _BrowserDesktopRow(
                  key: ValueKey('$_currentPath:${entry.path}'),
                  entry: entry,
                  category: category,
                  qualityTags: entry.isDirectory ? const [] : _extractQualityTags(entry.name),
                  typeLabel: _formatTypeLabel(entry, category),
                  sizeLabel: entry.size == null ? '—' : ByteFormatter.formatBytes(entry.size!),
                  modifiedLabel: _formatTimestamp(entry.modifiedAt),
                  colors: colors,
                  accent: accent,
                  isTv: isTv,
                  autofocus: isTv && index == 0,
                  onOpen: canOpen ? () => _open(entry) : null,
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCompactListView({
    required BuildContext context,
    required ({Color bg, Color outline, Color surface, Color text, Color textMuted}) colors,
    required Color accent,
    required List<StorageEntry> entries,
  }) {
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.outline),
      ),
      child: ListView.separated(
        itemCount: entries.length,
        separatorBuilder: (_, _) => Divider(height: 1, thickness: 1, color: colors.outline.withValues(alpha: 0.65)),
        itemBuilder: (context, index) {
          final entry = entries[index];
          final category = _classifyEntry(entry);
          final canOpen = entry.isDirectory || category.isPlayable;
          final subtitleParts = <String>[
            _formatTypeLabel(entry, category),
            if (entry.size != null) ByteFormatter.formatBytes(entry.size!),
            if (entry.modifiedAt != null) _formatTimestamp(entry.modifiedAt),
          ];
          return InkWell(
            onTap: canOpen ? () => _open(entry) : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              child: Row(
                children: [
                  _EntryIconBadge(category: category, accent: accent, muted: colors.textMuted, size: 36),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          entry.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: canOpen ? colors.text : colors.textMuted,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          subtitleParts.join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: colors.textMuted),
                        ),
                      ],
                    ),
                  ),
                  if (canOpen)
                    AppIcon(
                      entry.isDirectory ? Symbols.chevron_right_rounded : Symbols.play_arrow_rounded,
                      size: 20,
                      color: entry.isDirectory ? colors.textMuted : accent,
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildGridView({
    required BuildContext context,
    required bool isTv,
    required ({Color bg, Color outline, Color surface, Color text, Color textMuted}) colors,
    required Color accent,
    required List<StorageEntry> entries,
    required double width,
  }) {
    final crossAxisCount = isTv
        ? (width >= 1080 ? 3 : 2)
        : (width >= 1000 ? 4 : (width >= 660 ? 3 : 2));
    final spacing = isTv ? 14.0 : 12.0;
    final mainAxisExtent = isTv ? 148.0 : 138.0;

    return GridView.builder(
      padding: EdgeInsets.only(bottom: isTv ? 8 : 4),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: crossAxisCount,
        crossAxisSpacing: spacing,
        mainAxisSpacing: spacing,
        mainAxisExtent: mainAxisExtent,
      ),
      itemCount: entries.length,
      itemBuilder: (context, index) {
        final entry = entries[index];
        final category = _classifyEntry(entry);
        final canOpen = entry.isDirectory || category.isPlayable;
        return _BrowserGridCard(
          key: ValueKey('$_currentPath:${entry.path}'),
          entry: entry,
          category: category,
          qualityTags: entry.isDirectory ? const [] : _extractQualityTags(entry.name),
          typeLabel: _formatTypeLabel(entry, category),
          sizeLabel: entry.size == null ? null : ByteFormatter.formatBytes(entry.size!),
          modifiedLabel: _formatTimestamp(entry.modifiedAt),
          colors: colors,
          accent: accent,
          isTv: isTv,
          autofocus: isTv && index == 0,
          onOpen: canOpen ? () => _open(entry) : null,
        );
      },
    );
  }
}

Widget _maybeTvFocusable({
  required bool isTv,
  required double borderRadius,
  required Widget child,
  String? semanticLabel,
  VoidCallback? onSelect,
}) {
  if (!isTv) return child;
  return FocusableWrapper(
    borderRadius: borderRadius,
    disableScale: true,
    descendantsAreFocusable: false,
    semanticLabel: semanticLabel,
    onSelect: onSelect,
    child: child,
  );
}

class _BrowserIconButton extends StatelessWidget {
  const _BrowserIconButton({
    required this.icon,
    required this.colors,
    required this.size,
  });

  final IconData icon;
  final ({Color bg, Color outline, Color surface, Color text, Color textMuted}) colors;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.outline),
      ),
      alignment: Alignment.center,
      child: AppIcon(icon, size: size * 0.52, color: colors.text),
    );
  }
}

class _BreadcrumbCrumb extends StatelessWidget {
  const _BreadcrumbCrumb({
    required this.label,
    required this.isCurrent,
    required this.fontSize,
    required this.colors,
    required this.accent,
    required this.isTv,
    this.onTap,
  });

  final String label;
  final bool isCurrent;
  final double fontSize;
  final ({Color bg, Color outline, Color surface, Color text, Color textMuted}) colors;
  final Color accent;
  final bool isTv;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final text = Text(
      label,
      style: TextStyle(
        fontSize: fontSize,
        fontWeight: isCurrent ? FontWeight.w700 : FontWeight.w600,
        color: isCurrent ? colors.text : colors.textMuted,
      ),
    );
    if (onTap == null) return text;
    final clickable = InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: isTv ? 6 : 5, vertical: 2),
        child: isTv
            ? Text(
                label,
                style: TextStyle(fontSize: fontSize, fontWeight: FontWeight.w600, color: accent),
              )
            : text,
      ),
    );
    return _maybeTvFocusable(isTv: isTv, borderRadius: 6, semanticLabel: label, onSelect: onTap, child: clickable);
  }
}

class _BrowserToolbarPill extends StatelessWidget {
  const _BrowserToolbarPill({
    required this.icon,
    required this.label,
    required this.selected,
    required this.isTv,
    required this.colors,
    required this.accent,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final bool isTv;
  final ({Color bg, Color outline, Color surface, Color text, Color textMuted}) colors;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bg = selected ? accent.withValues(alpha: 0.16) : colors.surface;
    final borderColor = selected ? accent.withValues(alpha: 0.55) : colors.outline;
    final fg = selected ? accent : colors.text;

    final content = AnimatedContainer(
      duration: const Duration(milliseconds: 140),
      padding: EdgeInsets.symmetric(horizontal: isTv ? 13 : 11, vertical: isTv ? 8 : 6),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppIcon(icon, size: isTv ? 17 : 15, color: fg),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(fontSize: isTv ? 13 : 12.5, fontWeight: FontWeight.w600, color: fg),
          ),
        ],
      ),
    );

    final clickable = InkWell(borderRadius: BorderRadius.circular(10), onTap: onTap, child: content);
    return _maybeTvFocusable(isTv: isTv, borderRadius: 10, semanticLabel: label, onSelect: onTap, child: clickable);
  }
}

class _EntryIconBadge extends StatelessWidget {
  const _EntryIconBadge({
    required this.category,
    required this.accent,
    required this.muted,
    required this.size,
  });

  final _EntryCategory category;
  final Color accent;
  final Color muted;
  final double size;

  @override
  Widget build(BuildContext context) {
    final (icon, tint) = switch (category) {
      _EntryCategory.folder => (Symbols.folder_rounded, const Color(0xFFF59E0B)),
      _EntryCategory.video => (Symbols.play_circle_rounded, accent),
      _EntryCategory.audio => (Symbols.music_note_rounded, const Color(0xFF8B5CF6)),
      _EntryCategory.subtitle => (Symbols.subtitles_rounded, const Color(0xFF38BDF8)),
      _EntryCategory.image => (Symbols.image_rounded, const Color(0xFF10B981)),
      _EntryCategory.other => (Symbols.draft_rounded, muted),
    };

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: tint.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(size * 0.28),
        border: Border.all(color: tint.withValues(alpha: 0.28)),
      ),
      alignment: Alignment.center,
      child: AppIcon(icon, size: size * 0.56, color: tint),
    );
  }
}

class _MiniTagPill extends StatelessWidget {
  const _MiniTagPill({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: color, height: 1.15),
      ),
    );
  }
}

class _BrowserDesktopRow extends StatefulWidget {
  const _BrowserDesktopRow({
    super.key,
    required this.entry,
    required this.category,
    required this.qualityTags,
    required this.typeLabel,
    required this.sizeLabel,
    required this.modifiedLabel,
    required this.colors,
    required this.accent,
    required this.isTv,
    required this.autofocus,
    this.onOpen,
  });

  final StorageEntry entry;
  final _EntryCategory category;
  final List<String> qualityTags;
  final String typeLabel;
  final String sizeLabel;
  final String modifiedLabel;
  final ({Color bg, Color outline, Color surface, Color text, Color textMuted}) colors;
  final Color accent;
  final bool isTv;
  final bool autofocus;
  final VoidCallback? onOpen;

  @override
  State<_BrowserDesktopRow> createState() => _BrowserDesktopRowState();
}

class _BrowserDesktopRowState extends State<_BrowserDesktopRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final canOpen = widget.onOpen != null;
    final tabularStyle = TextStyle(
      fontSize: 12.5,
      color: widget.colors.textMuted,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    final row = MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      cursor: canOpen ? SystemMouseCursors.click : SystemMouseCursors.basic,
      child: InkWell(
        onTap: widget.onOpen,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 110),
          color: _hovered && canOpen ? widget.accent.withValues(alpha: 0.08) : Colors.transparent,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          child: Row(
            children: [
              _EntryIconBadge(
                category: widget.category,
                accent: widget.accent,
                muted: widget.colors.textMuted,
                size: 36,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        widget.entry.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: widget.isTv ? 15 : 14,
                          fontWeight: FontWeight.w600,
                          color: canOpen ? widget.colors.text : widget.colors.textMuted,
                        ),
                      ),
                    ),
                    if (widget.qualityTags.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      for (final tag in widget.qualityTags) ...[
                        _MiniTagPill(label: tag, color: widget.accent),
                        const SizedBox(width: 5),
                      ],
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 12),
              SizedBox(
                width: 82,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: _MiniTagPill(
                    label: widget.typeLabel,
                    color: widget.category == _EntryCategory.folder
                        ? const Color(0xFFF59E0B)
                        : (canOpen ? widget.accent : widget.colors.textMuted),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              SizedBox(
                width: 96,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Text(widget.sizeLabel, style: tabularStyle),
                ),
              ),
              const SizedBox(width: 16),
              SizedBox(
                width: 136,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Text(widget.modifiedLabel, style: tabularStyle),
                ),
              ),
              const SizedBox(width: 10),
              SizedBox(
                width: 20,
                child: canOpen
                    ? AppIcon(
                        widget.entry.isDirectory ? Symbols.chevron_right_rounded : Symbols.play_arrow_rounded,
                        size: 20,
                        color: widget.entry.isDirectory ? widget.colors.textMuted : widget.accent,
                      )
                    : null,
              ),
            ],
          ),
        ),
      ),
    );

    if (widget.isTv) {
      return FocusableWrapper(
        autofocus: widget.autofocus,
        borderRadius: 10,
        disableScale: true,
        descendantsAreFocusable: false,
        semanticLabel: widget.entry.name,
        onSelect: widget.onOpen,
        child: row,
      );
    }
    return row;
  }
}

class _BrowserGridCard extends StatelessWidget {
  const _BrowserGridCard({
    super.key,
    required this.entry,
    required this.category,
    required this.qualityTags,
    required this.typeLabel,
    required this.sizeLabel,
    required this.modifiedLabel,
    required this.colors,
    required this.accent,
    required this.isTv,
    required this.autofocus,
    this.onOpen,
  });

  final StorageEntry entry;
  final _EntryCategory category;
  final List<String> qualityTags;
  final String typeLabel;
  final String? sizeLabel;
  final String modifiedLabel;
  final ({Color bg, Color outline, Color surface, Color text, Color textMuted}) colors;
  final Color accent;
  final bool isTv;
  final bool autofocus;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final canOpen = onOpen != null;
    final tagColor = category == _EntryCategory.folder
        ? const Color(0xFFF59E0B)
        : (canOpen ? accent : colors.textMuted);
    final metaParts = <String>[
      ?sizeLabel,
      if (modifiedLabel != '—') modifiedLabel,
    ];
    final metaText = metaParts.isEmpty ? (entry.isDirectory ? '目录' : '不可直接播放') : metaParts.join(' · ');

    final card = InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onOpen,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: colors.outline),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                _EntryIconBadge(
                  category: category,
                  accent: accent,
                  muted: colors.textMuted,
                  size: isTv ? 38 : 34,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      for (final tag in qualityTags) ...[
                        _MiniTagPill(label: tag, color: accent),
                        const SizedBox(width: 4),
                      ],
                      _MiniTagPill(label: typeLabel, color: tagColor),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Expanded(
              child: Text(
                entry.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: isTv ? 15 : 14,
                  fontWeight: FontWeight.w600,
                  height: 1.25,
                  color: canOpen ? colors.text : colors.textMuted,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    metaText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: colors.textMuted,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                if (canOpen)
                  AppIcon(
                    entry.isDirectory ? Symbols.chevron_right_rounded : Symbols.play_arrow_rounded,
                    size: 18,
                    color: entry.isDirectory ? colors.textMuted : accent,
                  ),
              ],
            ),
          ],
        ),
      ),
    );

    if (isTv) {
      return FocusableWrapper(
        autofocus: autofocus,
        borderRadius: 14,
        disableScale: true,
        descendantsAreFocusable: false,
        semanticLabel: entry.name,
        onSelect: onOpen,
        child: card,
      );
    }
    return card;
  }
}
