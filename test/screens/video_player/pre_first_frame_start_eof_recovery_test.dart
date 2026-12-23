import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:provider/provider.dart';
import 'package:ttplay/database/app_database.dart';
import 'package:ttplay/i18n/strings.g.dart';
import 'package:ttplay/media/ids.dart';
import 'package:ttplay/media/media_backend.dart';
import 'package:ttplay/media/media_server_client.dart';
import 'package:ttplay/media/media_source_info.dart';
import 'package:ttplay/media/server_capabilities.dart';
import 'package:ttplay/models/transcode_quality_preset.dart';
import 'package:ttplay/mpv/player/player_base.dart';
import 'package:ttplay/providers/account_preferences_controller.dart';
import 'package:ttplay/providers/companion_remote_provider.dart';
import 'package:ttplay/providers/multi_server_provider.dart';
import 'package:ttplay/providers/playback_state_provider.dart';
import 'package:ttplay/providers/shader_provider.dart';
import 'package:ttplay/screens/video_player_screen.dart';
import 'package:ttplay/services/download_storage_service.dart';
import 'package:ttplay/services/music/music_playback_service.dart';
import 'package:ttplay/services/offline_watch_sync_service.dart';
import 'package:ttplay/services/playback_coordinator.dart';
import 'package:ttplay/services/playback_initialization_types.dart';
import 'package:ttplay/services/settings_service.dart';
import 'package:ttplay/utils/video_player_navigation.dart';

import '../../test_helpers/hdr_startup.dart';
import '../../test_helpers/io_fakes.dart';
import '../../test_helpers/media_items.dart';
import '../../test_helpers/mock_player_channels.dart';
import '../../test_helpers/multi_server_fixtures.dart';
import '../../test_helpers/playback_report_fakes.dart';
import '../../test_helpers/pump.dart';
import '../../test_helpers/stub_music_playback_service.dart';

/// Verifies Layer 3 recovery: when a playback open carries a positive start
/// offset (with unknown metadata duration so Layer 1 cannot clamp beforehand)
/// and mpv hits EOF before rendering its first frame, the screen automatically
/// reopens once from 0:00 instead of stalling to openTimedOut or showing an
/// error view.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tmpRoot;
  late PathProviderPlatform previousPathProvider;
  late AppDatabase db;

  setUp(() async {
    LocaleSettings.setLocaleSync(AppLocale.en);
    await initializeDateFormatting('en');
    tmpRoot = await Directory.systemTemp.createTemp('pre_first_frame_start_eof_test_');
    previousPathProvider = PathProviderPlatform.instance;
    PathProviderPlatform.instance = FakePathProvider(tmpRoot);
    await installHdrStartupHarness();
    DownloadStorageService.resetForTesting();
    await DownloadStorageService.instance.initialize(SettingsService.instance);
    db = AppDatabase.forTesting(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
    DownloadStorageService.resetForTesting();
    SettingsService.resetForTesting();
    PathProviderPlatform.instance = previousPathProvider;
    if (await tmpRoot.exists()) {
      await tmpRoot.delete(recursive: true);
    }
  });

  testWidgets('pre-first-frame EOF with positive start offset automatically reopens from 0:00', (tester) async {
    final client = _StreamClient();
    final multi = testMultiServer(clients: [client]);
    final offlineWatch = OfflineWatchSyncService(database: db, serverManager: multi.manager);
    final accountPreferences = AccountPreferencesController();
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const windowChannel = MethodChannel('window_manager');
    const mediaControlMethods = MethodChannel('com.edde746.os_media_controls/methods');
    const mediaControlEvents = MethodChannel('com.edde746.os_media_controls/events');
    messenger.setMockMethodCallHandler(windowChannel, (call) async => call.method.startsWith('is') ? false : null);
    messenger.setMockMethodCallHandler(mediaControlMethods, (call) async => null);
    messenger.setMockMethodCallHandler(mediaControlEvents, (call) async => null);
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      messenger.setMockMethodCallHandler(windowChannel, null);
      messenger.setMockMethodCallHandler(mediaControlMethods, null);
      messenger.setMockMethodCallHandler(mediaControlEvents, null);
      tester.view.reset();
      offlineWatch.dispose();
      accountPreferences.dispose();
    });

    final navigator = GlobalKey<NavigatorState>();
    final key = GlobalKey<VideoPlayerScreenState>();
    final loadfileUrls = <String>[];
    final startValues = <String>[];
    String? latestStart;
    final startValuesAtLoadfile = <String?>[];

    await withMockPlayerChannels(
      methodChannelName: 'com.ttai.ttplay/mpv_player',
      eventChannelName: 'com.ttai.ttplay/mpv_player/events',
      methodHandler: (call) async {
        if (call.method == 'initialize') return true;
        if (call.method == 'setProperty') {
          final args = call.arguments as Map?;
          if (args?['name'] == 'start') {
            latestStart = args?['value'] as String?;
            if (latestStart != null) startValues.add(latestStart!);
          }
          return null;
        }
        if (call.method != 'command') return null;
        final args = (call.arguments as Map?)?['args'];
        if (args is! List || args.isEmpty || args.first != 'loadfile') return null;
        loadfileUrls.add(args[1] as String);
        startValuesAtLoadfile.add(latestStart);
        final player = key.currentState!.player! as PlayerBase;
        final sourceId = loadfileUrls.length;
        player.handlePlayerEvent('start-file', {'sourceId': sourceId});
        player.handlePlayerEvent('file-loaded', {'sourceId': sourceId});
        if (sourceId == 1) {
          // Simulate hitting EOF immediately due to a stale/beyond-EOF start offset.
          player.handlePlayerEvent('end-file', {'sourceId': sourceId, 'reason': 0});
        } else {
          player.handlePlayerEvent('playback-restart', {'sourceId': sourceId, 'positionSeconds': 0.0});
        }
        return null;
      },
      testBody: () async {
        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider(create: (_) => PlaybackStateProvider()),
              ChangeNotifierProvider<MultiServerProvider>.value(value: multi.provider),
              ChangeNotifierProvider<OfflineWatchSyncService>.value(value: offlineWatch),
              ChangeNotifierProvider<AccountPreferencesController>.value(value: accountPreferences),
              ChangeNotifierProvider(create: (_) => CompanionRemoteProvider()),
              ChangeNotifierProvider(create: (_) => ShaderProvider()),
              ChangeNotifierProvider<MusicPlaybackService>(create: (_) => StubMusicPlaybackService()),
              Provider<AppDatabase>.value(value: db),
            ],
            child: MaterialApp(
              navigatorKey: navigator,
              home: const Scaffold(body: Text('Browse')),
            ),
          ),
        );
        unawaited(
          VideoPlayerRoute(
            builder: (_) => VideoPlayerScreen(
              key: key,
              metadata: testMediaItem(
                id: 'stale-start-eof',
                serverId: 'srv-1',
                title: 'Stale start EOF',
                backend: MediaBackend.jellyfin,
                viewOffsetMs: 2400000,
              ),
              selectedQualityPreset: TranscodeQualityPreset.original,
            ),
          ).push(navigator.currentState!),
        );

        await pumpUntil(
          tester,
          () => loadfileUrls.length == 2,
          describe: () => 'expected automatic restart loadfile, got loadfiles=$loadfileUrls starts=$startValues',
        );
        expect(startValuesAtLoadfile, ['2400.0', 'none']);
        expect(loadfileUrls[1], loadfileUrls[0]);

        await pumpUntil(
          tester,
          () => key.currentState?.debugMediaControlsActiveForTesting == true,
          describe: () => 'media controls did not activate after restarting from 0:00',
        );
        expect(find.widgetWithText(FilledButton, t.common.retry), findsNothing);
        expect(find.text('Browse'), findsNothing);

        var shutdownDone = false;
        final shutdown = PlaybackCoordinator.instance.shutdownVideo().whenComplete(() => shutdownDone = true);
        await pumpUntil(tester, () => shutdownDone);
        await shutdown;
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
    );
  });
}

class _StreamClient with PlaybackReportRecorder implements MediaServerClient {
  @override
  ServerId get serverId => ServerId('srv-1');
  @override
  String get serverName => 'Server';
  @override
  MediaBackend get backend => MediaBackend.jellyfin;
  @override
  ServerCapabilities get capabilities => ServerCapabilities.jellyfin;
  @override
  double get watchedThreshold => 0.9;
  @override
  bool get marksWatchedOnPlaybackStopped => true;
  @override
  Map<String, String> get streamHeaders => const {};

  @override
  Future<PlaybackInitializationResult> getPlaybackInitialization(PlaybackInitializationOptions options) async =>
      PlaybackInitializationResult(
        availableVersions: const [],
        videoUrl: 'https://example.invalid/${options.metadata.id}',
      );

  @override
  Future<PlaybackExtras> fetchPlaybackExtras(
    String itemId, {
    String? introPattern,
    String? creditsPattern,
    bool forceChapterFallback = false,
    bool forceRefresh = false,
  }) async => PlaybackExtras(chapters: const [], markers: const []);

  @override
  Future<PlaybackExtras?> fetchPlaybackExtrasFromCacheOnly(
    String itemId, {
    String? introPattern,
    String? creditsPattern,
    bool forceChapterFallback = false,
  }) async => null;

  @override
  Future<void> onPlaybackReport(PlaybackReportCall call) async {}

  @override
  void close() {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
