import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../media/media_item.dart';
import '../media/media_kind.dart';
import '../media/media_version.dart';
import '../media/play_queue.dart';
import '../navigation/profile_navigation_scope.dart';
import '../providers/playback_state_provider.dart';
import '../screens/video_player/standalone_vod_args.dart';
import '../screens/video_player_screen.dart';
import '../services/external_player_service.dart';
import '../services/playback_context.dart';
import '../services/playback_initialization_types.dart';
import '../services/settings_service.dart';
import '../utils/app_logger.dart';
import '../utils/platform_detector.dart';
import '../utils/snackbar_helper.dart';
import '../utils/video_player_navigation.dart';
import 'aggregator_models.dart';
import 'aggregator_provider.dart';

typedef _ResolvedEpisodeBinding = ({
  AggregatorVodItem item,
  String routeName,
  int episodeIndex,
  String episodeName,
});

/// Bridges an Aggregator VOD item (its routes, episodes, and cross-site alternatives)
/// into TTPlay's universal [VideoPlayerScreen] via [StandaloneVodArgs].
///
/// Completely independent of the Media Library: returns `reportingClient: null` and
/// `reportingMode: PlaybackReportingMode.disabled`, persisting watch progress solely
/// to [AggregatorProvider.recordWatchProgress].
class AggregatorPlaybackSession {
  AggregatorPlaybackSession({
    required this.provider,
    required this.item,
    List<AggregatorVodItem> alternativeSites = const [],
    this.posterUrl,
    this.scrapedYear,
  }) : alternativeSites = List.unmodifiable([
         for (final alt in alternativeSites)
           if (alt.siteKey != item.siteKey) alt,
       ]) {
    versions = List.unmodifiable(_buildVersions());
  }

  static const String serverId = 'aggregator';

  final AggregatorProvider provider;
  final AggregatorVodItem item;
  final List<AggregatorVodItem> alternativeSites;
  final String? posterUrl;
  final int? scrapedYear;

  late final List<MediaVersion> versions;

  final Map<String, AggregatorVodItem> _detailedAltCache = {};
  final Map<String, _ResolvedEpisodeBinding> _resolvedBindings = {};

  String get queueContextKey => 'agg:${item.uniqueKey}';

  List<MediaVersion> _buildVersions() {
    final out = <MediaVersion>[];
    for (var i = 0; i < item.playRoutes.length; i++) {
      final route = item.playRoutes[i];
      out.add(
        MediaVersion(
          id: 'route:$i',
          name: '${route.routeName}${route.isDirectPlayable ? ' (直链)' : ''}',
          description: '${item.siteName} · ${route.episodes.length}集',
        ),
      );
    }
    for (final alt in alternativeSites) {
      final remark = (alt.vodRemarks?.isNotEmpty ?? false) ? ' · ${alt.vodRemarks}' : '';
      out.add(
        MediaVersion(
          id: 'alt:${alt.uniqueKey}',
          name: alt.siteName,
          description: '同名换源$remark',
        ),
      );
    }
    return out;
  }

  /// Builds neutral [MediaItem] entries for every episode of [routeIndex] so
  /// [VideoPlayerScreen] gets native title/danmaku/episode-queue/auto-next support.
  List<MediaItem> buildEpisodeMediaItems({
    required int routeIndex,
    required int initialEpisodeIndex,
    Duration? initialPosition,
  }) {
    if (item.playRoutes.isEmpty) return const [];
    final safeRouteIdx = routeIndex.clamp(0, item.playRoutes.length - 1);
    final route = item.playRoutes[safeRouteIdx];
    final episodes = route.episodes;
    if (episodes.isEmpty) return const [];

    final year = scrapedYear ?? int.tryParse(item.vodYear ?? '');
    final thumb = (posterUrl != null && posterUrl!.isNotEmpty) ? posterUrl : item.vodPic;
    final savedProgress = provider.watchProgressFor(item);
    final isSeries = episodes.length > 1;

    return List<MediaItem>.unmodifiable([
      for (var i = 0; i < episodes.length; i++)
        MediaItem.jellyfin(
          id: 'agg:${item.uniqueKey}:ep:$i',
          kind: isSeries ? MediaKind.episode : MediaKind.movie,
          serverId: serverId,
          serverName: item.siteName,
          title: isSeries ? episodes[i].name : item.vodName,
          grandparentTitle: isSeries ? item.vodName : null,
          parentTitle: isSeries ? route.routeName : null,
          grandparentId: isSeries ? queueContextKey : null,
          parentIndex: isSeries ? 1 : null,
          index: isSeries ? i + 1 : null,
          year: year,
          thumbPath: thumb,
          viewOffsetMs: i == initialEpisodeIndex && initialPosition != null
              ? initialPosition.inMilliseconds
              : (savedProgress != null && savedProgress.episodeIndex == i && savedProgress.positionMs > 5000)
              ? savedProgress.positionMs
              : null,
          durationMs: (savedProgress != null && savedProgress.episodeIndex == i && savedProgress.durationMs > 0)
              ? savedProgress.durationMs
              : null,
          mediaVersions: versions,
        ),
    ]);
  }

  static int _episodeIndexFromMetadata(MediaItem metadata) {
    final match = RegExp(r':ep:(\d+)$').firstMatch(metadata.id);
    if (match != null) {
      final parsed = int.tryParse(match.group(1)!);
      if (parsed != null && parsed >= 0) return parsed;
    }
    final oneBased = metadata.index;
    if (oneBased != null && oneBased > 0) return oneBased - 1;
    return 0;
  }

  int _resolveVersionIndex(PlaybackInitializationOptions options) {
    if (versions.isEmpty) return 0;
    final sourceId = options.selectedMediaSourceId;
    if (sourceId != null && sourceId.isNotEmpty) {
      final byId = versions.indexWhere((v) => v.id == sourceId);
      if (byId >= 0) return byId;
    }
    return options.selectedMediaIndex.clamp(0, versions.length - 1);
  }

  /// Resolves the playable stream URL, HTTP headers, and version list for [options].
  Future<PlaybackContext> resolvePlayback(PlaybackInitializationOptions options) async {
    if (versions.isEmpty) {
      throw const PlaybackException('该片源暂无可播放线路', reason: PlaybackFailureReason.noPlayableSource);
    }

    final versionIdx = _resolveVersionIndex(options);
    final epIdx = _episodeIndexFromMetadata(options.metadata);

    AggregatorVodItem activeVod;
    AggregatorPlayRoute route;

    if (versionIdx < item.playRoutes.length) {
      activeVod = item;
      route = item.playRoutes[versionIdx];
    } else {
      final altIdx = versionIdx - item.playRoutes.length;
      final alt = alternativeSites[altIdx.clamp(0, alternativeSites.length - 1)];
      activeVod = _detailedAltCache[alt.uniqueKey] ?? await provider.fetchVodDetail(alt);
      _detailedAltCache[alt.uniqueKey] = activeVod;
      if (activeVod.playRoutes.isEmpty) {
        throw PlaybackException('站点「${alt.siteName}」暂无可播放线路', reason: PlaybackFailureReason.noPlayableSource);
      }
      route = activeVod.playRoutes.first;
    }

    if (route.episodes.isEmpty) {
      throw PlaybackException('线路「${route.routeName}」暂无可播放剧集', reason: PlaybackFailureReason.noPlayableSource);
    }

    final safeEpIdx = epIdx.clamp(0, route.episodes.length - 1);
    final episode = route.episodes[safeEpIdx];
    final resolved = await provider.resolveEpisodePlayUrl(
      episode,
      sitePlayUrl: activeVod.playUrlPrefix,
      routeName: route.routeName,
    );
    final streamUrl = resolved.url.trim();
    if (streamUrl.isEmpty || !(streamUrl.startsWith('http://') || streamUrl.startsWith('https://'))) {
      throw const PlaybackException(
        '无法解析当前剧集的播放地址，请在播放器版本菜单中切换其他线路或同名站点',
        reason: PlaybackFailureReason.noPlayableSource,
      );
    }

    appLogger.d(
      'AggregatorPlaybackSession: resolved "${activeVod.vodName}" [${route.routeName}] '
      'ep#${safeEpIdx + 1} (${episode.name}) -> $streamUrl',
    );

    _resolvedBindings['${options.metadata.id}|$versionIdx'] = (
      item: activeVod,
      routeName: route.routeName,
      episodeIndex: safeEpIdx,
      episodeName: episode.name,
    );

    final headers = <String, String>{
      'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/126.0.0.0 Safari/537.36',
      ...resolved.headers,
    };

    return PlaybackContext(
      metadata: options.metadata,
      result: PlaybackInitializationResult(
        availableVersions: versions,
        videoUrl: streamUrl,
        isOffline: false,
        playMethod: 'DirectPlay',
        selectedMediaIndex: versionIdx,
        selectedMediaSourceId: versions[versionIdx].id,
      ),
      sourceKind: PlaybackSourceKind.remoteDirect,
      reportingMode: PlaybackReportingMode.disabled,
      reportingClient: null,
      streamHeaders: headers,
    );
  }

  /// Persists standalone watch progress exclusively into [AggregatorProvider].
  void onProgress({
    required MediaItem metadata,
    required int mediaIndex,
    required Duration position,
    required Duration duration,
  }) {
    final binding = _resolvedBindings['${metadata.id}|$mediaIndex'];
    final targetItem = binding?.item ?? item;
    final routeName =
        binding?.routeName ??
        (item.playRoutes.isNotEmpty
            ? item.playRoutes[mediaIndex.clamp(0, item.playRoutes.length - 1)].routeName
            : '默认线路');
    final epIdx = binding?.episodeIndex ?? _episodeIndexFromMetadata(metadata);
    final epName = binding?.episodeName ?? metadata.title ?? '第${epIdx + 1}集';

    unawaited(
      provider.recordWatchProgress(
        item: targetItem,
        routeName: routeName,
        episodeIndex: epIdx,
        episodeName: epName,
        positionMs: position.inMilliseconds,
        durationMs: duration.inMilliseconds,
      ),
    );
  }
}

/// Launches TTPlay's universal [VideoPlayerScreen] on the profile-level navigator
/// (above [MainScreen]) for an Aggregator VOD item.
Future<bool?> navigateToAggregatorVod(
  BuildContext context, {
  required AggregatorVodItem item,
  int initialRouteIndex = 0,
  int initialEpisodeIndex = 0,
  Duration? initialPosition,
  List<AggregatorVodItem> alternativeSites = const [],
  String? posterUrl,
  int? scrapedYear,
}) async {
  if (item.playRoutes.isEmpty) {
    showErrorSnackBar(context, '该片源暂无可播放线路，请尝试切换其他同名站点');
    return null;
  }

  final safeRouteIdx = initialRouteIndex.clamp(0, item.playRoutes.length - 1);
  final activeRoute = item.playRoutes[safeRouteIdx];
  if (activeRoute.episodes.isEmpty) {
    showErrorSnackBar(context, '当前线路暂无可播放剧集');
    return null;
  }
  final safeEpIdx = initialEpisodeIndex.clamp(0, activeRoute.episodes.length - 1);

  final provider = context.read<AggregatorProvider>();
  final playbackState = context.read<PlaybackStateProvider>();
  final navigator = ProfileNavigationScope.maybeOf(context)?.navigatorKey.currentState ?? Navigator.of(context);

  final session = AggregatorPlaybackSession(
    provider: provider,
    item: item,
    alternativeSites: alternativeSites,
    posterUrl: posterUrl,
    scrapedYear: scrapedYear,
  );

  final episodeItems = session.buildEpisodeMediaItems(
    routeIndex: safeRouteIdx,
    initialEpisodeIndex: safeEpIdx,
    initialPosition: initialPosition,
  );
  if (episodeItems.isEmpty) return null;
  final initialMetadata = episodeItems[safeEpIdx];
  final selectedSourceId = session.versions[safeRouteIdx].id;

  // Respect the user's global External Player preference when enabled.
  try {
    if (PlatformDetector.supportsExternalPlayers()) {
      final settings = SettingsService.instanceOrNull ?? await SettingsService.getInstance();
      if (settings.read(SettingsService.useExternalPlayer)) {
        final ctx = await session.resolvePlayback(
          PlaybackInitializationOptions(
            metadata: initialMetadata,
            selectedMediaIndex: safeRouteIdx,
            selectedMediaSourceId: selectedSourceId,
            startPosition: initialPosition,
          ),
        );
        final videoUrl = ctx.result.videoUrl;
        if (videoUrl != null && videoUrl.isNotEmpty && context.mounted) {
          final launched = await ExternalPlayerService.launch(
            context: context,
            videoUrl: videoUrl,
            metadata: initialMetadata,
          );
          if (launched) return null;
        }
      }
    }
  } catch (e) {
    appLogger.w('Aggregator external player launch failed, falling back to built-in player', error: e);
  }

  if (!context.mounted) return null;

  if (episodeItems.length > 1) {
    playbackState.setPlaybackFromLocalQueue(
      LocalPlayQueue(items: episodeItems, currentIndex: safeEpIdx),
      contextKey: session.queueContextKey,
    );
  } else {
    playbackState.clearShuffle();
  }

  final route = VideoPlayerRoute(
    builder: (_) => VideoPlayerScreen(
      metadata: initialMetadata,
      selectedMediaIndex: safeRouteIdx,
      selectedMediaSourceId: selectedSourceId,
      initialPosition: initialPosition,
      vod: StandaloneVodArgs(resolvePlayback: session.resolvePlayback, onProgress: session.onProgress),
    ),
  );

  return route.push(navigator);
}
