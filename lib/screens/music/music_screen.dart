import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../library/library_scan_service.dart';
import '../../library/local_library_client.dart';
import '../../media/ids.dart';
import '../../media/media_item.dart';
import '../../mixins/refreshable.dart';
import '../../providers/multi_server_provider.dart';
import '../../services/music/music_playback_service.dart';
import '../../theme/mono_tokens.dart';
import '../../ttplay/ttplay_session_binder.dart';
import '../../utils/app_logger.dart';
import '../../utils/media_image_helper.dart';
import '../../utils/music_navigation.dart';
import '../../utils/snackbar_helper.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/desktop_top_bar.dart';
import '../../widgets/focusable_tab_chip.dart';
import '../../widgets/music/mini_player.dart';
import '../../widgets/music/track_row.dart';
import '../../widgets/optimized_media_image.dart';
import '../storage/mounts_screen.dart';
import 'music_match_dialog.dart';

enum _MusicSubTab { overview, albums, artists, tracks, playlists, folders, unmatched }

class MusicScreen extends StatefulWidget {
  const MusicScreen({super.key, this.embedded = false});

  /// True when hosted inside another scaffold (e.g. phone top switcher).
  final bool embedded;

  @override
  State<MusicScreen> createState() => _MusicScreenState();
}

class _MusicScreenState extends State<MusicScreen> with Refreshable, ManualRefreshable, FocusableTab {
  _MusicSubTab _subTab = _MusicSubTab.overview;
  bool _loading = true;
  bool _isManualRefreshing = false;
  String? _error;

  ({int artists, int albums, int tracks}) _counts = (artists: 0, albums: 0, tracks: 0);
  List<MediaItem> _recentAlbums = const [];
  List<MediaItem> _artists = const [];
  List<MediaItem> _recentTracks = const [];
  List<MediaItem> _albums = const [];
  List<MediaItem> _tracks = const [];
  List<MediaItem> _playlists = const [];
  List<({String mountId, String mountName, String directoryPath, List<MediaItem> tracks})> _folders = const [];
  List<UnmatchedMusicAlbum> _unmatchedAlbums = const [];
  List<UnmatchedMusicArtist> _unmatchedArtists = const [];
  ({int pendingAlbums, int unmatchedAlbums, int unmatchedArtists}) _unmatchedCounts = (
    pendingAlbums: 0,
    unmatchedAlbums: 0,
    unmatchedArtists: 0,
  );
  bool _hasMusicMount = false;

  LibraryScanService? _scanService;
  final Map<_MusicSubTab, FocusNode> _tabFocusNodes = {
    for (final tab in _MusicSubTab.values) tab: FocusNode(debugLabel: 'music_tab_${tab.name}'),
  };

  @override
  void initState() {
    super.initState();
    unawaited(_loadData());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scan = context.read<LibraryScanService?>();
    if (!identical(_scanService, scan)) {
      _scanService?.removeListener(_onScanStateChanged);
      _scanService?.removeLibraryListener(_onLibraryChanged);
      _scanService = scan;
      _scanService?.addListener(_onScanStateChanged);
      _scanService?.addLibraryListener(_onLibraryChanged);
    }
  }

  @override
  void dispose() {
    _scanService?.removeListener(_onScanStateChanged);
    _scanService?.removeLibraryListener(_onLibraryChanged);
    for (final node in _tabFocusNodes.values) {
      node.dispose();
    }
    super.dispose();
  }

  void _onScanStateChanged() {
    if (mounted) setState(() {});
  }

  void _onLibraryChanged() {
    if (mounted) unawaited(_loadData(silent: true));
  }

  @override
  void refresh() {
    unawaited(_loadData(silent: true));
  }

  @override
  void manualRefresh() {
    unawaited(_refreshFromToolbar());
  }

  Future<void> _refreshFromToolbar() async {
    if (_isManualRefreshing) return;
    _isManualRefreshing = true;
    OptimizedMediaImage.retryFailedImages();
    try {
      TtplaySessionBinder? binder;
      try {
        binder = context.read<TtplaySessionBinder?>();
      } on ProviderNotFoundException {
        binder = null;
      }
      if (binder != null && binder.isMediaLibraryV1Active) {
        try {
          await binder.syncCloudProjection(full: false);
        } catch (e) {
          appLogger.w('Music cloud projection sync failed: $e');
        }
      }
      if (mounted) {
        await _loadData(silent: true);
      }
      final scan = _scanService;
      if (mounted && scan != null && !scan.isBusyMusic) {
        unawaited(scan.scrapeMusicLibrary(retryUnmatched: false));
      }
    } finally {
      _isManualRefreshing = false;
    }
  }

  @override
  void focusActiveTabIfReady() {
    _tabFocusNodes[_subTab]?.requestFocus();
  }

  LocalLibraryClient? _resolveLocalClient() {
    final manager = context.read<MultiServerProvider>().serverManager;
    final direct = manager.getClient(ServerId(LocalLibraryClient.localServerId));
    if (direct is LocalLibraryClient) return direct;
    for (final id in manager.serverIds) {
      final candidate = manager.getClient(ServerId(id));
      if (candidate is LocalLibraryClient) return candidate;
    }
    return null;
  }

  Future<void> _loadData({bool silent = false}) async {
    final client = _resolveLocalClient();
    if (client == null) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = null;
        });
      }
      return;
    }
    if (!silent && mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final mounts = await client.mountManager.registry.list();
      final hasMusicMount = mounts.any((m) => m.hasMusicScope);

      final overview = await client.fetchMusicOverview();
      final albums = await client.fetchMusicAlbums(limit: 300);
      final artists = await client.fetchMusicArtists(limit: 300);
      final tracks = await client.fetchMusicTracks(limit: 500);
      final playlists = await client.fetchMusicPlaylists();
      final folders = await client.fetchMusicFolderGroups();
      final unmatchedData = await client.fetchMusicUnmatchedData();

      if (!mounted) return;
      setState(() {
        _hasMusicMount = hasMusicMount;
        _counts = overview.counts;
        _recentAlbums = overview.recentAlbums;
        _artists = artists;
        _recentTracks = overview.recentTracks;
        _albums = albums;
        _tracks = tracks;
        _playlists = playlists;
        _folders = folders;
        _unmatchedAlbums = unmatchedData.albums;
        _unmatchedArtists = unmatchedData.artists;
        _unmatchedCounts = (
          pendingAlbums: unmatchedData.pendingAlbums,
          unmatchedAlbums: unmatchedData.unmatchedAlbums,
          unmatchedArtists: unmatchedData.unmatchedArtists,
        );
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$e';
      });
    }
  }

  Future<void> _playQueue(
    List<MediaItem> tracks, {
    MediaItem? startTrack,
    required MusicPlayContext contextInfo,
    bool shuffle = false,
  }) async {
    if (tracks.isEmpty) return;
    final musicService = context.read<MusicPlaybackService?>();
    if (musicService == null) {
      showErrorSnackBar(context, '音乐播放器尚未就绪');
      return;
    }
    await musicService.playFromList(
      tracks: tracks,
      startTrack: startTrack,
      playContext: contextInfo,
      shuffle: shuffle,
    );
  }

  Future<void> _triggerMusicScan() async {
    final scan = _scanService;
    if (scan == null) return;
    if (scan.isBusyMusic) {
      scan.cancelMusicScan();
      return;
    }
    await scan.scanMusicMounts();
    if (mounted) {
      await _loadData(silent: true);
    }
  }

  Future<void> _openMounts() async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const MountsScreen()));
    if (mounted) {
      await _loadData(silent: true);
    }
  }

  Future<void> _openMatchDialog(LocalLibraryClient client, MediaItem album) async {
    final updated = await showDialog<bool>(
      context: context,
      builder: (_) => MusicMatchDialog(client: client, album: album),
    );
    if (updated == true && mounted) {
      await _loadData(silent: true);
    }
  }

  Future<void> _createPlaylist(LocalLibraryClient client) async {
    final controller = TextEditingController();
    final created = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('新建歌单'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(labelText: '歌单名称'),
          onSubmitted: (v) => Navigator.of(ctx).pop(v.trim()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(controller.text.trim()), child: const Text('创建')),
        ],
      ),
    );
    controller.dispose();
    if (created == null || created.isEmpty) return;
    await client.createPlaylist(title: created, items: const []);
    await _loadData(silent: true);
  }

  String _tabLabel(_MusicSubTab tab) {
    final totalUnmatched =
        _unmatchedCounts.pendingAlbums + _unmatchedCounts.unmatchedAlbums + _unmatchedCounts.unmatchedArtists;
    return switch (tab) {
      _MusicSubTab.overview => '概览',
      _MusicSubTab.albums => '专辑',
      _MusicSubTab.artists => '歌手',
      _MusicSubTab.tracks => '歌曲',
      _MusicSubTab.playlists => '歌单',
      _MusicSubTab.folders => '文件夹',
      _MusicSubTab.unmatched => totalUnmatched > 0 ? '未匹配 ($totalUnmatched)' : '未匹配',
    };
  }

  @override
  Widget build(BuildContext context) {
    final t = tokens(context);
    final miniOverlayHeight = context.select<MiniPlayerInsetController?, double>((c) => c?.overlayHeight ?? 0);
    final bottomPad = 24.0 + miniOverlayHeight;
    final client = _resolveLocalClient();

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _buildHeader(context, t),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                  ? Center(child: Text('加载失败：$_error', style: TextStyle(color: t.danger)))
                  : client == null
                  ? const Center(child: Text('本地媒体库未就绪'))
                  : _counts.tracks == 0
                  ? _buildEmptyState(context, t)
                  : _buildBody(context, client, t, bottomPad),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context, MonoTokens t) {
    final theme = Theme.of(context);
    final hasDesktopTopBar = DesktopTopBarScope.isActive(context);
    final scan = _scanService;
    final scanning = scan?.isScanningMusic ?? false;
    final scraping = scan?.isScrapingMusic ?? false;
    final scanProg = scan?.musicScanProgress;
    final scrapeProg = scan?.musicScrapeProgress;

    String scanLabel = '扫描音乐';
    if (scanning) {
      scanLabel = scanProg == null ? '扫描中…（点此取消）' : '已发现 ${scanProg.filesSeen} 个文件（取消）';
    } else if (scraping) {
      scanLabel = scrapeProg == null || scrapeProg.total == 0
          ? '刮削中…'
          : '刮削 ${scrapeProg.done}/${scrapeProg.total}';
    }

    return Padding(
      padding: EdgeInsets.fromLTRB(16, (widget.embedded || hasDesktopTopBar) ? 8 : 14, 16, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!widget.embedded && !hasDesktopTopBar) ...[
            Row(
              children: [
                AppIcon(Symbols.library_music_rounded, size: 26, color: t.accent, fill: 1),
                const SizedBox(width: 10),
                Text('音乐', style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(width: 12),
                if (_counts.tracks > 0)
                  Text(
                    '${_counts.albums} 张专辑 · ${_counts.artists} 位歌手 · ${_counts.tracks} 首曲目',
                    style: theme.textTheme.bodySmall?.copyWith(color: t.textMuted),
                  ),
                const Spacer(),
                OutlinedButton.icon(
                  onPressed: _openMounts,
                  icon: const AppIcon(Symbols.folder_open_rounded, size: 18),
                  label: const Text('音乐目录'),
                ),
                const SizedBox(width: 8),
                FilledButton.tonalIcon(
                  onPressed: _triggerMusicScan,
                  icon: AppIcon(
                    (scanning || scraping) ? Symbols.stop_rounded : Symbols.sync_rounded,
                    size: 18,
                  ),
                  label: Text(scanLabel),
                ),
              ],
            ),
            const SizedBox(height: 12),
          ],
          Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (var i = 0; i < _MusicSubTab.values.length; i++) ...[
                        if (i > 0) const SizedBox(width: 8),
                        FocusableTabChip(
                          label: _tabLabel(_MusicSubTab.values[i]),
                          isSelected: _subTab == _MusicSubTab.values[i],
                          focusNode: _tabFocusNodes[_MusicSubTab.values[i]],
                          onNavigateLeft: i > 0 ? () => _focusTab(_MusicSubTab.values[i - 1]) : null,
                          onNavigateRight:
                              i < _MusicSubTab.values.length - 1 ? () => _focusTab(_MusicSubTab.values[i + 1]) : null,
                          onSelect: () => setState(() => _subTab = _MusicSubTab.values[i]),
                        ),
                      ],
                      if (hasDesktopTopBar && _counts.tracks > 0) ...[
                        const SizedBox(width: 16),
                        Text(
                          '${_counts.albums} 张专辑 · ${_counts.artists} 位歌手 · ${_counts.tracks} 首曲目',
                          style: theme.textTheme.bodySmall?.copyWith(color: t.textMuted),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              if (widget.embedded) ...[
                IconButton(
                  tooltip: scanLabel,
                  onPressed: _triggerMusicScan,
                  icon: AppIcon((scanning || scraping) ? Symbols.stop_rounded : Symbols.sync_rounded, size: 20),
                ),
                IconButton(
                  tooltip: '音乐目录',
                  onPressed: _openMounts,
                  icon: const AppIcon(Symbols.folder_open_rounded, size: 20),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  void _focusTab(_MusicSubTab tab) {
    setState(() => _subTab = tab);
    _tabFocusNodes[tab]?.requestFocus();
  }

  Widget _buildEmptyState(BuildContext context, MonoTokens t) {
    final theme = Theme.of(context);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  color: t.surfaceElevated,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Center(child: AppIcon(Symbols.library_music_rounded, size: 36, color: t.accent, fill: 1)),
              ),
              const SizedBox(height: 16),
              Text(
                _hasMusicMount ? '音乐库暂无曲目' : '尚未配置音乐目录',
                style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              Text(
                _hasMusicMount
                    ? '点击下方“立即扫描音乐”全盘索引已挂载的音乐目录并自动刮削封面与歌词。'
                    : '在挂载管理中为网盘/WebDAV/SMB 添加“音乐目录”，或挂载本地“音乐文件夹”后即可构建音乐库。',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(color: t.textMuted),
              ),
              const SizedBox(height: 20),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                alignment: WrapAlignment.center,
                children: [
                  FilledButton.icon(
                    onPressed: _hasMusicMount ? _triggerMusicScan : _openMounts,
                    icon: AppIcon(_hasMusicMount ? Symbols.sync_rounded : Symbols.add_rounded, size: 18),
                    label: Text(_hasMusicMount ? '立即扫描音乐' : '配置音乐目录'),
                  ),
                  if (_hasMusicMount)
                    OutlinedButton.icon(
                      onPressed: _openMounts,
                      icon: const AppIcon(Symbols.folder_open_rounded, size: 18),
                      label: const Text('管理音乐目录'),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context, LocalLibraryClient client, MonoTokens t, double bottomPad) {
    return switch (_subTab) {
      _MusicSubTab.overview => _buildOverview(context, client, t, bottomPad),
      _MusicSubTab.albums => _buildAlbumsGrid(context, client, t, bottomPad),
      _MusicSubTab.artists => _buildArtistsGrid(context, client, t, bottomPad),
      _MusicSubTab.tracks => _buildTracksList(context, client, t, bottomPad),
      _MusicSubTab.playlists => _buildPlaylists(context, client, t, bottomPad),
      _MusicSubTab.folders => _buildFolders(context, client, t, bottomPad),
      _MusicSubTab.unmatched => _buildUnmatched(context, client, t, bottomPad),
    };
  }

  Widget _buildOverview(BuildContext context, LocalLibraryClient client, MonoTokens t, double bottomPad) {
    final theme = Theme.of(context);
    return ListView(
      padding: EdgeInsets.fromLTRB(16, 4, 16, bottomPad),
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            FilledButton.icon(
              onPressed: _tracks.isEmpty
                  ? null
                  : () => _playQueue(
                      _tracks,
                      contextInfo: const MusicPlayContext(title: '全部音乐', kind: MusicPlayContextKind.tracks),
                      shuffle: true,
                    ),
              icon: const AppIcon(Symbols.shuffle_rounded, size: 18),
              label: const Text('全部随机播放'),
            ),
            OutlinedButton.icon(
              onPressed: _recentTracks.isEmpty
                  ? null
                  : () => _playQueue(
                      _recentTracks,
                      contextInfo: const MusicPlayContext(title: '最近添加', kind: MusicPlayContextKind.tracks),
                    ),
              icon: const AppIcon(Symbols.play_arrow_rounded, size: 18, fill: 1),
              label: const Text('播放最近曲目'),
            ),
          ],
        ),
        if (_recentAlbums.isNotEmpty) ...[
          const SizedBox(height: 22),
          _sectionHeader(context, '最近添加的专辑', onMore: () => setState(() => _subTab = _MusicSubTab.albums)),
          const SizedBox(height: 10),
          SizedBox(
            height: 205,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _recentAlbums.length,
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder: (context, index) => SizedBox(
                width: 148,
                child: _albumCard(context, client, _recentAlbums[index], t),
              ),
            ),
          ),
        ],
        if (_artists.isNotEmpty) ...[
          const SizedBox(height: 22),
          _sectionHeader(context, '歌手', onMore: () => setState(() => _subTab = _MusicSubTab.artists)),
          const SizedBox(height: 10),
          SizedBox(
            height: 152,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _artists.length.clamp(0, 20),
              separatorBuilder: (_, _) => const SizedBox(width: 14),
              itemBuilder: (context, index) => SizedBox(
                width: 108,
                child: _artistCard(context, client, _artists[index], t),
              ),
            ),
          ),
        ],
        if (_recentTracks.isNotEmpty) ...[
          const SizedBox(height: 22),
          _sectionHeader(context, '最近曲目', onMore: () => setState(() => _subTab = _MusicSubTab.tracks)),
          const SizedBox(height: 8),
          for (var i = 0; i < _recentTracks.length; i++) ...[
            if (i > 0) SizedBox(height: t.groupGap),
            TrackRow(
              item: _recentTracks[i],
              isFirst: i == 0,
              isLast: i == _recentTracks.length - 1,
              showArtist: true,
              onTap: () => _playQueue(
                _recentTracks,
                startTrack: _recentTracks[i],
                contextInfo: const MusicPlayContext(title: '最近曲目', kind: MusicPlayContextKind.tracks),
              ),
            ),
          ],
        ],
        if (_recentAlbums.isEmpty && _artists.isEmpty && _recentTracks.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 48),
            child: Center(child: Text('暂无内容', style: theme.textTheme.bodyMedium?.copyWith(color: t.textMuted))),
          ),
      ],
    );
  }

  Widget _sectionHeader(BuildContext context, String title, {VoidCallback? onMore}) {
    return Row(
      children: [
        Text(title, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
        const Spacer(),
        if (onMore != null)
          TextButton(onPressed: onMore, child: const Text('查看全部')),
      ],
    );
  }

  Widget _buildAlbumsGrid(BuildContext context, LocalLibraryClient client, MonoTokens t, double bottomPad) {
    if (_albums.isEmpty) {
      return Center(child: Text('暂无专辑', style: TextStyle(color: t.textMuted)));
    }
    return GridView.builder(
      padding: EdgeInsets.fromLTRB(16, 4, 16, bottomPad),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 185,
        mainAxisSpacing: 14,
        crossAxisSpacing: 14,
        childAspectRatio: 0.76,
      ),
      itemCount: _albums.length,
      itemBuilder: (context, index) => _albumCard(context, client, _albums[index], t),
    );
  }

  Widget _albumCard(BuildContext context, LocalLibraryClient client, MediaItem album, MonoTokens t) {
    final theme = Theme.of(context);
    final subtitle = [
      if (album.parentTitle != null && album.parentTitle!.isNotEmpty) album.parentTitle!,
      if (album.year != null && album.year! > 0) '${album.year}',
    ].join(' · ');

    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () => navigateToAlbum(context, album),
      onLongPress: () => _openMatchDialog(client, album),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AspectRatio(
            aspectRatio: 1,
            child: Stack(
              fit: StackFit.expand,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: OptimizedMediaImage(
                    client: client,
                    imagePath: album.thumbPath,
                    imageType: ImageType.square,
                    fit: BoxFit.cover,
                    placeholder: (_, _) => ColoredBox(
                      color: t.surfaceElevated,
                      child: Center(child: AppIcon(Symbols.album_rounded, size: 34, color: t.textMuted)),
                    ),
                    errorWidget: (_, _, _) => ColoredBox(
                      color: t.surfaceElevated,
                      child: Center(child: AppIcon(Symbols.album_rounded, size: 34, color: t.textMuted)),
                    ),
                  ),
                ),
                Positioned(
                  right: 4,
                  top: 4,
                  child: Material(
                    color: Colors.black54,
                    shape: const CircleBorder(),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () => _openMatchDialog(client, album),
                      child: const Padding(
                        padding: EdgeInsets.all(5),
                        child: Icon(Symbols.edit_rounded, size: 14, color: Colors.white),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Text(
            album.displayTitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
          if (subtitle.isNotEmpty)
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(color: t.textMuted),
            ),
        ],
      ),
    );
  }

  Widget _buildArtistsGrid(BuildContext context, LocalLibraryClient client, MonoTokens t, double bottomPad) {
    if (_artists.isEmpty) {
      return Center(child: Text('暂无歌手', style: TextStyle(color: t.textMuted)));
    }
    return GridView.builder(
      padding: EdgeInsets.fromLTRB(16, 4, 16, bottomPad),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 155,
        mainAxisSpacing: 14,
        crossAxisSpacing: 14,
        childAspectRatio: 0.80,
      ),
      itemCount: _artists.length,
      itemBuilder: (context, index) => _artistCard(context, client, _artists[index], t),
    );
  }

  Widget _artistCard(BuildContext context, LocalLibraryClient client, MediaItem artist, MonoTokens t) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => navigateToArtist(context, artist),
      child: Column(
        children: [
          AspectRatio(
            aspectRatio: 1,
            child: ClipOval(
              child: OptimizedMediaImage(
                client: client,
                imagePath: artist.thumbPath,
                imageType: ImageType.square,
                fit: BoxFit.cover,
                placeholder: (_, _) => ColoredBox(
                  color: t.surfaceElevated,
                  child: Center(child: AppIcon(Symbols.person_rounded, size: 34, color: t.textMuted)),
                ),
                errorWidget: (_, _, _) => ColoredBox(
                  color: t.surfaceElevated,
                  child: Center(child: AppIcon(Symbols.person_rounded, size: 34, color: t.textMuted)),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            artist.displayTitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w500),
          ),
        ],
      ),
    );
  }

  Widget _buildTracksList(BuildContext context, LocalLibraryClient client, MonoTokens t, double bottomPad) {
    if (_tracks.isEmpty) {
      return Center(child: Text('暂无歌曲', style: TextStyle(color: t.textMuted)));
    }
    return ListView.separated(
      padding: EdgeInsets.fromLTRB(16, 4, 16, bottomPad),
      itemCount: _tracks.length,
      separatorBuilder: (_, _) => SizedBox(height: t.groupGap),
      itemBuilder: (context, i) => TrackRow(
        item: _tracks[i],
        isFirst: i == 0,
        isLast: i == _tracks.length - 1,
        showArtist: true,
        onTap: () => _playQueue(
          _tracks,
          startTrack: _tracks[i],
          contextInfo: const MusicPlayContext(title: '歌曲列表', kind: MusicPlayContextKind.tracks),
        ),
      ),
    );
  }

  Widget _buildPlaylists(BuildContext context, LocalLibraryClient client, MonoTokens t, double bottomPad) {
    return ListView(
      padding: EdgeInsets.fromLTRB(16, 4, 16, bottomPad),
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.tonalIcon(
            onPressed: () => _createPlaylist(client),
            icon: const AppIcon(Symbols.playlist_add_rounded, size: 18),
            label: const Text('新建歌单'),
          ),
        ),
        const SizedBox(height: 12),
        if (_playlists.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 40),
            child: Center(child: Text('还没有本地音乐歌单，可在歌曲菜单或此处创建', style: TextStyle(color: t.textMuted))),
          )
        else
          for (final pl in _playlists)
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                leading: const AppIcon(Symbols.queue_music_rounded, size: 24),
                title: Text(pl.displayTitle),
                subtitle: Text('${pl.leafCount ?? 0} 首歌曲'),
                trailing: IconButton(
                  icon: const AppIcon(Symbols.play_arrow_rounded, size: 22, fill: 1),
                  onPressed: () async {
                    final page = await client.fetchCollectionPage(pl.id);
                    if (page.items.isNotEmpty && mounted) {
                      await _playQueue(
                        page.items,
                        contextInfo: MusicPlayContext(title: pl.displayTitle, kind: MusicPlayContextKind.playlist),
                      );
                    }
                  },
                ),
              ),
            ),
      ],
    );
  }

  Widget _buildFolders(BuildContext context, LocalLibraryClient client, MonoTokens t, double bottomPad) {
    if (_folders.isEmpty) {
      return Center(child: Text('暂无已扫描的音乐目录', style: TextStyle(color: t.textMuted)));
    }
    return ListView.builder(
      padding: EdgeInsets.fromLTRB(16, 4, 16, bottomPad),
      itemCount: _folders.length,
      itemBuilder: (context, index) {
        final group = _folders[index];
        return Card(
          margin: const EdgeInsets.only(bottom: 8),
          child: ExpansionTile(
            leading: const AppIcon(Symbols.folder_rounded, size: 22),
            title: Text(group.directoryPath, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text('${group.mountName} · ${group.tracks.length} 首'),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: '重新扫描此目录',
                  icon: const AppIcon(Symbols.sync_rounded, size: 20),
                  onPressed: () {
                    final scan = _scanService;
                    if (scan == null) return;
                    if (scan.isBusyMusic) {
                      showErrorSnackBar(context, '当前已有音乐扫描任务正在进行');
                      return;
                    }
                    unawaited(
                      scan.scanMusicMounts(mountId: group.mountId, directoryPath: group.directoryPath).then((_) {
                        if (mounted) unawaited(_loadData(silent: true));
                      }),
                    );
                  },
                ),
                IconButton(
                  tooltip: '播放此文件夹',
                  icon: const AppIcon(Symbols.play_arrow_rounded, size: 22, fill: 1),
                  onPressed: () => _playQueue(
                    group.tracks,
                    contextInfo: MusicPlayContext(title: group.directoryPath, kind: MusicPlayContextKind.tracks),
                  ),
                ),
              ],
            ),
            children: [
              for (var i = 0; i < group.tracks.length; i++)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  child: TrackRow(
                    item: group.tracks[i],
                    isFirst: i == 0,
                    isLast: i == group.tracks.length - 1,
                    showArtist: true,
                    onTap: () => _playQueue(
                      group.tracks,
                      startTrack: group.tracks[i],
                      contextInfo: MusicPlayContext(title: group.directoryPath, kind: MusicPlayContextKind.tracks),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _triggerRetryUnmatchedScrape() async {
    final scan = _scanService;
    if (scan == null) return;
    if (scan.isScrapingMusic) {
      scan.cancelMusicScan();
      return;
    }
    if (scan.isScanningMusic) {
      showErrorSnackBar(context, '当前正在扫描音乐目录，请稍后再试');
      return;
    }
    final started = await scan.scrapeMusicLibrary(retryUnmatched: true);
    if (!started && mounted) {
      showAppSnackBar(context, '没有需要重新刮削的未匹配音乐');
    }
  }

  Future<void> _ignoreUnmatched(LocalLibraryClient client, String itemId, String title) async {
    await client.ignoreUnmatchedMusicItem(itemId);
    _scanService?.notifyCatalogMutated();
    if (!mounted) return;
    showAppSnackBar(context, '已忽略「$title」，将保留本地标签');
    await _loadData(silent: true);
  }

  Widget _buildUnmatchedStatusBadge(bool isPending, MonoTokens t) {
    final color = isPending ? t.info : t.warn;
    final label = isPending ? '待刮削' : '未匹配';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: color),
      ),
    );
  }

  Widget _buildUnmatched(BuildContext context, LocalLibraryClient client, MonoTokens t, double bottomPad) {
    final theme = Theme.of(context);
    if (_unmatchedAlbums.isEmpty && _unmatchedArtists.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppIcon(Symbols.check_circle_rounded, size: 42, color: t.good, fill: 1),
              const SizedBox(height: 12),
              Text('所有音乐均已完成元数据匹配', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              Text(
                '如有新增文件，可前往挂载管理或“文件夹”页签重新扫描对应目录。',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(color: t.textMuted),
              ),
            ],
          ),
        ),
      );
    }

    final scan = _scanService;
    final scanning = scan?.isScanningMusic ?? false;
    final scraping = scan?.isScrapingMusic ?? false;
    final scrapeProg = scan?.musicScrapeProgress;

    final summaryParts = <String>[
      '未匹配 ${_unmatchedCounts.unmatchedAlbums} 张专辑',
      '待刮削 ${_unmatchedCounts.pendingAlbums} 张',
      if (_unmatchedCounts.unmatchedArtists > 0) '未匹配歌手 ${_unmatchedCounts.unmatchedArtists} 位',
    ];

    final retryLabel = scraping
        ? (scrapeProg != null && scrapeProg.total > 0
              ? '取消刮削 (${scrapeProg.done}/${scrapeProg.total})'
              : '取消刮削')
        : scanning
        ? '扫描中…'
        : '重新刮削未匹配';

    return ListView(
      padding: EdgeInsets.fromLTRB(16, 4, 16, bottomPad),
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  summaryParts.join(' · '),
                  style: theme.textTheme.bodySmall?.copyWith(color: t.textMuted),
                ),
              ),
              const SizedBox(width: 12),
              FilledButton.tonalIcon(
                onPressed: scanning ? null : _triggerRetryUnmatchedScrape,
                icon: AppIcon(scraping ? Symbols.stop_rounded : Symbols.auto_awesome_rounded, size: 18),
                label: Text(retryLabel),
              ),
            ],
          ),
        ),
        if (_unmatchedAlbums.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              '未匹配专辑 (${_unmatchedAlbums.length})',
              style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
          for (final entry in _unmatchedAlbums) _buildUnmatchedAlbumCard(context, client, entry, t),
        ],
        if (_unmatchedArtists.isNotEmpty) ...[
          SizedBox(height: _unmatchedAlbums.isNotEmpty ? 16 : 0),
          Text(
            '未匹配歌手 (${_unmatchedArtists.length})',
            style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          Text(
            '可点击上方“重新刮削未匹配”重试，或在手动匹配对应专辑后自动归并。',
            style: theme.textTheme.bodySmall?.copyWith(color: t.textMuted),
          ),
          const SizedBox(height: 8),
          for (final entry in _unmatchedArtists) _buildUnmatchedArtistCard(context, client, entry, t),
        ],
      ],
    );
  }

  Widget _buildUnmatchedAlbumCard(
    BuildContext context,
    LocalLibraryClient client,
    UnmatchedMusicAlbum entry,
    MonoTokens t,
  ) {
    final theme = Theme.of(context);
    final album = entry.album;
    final metaLine = [
      if (album.parentTitle != null && album.parentTitle!.isNotEmpty) album.parentTitle!,
      '${entry.trackCount} 首',
      if (album.year != null && album.year! > 0) '${album.year}',
    ].join(' · ');

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => navigateToAlbum(context, album),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: SizedBox(
                  width: 52,
                  height: 52,
                  child: OptimizedMediaImage(
                    client: client,
                    imagePath: album.thumbPath,
                    imageType: ImageType.square,
                    fit: BoxFit.cover,
                    placeholder: (_, _) => ColoredBox(
                      color: t.surfaceElevated,
                      child: Center(child: AppIcon(Symbols.album_rounded, size: 24, color: t.textMuted)),
                    ),
                    errorWidget: (_, _, _) => ColoredBox(
                      color: t.surfaceElevated,
                      child: Center(child: AppIcon(Symbols.album_rounded, size: 24, color: t.textMuted)),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            album.displayTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
                          ),
                        ),
                        const SizedBox(width: 8),
                        _buildUnmatchedStatusBadge(entry.isPending, t),
                      ],
                    ),
                    if (metaLine.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        metaLine,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(color: t.textMuted),
                      ),
                    ],
                    if (entry.directoryPath != null && entry.directoryPath!.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          AppIcon(Symbols.folder_rounded, size: 13, color: t.textMuted),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              entry.directoryPath!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(color: t.textMuted, fontSize: 11),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: () => _openMatchDialog(client, album),
                icon: const AppIcon(Symbols.search_rounded, size: 16),
                label: const Text('手动匹配'),
              ),
              const SizedBox(width: 4),
              IconButton(
                tooltip: '忽略（保留本地标签）',
                icon: const AppIcon(Symbols.visibility_off_rounded, size: 20),
                onPressed: () => _ignoreUnmatched(client, album.id, album.displayTitle),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildUnmatchedArtistCard(
    BuildContext context,
    LocalLibraryClient client,
    UnmatchedMusicArtist entry,
    MonoTokens t,
  ) {
    final artist = entry.artist;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        onTap: () => navigateToArtist(context, artist),
        leading: SizedBox(
          width: 40,
          height: 40,
          child: ClipOval(
            child: OptimizedMediaImage(
              client: client,
              imagePath: artist.thumbPath,
              imageType: ImageType.square,
              fit: BoxFit.cover,
              placeholder: (_, _) => ColoredBox(
                color: t.surfaceElevated,
                child: Center(child: AppIcon(Symbols.person_rounded, size: 20, color: t.textMuted)),
              ),
              errorWidget: (_, _, _) => ColoredBox(
                color: t.surfaceElevated,
                child: Center(child: AppIcon(Symbols.person_rounded, size: 20, color: t.textMuted)),
              ),
            ),
          ),
        ),
        title: Row(
          children: [
            Flexible(
              child: Text(artist.displayTitle, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
            const SizedBox(width: 8),
            _buildUnmatchedStatusBadge(entry.isPending, t),
          ],
        ),
        trailing: IconButton(
          tooltip: '忽略（保留本地标签）',
          icon: const AppIcon(Symbols.visibility_off_rounded, size: 20),
          onPressed: () => _ignoreUnmatched(client, artist.id, artist.displayTitle),
        ),
      ),
    );
  }
}
