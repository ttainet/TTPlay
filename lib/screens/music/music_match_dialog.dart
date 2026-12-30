import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../library/library_scan_service.dart';
import '../../library/local_library_client.dart';
import '../../library/scrapers/server_music_metadata_provider.dart';
import '../../media/media_item.dart';
import '../../theme/mono_tokens.dart';
import '../../utils/snackbar_helper.dart';
import '../../widgets/app_icon.dart';

class MusicMatchDialog extends StatefulWidget {
  const MusicMatchDialog({super.key, required this.client, required this.album});

  final LocalLibraryClient client;
  final MediaItem album;

  @override
  State<MusicMatchDialog> createState() => _MusicMatchDialogState();
}

class _MusicMatchDialogState extends State<MusicMatchDialog> {
  late final TextEditingController _queryController;
  late final TextEditingController _artistController;
  List<MusicSearchCandidate> _results = const [];
  bool _searching = false;
  bool _applying = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _queryController = TextEditingController(text: widget.album.title ?? '');
    _artistController = TextEditingController(text: widget.album.parentTitle ?? widget.album.grandparentTitle ?? '');
    _runSearch();
  }

  @override
  void dispose() {
    _queryController.dispose();
    _artistController.dispose();
    super.dispose();
  }

  Future<void> _runSearch() async {
    final query = _queryController.text.trim();
    if (query.isEmpty) return;
    setState(() {
      _searching = true;
      _error = null;
    });
    try {
      final results = await widget.client.searchMusicAlbumCandidates(
        query,
        artist: _artistController.text.trim().isEmpty ? null : _artistController.text.trim(),
      );
      if (!mounted) return;
      setState(() {
        _results = results;
        _searching = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _searching = false;
        _error = '$e';
      });
    }
  }

  Future<void> _apply(MusicSearchCandidate candidate) async {
    setState(() {
      _applying = true;
      _error = null;
    });
    try {
      await widget.client.applyManualMusicAlbumMatch(widget.album.id, candidate);
      if (!mounted) return;
      context.read<LibraryScanService?>()?.notifyCatalogMutated();
      showSuccessSnackBar(context, '已更新专辑「${candidate.title}」的元数据');
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _applying = false;
        _error = '$e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = tokens(context);
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('重新匹配专辑元数据'),
      content: SizedBox(
        width: 560,
        height: 460,
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  flex: 3,
                  child: TextField(
                    controller: _queryController,
                    decoration: const InputDecoration(
                      labelText: '专辑名称',
                      isDense: true,
                    ),
                    onSubmitted: (_) => _runSearch(),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: TextField(
                    controller: _artistController,
                    decoration: const InputDecoration(
                      labelText: '艺人（可选）',
                      isDense: true,
                    ),
                    onSubmitted: (_) => _runSearch(),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton.icon(
                  onPressed: _searching || _applying ? null : _runSearch,
                  icon: const AppIcon(Symbols.search_rounded, size: 18),
                  label: const Text('搜索'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(_error!, style: theme.textTheme.bodySmall?.copyWith(color: t.danger)),
              ),
            Expanded(
              child: _searching || _applying
                  ? const Center(child: CircularProgressIndicator())
                  : _results.isEmpty
                  ? Center(
                      child: Text('未找到匹配候选，可尝试修改专辑名或艺人', style: theme.textTheme.bodyMedium?.copyWith(color: t.textMuted)),
                    )
                  : ListView.separated(
                      itemCount: _results.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 6),
                      itemBuilder: (context, index) {
                        final item = _results[index];
                        final subtitleParts = <String>[
                          if (item.artist != null && item.artist!.isNotEmpty) item.artist!,
                          if (item.year != null && item.year! > 0) '${item.year}',
                          if (item.trackCount != null && item.trackCount! > 0) '${item.trackCount} 首',
                          item.source.toUpperCase(),
                        ];
                        return ListTile(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                            side: BorderSide(color: t.outline),
                          ),
                          leading: ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: SizedBox(
                              width: 48,
                              height: 48,
                              child: (item.coverUrl != null && item.coverUrl!.isNotEmpty)
                                  ? Image.network(
                                      widget.client.thumbnailUrl(item.coverUrl, width: 180, height: 180),
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, _, _) => _placeholder(t),
                                    )
                                  : _placeholder(t),
                            ),
                          ),
                          title: Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                          subtitle: Text(subtitleParts.join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis),
                          onTap: _applying ? null : () => _apply(item),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _applying ? null : () => Navigator.of(context).pop(false),
          child: const Text('取消'),
        ),
      ],
    );
  }

  Widget _placeholder(MonoTokens t) => ColoredBox(
    color: t.surfaceElevated,
    child: Center(child: AppIcon(Symbols.album_rounded, size: 24, color: t.textMuted)),
  );
}
