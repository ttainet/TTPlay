import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ttplay/aggregator/aggregator_cache.dart';
import 'package:ttplay/aggregator/aggregator_models.dart';
import 'package:ttplay/aggregator/aggregator_playback_session.dart';
import 'package:ttplay/aggregator/aggregator_presets.dart';
import 'package:ttplay/aggregator/aggregator_provider.dart';
import 'package:ttplay/aggregator/aggregator_scraper_service.dart';
import 'package:ttplay/aggregator/cms_api_client.dart';
import 'package:ttplay/aggregator/tvbox_config_parser.dart';
import 'package:ttplay/database/app_database.dart';
import 'package:ttplay/library/scrapers/scraped_metadata.dart';
import 'package:ttplay/models/sync_config_entry.dart';
import 'package:ttplay/services/playback_context.dart';
import 'package:ttplay/services/playback_initialization_types.dart';
import 'package:ttplay/services/sync_config_store.dart';

void main() {
  group('AggregatorPresets (PDF fidelity)', () {
    test('contains all 3 PDF VOD categories and all 29 curated sources', () {
      expect(AggregatorPresets.primarySources, hasLength(2));
      expect(AggregatorPresets.multiSubRepoSources, hasLength(20));
      expect(AggregatorPresets.backupRawSources, hasLength(7));
      expect(AggregatorPresets.all, hasLength(29));
      expect(
        AggregatorPresets.primarySources.first.url,
        'https://tvbox.souljian.cn/output/multi.json',
      );
      expect(
        AggregatorPresets.primarySources.last.url,
        'https://tvbox.souljian.cn/output/all.json',
      );
    });
  });

  group('TvboxConfigParser', () {
    test('strips UTF-8 BOM, // comments, /* */ comments, trailing commas without corrupting URLs', () {
      const raw = '''\uFEFF{
        // leading comment
        "sites": [
          {
            "key": "s1",
            "name": "测试站点",
            "type": 1,
            "api": "https://example.com/api.php/provide/vod/?ac=list", /* inline block comment */
          },
        ],
      }''';
      final decoded = TvboxConfigParser.decodeTvboxJson(raw);
      expect(decoded, isNotNull);
      final extracted = TvboxConfigParser.extractStandardSites(decoded!);
      expect(extracted.sites, hasLength(1));
      expect(extracted.sites.single.api, 'https://example.com/api.php/provide/vod/?ac=list');
    });

    test('decodes TVBox ** Base64 obfuscated payload', () {
      final inner = jsonEncode({
        'sites': [
          {'key': 'sn', 'name': '索尼高清', 'type': 1, 'api': 'https://suoni.test/api.php/provide/vod/'},
        ],
      });
      final obfuscated = 'a1b2c3d4e5f6**${base64Encode(utf8.encode(inner))}';
      final decoded = TvboxConfigParser.decodeTvboxJson(obfuscated);
      expect(decoded, isNotNull);
      final extracted = TvboxConfigParser.extractStandardSites(decoded!);
      expect(extracted.sites, hasLength(1));
      expect(extracted.sites.single.name, '索尼高清');
    });

    test('converts Chinese IDN hosts to ASCII Punycode', () {
      final uri1 = TvboxConfigParser.normalizeRequestUri('http://肥猫.net/tv');
      expect(uri1, isNotNull);
      expect(uri1!.host, startsWith('xn--'));
      expect(uri1.host, endsWith('.net'));
      expect(uri1.path, '/tv');

      final uri2 = TvboxConfigParser.normalizeRequestUri('http://www.饭太硬.net/tv');
      expect(uri2, isNotNull);
      expect(uri2!.host, startsWith('www.xn--'));
      expect(uri2.host, endsWith('.net'));
    });

    test('resolves nested multi-repo, deduplicates APIs, and counts incompatible plugins', () async {
      http.Response jsonUtf8(Object data) => http.Response.bytes(
        utf8.encode(jsonEncode(data)),
        200,
        headers: const {'content-type': 'application/json; charset=utf-8'},
      );
      final client = MockClient((req) async {
        final url = req.url.toString();
        if (url == 'https://mock.test/multi.json') {
          return jsonUtf8({
            'urls': [
              {'name': '老刘备', 'url': 'https://mock.test/sub1.json'},
              {'name': '拾光多仓', 'url': 'https://mock.test/nested.json'},
            ],
          });
        }
        if (url == 'https://mock.test/sub1.json') {
          return jsonUtf8({
            'sites': [
              {'key': 'jar1', 'name': '豆瓣', 'type': 3, 'api': 'csp_DouDou'},
              {'key': 'sn', 'name': '索尼', 'type': 1, 'api': 'https://cms1.test/api.php/provide/vod/?ac=list'},
              {'key': 'xml1', 'name': 'XML站', 'type': 0, 'api': 'https://cms2.test/api.php/provide/vod/at/xml/'},
            ],
          });
        }
        if (url == 'https://mock.test/nested.json') {
          return jsonUtf8({
            'urls': [
              {'name': 'SVIP', 'url': 'https://mock.test/nested_leaf.json'},
            ],
          });
        }
        if (url == 'https://mock.test/nested_leaf.json') {
          return jsonUtf8({
            'sites': [
              // Duplicate of cms1 (without ?ac=list) -> must be deduped!
              {'key': 'sn_dup', 'name': '索尼重复', 'type': 1, 'api': 'https://cms1.test/api.php/provide/vod/'},
              {'key': 'js1', 'name': 'JS插件', 'type': 3, 'api': 'https://mock.test/drpy.js'},
              {'key': 'tp', 'name': '淘片', 'type': 1, 'api': 'https://cms3.test/cjapi/mc/vod/json.html'},
            ],
          });
        }
        return http.Response('Not Found', 404);
      });

      const source = AggregatorSource(
        id: 'test-multi',
        name: '测试多仓',
        url: 'https://mock.test/multi.json',
        category: AggregatorSourceCategory.primary,
      );

      final resolved = await TvboxConfigParser.fetchAndResolve(source, client: client);
      expect(resolved.isMultiRepo, isTrue);
      expect(resolved.subRepos, hasLength(2));
      expect(resolved.totalUniqueSites, 3);
      expect(resolved.totalDedupedCount, 1);
      expect(resolved.totalSkippedIncompatible, 2);
      expect(resolved.allUniqueSites.first.displayLabel, '索尼 (JSON) · 老刘备');
    });
  });

  group('CmsApiClient', () {
    const sampleSite = AggregatorCmsSite(
      siteKey: 'https://cms.test/api.php/provide/vod',
      rawKey: 'cms',
      name: '淘片采集',
      api: 'https://cms.test/api.php/provide/vod/?ac=list',
      apiFormat: AggregatorApiFormat.json,
    );

    test('overrides existing ?ac=list cleanly when building videolist / detail / search URIs', () {
      final uri = CmsApiClient.buildCmsUri(sampleSite.api, ac: 'videolist', page: 2, typeId: '15');
      expect(uri.queryParameters['ac'], 'videolist');
      expect(uri.queryParameters['pg'], '2');
      expect(uri.queryParameters['t'], '15');
    });

    test('parses JSON VOD list, strips HTML content, prioritizes m3u8 route, and unwraps iframe query URL', () {
      final payload = jsonEncode({
        'pageindex': 1,
        'pagecount': 10,
        'class': [
          {'type_id': 1, 'type_name': '电视剧/国产剧'},
        ],
        'list': [
          {
            'vod_id': 1001,
            'vod_name': '广州风云',
            'vod_pic': 'https://img.test/poster.jpg',
            'vod_remarks': '全36集',
            'vod_year': 2026,
            'type_name': '电视剧/国产剧',
            'vod_content': '<p>一段&nbsp;传奇故事</p><br/>续集',
            'vod_play_from': r'tpiframe$$$tpm3u8',
            'vod_play_url':
                r'第1集$https://player.test/play.html?uri=https%3A%2F%2Fcdn.test%2Fep1.m3u8$$$第1集$https://cdn.test/ep1.m3u8#第2集$https://cdn.test/ep2.m3u8',
          },
        ],
      });

      final page = CmsApiClient.parseVodPage(payload, site: sampleSite);
      expect(page.categories.single.shortLabel, '国产剧');
      expect(page.items, hasLength(1));
      final item = page.items.single;
      expect(item.cardSubtitle, '2026 · 国产剧 · 淘片采集');
      expect(item.vodContent, '一段 传奇故事\n\n续集');
      // Direct m3u8 route must be sorted ahead of iframe route.
      expect(item.playRoutes.first.routeName, 'tpm3u8');
      expect(item.playRoutes.first.episodes, hasLength(2));
      expect(item.playRoutes.first.episodes.first.isDirectStream, isTrue);
      // Iframe route also unwraps nested ?uri=...m3u8
      expect(item.playRoutes.last.episodes.first.directUrl, 'https://cdn.test/ep1.m3u8');
    });

    test('parses XML MacCMS response cleanly', () {
      const xmlBody = '''<?xml version="1.0" encoding="utf-8"?>
<rss version="5.1">
  <class><ty id="6">动作片</ty></class>
  <list page="1" pagecount="3" recordcount="50">
    <video>
      <id>42</id>
      <name><![CDATA[埃尔西诺]]></name>
      <type>剧情片</type>
      <pic>https://img.test/elsinore.jpg</pic>
      <note>TC中字</note>
      <year>2026</year>
      <dl><dd flag="snm3u8"><![CDATA[正片\$https://cdn.test/elsinore.m3u8]]></dd></dl>
    </video>
  </list>
</rss>''';
      final page = CmsApiClient.parseVodPage(
        xmlBody,
        site: const AggregatorCmsSite(
          siteKey: 'https://xml.test/vod',
          rawKey: 'xml',
          name: '索尼XML',
          api: 'https://xml.test/vod',
          apiFormat: AggregatorApiFormat.xml,
        ),
      );
      expect(page.categories.single.typeName, '动作片');
      expect(page.items.single.vodName, '埃尔西诺');
      expect(page.items.single.playRoutes.single.episodes.single.effectiveUrl, 'https://cdn.test/elsinore.m3u8');
    });

    test('rejects HTTP 200 HTML parked / WAF pages during probe', () async {
      final client = CmsApiClient(
        httpClientFactory: () => MockClient((_) async => http.Response('<!DOCTYPE html><html><body>Parked</body></html>', 200)),
      );
      final health = await client.probeSite(sampleSite);
      expect(health.alive, isFalse);
      expect(health.error, contains('HTML'));
    });

    test('extracts relative signed .m3u8 stream URL from /share/ HTML player pages with Referer header', () async {
      const shareUrl = 'https://setup.ffzy-ting.com/share/1d833a78ef4b542f594ef2cd734e1d14';
      const html = '''<!DOCTYPE html><html><head><script>
        const vid = "1d833a78ef4b542f594ef2cd734e1d14";
        const url = "/20261229/49532_1d833a78/index.m3u8?sign=b6be6a19ddbbb239d255126b7b2f48d3";
      </script></head><body></body></html>''';

      expect(
        CmsApiClient.extractStreamUrlFromHtml(html, Uri.parse(shareUrl)),
        'https://setup.ffzy-ting.com/20261229/49532_1d833a78/index.m3u8?sign=b6be6a19ddbbb239d255126b7b2f48d3',
      );

      final client = CmsApiClient(
        httpClientFactory: () => MockClient((req) async {
          if (req.url.toString() == shareUrl) {
            return http.Response(html, 200, headers: const {'content-type': 'text/html; charset=utf-8'});
          }
          return http.Response('not found', 404);
        }),
      );
      final resolved = await client.resolvePlayableUrl(
        const AggregatorEpisode(name: 'HD中字', rawUrl: shareUrl),
      );
      expect(
        resolved.url,
        'https://setup.ffzy-ting.com/20261229/49532_1d833a78/index.m3u8?sign=b6be6a19ddbbb239d255126b7b2f48d3',
      );
      expect(resolved.headers['Referer'], 'https://setup.ffzy-ting.com/');
    });
  });

  group('AggregatorPlaybackSession', () {
    test('resolves primary routes and cross-site MediaVersions and writes progress only to aggregator history', () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      final syncStore = SyncConfigStore(db);
      addTearDown(() async {
        syncStore.dispose();
        await db.close();
      });

      http.Response jsonUtf8(Object data) => http.Response.bytes(
        utf8.encode(jsonEncode(data)),
        200,
        headers: const {'content-type': 'application/json; charset=utf-8'},
      );

      final provider = AggregatorProvider(
        syncConfigStore: syncStore,
        database: db,
        cache: const AggregatorCache.noop(),
        scraperService: AggregatorScraperService(disableDiskCache: true),
        httpClientFactory: () => MockClient((req) async {
          if (req.url.toString().startsWith('https://alt.cms/api.php/provide/vod/')) {
            return jsonUtf8({
              'page': 1,
              'pagecount': 1,
              'list': [
                {
                  'vod_id': '202',
                  'vod_name': '暴雪2026',
                  'vod_remarks': 'HD中字',
                  'vod_play_from': 'altm3u8',
                  'vod_play_url': r'正片$https://alt.cdn/blizzard.m3u8',
                },
              ],
            });
          }
          return http.Response('not found', 404);
        }),
      );
      addTearDown(provider.dispose);
      await provider.initialize();

      const primaryItem = AggregatorVodItem(
        vodId: '101',
        siteKey: 'https://ff.cms/api.php/provide/vod',
        siteName: '非凡直连',
        siteApi: 'https://ff.cms/api.php/provide/vod/',
        apiFormat: AggregatorApiFormat.json,
        vodName: '暴雪2026',
        vodYear: '2026',
        playRoutes: [
          AggregatorPlayRoute(
            routeName: 'ffm3u8',
            isDirectPlayable: true,
            episodes: [
              AggregatorEpisode(
                name: 'HD中字',
                rawUrl: 'https://ff.cdn/blizzard.m3u8',
                directUrl: 'https://ff.cdn/blizzard.m3u8',
              ),
            ],
          ),
        ],
      );
      const altItem = AggregatorVodItem(
        vodId: '202',
        siteKey: 'https://alt.cms/api.php/provide/vod',
        siteName: '备用高清站',
        siteApi: 'https://alt.cms/api.php/provide/vod/',
        apiFormat: AggregatorApiFormat.json,
        vodName: '暴雪2026',
        vodRemarks: 'HD中字',
      );

      final session = AggregatorPlaybackSession(
        provider: provider,
        item: primaryItem,
        alternativeSites: const [altItem],
      );
      expect(session.versions, hasLength(2));
      expect(session.versions.first.id, 'route:0');
      expect(session.versions.last.id, startsWith('alt:'));

      final mediaItems = session.buildEpisodeMediaItems(routeIndex: 0, initialEpisodeIndex: 0);
      expect(mediaItems, hasLength(1));

      // Primary route resolution
      final primaryCtx = await session.resolvePlayback(
        PlaybackInitializationOptions(
          metadata: mediaItems.first,
          selectedMediaIndex: 0,
          selectedMediaSourceId: session.versions.first.id,
        ),
      );
      expect(primaryCtx.result.videoUrl, 'https://ff.cdn/blizzard.m3u8');
      expect(primaryCtx.reportingClient, isNull);
      expect(primaryCtx.reportingMode, PlaybackReportingMode.disabled);

      // Cross-site switch via MediaVersion
      final altCtx = await session.resolvePlayback(
        PlaybackInitializationOptions(
          metadata: mediaItems.first,
          selectedMediaIndex: 1,
          selectedMediaSourceId: session.versions.last.id,
        ),
      );
      expect(altCtx.result.videoUrl, 'https://alt.cdn/blizzard.m3u8');
      expect(altCtx.result.selectedMediaIndex, 1);

      // Independent watch progress must stay isolated from Media Library
      session.onProgress(
        metadata: mediaItems.first,
        mediaIndex: 0,
        position: const Duration(minutes: 12),
        duration: const Duration(minutes: 90),
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final syncedHistory = await syncStore.listRawByNamespace(
        SyncConfigScope.account,
        SyncConfigNamespaces.aggregatorHistory,
      );
      expect(syncedHistory, hasLength(1));
      expect(await db.select(db.libraryItems).get(), isEmpty);
    });
  });

  group('AggregatorScraperService.cleanVodTitle', () {
    test('extracts clean title, year, season, and media kind from noisy CMS titles', () {
      final q1 = AggregatorScraperService.cleanVodTitle('双城记 2026', typeName: '电视剧/欧美剧', remarks: '连载到1集');
      expect(q1.title, '双城记');
      expect(q1.year, 2026);
      expect(q1.kind, 'show');

      final q2 = AggregatorScraperService.cleanVodTitle('野兽游戏第三季 [HD中字]', rawYear: '2026', typeName: '欧美综艺');
      expect(q2.title, '野兽游戏');
      expect(q2.season, 3);
      expect(q2.year, 2026);
      expect(q2.kind, 'show');

      final q3 = AggregatorScraperService.cleanVodTitle('棕色4：坤蒂拉娜 TC中字', rawYear: '2026', typeName: '恐怖片');
      expect(q3.title, '棕色4：坤蒂拉娜');
      expect(q3.kind, 'movie');
    });

    test('handles glued release years and classifies 剧情片 / 喜剧片 as movie without mis-stripping real numeric titles', () {
      final blizzard2026 = AggregatorScraperService.cleanVodTitle(
        '暴雪2026',
        rawYear: '2026',
        typeName: '剧情片',
        remarks: 'HD中字',
      );
      expect(blizzard2026.title, '暴雪');
      expect(blizzard2026.year, 2026);
      expect(blizzard2026.kind, 'movie');
      expect(blizzard2026.strictKind, isTrue);

      final comedy = AggregatorScraperService.cleanVodTitle('开心麻花', rawYear: '2025', typeName: '喜剧片');
      expect(comedy.kind, 'movie');
      expect(comedy.strictKind, isTrue);

      final shortDrama = AggregatorScraperService.cleanVodTitle(
        '暴雪种粮窑',
        rawYear: '2026',
        typeName: '古装仙侠短剧',
        remarks: '全31集',
      );
      expect(shortDrama.kind, 'show');
      expect(shortDrama.strictKind, isTrue);

      final numericMovie = AggregatorScraperService.cleanVodTitle('1917', rawYear: '2019', typeName: '战争片');
      expect(numericMovie.title, '1917');
      expect(numericMovie.year, 2019);

      final bladeRunner = AggregatorScraperService.cleanVodTitle('银翼杀手2049', rawYear: '2017', typeName: '科幻片');
      expect(bladeRunner.title, '银翼杀手2049');
      expect(bladeRunner.year, 2017);

      final variety = AggregatorScraperService.cleanVodTitle('乘风2026', rawYear: '2026', typeName: '大陆综艺');
      expect(variety.title, '乘风2026');
      expect(variety.kind, 'show');
    });

    test('validates automatic scrape matches against title similarity and year compatibility', () {
      final qBlizzard2026 = AggregatorScraperService.cleanVodTitle(
        '暴雪2026',
        rawYear: '2026',
        typeName: '剧情片',
      );
      const wrongVariety = ScrapedTitle(
        source: 'tmdb',
        title: '乘风破浪的姐姐 第七季',
        aliases: ['乘风2026'],
        year: 2026,
      );
      const oldBlizzard2024 = ScrapedTitle(
        source: 'tmdb',
        title: '暴雪',
        originalTitle: '폭설',
        year: 2024,
      );
      const rightBlizzard2026 = ScrapedTitle(
        source: 'tmdb',
        title: '暴雪',
        originalTitle: '폭설',
        year: 2026,
      );

      expect(AggregatorScraperService.isPlausibleAutoMatch(qBlizzard2026, wrongVariety), isFalse);
      expect(AggregatorScraperService.isPlausibleAutoMatch(qBlizzard2026, oldBlizzard2024), isFalse);
      expect(AggregatorScraperService.isPlausibleAutoMatch(qBlizzard2026, rightBlizzard2026), isTrue);

      final qBlizzard2023 = AggregatorScraperService.cleanVodTitle(
        '暴雪',
        rawYear: '2023',
        typeName: '爱情片',
      );
      expect(AggregatorScraperService.isPlausibleAutoMatch(qBlizzard2023, oldBlizzard2024), isTrue);

      final qShortDrama = AggregatorScraperService.cleanVodTitle(
        '暴雪种粮窑',
        rawYear: '2026',
        typeName: '古装仙侠短剧',
      );
      expect(AggregatorScraperService.isPlausibleAutoMatch(qShortDrama, rightBlizzard2026), isFalse);
    });

    test('normalizes private metadata artwork proxy URLs to public proxy without token', () {
      expect(
        AggregatorScraperService.normalizePublicArtworkUrl(
          'https://play.ttai.net/api/v1/metadata/artwork?src=%2F4qOON.jpg&size=w780&token=abc',
        ),
        'https://play.ttai.net/api/v1/public/metadata/artwork?src=%2F4qOON.jpg&size=w780',
      );
      expect(
        AggregatorScraperService.normalizePublicArtworkUrl('https://cdn.example.com/poster.jpg'),
        'https://cdn.example.com/poster.jpg',
      );
    });
  });
}
