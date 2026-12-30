import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'aggregator_models.dart';

/// Parses TVBox / 影视仓 multi-repo (`urls` / `storeHouse`), single-repo (`sites`),
/// and direct MacCMS JSON/XML URLs into normalized standard HTTP CMS sites.
class TvboxConfigParser {
  TvboxConfigParser._();

  static const String defaultUserAgent = 'okhttp/4.12.0';
  static const int _maxNestingDepth = 2;
  static const int _maxConcurrentFetches = 6;
  static const Duration _requestTimeout = Duration(seconds: 9);

  /// Converts an HTTP(S) URL whose host may contain non-ASCII Unicode labels
  /// (e.g. `http://肥猫.net/tv`, `http://www.饭太硬.net/tv`) into an ASCII Punycode URI.
  static Uri? normalizeRequestUri(String rawUrl) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) return null;
    final match = RegExp(r'^(https?)://([^/?#]+)(.*)$', caseSensitive: false).firstMatch(trimmed);
    if (match == null) {
      final parsed = Uri.tryParse(trimmed);
      if (parsed == null || !parsed.hasScheme || parsed.host.isEmpty) return null;
      return parsed;
    }
    final scheme = match.group(1)!.toLowerCase();
    final authority = match.group(2)!;
    final rest = match.group(3)!;

    var userInfo = '';
    var hostPort = authority;
    final atIdx = authority.lastIndexOf('@');
    if (atIdx >= 0) {
      userInfo = authority.substring(0, atIdx + 1);
      hostPort = authority.substring(atIdx + 1);
    }

    String host;
    String portPart = '';
    if (hostPort.startsWith('[')) {
      final endBracket = hostPort.indexOf(']');
      if (endBracket < 0) return null;
      host = hostPort.substring(0, endBracket + 1);
      portPart = hostPort.substring(endBracket + 1);
    } else {
      final colonIdx = hostPort.lastIndexOf(':');
      if (colonIdx >= 0 && int.tryParse(hostPort.substring(colonIdx + 1)) != null) {
        host = hostPort.substring(0, colonIdx);
        portPart = hostPort.substring(colonIdx);
      } else {
        host = hostPort;
      }
    }

    final asciiHost = host.codeUnits.every((c) => c < 0x80) ? host : _encodeDomainPunycode(host);
    final rebuilt = '$scheme://$userInfo$asciiHost$portPart$rest';
    return Uri.tryParse(rebuilt);
  }

  static String _encodeDomainPunycode(String domain) {
    final labels = domain.split('.');
    return [
      for (final label in labels)
        if (label.isEmpty || label.codeUnits.every((c) => c < 0x80)) label else 'xn--${_punycodeEncodeLabel(label)}',
    ].join('.');
  }

  /// RFC 3492 Bootstring / Punycode encoder for individual IDNA labels.
  static String _punycodeEncodeLabel(String input) {
    const base = 36;
    const tMin = 1;
    const tMax = 26;
    const skew = 38;
    const damp = 700;
    const initialBias = 72;
    const initialN = 128;

    int adapt(int delta, int numPoints, bool firstTime) {
      var d = firstTime ? delta ~/ damp : delta >> 1;
      d += d ~/ numPoints;
      var k = 0;
      while (d > ((base - tMin) * tMax) ~/ 2) {
        d ~/= base - tMin;
        k += base;
      }
      return k + (((base - tMin + 1) * d) ~/ (d + skew));
    }

    int encodeDigit(int d) => d + 22 + (d < 26 ? 75 : 0);

    final codePoints = input.toLowerCase().runes.toList(growable: false);
    final output = StringBuffer();
    var basicCount = 0;
    for (final cp in codePoints) {
      if (cp < 0x80) {
        output.writeCharCode(cp);
        basicCount++;
      }
    }
    var handled = basicCount;
    if (basicCount > 0) {
      output.write('-');
    }

    var n = initialN;
    var delta = 0;
    var bias = initialBias;

    while (handled < codePoints.length) {
      var m = 0x110000;
      for (final cp in codePoints) {
        if (cp >= n && cp < m) m = cp;
      }
      delta += (m - n) * (handled + 1);
      n = m;

      for (final cp in codePoints) {
        if (cp < n) {
          delta++;
        } else if (cp == n) {
          var q = delta;
          for (var k = base;; k += base) {
            final t = k <= bias ? tMin : (k >= bias + tMax ? tMax : k - bias);
            if (q < t) break;
            output.writeCharCode(encodeDigit(t + ((q - t) % (base - t))));
            q = (q - t) ~/ (base - t);
          }
          output.writeCharCode(encodeDigit(q));
          bias = adapt(delta, handled + 1, handled == basicCount);
          delta = 0;
          handled++;
        }
      }
      delta++;
      n++;
    }
    return output.toString();
  }

  /// Cleans BOM, TVBox `**` Base64 obfuscation, comments, and trailing commas, then decodes JSON.
  static Map<String, dynamic>? decodeTvboxJson(String rawBody) {
    var text = rawBody;
    if (text.startsWith('\uFEFF')) {
      text = text.substring(1);
    }
    text = text.trim();
    if (text.isEmpty) return null;

    // 1. Direct or comment-stripped JSON object
    final direct = _tryParseJsonObject(text);
    if (direct != null) return direct;

    // 2. TVBox `**` Base64 payload obfuscation (image/text prefix + `**` + base64 JSON)
    final starIdx = text.indexOf('**');
    if (starIdx >= 0 && starIdx + 2 < text.length) {
      final candidate = _decodeBase64Utf8(text.substring(starIdx + 2));
      if (candidate != null) {
        final parsed = _tryParseJsonObject(candidate);
        if (parsed != null) return parsed;
      }
    }

    // 3. Pure Base64 JSON payload
    if (!text.startsWith('{') && !text.startsWith('<')) {
      final candidate = _decodeBase64Utf8(text);
      if (candidate != null) {
        final parsed = _tryParseJsonObject(candidate);
        if (parsed != null) return parsed;
      }
    }

    return null;
  }

  static String? _decodeBase64Utf8(String raw) {
    final compact = raw.replaceAll(RegExp(r'\s+'), '');
    if (compact.length < 8) return null;
    try {
      final normalized = base64.normalize(compact);
      final bytes = base64.decode(normalized);
      return utf8.decode(bytes, allowMalformed: true);
    } catch (_) {
      return null;
    }
  }

  static Map<String, dynamic>? _tryParseJsonObject(String input) {
    var text = input;
    if (text.startsWith('\uFEFF')) {
      text = text.substring(1);
    }
    text = text.trim();
    if (text.isEmpty || text.startsWith('<')) return null;

    try {
      final decoded = jsonDecode(text);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {
      // Retry after cleaning JS-style comments and trailing commas.
    }

    final cleaned = _stripTrailingCommas(_stripJsonComments(text)).trim();
    if (!cleaned.startsWith('{')) return null;
    try {
      final decoded = jsonDecode(cleaned);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {
      return null;
    }
    return null;
  }

  /// Strips `//` line comments and `/* ... */` block comments outside JSON string literals.
  static String _stripJsonComments(String input) {
    final out = StringBuffer();
    var inString = false;
    var escaped = false;
    final len = input.length;

    for (var i = 0; i < len; i++) {
      final ch = input.codeUnitAt(i);
      if (inString) {
        out.writeCharCode(ch);
        if (escaped) {
          escaped = false;
        } else if (ch == 0x5C /* \ */ ) {
          escaped = true;
        } else if (ch == 0x22 /* " */ ) {
          inString = false;
        }
        continue;
      }

      if (ch == 0x22 /* " */ ) {
        inString = true;
        out.writeCharCode(ch);
        continue;
      }

      if (ch == 0x2F /* slash */ && i + 1 < len) {
        final next = input.codeUnitAt(i + 1);
        if (next == 0x2F /* line comment */ ) {
          i += 2;
          while (i < len && input.codeUnitAt(i) != 0x0A && input.codeUnitAt(i) != 0x0D) {
            i++;
          }
          if (i < len) out.writeCharCode(input.codeUnitAt(i));
          continue;
        }
        if (next == 0x2A /* block comment */ ) {
          i += 2;
          while (i + 1 < len && !(input.codeUnitAt(i) == 0x2A && input.codeUnitAt(i + 1) == 0x2F)) {
            i++;
          }
          i++; // advance past closing slash
          continue;
        }
      }

      out.writeCharCode(ch);
    }
    return out.toString();
  }

  /// Strips trailing commas immediately before `}` or `]` outside string literals.
  static String _stripTrailingCommas(String input) {
    final out = StringBuffer();
    var inString = false;
    var escaped = false;
    final len = input.length;

    for (var i = 0; i < len; i++) {
      final ch = input.codeUnitAt(i);
      if (inString) {
        out.writeCharCode(ch);
        if (escaped) {
          escaped = false;
        } else if (ch == 0x5C /* \ */ ) {
          escaped = true;
        } else if (ch == 0x22 /* " */ ) {
          inString = false;
        }
        continue;
      }

      if (ch == 0x22 /* " */ ) {
        inString = true;
        out.writeCharCode(ch);
        continue;
      }

      if (ch == 0x2C /* , */ ) {
        var j = i + 1;
        while (j < len) {
          final ws = input.codeUnitAt(j);
          if (ws == 0x20 || ws == 0x09 || ws == 0x0A || ws == 0x0D) {
            j++;
          } else {
            break;
          }
        }
        if (j < len && (input.codeUnitAt(j) == 0x7D /* } */ || input.codeUnitAt(j) == 0x5D /* ] */ )) {
          continue;
        }
      }

      out.writeCharCode(ch);
    }
    return out.toString();
  }

  /// Extracts standard HTTP MacCMS sites (`type == 0` XML / `type == 1` JSON) from a parsed repo JSON object.
  static ({
    List<AggregatorCmsSite> sites,
    List<AggregatorParseEndpoint> parses,
    int dedupedCount,
    int skippedIncompatibleCount,
  })
  extractStandardSites(
    Map<String, dynamic> repoJson, {
    String? originRepoName,
  }) {
    final rawSites = repoJson['sites'];
    final sites = <AggregatorCmsSite>[];
    final seenSiteKeys = <String>{};
    var deduped = 0;
    var skippedIncompatible = 0;

    if (rawSites is List) {
      for (final entry in rawSites) {
        if (entry is! Map) {
          skippedIncompatible++;
          continue;
        }
        final map = Map<String, dynamic>.from(entry);
        final rawType = map['type'];
        final typeInt = rawType is num ? rawType.toInt() : int.tryParse('$rawType');
        final api = (map['api'] as String? ?? '').trim();

        if (!_isStandardHttpCmsSite(typeInt, api)) {
          skippedIncompatible++;
          continue;
        }

        final siteKey = AggregatorCmsSite.normalizeApiKey(api);
        if (!seenSiteKeys.add(siteKey)) {
          deduped++;
          continue;
        }

        final rawKey = (map['key'] as String? ?? '').trim();
        final name = (map['name'] as String? ?? '').trim();
        final playUrl = ((map['playUrl'] ?? map['playurl']) as String?)?.trim();
        final rawCategories = map['categories'];
        final categories = <String>[
          if (rawCategories is List)
            for (final c in rawCategories)
              if ('$c'.trim().isNotEmpty) '$c'.trim(),
        ];

        final searchable = _parseBoolFlag(map['searchable'], defaultValue: true);
        final quickSearch = _parseBoolFlag(map['quickSearch'], defaultValue: true);

        sites.add(
          AggregatorCmsSite(
            siteKey: siteKey,
            rawKey: rawKey.isNotEmpty ? rawKey : siteKey,
            name: name.isNotEmpty ? name : (rawKey.isNotEmpty ? rawKey : api),
            api: api,
            apiFormat: typeInt == 0 ? AggregatorApiFormat.xml : AggregatorApiFormat.json,
            originRepoName: originRepoName,
            searchable: searchable,
            quickSearch: quickSearch,
            playUrl: (playUrl == null || playUrl.isEmpty) ? null : playUrl,
            allowedCategories: categories,
          ),
        );
      }
    }

    final parses = <AggregatorParseEndpoint>[];
    final rawParses = repoJson['parses'];
    if (rawParses is List) {
      for (final entry in rawParses) {
        if (entry is! Map) continue;
        final typeRaw = entry['type'];
        final typeInt = typeRaw is num ? typeRaw.toInt() : int.tryParse('$typeRaw');
        final url = (entry['url'] as String? ?? '').trim();
        if (typeInt != 1 || !(url.startsWith('http://') || url.startsWith('https://'))) continue;
        final name = (entry['name'] as String? ?? '').trim();
        final ext = entry['ext'];
        final flags = <String>[];
        if (ext is Map && ext['flag'] is List) {
          for (final f in ext['flag'] as List) {
            if ('$f'.trim().isNotEmpty) flags.add('$f'.trim());
          }
        }
        parses.add(AggregatorParseEndpoint(name: name.isNotEmpty ? name : url, url: url, flags: flags));
      }
    }

    return (
      sites: sites,
      parses: parses,
      dedupedCount: deduped,
      skippedIncompatibleCount: skippedIncompatible,
    );
  }

  static bool _isStandardHttpCmsSite(int? typeInt, String api) {
    if (typeInt != 0 && typeInt != 1) return false;
    final lower = api.toLowerCase();
    if (!(lower.startsWith('http://') || lower.startsWith('https://'))) return false;
    if (lower.startsWith('http://127.0.0.1') || lower.startsWith('http://localhost')) return false;
    if (lower.endsWith('.js') || lower.endsWith('.py') || lower.endsWith('.jar')) return false;
    return true;
  }

  static bool _parseBoolFlag(Object? raw, {required bool defaultValue}) {
    if (raw == null) return defaultValue;
    if (raw is bool) return raw;
    if (raw is num) return raw != 0;
    final s = '$raw'.trim().toLowerCase();
    if (s == '0' || s == 'false') return false;
    if (s == '1' || s == 'true') return true;
    return defaultValue;
  }

  /// Extracts child warehouse entries from a multi-repo JSON (`urls` or `storeHouse`).
  static List<({String name, String url})> extractChildRepoEntries(Map<String, dynamic> json) {
    final raw = json['urls'] ?? json['storeHouse'];
    if (raw is! List) return const [];
    final out = <({String name, String url})>[];
    final seen = <String>{};
    for (final entry in raw) {
      if (entry is! Map) continue;
      final url = (entry['url'] ?? entry['sourceUrl'] ?? '').toString().trim();
      final name = (entry['name'] ?? entry['sourceName'] ?? '').toString().trim();
      if (url.isEmpty || !(url.startsWith('http://') || url.startsWith('https://'))) continue;
      final key = url.toLowerCase();
      if (!seen.add(key)) continue;
      out.add((name: name.isNotEmpty ? name : url, url: url));
    }
    return out;
  }

  /// Fetches and resolves an [AggregatorSource] (multi-repo, single-repo, or direct MacCMS API).
  static Future<AggregatorResolvedRepo> fetchAndResolve(
    AggregatorSource source, {
    http.Client? client,
    void Function(int completed, int total)? onSubRepoProgress,
  }) async {
    final ownsClient = client == null;
    final activeClient = client ?? http.Client();
    final headers = _buildHeaders(userAgent: source.userAgent, referer: source.referer);

    try {
      final rootBody = await _fetchText(activeClient, source.url, headers: headers);
      final rootJson = decodeTvboxJson(rootBody);

      // Direct XML MacCMS endpoint pasted as a custom source
      if (rootJson == null) {
        final trimmed = rootBody.trimLeft();
        if (trimmed.startsWith('<?xml') || trimmed.startsWith('<rss') || trimmed.contains('<list')) {
          final site = AggregatorCmsSite(
            siteKey: AggregatorCmsSite.normalizeApiKey(source.url),
            rawKey: source.id,
            name: source.name,
            api: source.url,
            apiFormat: AggregatorApiFormat.xml,
          );
          return AggregatorResolvedRepo(
            sourceId: source.id,
            fingerprint: source.fingerprint,
            isMultiRepo: false,
            subRepos: [
              AggregatorSubRepo(id: source.url, name: source.name, url: source.url, sites: [site]),
            ],
            allUniqueSites: [site],
            totalDedupedCount: 0,
            totalSkippedIncompatible: 0,
            cachedAt: DateTime.now(),
          );
        }
        throw const FormatException('无法解析聚合源配置（不支持的加密格式或非 JSON/XML 响应）');
      }

      // Direct JSON MacCMS endpoint pasted as a custom source (has `list` / `class`, no `sites`/`urls`)
      if (rootJson['sites'] is! List &&
          rootJson['urls'] is! List &&
          rootJson['storeHouse'] is! List &&
          (rootJson['list'] is List || rootJson['class'] is List)) {
        final site = AggregatorCmsSite(
          siteKey: AggregatorCmsSite.normalizeApiKey(source.url),
          rawKey: source.id,
          name: source.name,
          api: source.url,
          apiFormat: AggregatorApiFormat.json,
        );
        return AggregatorResolvedRepo(
          sourceId: source.id,
          fingerprint: source.fingerprint,
          isMultiRepo: false,
          subRepos: [
            AggregatorSubRepo(id: source.url, name: source.name, url: source.url, sites: [site]),
          ],
          allUniqueSites: [site],
          totalDedupedCount: 0,
          totalSkippedIncompatible: 0,
          cachedAt: DateTime.now(),
        );
      }

      // Multi-repo (`urls` / `storeHouse`)
      final childEntries = extractChildRepoEntries(rootJson);
      if (childEntries.isNotEmpty) {
        final visited = <String>{source.url.trim().toLowerCase()};
        final subRepos = List<AggregatorSubRepo?>.filled(childEntries.length, null);
        var completed = 0;

        await _runPooled(childEntries.length, _maxConcurrentFetches, (index) async {
          final entry = childEntries[index];
          subRepos[index] = await _resolveSubRepo(
            activeClient,
            name: entry.name,
            url: entry.url,
            headers: headers,
            visitedUrls: visited,
            depth: 1,
          );
          completed++;
          onSubRepoProgress?.call(completed, childEntries.length);
        });

        final resolvedSubRepos = [for (final r in subRepos) ?r];
        final mergedSites = <AggregatorCmsSite>[];
        final seenGlobalKeys = <String>{};
        final mergedParses = <AggregatorParseEndpoint>[];
        final seenParseUrls = <String>{};
        var totalDeduped = 0;
        var totalSkipped = 0;

        for (final sub in resolvedSubRepos) {
          totalDeduped += sub.dedupedCount;
          totalSkipped += sub.skippedIncompatibleCount;
          for (final site in sub.sites) {
            if (seenGlobalKeys.add(site.siteKey)) {
              mergedSites.add(site);
            } else {
              totalDeduped++;
            }
          }
          for (final p in sub.parses) {
            if (seenParseUrls.add(p.url)) {
              mergedParses.add(p);
            }
          }
        }

        return AggregatorResolvedRepo(
          sourceId: source.id,
          fingerprint: source.fingerprint,
          isMultiRepo: true,
          subRepos: List.unmodifiable(resolvedSubRepos),
          allUniqueSites: List.unmodifiable(mergedSites),
          totalDedupedCount: totalDeduped,
          totalSkippedIncompatible: totalSkipped,
          cachedAt: DateTime.now(),
          parses: List.unmodifiable(mergedParses),
        );
      }

      // Single-repo (`sites`)
      final extracted = extractStandardSites(rootJson);
      final singleSub = AggregatorSubRepo(
        id: source.url,
        name: source.name,
        url: source.url,
        sites: extracted.sites,
        parses: extracted.parses,
        skippedIncompatibleCount: extracted.skippedIncompatibleCount,
        dedupedCount: extracted.dedupedCount,
      );
      return AggregatorResolvedRepo(
        sourceId: source.id,
        fingerprint: source.fingerprint,
        isMultiRepo: false,
        subRepos: [singleSub],
        allUniqueSites: List.unmodifiable(extracted.sites),
        totalDedupedCount: extracted.dedupedCount,
        totalSkippedIncompatible: extracted.skippedIncompatibleCount,
        cachedAt: DateTime.now(),
        parses: List.unmodifiable(extracted.parses),
      );
    } finally {
      if (ownsClient) {
        activeClient.close();
      }
    }
  }

  static Future<AggregatorSubRepo> _resolveSubRepo(
    http.Client client, {
    required String name,
    required String url,
    required Map<String, String> headers,
    required Set<String> visitedUrls,
    required int depth,
  }) async {
    final normUrl = url.trim().toLowerCase();
    if (!visitedUrls.add(normUrl)) {
      return AggregatorSubRepo(id: url, name: name, url: url, sites: const []);
    }

    try {
      final body = await _fetchText(client, url, headers: headers);
      final decoded = decodeTvboxJson(body);
      if (decoded == null) {
        return AggregatorSubRepo(id: url, name: name, url: url, sites: const [], error: '配置格式不支持或解析失败');
      }

      // Handle nested multi-repo (e.g. 拾光多仓 / 挺好多仓 / 小盒子多仓) up to depth 2.
      final nestedEntries = extractChildRepoEntries(decoded);
      if (nestedEntries.isNotEmpty && depth < _maxNestingDepth) {
        final nestedResults = List<AggregatorSubRepo?>.filled(nestedEntries.length, null);
        await _runPooled(nestedEntries.length, 4, (idx) async {
          final child = nestedEntries[idx];
          nestedResults[idx] = await _resolveSubRepo(
            client,
            name: '$name · ${child.name}',
            url: child.url,
            headers: headers,
            visitedUrls: visitedUrls,
            depth: depth + 1,
          );
        });

        final mergedSites = <AggregatorCmsSite>[];
        final seenKeys = <String>{};
        final mergedParses = <AggregatorParseEndpoint>[];
        final seenParses = <String>{};
        var deduped = 0;
        var skipped = 0;

        for (final child in nestedResults) {
          if (child == null) continue;
          deduped += child.dedupedCount;
          skipped += child.skippedIncompatibleCount;
          for (final site in child.sites) {
            if (seenKeys.add(site.siteKey)) {
              mergedSites.add(site);
            } else {
              deduped++;
            }
          }
          for (final p in child.parses) {
            if (seenParses.add(p.url)) mergedParses.add(p);
          }
        }
        return AggregatorSubRepo(
          id: url,
          name: name,
          url: url,
          sites: List.unmodifiable(mergedSites),
          parses: List.unmodifiable(mergedParses),
          skippedIncompatibleCount: skipped,
          dedupedCount: deduped,
        );
      }

      final extracted = extractStandardSites(decoded, originRepoName: name);
      return AggregatorSubRepo(
        id: url,
        name: name,
        url: url,
        sites: List.unmodifiable(extracted.sites),
        parses: List.unmodifiable(extracted.parses),
        skippedIncompatibleCount: extracted.skippedIncompatibleCount,
        dedupedCount: extracted.dedupedCount,
      );
    } catch (e) {
      return AggregatorSubRepo(
        id: url,
        name: name,
        url: url,
        sites: const [],
        error: e is FormatException ? e.message : '$e',
      );
    }
  }

  static Future<String> _fetchText(
    http.Client client,
    String rawUrl, {
    required Map<String, String> headers,
  }) async {
    final uri = normalizeRequestUri(rawUrl);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https') || uri.host.isEmpty) {
      throw const FormatException('请输入有效的 http:// 或 https:// 订阅地址');
    }
    try {
      final resp = await client.get(uri, headers: headers).timeout(_requestTimeout);
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        throw FormatException('配置拉取失败（HTTP ${resp.statusCode}）');
      }
      return utf8.decode(resp.bodyBytes, allowMalformed: true);
    } on TimeoutException {
      throw const FormatException('配置拉取超时，请稍后重试或切换备用源');
    }
  }

  static Map<String, String> _buildHeaders({String? userAgent, String? referer}) {
    final ua = userAgent?.trim();
    final ref = referer?.trim();
    return {
      'User-Agent': (ua != null && ua.isNotEmpty) ? ua : defaultUserAgent,
      'Accept': 'application/json, text/plain, */*',
      if (ref != null && ref.isNotEmpty) 'Referer': ref,
    };
  }

  static Future<void> _runPooled(int count, int concurrency, Future<void> Function(int index) worker) async {
    if (count <= 0) return;
    var nextIndex = 0;
    final workerCount = count < concurrency ? count : concurrency;
    await Future.wait([
      for (var i = 0; i < workerCount; i++)
        () async {
          while (true) {
            final idx = nextIndex++;
            if (idx >= count) break;
            await worker(idx);
          }
        }(),
    ]);
  }
}
