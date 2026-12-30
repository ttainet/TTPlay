import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:ttplay/aggregator/aggregator_cache.dart';
import 'package:ttplay/aggregator/aggregator_models.dart';
import 'package:ttplay/aggregator/aggregator_provider.dart';
import 'package:ttplay/aggregator/aggregator_scraper_service.dart';
import 'package:ttplay/database/app_database.dart';
import 'package:ttplay/models/sync_config_entry.dart';
import 'package:ttplay/screens/aggregator/aggregator_screen.dart';
import 'package:ttplay/services/sync_config_store.dart';
import 'package:ttplay/theme/mono_theme.dart';

void main() {
  late AppDatabase db;
  late SyncConfigStore syncStore;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    syncStore = SyncConfigStore(db);
  });

  tearDown(() async {
    syncStore.dispose();
    await db.close();
  });

  http.Client createMockClient() {
    http.Response jsonUtf8(Object data) => http.Response.bytes(
      utf8.encode(jsonEncode(data)),
      200,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );
    return MockClient((req) async {
      final url = req.url.toString();
      if (url == 'https://tvbox.souljian.cn/output/multi.json') {
        return jsonUtf8({
          'urls': [
            {'name': '老刘备', 'url': 'https://mock.repo/laoliubei.json'},
          ],
        });
      }
      if (url == 'https://mock.repo/laoliubei.json') {
        return jsonUtf8({
          'sites': [
            {'key': 'jar_skip', 'name': '不兼容插件', 'type': 3, 'api': 'csp_Douban'},
            {'key': 'sn', 'name': '索尼高清', 'type': 1, 'api': 'https://mock.cms/api.php/provide/vod/'},
          ],
        });
      }
      if (url.startsWith('https://mock.cms/api.php/provide/vod/')) {
        return jsonUtf8({
          'page': 1,
          'pagecount': 1,
          'class': [
            {'type_id': 1, 'type_name': '动作片'},
            {'type_id': 2, 'type_name': '国产剧'},
          ],
          'list': [
            {
              'vod_id': 99,
              'vod_name': '广州风云',
              'vod_pic': '',
              'vod_remarks': '全36集',
              'vod_year': 2026,
              'type_name': '国产剧',
              'vod_play_from': 'snm3u8',
              'vod_play_url': r'第1集$https://cdn.mock/ep1.m3u8',
            },
          ],
        });
      }
      return http.Response('not found', 404);
    });
  }

  test('syncs custom sources and favorites via SyncConfigStore without writing to library_items', () async {
    final provider = AggregatorProvider(
      syncConfigStore: syncStore,
      database: db,
      httpClientFactory: createMockClient,
      cache: const AggregatorCache.noop(),
      scraperService: AggregatorScraperService(disableDiskCache: true),
    );
    addTearDown(provider.dispose);

    await provider.initialize();
    expect(provider.hasSources, isTrue);
    expect(provider.enabledSources, hasLength(29));

    const custom = AggregatorSource(
      id: 'agg-custom-1',
      name: '我的自建源',
      url: 'https://custom.test/box.json',
      category: AggregatorSourceCategory.custom,
    );
    await provider.upsertCustomSource(custom);

    const sampleVod = AggregatorVodItem(
      vodId: '99',
      siteKey: 'https://mock.cms/api.php/provide/vod',
      siteName: '索尼高清',
      siteApi: 'https://mock.cms/api.php/provide/vod/',
      apiFormat: AggregatorApiFormat.json,
      vodName: '广州风云',
      vodRemarks: '全36集',
      vodYear: '2026',
      typeName: '国产剧',
    );
    await provider.toggleFavorite(sampleVod);

    final syncedSources = await syncStore.listRawByNamespace(
      SyncConfigScope.account,
      SyncConfigNamespaces.aggregatorSources,
    );
    expect(syncedSources.keys, contains('agg-custom-1'));

    final syncedFavs = await syncStore.listRawByNamespace(
      SyncConfigScope.account,
      SyncConfigNamespaces.aggregatorFavorites,
    );
    expect(syncedFavs, hasLength(1));

    // Must remain strictly independent of the Media Library table.
    final libRows = await db.select(db.libraryItems).get();
    expect(libRows, isEmpty);
  });

  testWidgets('AggregatorScreen renders 3-level pickers, stats pill, categories, and poster card', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final provider = AggregatorProvider(
      syncConfigStore: syncStore,
      database: db,
      httpClientFactory: createMockClient,
      cache: const AggregatorCache.noop(),
      scraperService: AggregatorScraperService(
        disableDiskCache: true,
        customIdentify: (_) async => null,
      ),
    );
    addTearDown(provider.dispose);
    await provider.initialize();

    await tester.pumpWidget(
      ChangeNotifierProvider<AggregatorProvider>.value(
        value: provider,
        child: MaterialApp(
          theme: monoTheme(MonoPalette.dark),
          home: const AggregatorScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('点播 (多仓订阅20源)'), findsOneWidget);
    expect(find.textContaining('全部子仓聚合 (1 接口)'), findsOneWidget);
    expect(find.text('1 接口 · 去重 0'), findsOneWidget);
    expect(find.text('测活优选'), findsOneWidget);
    expect(find.text('聚合搜(前10站)'), findsOneWidget);
    expect(find.text('动作片'), findsOneWidget);
    expect(find.text('国产剧'), findsOneWidget);
    expect(find.text('广州风云'), findsAtLeastNWidgets(1));
    expect(find.text('全36集'), findsOneWidget);
  });
}
