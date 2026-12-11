import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../i18n/strings.g.dart';
import '../library/library_scan_service.dart';
import '../library/library_scrape_runner.dart';
import '../storage/storage_mount.dart';
import '../ttplay/ttplay_session_binder.dart';
import '../utils/app_logger.dart';
import '../utils/dialogs.dart';
import '../utils/snackbar_helper.dart';

T? _readOptional<T>(BuildContext context) {
  try {
    return Provider.of<T?>(context, listen: false);
  } on ProviderNotFoundException {
    return null;
  }
}

Future<void> triggerLocalToolbarIncrementalRefresh(
  BuildContext context, {
  required String source,
  bool syncCloudFirst = false,
}) async {
  if (syncCloudFirst) {
    final binder = _readOptional<TtplaySessionBinder>(context);
    if (binder != null && binder.isMediaLibraryV1Active) {
      try {
        await binder.syncCloudProjection(full: false);
      } catch (e) {
        appLogger.d('Pre-incremental cloud sync skipped from $source: $e');
      }
      if (!context.mounted) return;
    }
  }
  final scans = _readOptional<LibraryScanService>(context);
  if (scans == null) {
    appLogger.i('[夸克扫描] $source刷新跳过增量检查，本机媒体库扫描服务未启用');
    return;
  }
  try {
    final result = await scans.triggerManualIncrementalRefresh(canRun: () => context.mounted, source: source);
    if (!context.mounted) return;
    if (result.onCooldown && result.remaining != null && Scaffold.maybeOf(context) != null) {
      final seconds = result.remaining!.inSeconds.clamp(1, 3600);
      showAppSnackBar(context, t.storage.incrementalCooldown(seconds: seconds));
    }
  } catch (error, stack) {
    appLogger.w('Media library incremental update failed', error: error, stackTrace: stack);
  }
}

Future<void> confirmCancelLibraryUpdate(BuildContext context, LibraryScanService scans, LibraryUpdate job) async {
  if (job.cancel.isCancelled) return;
  final confirmed = await showConfirmDialog(
    context,
    title: t.storage.cancelUpdateTitle,
    message: t.storage.cancelUpdateMessage,
    confirmText: t.storage.scanStop,
  );
  if (confirmed) scans.cancelUpdate(job);
}

Future<bool> showFullLibraryScanConfirmation(BuildContext context, {bool allSources = false}) {
  return showConfirmDialog(
    context,
    title: t.storage.fullUpdate,
    message: allSources ? t.storage.fullLibraryScanMessage : t.storage.fullUpdateMessage,
    warning: t.storage.fullUpdateWarning,
    confirmText: t.storage.fullUpdate,
  );
}

Future<void> confirmFullLibraryScan(BuildContext context, LibraryScanService scans, StorageMount mount) async {
  final confirmed = await showFullLibraryScanConfirmation(context);
  if (!confirmed || !context.mounted) return;
  try {
    final scrapeRuns = scans.scrapeStatus.runs;
    final started = await scans.updateMounts([mount], LibraryUpdateMode.full);
    if (!context.mounted) return;
    if (!started) {
      showErrorSnackBar(context, t.storage.updateBusy);
      return;
    }
    final error = scans.statusOf(mount.id).error;
    if (error != null) {
      showErrorSnackBar(context, '${mount.displayName} · ${t.storage.scanFailed(message: error)}');
      return;
    }
    final note = scans.scrapeStatus.note;
    if (note != null && scans.scrapeStatus.runs != scrapeRuns) {
      showErrorSnackBar(
        context,
        note == LibraryScrapeRunner.noTmdbKey
            ? t.storage.metadataServerTestNoKey
            : t.storage.scrapeStopped(message: note),
      );
    }
  } catch (error) {
    if (context.mounted) showErrorSnackBar(context, t.storage.scanFailed(message: '$error'));
  }
}

Future<void> triggerMountIncrementalScanWithFeedback(
  BuildContext context,
  LibraryScanService scans,
  StorageMount mount,
) async {
  try {
    final result = await scans.triggerMountIncrementalScan(mount, canRun: () => context.mounted);
    if (!context.mounted) return;
    if (result.unsupported) {
      showAppSnackBar(context, t.storage.incrementalUnavailable);
    } else if (result.needsBaseline) {
      showAppSnackBar(context, t.storage.incrementalNeedsFull);
    } else if (result.busy) {
      showAppSnackBar(context, t.storage.updateBusy);
    } else if (result.started) {
      showAppSnackBar(context, '已开始「${mount.displayName}」增量检查');
    }
  } catch (error) {
    if (context.mounted) showErrorSnackBar(context, t.storage.scanFailed(message: '$error'));
  }
}
