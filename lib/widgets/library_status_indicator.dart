import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../i18n/strings.g.dart';
import '../library/library_scan_service.dart';
import '../library/library_scrape_runner.dart';
import '../library/library_settings.dart';
import '../library_cloud/scan_session_runner.dart';
import '../screens/storage/scraper_settings_screen.dart';
import '../ttplay/ttplay_session_binder.dart';
import 'app_icon.dart';

enum LibraryStatusDomain { all, videoOnly, musicOnly }

/// Compact top-bar indicator displaying local or cloud library scan/scrape
/// progress, cloud projection sync activity, or the latest failure.
class LibraryStatusIndicator extends StatelessWidget {
  const LibraryStatusIndicator({
    super.key,
    this.domain = LibraryStatusDomain.all,
    this.allowMusicCancel = false,
  });

  final LibraryStatusDomain domain;
  final bool allowMusicCancel;

  @override
  Widget build(BuildContext context) {
    LibraryScanService? scans;
    try {
      scans = context.watch<LibraryScanService?>();
    } on ProviderNotFoundException {
      scans = null;
    }

    TtplaySessionBinder? binder;
    try {
      binder = context.watch<TtplaySessionBinder?>();
    } on ProviderNotFoundException {
      binder = null;
    }

    final status = _resolveStatus(scans, binder, domain);
    if (status == null) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final color = status.failed ? theme.colorScheme.error : theme.colorScheme.onSurface;
    final style = theme.textTheme.labelMedium?.copyWith(color: color);
    final canOpenSettings = status.isNoTmdbKey && Provider.of<LibrarySettingsStore?>(context, listen: false) != null;

    Widget content = Padding(
      padding: const EdgeInsetsDirectional.only(end: 8),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (status.failed)
            AppIcon(Symbols.error_outline_rounded, color: color, size: 14)
          else
            const SizedBox.square(dimension: 12, child: CircularProgressIndicator(strokeWidth: 2)),
          const SizedBox(width: 6),
          Flexible(
            child: status.scrapeCount == null
                ? Text(status.inlineText, style: style, maxLines: 1, overflow: TextOverflow.ellipsis)
                : LayoutBuilder(
                    builder: (context, constraints) {
                      final textWidth = TextPainter.computeWidth(
                        text: TextSpan(text: status.inlineText, style: DefaultTextStyle.of(context).style.merge(style)),
                        textDirection: Directionality.of(context),
                        textScaler: MediaQuery.textScalerOf(context),
                        locale: Localizations.maybeLocaleOf(context),
                        maxLines: 1,
                      );
                      if (textWidth <= constraints.maxWidth) {
                        return Text(status.inlineText, style: style, maxLines: 1, softWrap: false);
                      }
                      return FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: AlignmentDirectional.centerStart,
                        child: Text(status.scrapeCount!, style: style, maxLines: 1, softWrap: false),
                      );
                    },
                  ),
          ),
          if (allowMusicCancel && status.cancellable && scans != null) ...[
            const SizedBox(width: 4),
            Tooltip(
              message: '取消音乐扫描',
              child: InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: scans.cancelMusicScan,
                child: Padding(
                  padding: const EdgeInsets.all(2),
                  child: AppIcon(Symbols.close_rounded, size: 14, color: color),
                ),
              ),
            ),
          ],
        ],
      ),
    );

    final VoidCallback? onTap = canOpenSettings
        ? () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              settings: RouteSettings(name: t.storage.scraperSettings),
              builder: (_) => const ScraperSettingsScreen(),
            ),
          )
        : null;

    if (onTap != null) {
      content = MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap, child: content),
      );
    }

    return Tooltip(message: status.tooltip, child: content);
  }

  static _LibraryStatus? _resolveMusicStatus(LibraryScanService? scans) {
    if (scans == null) return null;
    if (scans.isScanningMusic) {
      final p = scans.musicScanProgress;
      final inlineText = p == null ? '音乐扫描中…' : '已发现 ${p.filesSeen} 个文件';
      final tooltip = p == null
          ? '正在全盘扫描音乐目录'
          : '正在扫描：${p.currentPath}\n已遍历 ${p.directoriesDone} 个目录 · 新增 ${p.tracksAdded} · 跳过 ${p.tracksSkipped}';
      return _LibraryStatus(inlineText: inlineText, tooltip: tooltip, cancellable: true);
    }
    if (scans.isScrapingMusic) {
      final sp = scans.musicScrapeProgress;
      final inlineText = sp.total > 0 ? '音乐刮削 ${sp.done}/${sp.total}' : '音乐刮削中…';
      return _LibraryStatus(
        inlineText: inlineText,
        tooltip: '正在匹配音乐专辑、歌手与封面信息',
        scrapeCount: sp.total > 0 ? '${sp.done} / ${sp.total}' : null,
        cancellable: true,
      );
    }
    if (scans.musicScanError case final err?) {
      final label = scans.lastMusicErrorIsScrape ? '音乐刮削失败' : '音乐扫描失败';
      return _LibraryStatus(
        inlineText: label,
        tooltip: '$label\n$err',
        failed: true,
      );
    }
    return null;
  }

  static _LibraryStatus? _resolveStatus(
    LibraryScanService? scans,
    TtplaySessionBinder? binder,
    LibraryStatusDomain domain,
  ) {
    if (domain == LibraryStatusDomain.musicOnly) {
      return _resolveMusicStatus(scans);
    }
    final videoOrCloud = _resolveVideoAndCloudStatus(scans, binder);
    if (videoOrCloud != null || domain == LibraryStatusDomain.videoOnly) {
      return videoOrCloud;
    }
    return _resolveMusicStatus(scans);
  }

  static _LibraryStatus? _resolveVideoAndCloudStatus(LibraryScanService? scans, TtplaySessionBinder? binder) {
    final job = scans?.update;
    final files = job?.filesSeen ?? scans?.standaloneScanFiles;
    final scanError = scans?.updateError;
    final scrapeStatus = scans?.scrapeStatus;
    if (job != null || files != null) {
      final mode = job?.mode ?? scanError?.mode ?? LibraryUpdateMode.full;
      final scanLabel = mode == LibraryUpdateMode.incremental ? t.storage.incrementalUpdate : t.storage.fullUpdate;
      final isCancelled = job != null && job.cancel.isCancelled;
      final isScraping = (job?.scraping ?? false) || (scrapeStatus?.running ?? false);
      final done = (job?.scraping ?? false) ? job!.scraped : (scrapeStatus?.done ?? 0);
      final total = (job?.scraping ?? false) ? job!.scrapeTotal : (scrapeStatus?.total ?? 0);

      final String line1;
      if (isCancelled) {
        line1 = '$scanLabel · ${t.storage.cancellingUpdate}';
      } else if ((job == null || job.scanning) && files != null) {
        line1 = job != null ? '$scanLabel · ${t.storage.scanning(files: files)}' : t.storage.scanning(files: files);
      } else if (job != null && !job.scanning) {
        line1 = files != null && files > 0
            ? '$scanLabel · ${t.storage.scanCompletedFiles(files: files)}'
            : '$scanLabel · ${t.storage.scanCompleted}';
      } else {
        line1 = t.storage.waitingToUpdate(mode: scanLabel);
      }

      String? line2;
      if (!isCancelled) {
        if (isScraping) {
          final scrapeDetail = total > 0 ? t.storage.scrapingProgress(done: done, total: total) : t.storage.scraping;
          line2 = '${t.storage.scrapeTitle} · $scrapeDetail';
        } else if (scrapeStatus?.note case final note?) {
          final noteMsg = note == LibraryScrapeRunner.noTmdbKey
              ? t.storage.metadataServerTestNoKey
              : t.storage.scrapeStopped(message: note);
          line2 = '${t.storage.scrapeTitle} · $noteMsg';
        } else {
          line2 = '${t.storage.scrapeTitle} · ${t.storage.waitingToScrape}';
        }
      }

      final String inlineText;
      if (isCancelled) {
        inlineText = '$scanLabel · ${t.storage.cancellingUpdate}';
      } else if ((job == null || job.scanning) && files != null && isScraping) {
        final scrapeShort = total > 0 ? t.storage.scrapeShort(done: done, total: total) : t.storage.scrapeTitle;
        inlineText = '${t.storage.scanShort(files: files)} · $scrapeShort';
      } else if (isScraping) {
        inlineText = total > 0 ? t.storage.scrapingProgress(done: done, total: total) : t.storage.scraping;
      } else if (files != null) {
        inlineText = job != null
            ? '$scanLabel · ${t.storage.scanning(files: files)}'
            : t.storage.scanning(files: files);
      } else {
        inlineText = t.storage.waitingToUpdate(mode: scanLabel);
      }

      return _LibraryStatus(
        inlineText: inlineText,
        tooltip: line2 == null ? line1 : '$line1\n$line2',
        scrapeCount: !isCancelled && isScraping && total > 0 ? '$done / $total' : null,
      );
    }

    if (scrapeStatus != null && scrapeStatus.running) {
      final detail = scrapeStatus.total > 0
          ? t.storage.scrapingProgress(done: scrapeStatus.done, total: scrapeStatus.total)
          : t.storage.scraping;
      return _LibraryStatus(
        inlineText: detail,
        tooltip: '${t.storage.scrapeTitle} · $detail',
        scrapeCount: scrapeStatus.total > 0 ? '${scrapeStatus.done} / ${scrapeStatus.total}' : null,
      );
    }

    final cloudRunner = binder?.cloudScanRunner;
    if (cloudRunner != null && cloudRunner.hasActiveScans) {
      final active = cloudRunner.activeScans;
      return _resolveCloudScanStatus(active, syncingProjection: binder?.isCloudProjectionSyncing == true);
    }

    if (binder?.isCloudProjectionSyncing == true) {
      return const _LibraryStatus(inlineText: '正在同步片库…', tooltip: '正在同步账号片库的变更');
    }

    final hydration = binder?.catalogHydrationProgress;
    if (hydration != null) {
      final progress = '${hydration.completed} / ${hydration.total}';
      return _LibraryStatus(
        inlineText: '正在补全封面 (${hydration.completed}/${hydration.total})',
        tooltip: '正在补全片库封面与片名 ($progress)',
        scrapeCount: progress,
      );
    }

    if (scanError != null) {
      final label = scanError.mode == LibraryUpdateMode.incremental
          ? t.storage.incrementalUpdate
          : t.storage.fullUpdate;
      final isNoKey = scanError.message == LibraryScrapeRunner.noTmdbKey;
      final detail = isNoKey ? t.storage.metadataServerTestNoKey : scanError.message;
      return _LibraryStatus(
        inlineText: '$label · ${t.common.error}',
        tooltip: '$label\n$detail',
        failed: true,
        isNoTmdbKey: isNoKey,
      );
    }

    final scrapeNote = scrapeStatus?.note;
    if (scrapeNote != null) {
      final isNoKey = scrapeNote == LibraryScrapeRunner.noTmdbKey;
      final detail = isNoKey ? t.storage.metadataServerTestNoKey : t.storage.scrapeStopped(message: scrapeNote);
      return _LibraryStatus(
        inlineText: '${t.storage.scrapeTitle} · ${t.common.error}',
        tooltip: '${t.storage.scrapeTitle}\n$detail',
        failed: true,
        isNoTmdbKey: isNoKey,
      );
    }

    final cloudError = cloudRunner?.latestError;
    if (cloudError != null) {
      return _LibraryStatus(inlineText: '云端扫描失败', tooltip: '云端扫描失败\n${cloudError.message}', failed: true);
    }

    return null;
  }

  static _LibraryStatus _resolveCloudScanStatus(List<CloudScanProgress> active, {required bool syncingProjection}) {
    var totalDirs = 0;
    var totalFound = 0;
    var totalReported = 0;
    var allCancelling = active.isNotEmpty;
    final allIncremental = active.isNotEmpty && active.every((p) => p.scanType == 'incremental');
    final lines = <String>[];

    for (final p in active) {
      totalDirs += p.directoriesVisited;
      totalFound += p.filesFound;
      totalReported += p.filesReported;
      if (!p.cancelling) allCancelling = false;
      final target = (p.targetLabel != null && p.targetLabel!.isNotEmpty) ? p.targetLabel! : p.sourceId;
      final isInc = p.scanType == 'incremental';
      final statusWord = p.cancelling ? '正在取消' : (isInc ? '增量扫描中' : '扫描中');
      lines.add(
        '$target（$statusWord）：已遍历 ${p.directoriesVisited} 目录 · 发现 ${p.filesFound} / 上报 ${p.filesReported} 文件'
        '${p.filesAdded + p.filesChanged > 0 ? ' · 新增 ${p.filesAdded} / 更新 ${p.filesChanged}' : ''}',
      );
    }

    if (syncingProjection) {
      lines.add('同时正在同步最新已刮削片库...');
    }

    final prefix = allIncremental ? '云端增量扫描' : '云端扫描';
    final String inlineText;
    if (allCancelling) {
      inlineText = '$prefix · 正在取消...';
    } else if (totalFound > 0 || totalReported > 0) {
      inlineText = '$prefix · 发现 $totalFound / 上报 $totalReported';
    } else if (allIncremental && totalDirs == 0) {
      inlineText = '云端增量检查中...';
    } else {
      inlineText = '$prefix · 已遍历 $totalDirs 目录';
    }

    return _LibraryStatus(inlineText: inlineText, tooltip: lines.isEmpty ? inlineText : lines.join('\n'));
  }
}

class _LibraryStatus {
  const _LibraryStatus({
    required this.inlineText,
    required this.tooltip,
    this.scrapeCount,
    this.failed = false,
    this.isNoTmdbKey = false,
    this.cancellable = false,
  });

  final String inlineText;
  final String tooltip;
  final String? scrapeCount;
  final bool failed;
  final bool isNoTmdbKey;
  final bool cancellable;
}
