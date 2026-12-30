import '../../media/media_item.dart';
import '../../services/playback_context.dart';
import '../../services/playback_initialization_types.dart';

/// Launch parameters for standalone VOD playback outside [MultiServerProvider]
/// and the Media Library database (e.g. Aggregator VOD sources).
class StandaloneVodArgs {
  /// Resolves a [PlaybackContext] (direct stream URL, HTTP headers, and
  /// [MediaVersion] list for route / cross-site switching) for [options].
  final Future<PlaybackContext> Function(PlaybackInitializationOptions options) resolvePlayback;

  /// Optional progress callback invoked periodically during playback and on
  /// pause / item switch / exit so the caller can persist its own independent
  /// watch progress without touching `library_items` or `OfflineWatchSyncService`.
  final void Function({
    required MediaItem metadata,
    required int mediaIndex,
    required Duration position,
    required Duration duration,
  })?
  onProgress;

  const StandaloneVodArgs({required this.resolvePlayback, this.onProgress});
}
