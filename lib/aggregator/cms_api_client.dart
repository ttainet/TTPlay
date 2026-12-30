import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:xml/xml.dart';

import 'aggregator_models.dart';
import 'tvbox_config_parser.dart';

/// Standard HTTP client for MacCMS / AppleCMS v10 JSON (`type=1`) and XML (`type=0`) VOD APIs.
class CmsApiClient {
  CmsApiClient({http.Client Function()? httpClientFactory})
    : _httpClientFactory = httpClientFactory ?? http.Client.new;

  final http.Client Function() _httpClientFactory;

  static const Duration _defaultTimeout = Duration(seconds: 10);
  static const Duration _probeTimeout = Duration(seconds: 5);

  /// Builds a CMS query URI while safely overriding `ac` / `pg` / `t` / `wd` / `ids`
  /// even when `site.api` already contains `?ac=list`.
  static Uri buildCmsUri(
    String rawApi, {
    required String ac,
    int? page,
    String? typeId,
    String? keyword,
    String? ids,
  }) {
    final base = TvboxConfigParser.normalizeRequestUri(rawApi);
    if (base == null) {
      throw FormatException('无效的采集接口地址：$rawApi');
    }
    final params = Map<String, String>.from(base.queryParameters);
    params['ac'] = ac;
    if (page != null && page > 0) {
      params['pg'] = '$page';
    } else {
      params.remove('pg');
    }
    if (typeId != null && typeId.trim().isNotEmpty) {
      params['t'] = typeId.trim();
    } else {
      params.remove('t');
    }
    if (keyword != null && keyword.trim().isNotEmpty) {
      params['wd'] = keyword.trim();
    } else {
      params.remove('wd');
    }
    if (ids != null && ids.trim().isNotEmpty) {
      params['ids'] = ids.trim();
    } else {
      params.remove('ids');
    }
    return base.replace(queryParameters: params);
  }

  /// Fetches VOD items (and categories on page 1, automatically querying `ac=list` when `videolist` omits `class`).
  Future<AggregatorVodPage> fetchCategoryPage(
    AggregatorCmsSite site, {
    String? typeId,
    int page = 1,
    bool includeCategories = false,
  }) async {
    final client = _httpClientFactory();
    try {
      final headers = _headersFor(site);
      final videoUri = buildCmsUri(site.api, ac: 'videolist', page: page, typeId: typeId);
      final resp = await client.get(videoUri, headers: headers).timeout(_defaultTimeout);
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        throw FormatException('站点响应异常（HTTP ${resp.statusCode}）');
      }
      final body = utf8.decode(resp.bodyBytes, allowMalformed: true);
      var parsed = parseVodPage(body, site: site);

      // Many MacCMS v10 sites return `class` only on `ac=list`, not on `ac=videolist`.
      if (includeCategories && parsed.categories.isEmpty) {
        try {
          final listUri = buildCmsUri(site.api, ac: 'list');
          final listResp = await client.get(listUri, headers: headers).timeout(const Duration(seconds: 7));
          if (listResp.statusCode >= 200 && listResp.statusCode < 300) {
            final listBody = utf8.decode(listResp.bodyBytes, allowMalformed: true);
            final listParsed = parseVodPage(listBody, site: site);
            if (listParsed.categories.isNotEmpty) {
              parsed = AggregatorVodPage(
                items: parsed.items,
                page: parsed.page,
                pageCount: parsed.pageCount,
                total: parsed.total,
                categories: _filterCategories(listParsed.categories, site.allowedCategories),
              );
            }
          }
        } catch (_) {
          // Category supplement is best-effort; fall back to deriving from items below.
        }
      } else if (parsed.categories.isNotEmpty) {
        parsed = AggregatorVodPage(
          items: parsed.items,
          page: parsed.page,
          pageCount: parsed.pageCount,
          total: parsed.total,
          categories: _filterCategories(parsed.categories, site.allowedCategories),
        );
      }

      // Fallback: derive category pills from returned VOD items when `class` is unavailable.
      if (parsed.categories.isEmpty && parsed.items.isNotEmpty) {
        final derived = <AggregatorCategory>[];
        final seenTypeIds = <String>{};
        for (final item in parsed.items) {
          final tid = item.typeId?.trim() ?? '';
          final tname = item.typeName?.trim() ?? '';
          if (tid.isNotEmpty && tname.isNotEmpty && seenTypeIds.add(tid)) {
            derived.add(AggregatorCategory(typeId: tid, typeName: tname));
          }
        }
        if (derived.isNotEmpty) {
          parsed = AggregatorVodPage(
            items: parsed.items,
            page: parsed.page,
            pageCount: parsed.pageCount,
            total: parsed.total,
            categories: _filterCategories(derived, site.allowedCategories),
          );
        }
      }

      return parsed;
    } on TimeoutException {
      throw const FormatException('接口请求超时，请尝试点击「测活优选」切换可用站点');
    } finally {
      client.close();
    }
  }

  /// Fetches full VOD details + playable episode lines via `ac=detail&ids=...`.
  Future<AggregatorVodItem?> fetchDetail(AggregatorCmsSite site, String vodId) async {
    final client = _httpClientFactory();
    try {
      final headers = _headersFor(site);
      final uri = buildCmsUri(site.api, ac: 'detail', ids: vodId);
      final resp = await client.get(uri, headers: headers).timeout(_defaultTimeout);
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        throw FormatException('详情加载失败（HTTP ${resp.statusCode}）');
      }
      final body = utf8.decode(resp.bodyBytes, allowMalformed: true);
      final page = parseVodPage(body, site: site);
      return page.items.isEmpty ? null : page.items.first;
    } finally {
      client.close();
    }
  }

  /// Searches a single CMS site; falls back from `ac=videolist&wd=` to `ac=list&wd=` + `ac=detail&ids=`.
  Future<AggregatorVodPage> searchSite(
    AggregatorCmsSite site,
    String keyword, {
    int page = 1,
    Duration timeout = const Duration(seconds: 7),
  }) async {
    final trimmed = keyword.trim();
    if (trimmed.isEmpty) {
      return const AggregatorVodPage(items: [], page: 1, pageCount: 1);
    }

    final client = _httpClientFactory();
    try {
      final headers = _headersFor(site);
      final videoUri = buildCmsUri(site.api, ac: 'videolist', keyword: trimmed, page: page);
      final resp = await client.get(videoUri, headers: headers).timeout(timeout);
      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        final body = utf8.decode(resp.bodyBytes, allowMalformed: true);
        final parsed = parseVodPage(body, site: site);
        if (parsed.items.isNotEmpty) return parsed;
      }

      // Some CMS sites disable `wd` on `videolist` and only return IDs on `ac=list&wd=`.
      final listUri = buildCmsUri(site.api, ac: 'list', keyword: trimmed, page: page);
      final listResp = await client.get(listUri, headers: headers).timeout(timeout);
      if (listResp.statusCode < 200 || listResp.statusCode >= 300) {
        return const AggregatorVodPage(items: [], page: 1, pageCount: 1);
      }
      final listBody = utf8.decode(listResp.bodyBytes, allowMalformed: true);
      final listParsed = parseVodPage(listBody, site: site);
      if (listParsed.items.isEmpty) return listParsed;

      final missingPics = listParsed.items.every((it) => (it.vodPic ?? '').isEmpty);
      if (!missingPics) return listParsed;

      final ids = listParsed.items.take(20).map((it) => it.vodId).join(',');
      try {
        final detailUri = buildCmsUri(site.api, ac: 'detail', ids: ids);
        final detailResp = await client.get(detailUri, headers: headers).timeout(timeout);
        if (detailResp.statusCode >= 200 && detailResp.statusCode < 300) {
          final detailBody = utf8.decode(detailResp.bodyBytes, allowMalformed: true);
          final detailed = parseVodPage(detailBody, site: site);
          if (detailed.items.isNotEmpty) {
            return AggregatorVodPage(
              items: detailed.items,
              page: listParsed.page,
              pageCount: listParsed.pageCount,
              total: listParsed.total,
            );
          }
        }
      } catch (_) {}

      return listParsed;
    } finally {
      client.close();
    }
  }

  /// Probes whether a CMS site responds with valid VOD JSON/XML (rejecting parked HTML pages).
  Future<AggregatorSiteHealth> probeSite(AggregatorCmsSite site) async {
    final sw = Stopwatch()..start();
    final client = _httpClientFactory();
    try {
      final headers = _headersFor(site);
      final uri = buildCmsUri(site.api, ac: 'videolist', page: 1);
      final resp = await client.get(uri, headers: headers).timeout(_probeTimeout);
      sw.stop();
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        return AggregatorSiteHealth(alive: false, checkedAt: DateTime.now(), error: 'HTTP ${resp.statusCode}');
      }
      final body = utf8.decode(resp.bodyBytes, allowMalformed: true);
      final parsed = parseVodPage(body, site: site);
      if (parsed.items.isEmpty && parsed.categories.isEmpty) {
        return AggregatorSiteHealth(alive: false, checkedAt: DateTime.now(), error: '空响应');
      }
      return AggregatorSiteHealth(alive: true, latencyMs: sw.elapsedMilliseconds, checkedAt: DateTime.now());
    } on TimeoutException {
      return AggregatorSiteHealth(alive: false, checkedAt: DateTime.now(), error: '请求超时');
    } catch (e) {
      return AggregatorSiteHealth(
        alive: false,
        checkedAt: DateTime.now(),
        error: e is FormatException ? e.message : '连接失败',
      );
    } finally {
      client.close();
    }
  }

  /// Resolves an episode URL to a direct playable stream URL, invoking optional `json:` parse endpoint when needed.
  Future<({String url, Map<String, String> headers})> resolvePlayableUrl(
    AggregatorEpisode episode, {
    String? sitePlayUrl,
    List<AggregatorParseEndpoint> repoParses = const [],
    String? routeName,
  }) async {
    if (episode.isDirectStream) {
      return (url: episode.effectiveUrl, headers: const <String, String>{});
    }

    // Check site-level `json:http://...` parse prefix first.
    final candidates = <String>[];
    if (sitePlayUrl != null && sitePlayUrl.trim().isNotEmpty) {
      final raw = sitePlayUrl.trim();
      if (raw.toLowerCase().startsWith('json:')) {
        candidates.add(raw.substring(5).trim());
      } else if (raw.startsWith('http://') || raw.startsWith('https://')) {
        candidates.add(raw);
      }
    }
    final normalizedRoute = routeName?.trim().toLowerCase() ?? '';
    for (final parse in repoParses) {
      if (parse.flags.isEmpty ||
          parse.flags.any((f) => normalizedRoute.contains(f.toLowerCase()) || f.toLowerCase().contains(normalizedRoute))) {
        candidates.add(parse.url);
      }
    }

    if (candidates.isNotEmpty) {
      final client = _httpClientFactory();
      try {
        for (final endpoint in candidates.take(4)) {
          final target = '$endpoint${Uri.encodeComponent(episode.rawUrl)}';
          final uri = TvboxConfigParser.normalizeRequestUri(target);
          if (uri == null) continue;
          try {
            final resp = await client
                .get(uri, headers: const {'User-Agent': TvboxConfigParser.defaultUserAgent})
                .timeout(const Duration(seconds: 6));
            if (resp.statusCode < 200 || resp.statusCode >= 300) continue;
            final decoded = TvboxConfigParser.decodeTvboxJson(utf8.decode(resp.bodyBytes, allowMalformed: true));
            final resolved = (decoded?['url'] as String?)?.trim();
            if (resolved != null && (resolved.startsWith('http://') || resolved.startsWith('https://'))) {
              final extraHeaders = <String, String>{};
              final rawHdr = decoded?['header'];
              if (rawHdr is Map) {
                for (final e in rawHdr.entries) {
                  extraHeaders['${e.key}'] = '${e.value}';
                }
              }
              return (url: resolved, headers: extraHeaders);
            }
          } catch (_) {
            // Try next parse candidate.
          }
        }
      } finally {
        client.close();
      }
    }

    // Fallback: inspect the non-direct URL directly (handles extensionless `#EXTM3U`
    // playlists and `/share/<id>` HTML player pages embedding `.m3u8` / `.mp4`).
    final pageUri = TvboxConfigParser.normalizeRequestUri(episode.rawUrl);
    if (pageUri != null) {
      final client = _httpClientFactory();
      try {
        final resp = await client
            .get(
              pageUri,
              headers: const {
                'User-Agent':
                    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/126.0.0.0 Safari/537.36',
                'Accept': 'text/html,application/xhtml+xml,application/vnd.apple.mpegurl,*/*',
              },
            )
            .timeout(const Duration(seconds: 6));
        if (resp.statusCode >= 200 && resp.statusCode < 300) {
          final body = utf8.decode(resp.bodyBytes, allowMalformed: true);
          final trimmed = body.trimLeft();
          if (trimmed.startsWith('#EXTM3U')) {
            return (url: pageUri.toString(), headers: const <String, String>{});
          }
          final extracted = extractStreamUrlFromHtml(body, pageUri);
          if (extracted != null) {
            return (url: extracted, headers: {'Referer': '${pageUri.scheme}://${pageUri.authority}/'});
          }
        }
      } catch (_) {
        // Fall through to raw URL if direct page inspection fails.
      } finally {
        client.close();
      }
    }

    return (url: episode.effectiveUrl, headers: const <String, String>{});
  }

  /// Extracts a direct `.m3u8` / `.mp4` stream URL embedded inside an HTML share/player page
  /// (e.g. `const url = "/20261229/49532/index.m3u8?sign=..."`), resolving relative paths against [pageUri].
  static String? extractStreamUrlFromHtml(String htmlBody, Uri pageUri) {
    if (htmlBody.trim().isEmpty) return null;
    final normalized = htmlBody.replaceAll(r'\/', '/');
    final match = RegExp(
      r'''["']((?:https?:)?//[^"'\s<>]+?\.(?:m3u8|mp4)(?:\?[^"'\s<>]*)?|/[^"'\s<>]+?\.(?:m3u8|mp4)(?:\?[^"'\s<>]*)?)["']''',
      caseSensitive: false,
    ).firstMatch(normalized);
    if (match == null) return null;
    final raw = match.group(1)?.trim();
    if (raw == null || raw.isEmpty) return null;
    try {
      final resolved = pageUri.resolve(raw);
      if (resolved.scheme == 'http' || resolved.scheme == 'https') {
        return resolved.toString();
      }
    } catch (_) {}
    return null;
  }

  /// Parses a MacCMS JSON or XML response body into an [AggregatorVodPage].
  static AggregatorVodPage parseVodPage(String rawBody, {required AggregatorCmsSite site}) {
    var text = rawBody;
    if (text.startsWith('\uFEFF')) text = text.substring(1);
    text = text.trim();
    if (text.isEmpty) {
      throw const FormatException('采集站返回空内容');
    }

    final lowerHead = text.substring(0, text.length < 256 ? text.length : 256).toLowerCase();
    if (lowerHead.contains('<!doctype html') || lowerHead.contains('<html')) {
      throw const FormatException('站点返回了 HTML 网页（接口已失效或触发拦截）');
    }

    if (text.startsWith('{') || site.apiFormat == AggregatorApiFormat.json && !text.startsWith('<')) {
      return _parseJsonVodPage(text, site: site);
    }
    if (text.startsWith('<')) {
      return _parseXmlVodPage(text, site: site);
    }

    throw const FormatException('采集站返回格式不受支持');
  }

  static AggregatorVodPage _parseJsonVodPage(String text, {required AggregatorCmsSite site}) {
    final Object? decoded;
    try {
      decoded = jsonDecode(text);
    } catch (_) {
      throw const FormatException('采集站 JSON 格式解析失败');
    }
    if (decoded is! Map) {
      throw const FormatException('采集站 JSON 结构异常');
    }
    final map = Map<String, dynamic>.from(decoded);
    final rawList = map['list'];
    final rawClass = map['class'];
    if (rawList is! List && rawClass is! List) {
      throw const FormatException('采集站未返回有效的影片或分类数据');
    }

    final categories = <AggregatorCategory>[];
    if (rawClass is List) {
      for (final item in rawClass) {
        if (item is! Map) continue;
        final id = (item['type_id'] ?? '').toString().trim();
        final name = (item['type_name'] ?? '').toString().trim();
        if (id.isNotEmpty && name.isNotEmpty) {
          categories.add(AggregatorCategory(typeId: id, typeName: name));
        }
      }
    }

    final items = <AggregatorVodItem>[];
    if (rawList is List) {
      for (final item in rawList) {
        if (item is! Map) continue;
        final row = Map<String, dynamic>.from(item);
        final vodId = (row['vod_id'] ?? row['id'] ?? '').toString().trim();
        final vodName = _decodeHtmlEntities((row['vod_name'] ?? row['name'] ?? '').toString().trim());
        if (vodId.isEmpty || vodName.isEmpty) continue;

        final playFrom = (row['vod_play_from'] ?? '').toString();
        final playUrl = (row['vod_play_url'] ?? '').toString();
        final routes = parsePlayRoutes(playFrom, playUrl);

        final rawPic = (row['vod_pic'] ?? row['pic'] ?? '').toString().trim();
        final rawScore = (row['vod_douban_score'] ?? row['vod_score'] ?? row['imdb'] ?? '').toString().trim();

        items.add(
          AggregatorVodItem(
            vodId: vodId,
            siteKey: site.siteKey,
            siteName: site.name,
            siteApi: site.api,
            apiFormat: site.apiFormat,
            vodName: vodName,
            vodSub: _optClean(row['vod_sub']),
            vodPic: _normalizePosterUrl(rawPic, site.api),
            vodRemarks: _optClean(row['vod_remarks'] ?? row['note']),
            vodYear: _normalizeYear(row['vod_year']),
            typeId: _optStr(row['type_id']),
            typeName: _optClean(row['type_name'] ?? row['list_name']),
            vodArea: _optClean(row['vod_area']),
            vodLang: _optClean(row['vod_lang']),
            vodActor: _optClean(row['vod_actor']),
            vodDirector: _optClean(row['vod_director']),
            vodContent: cleanHtmlContent((row['vod_content'] ?? row['vod_blurb'] ?? '').toString()),
            vodScore: (rawScore.isEmpty || rawScore == '0' || rawScore == '0.0') ? null : rawScore,
            vodTime: _optStr(row['vod_time']),
            playUrlPrefix: site.playUrl,
            playRoutes: routes,
          ),
        );
      }
    }

    final page = _parseInt(map['page'] ?? map['pageindex'], fallback: 1);
    final pageCount = _parseInt(map['pagecount'], fallback: page);
    final total = _parseNullableInt(map['total'] ?? map['recordcount']);

    return AggregatorVodPage(
      items: List.unmodifiable(items),
      page: page,
      pageCount: pageCount < 1 ? 1 : pageCount,
      total: total,
      categories: List.unmodifiable(categories),
    );
  }

  static AggregatorVodPage _parseXmlVodPage(String text, {required AggregatorCmsSite site}) {
    final XmlDocument doc;
    try {
      doc = XmlDocument.parse(text);
    } catch (_) {
      throw const FormatException('采集站 XML 格式解析失败');
    }

    final categories = <AggregatorCategory>[];
    for (final ty in doc.findAllElements('ty')) {
      final id = (ty.getAttribute('id') ?? '').trim();
      final name = ty.innerText.trim();
      if (id.isNotEmpty && name.isNotEmpty) {
        categories.add(AggregatorCategory(typeId: id, typeName: name));
      }
    }

    final listEl = doc.findAllElements('list').firstOrNull;
    final page = _parseInt(listEl?.getAttribute('page'), fallback: 1);
    final pageCount = _parseInt(listEl?.getAttribute('pagecount'), fallback: page);
    final total = _parseNullableInt(listEl?.getAttribute('recordcount'));

    String? childText(XmlElement parent, String tag) {
      final found = parent.findElements(tag).firstOrNull;
      if (found == null) return null;
      final t = found.innerText.trim();
      return t.isEmpty ? null : t;
    }

    final items = <AggregatorVodItem>[];
    for (final video in doc.findAllElements('video')) {
      final vodId = childText(video, 'id') ?? '';
      final vodName = _decodeHtmlEntities(childText(video, 'name') ?? '');
      if (vodId.isEmpty || vodName.isEmpty) continue;

      final dlEl = video.findElements('dl').firstOrNull;
      final playFroms = <String>[];
      final playUrls = <String>[];
      if (dlEl != null) {
        for (final dd in dlEl.findElements('dd')) {
          final flag = (dd.getAttribute('flag') ?? '默认线路').trim();
          final body = dd.innerText.trim();
          if (body.isNotEmpty) {
            playFroms.add(flag.isNotEmpty ? flag : '默认线路');
            playUrls.add(body);
          }
        }
      }
      final routes = parsePlayRoutes(playFroms.join(r'$$$'), playUrls.join(r'$$$'));

      items.add(
        AggregatorVodItem(
          vodId: vodId,
          siteKey: site.siteKey,
          siteName: site.name,
          siteApi: site.api,
          apiFormat: site.apiFormat,
          vodName: vodName,
          vodPic: _normalizePosterUrl(childText(video, 'pic') ?? '', site.api),
          vodRemarks: _optClean(childText(video, 'note')),
          vodYear: _normalizeYear(childText(video, 'year')),
          typeId: childText(video, 'tid'),
          typeName: _optClean(childText(video, 'type')),
          vodArea: _optClean(childText(video, 'area')),
          vodLang: _optClean(childText(video, 'lang')),
          vodActor: _optClean(childText(video, 'actor')),
          vodDirector: _optClean(childText(video, 'director')),
          vodContent: cleanHtmlContent(childText(video, 'des') ?? ''),
          vodTime: childText(video, 'last'),
          playUrlPrefix: site.playUrl,
          playRoutes: routes,
        ),
      );
    }

    if (items.isEmpty && categories.isEmpty && listEl == null) {
      throw const FormatException('XML 响应不包含有效影片数据');
    }

    return AggregatorVodPage(
      items: List.unmodifiable(items),
      page: page,
      pageCount: pageCount < 1 ? 1 : pageCount,
      total: total,
      categories: List.unmodifiable(categories),
    );
  }

  /// Parses `vod_play_from` and `vod_play_url` (`$$$` routes, `#` episodes, `$` label/url),
  /// prioritizing direct `.m3u8` / `.mp4` stream routes ahead of web/iframe routes.
  static List<AggregatorPlayRoute> parsePlayRoutes(String rawPlayFrom, String rawPlayUrl) {
    final urlGroups = rawPlayUrl.trim().isEmpty ? const <String>[] : rawPlayUrl.split(r'$$$');
    if (urlGroups.isEmpty) return const [];
    final fromGroups = rawPlayFrom.trim().isEmpty ? const <String>[] : rawPlayFrom.split(r'$$$');

    final routes = <AggregatorPlayRoute>[];
    for (var i = 0; i < urlGroups.length; i++) {
      final groupBody = urlGroups[i].trim();
      if (groupBody.isEmpty) continue;
      final routeName = (i < fromGroups.length && fromGroups[i].trim().isNotEmpty)
          ? fromGroups[i].trim()
          : '线路 ${i + 1}';

      final episodes = <AggregatorEpisode>[];
      final rawEntries = groupBody.split('#');
      var epCounter = 0;
      for (final rawEntry in rawEntries) {
        final trimmed = rawEntry.trim();
        if (trimmed.isEmpty) continue;
        final dollarIdx = trimmed.indexOf(r'$');
        String epName;
        String epUrl;
        if (dollarIdx >= 0) {
          epName = trimmed.substring(0, dollarIdx).trim();
          epUrl = trimmed.substring(dollarIdx + 1).trim();
        } else {
          epName = '';
          epUrl = trimmed;
        }
        if (epUrl.isEmpty) continue;
        epCounter++;
        if (epName.isEmpty) {
          epName = rawEntries.length == 1 ? '正片' : '第$epCounter集';
        }
        final directUrl = extractDirectMediaUrl(epUrl);
        episodes.add(AggregatorEpisode(name: epName, rawUrl: epUrl, directUrl: directUrl));
      }
      if (episodes.isEmpty) continue;

      final isDirect = episodes.any((e) => e.isDirectStream);
      routes.add(
        AggregatorPlayRoute(
          routeName: routeName,
          episodes: List.unmodifiable(episodes),
          isDirectPlayable: isDirect,
        ),
      );
    }

    // Prioritize direct stream routes (especially *m3u8*) ahead of iframe/web player routes.
    routes.sort((a, b) {
      final aScore = _routePriorityScore(a);
      final bScore = _routePriorityScore(b);
      return bScore.compareTo(aScore);
    });
    return List.unmodifiable(routes);
  }

  static int _routePriorityScore(AggregatorPlayRoute route) {
    final lowerName = route.routeName.toLowerCase();
    var score = 0;
    if (route.isDirectPlayable) score += 100;
    if (lowerName.contains('m3u8')) score += 30;
    if (lowerName.contains('iframe') || lowerName.contains('web') || lowerName.contains('html')) score -= 40;
    return score;
  }

  static final RegExp _directMediaExtPattern = RegExp(
    r'\.(?:m3u8|mp4|mkv|flv|ts|mov|webm)(?:[?#]|$)|/m3u8/|playlist\.m3u8',
    caseSensitive: false,
  );

  /// Returns a direct stream URL when [rawUrl] is directly playable OR wraps an encoded direct stream in `?url=`/`?uri=`/`?v=`.
  static String? extractDirectMediaUrl(String rawUrl) {
    final trimmed = rawUrl.trim();
    if (!(trimmed.startsWith('http://') || trimmed.startsWith('https://'))) return null;

    final uri = Uri.tryParse(trimmed);
    if (uri != null && uri.queryParameters.isNotEmpty) {
      for (final key in const ['url', 'uri', 'v', 'vid', 'src', 'play']) {
        final candidate = uri.queryParameters[key]?.trim();
        if (candidate != null &&
            (candidate.startsWith('http://') || candidate.startsWith('https://')) &&
            _directMediaExtPattern.hasMatch(candidate)) {
          return candidate;
        }
      }
    }

    if (_directMediaExtPattern.hasMatch(trimmed)) {
      return trimmed;
    }
    return null;
  }

  /// Strips HTML tags and common entities from MacCMS `vod_content`.
  static String? cleanHtmlContent(String raw) {
    if (raw.trim().isEmpty) return null;
    var text = raw
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'</p\s*>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'<[^>]+>'), '');
    text = _decodeHtmlEntities(text);
    text = text.replaceAll(RegExp(r'[ \t]+\n'), '\n').replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
    return text.isEmpty ? null : text;
  }

  static String _decodeHtmlEntities(String input) {
    return input
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&quot;', '"')
        .replaceAll('&#039;', "'")
        .replaceAll('&#39;', "'")
        .replaceAll('&apos;', "'")
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>');
  }

  static String? _normalizePosterUrl(String rawPic, String siteApi) {
    final trimmed = rawPic.trim();
    if (trimmed.isEmpty) return null;
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) return trimmed;
    if (trimmed.startsWith('//')) return 'https:$trimmed';
    final base = Uri.tryParse(siteApi);
    if (base != null && base.hasScheme && base.host.isNotEmpty) {
      return base.resolve(trimmed).toString();
    }
    return null;
  }

  static String? _normalizeYear(Object? raw) {
    final str = (raw ?? '').toString().trim();
    if (str.isEmpty || str == '0') return null;
    final match = RegExp(r'(19\d{2}|20\d{2})').firstMatch(str);
    return match?.group(1) ?? (str.length <= 8 ? str : null);
  }

  static String? _optStr(Object? raw) {
    final s = (raw ?? '').toString().trim();
    return s.isEmpty ? null : s;
  }

  static String? _optClean(Object? raw) {
    final s = (raw ?? '').toString().trim();
    if (s.isEmpty) return null;
    final cleaned = _decodeHtmlEntities(s).trim();
    return cleaned.isEmpty ? null : cleaned;
  }

  static int _parseInt(Object? raw, {required int fallback}) {
    if (raw is int) return raw;
    if (raw is num) return raw.toInt();
    return int.tryParse('$raw'.trim()) ?? fallback;
  }

  static int? _parseNullableInt(Object? raw) {
    if (raw == null) return null;
    if (raw is int) return raw;
    if (raw is num) return raw.toInt();
    return int.tryParse('$raw'.trim());
  }

  static List<AggregatorCategory> _filterCategories(List<AggregatorCategory> all, List<String> allowed) {
    if (allowed.isEmpty) return all;
    final allowedNorm = {for (final a in allowed) a.trim().toLowerCase()};
    final filtered = <AggregatorCategory>[];
    for (final cat in all) {
      final full = cat.typeName.trim().toLowerCase();
      final short = cat.shortLabel.trim().toLowerCase();
      if (allowedNorm.contains(full) || allowedNorm.contains(short)) {
        filtered.add(cat);
      }
    }
    return filtered.isEmpty ? all : filtered;
  }

  static Map<String, String> _headersFor(AggregatorCmsSite site) => {
    'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/126.0.0.0 Safari/537.36',
    'Accept': 'application/json, application/xml, text/xml, */*',
    ...site.headers,
  };
}
