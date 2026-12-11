import 'dart:async';
import 'dart:convert';

import 'cloud_api_client.dart';

class CloudSnapshotPage {
  const CloudSnapshotPage({
    this.nextId,
    required this.snapshotSeq,
    required this.items,
    required this.total,
    required this.page,
    required this.pageSize,
    required this.hasMore,
  });

  final int? nextId;
  final int snapshotSeq;
  final List<Map<String, dynamic>> items;
  final int total;
  final int page;
  final int pageSize;
  final bool hasMore;

  factory CloudSnapshotPage.fromJson(Map<String, dynamic> json) => CloudSnapshotPage(
    nextId: (json['next_id'] as num?)?.toInt(),
    snapshotSeq: (json['snapshot_seq'] as num?)?.toInt() ?? 0,
    items: [
      for (final i in (json['items'] as List? ?? const []))
        if (i is Map) Map<String, dynamic>.from(i),
    ],
    total: (json['total'] as num?)?.toInt() ?? 0,
    page: (json['page'] as num?)?.toInt() ?? 1,
    pageSize: (json['page_size'] as num?)?.toInt() ?? 50,
    hasMore: json['has_more'] == true,
  );
}

class CloudChangesPage {
  const CloudChangesPage({
    required this.resetRequired,
    required this.latestSeq,
    required this.minRetainedSeq,
    required this.nextSinceSeq,
    required this.hasMore,
    required this.changes,
  });

  final bool resetRequired;
  final int latestSeq;
  final int minRetainedSeq;
  final int nextSinceSeq;
  final bool hasMore;
  final List<Map<String, dynamic>> changes;

  factory CloudChangesPage.fromJson(Map<String, dynamic> json) => CloudChangesPage(
    resetRequired: json['reset_required'] == true,
    latestSeq: (json['latest_seq'] as num?)?.toInt() ?? 0,
    minRetainedSeq: (json['min_retained_seq'] as num?)?.toInt() ?? 0,
    nextSinceSeq: (json['next_since_seq'] as num?)?.toInt() ?? 0,
    hasMore: json['has_more'] == true,
    changes: [
      for (final c in (json['changes'] as List? ?? const []))
        if (c is Map) Map<String, dynamic>.from(c),
    ],
  );
}

class CloudSseEvent {
  const CloudSseEvent({required this.id, required this.type, required this.data});

  final String id;
  final String type;
  final Map<String, dynamic> data;
}

/// Downstream projection sync, SSE listener, and user-data client for
/// `media_library` S4/S5 endpoints.
class CloudProjectionSyncClient {
  CloudProjectionSyncClient(this.api, {this.memberOnly = false});

  final bool memberOnly;

  final CloudApiClient api;

  // ─── Snapshot, Incremental Changes & Item Detail ────────────────────────

  Future<CloudSnapshotPage> fetchSnapshot({
    String? kind,
    String? libraryType,
    String? sourceId,
    int? parentId,
    String? query,
    String? sort,
    int page = 1,
    int? afterId,
    int pageSize = 100,
    bool includeFiles = false,
  }) async {
    final resp = await api.getJson(
      '/api/v1/library/snapshot',
      query: {
        if (kind != null && kind.isNotEmpty) 'kind': kind,
        if (libraryType != null && libraryType.isNotEmpty) 'library_type': libraryType,
        if (sourceId != null && sourceId.isNotEmpty) 'source_id': sourceId,
        if (parentId != null && parentId > 0) 'parent_id': '$parentId',
        if (query != null && query.trim().isNotEmpty) 'q': query.trim(),
        if (sort != null && sort.isNotEmpty) 'sort': sort,
        'page': '$page',
        if (afterId != null) 'after_id': '$afterId',
        'page_size': '$pageSize',
        if (includeFiles) 'compact': '1',
        if (includeFiles) 'include_files': '1',
      },
    );
    return CloudSnapshotPage.fromJson(resp);
  }

  Future<CloudChangesPage> fetchChanges({required int sinceSeq, int limit = 200, bool includeFiles = false}) async {
    final resp = await api.getJson(
      '/api/v1/library/changes',
      query: {
        'since_seq': '$sinceSeq',
        'limit': '$limit',
        if (memberOnly) 'view': 'member',
        if (includeFiles && !memberOnly) 'include_files': '1',
      },
    );
    return CloudChangesPage.fromJson(resp);
  }

  Future<Map<String, dynamic>> fetchItemDetail(int itemId) async {
    final resp = await api.getJson('/api/v1/items/$itemId');
    final item = resp['item'];
    return item is Map ? Map<String, dynamic>.from(item) : const {};
  }

  Future<Map<String, dynamic>> fetchItemDetailByWorkKey(String workKey) async {
    final resp = await api.getJson('/api/v1/items/by-work-key', query: {'work_key': workKey});
    final item = resp['item'];
    return item is Map ? Map<String, dynamic>.from(item) : const {};
  }

  /// Opens the `/api/v1/events` SSE stream and yields parsed [CloudSseEvent]s.
  Stream<CloudSseEvent> watchEvents() async* {
    try {
      final streamed = await api.openEventStream('/api/v1/events');
      if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
        throw CloudApiException(
          statusCode: streamed.statusCode,
          errorCode: 'sse_failed',
          message: 'SSE connection failed (${streamed.statusCode})',
        );
      }

      var currentId = '';
      var currentEvent = 'message';
      final dataLines = <String>[];

      await for (final line in streamed.stream.transform(utf8.decoder).transform(const LineSplitter())) {
        if (line.isEmpty) {
          if (dataLines.isNotEmpty) {
            final rawData = dataLines.join('\n');
            Map<String, dynamic> parsed = const {};
            try {
              final decoded = jsonDecode(rawData);
              if (decoded is Map) parsed = Map<String, dynamic>.from(decoded);
            } catch (_) {}
            yield CloudSseEvent(id: currentId, type: currentEvent, data: parsed);
          }
          currentId = '';
          currentEvent = 'message';
          dataLines.clear();
          continue;
        }
        if (line.startsWith(':')) continue;
        if (line.startsWith('id:')) {
          currentId = line.substring(3).trim();
        } else if (line.startsWith('event:')) {
          currentEvent = line.substring(6).trim();
        } else if (line.startsWith('data:')) {
          dataLines.add(line.substring(5).trim());
        }
      }
    } catch (_) {
      if (api.isClosed) return;
      rethrow;
    }
  }

  // ─── User Playback Progress, Favorites, Prefs & Lists ───────────────────

  Future<List<Map<String, dynamic>>> listProgress({String? workKey, int limit = 100, int offset = 0}) async {
    final resp = await api.getJson(
      '/api/v1/progress',
      query: {if (workKey != null && workKey.isNotEmpty) 'work_key': workKey, 'limit': '$limit', 'offset': '$offset'},
    );
    return [
      for (final i in (resp['items'] as List? ?? const []))
        if (i is Map) Map<String, dynamic>.from(i),
    ];
  }

  Future<List<Map<String, dynamic>>> listAllProgress() async {
    final result = <Map<String, dynamic>>[];
    var after = '';
    do {
      final page = await api.getJson('/api/v1/progress', query: {'after_key': after, 'limit': '500'});
      final items = page['items'] as List;
      result.addAll(items.map((e) => Map<String, dynamic>.from(e as Map)));
      final next = page['next_key'] as String? ?? '';
      if (next.isNotEmpty && next.compareTo(after) <= 0) {
        throw const FormatException('Progress pagination did not advance');
      }
      // A server predating keyset pagination can still restore a full library.
      if (!page.containsKey('next_key') && items.length == 500) {
        var offset = items.length;
        while (true) {
          final chunk = await listProgress(limit: 500, offset: offset);
          result.addAll(chunk);
          if (chunk.length < 500) break;
          offset += chunk.length;
        }
      }
      after = next;
    } while (after.isNotEmpty);
    return result;
  }

  Future<Map<String, dynamic>> upsertProgress({
    required String workKey,
    int seasonNumber = 0,
    int episodeNumber = 0,
    int? lastFileId,
    required int positionMs,
    int? durationMs,
    bool? watched,
  }) async {
    final resp = await api.postJson(
      '/api/v1/progress',
      body: {
        'work_key': workKey,
        if (seasonNumber > 0) 'season_number': seasonNumber,
        if (episodeNumber > 0) 'episode_number': episodeNumber,
        'last_file_id': ?lastFileId,
        'position_ms': positionMs,
        'duration_ms': ?durationMs,
        'watched': ?watched,
      },
    );
    final p = resp['progress'];
    return p is Map ? Map<String, dynamic>.from(p) : const {};
  }

  Future<List<Map<String, dynamic>>> listContinueWatching({int limit = 30}) async {
    final resp = await api.getJson('/api/v1/continue-watching', query: {'limit': '$limit'});
    return [
      for (final i in (resp['items'] as List? ?? const []))
        if (i is Map) Map<String, dynamic>.from(i),
    ];
  }

  Future<void> hideContinueWatching(String progressKey) async {
    await api.postJson('/api/v1/continue-watching/${Uri.encodeComponent(progressKey)}/hide');
  }

  Future<List<Map<String, dynamic>>> listFavorites() async {
    final resp = await api.getJson('/api/v1/favorites');
    return [
      for (final i in (resp['items'] as List? ?? const []))
        if (i is Map) Map<String, dynamic>.from(i),
    ];
  }

  Future<void> addFavorite(String workKey) async {
    await api.putJson('/api/v1/favorites/${Uri.encodeComponent(workKey)}');
  }

  Future<void> removeFavorite(String workKey) async {
    await api.deleteJson('/api/v1/favorites/${Uri.encodeComponent(workKey)}');
  }

  Future<List<Map<String, dynamic>>> listKv({
    String? namespace,
    int? sinceUpdatedAt,
    bool includeDeleted = false,
  }) async {
    final resp = await api.getJson(
      '/api/v1/kv',
      query: {
        if (namespace != null && namespace.isNotEmpty) 'namespace': namespace,
        if (sinceUpdatedAt != null && sinceUpdatedAt > 0) 'since_updated_at': '$sinceUpdatedAt',
        if (includeDeleted) 'include_deleted': '1',
      },
    );
    return [
      for (final i in (resp['items'] as List? ?? const []))
        if (i is Map) Map<String, dynamic>.from(i),
    ];
  }

  Future<Map<String, dynamic>> putKv({
    required String scope,
    required String namespace,
    required String key,
    required Map<String, dynamic> value,
    String? workKey,
  }) async {
    final resp = await api.putJson(
      '/api/v1/kv/${Uri.encodeComponent(scope)}/${Uri.encodeComponent(namespace)}/${Uri.encodeComponent(key)}',
      body: {if (workKey != null && workKey.isNotEmpty) 'work_key': workKey, 'value': value},
      timeout: const Duration(seconds: 8),
    );
    final entry = resp['entry'];
    return entry is Map ? Map<String, dynamic>.from(entry) : const {};
  }

  Future<void> deleteKv({required String scope, required String namespace, required String key}) async {
    await api.deleteJson(
      '/api/v1/kv/${Uri.encodeComponent(scope)}/${Uri.encodeComponent(namespace)}/${Uri.encodeComponent(key)}',
      timeout: const Duration(seconds: 8),
    );
  }

  Future<List<Map<String, dynamic>>> listLists({String? kind, bool includeEntries = true}) async {
    final resp = await api.getJson(
      '/api/v1/lists',
      query: {if (kind != null && kind.isNotEmpty) 'kind': kind, if (includeEntries) 'include_entries': '1'},
    );
    return [
      for (final i in (resp['lists'] as List? ?? const []))
        if (i is Map) Map<String, dynamic>.from(i),
    ];
  }

  Future<Map<String, dynamic>> createList({
    required String kind,
    required String title,
    String? summary,
    String? posterSource,
    String? tmdbId,
    bool shared = false,
  }) async {
    final resp = await api.postJson(
      '/api/v1/lists',
      body: {
        'kind': kind,
        'title': title,
        if (summary != null && summary.isNotEmpty) 'summary': summary,
        if (posterSource != null && posterSource.isNotEmpty) 'poster_source': posterSource,
        if (tmdbId != null && tmdbId.isNotEmpty) 'tmdb_id': tmdbId,
        'shared': shared,
      },
      timeout: const Duration(seconds: 8),
    );
    final lst = resp['list'];
    return lst is Map ? Map<String, dynamic>.from(lst) : const {};
  }

  Future<void> deleteList(String listId) async {
    await api.deleteJson('/api/v1/lists/${Uri.encodeComponent(listId)}', timeout: const Duration(seconds: 8));
  }

  Future<Map<String, dynamic>> addListEntry({
    required String listId,
    required String workKey,
    int? seasonNumber,
    int? episodeNumber,
    int? sortOrder,
  }) async {
    final resp = await api.postJson(
      '/api/v1/lists/${Uri.encodeComponent(listId)}/entries',
      body: {
        'work_key': workKey,
        'season_number': ?seasonNumber,
        'episode_number': ?episodeNumber,
        'sort_order': ?sortOrder,
      },
      timeout: const Duration(seconds: 8),
    );
    final entry = resp['entry'];
    return entry is Map ? Map<String, dynamic>.from(entry) : const {};
  }

  Future<void> removeListEntry({required String listId, required String entryKey}) async {
    await api.deleteJson(
      '/api/v1/lists/${Uri.encodeComponent(listId)}/entries/${Uri.encodeComponent(entryKey)}',
      timeout: const Duration(seconds: 8),
    );
  }

  // ─── Unmatched, Metadata Search & Manual Match (S4) ─────────────────────

  Future<({List<Map<String, dynamic>> items, int total})> listUnmatched({
    int page = 1,
    int pageSize = 100,
    String? sourceId,
    String? state,
  }) async {
    final resp = await api.getJson(
      '/api/v1/library/unmatched',
      query: {
        'page': '$page',
        'page_size': '$pageSize',
        if (sourceId != null && sourceId.isNotEmpty) 'source_id': sourceId,
        if (state != null && state.isNotEmpty) 'state': state,
      },
    );
    return (
      items: [
        for (final i in (resp['items'] as List? ?? const []))
          if (i is Map) Map<String, dynamic>.from(i),
      ],
      total: (resp['total'] as num?)?.toInt() ?? 0,
    );
  }

  Future<int> ignoreUnmatched({List<int>? fileIds, String? sourceId, String? pathPrefix}) async {
    final resp = await api.postJson(
      '/api/v1/library/unmatched/ignore',
      body: {
        if (fileIds != null && fileIds.isNotEmpty) 'file_ids': fileIds,
        if (sourceId != null && sourceId.isNotEmpty) 'source_id': sourceId,
        if (pathPrefix != null && pathPrefix.isNotEmpty) 'path_prefix': pathPrefix,
      },
    );
    return (resp['updated'] as num?)?.toInt() ?? 0;
  }

  Future<List<Map<String, dynamic>>> searchMetadata({
    required String query,
    String kind = 'movie',
    String? provider,
    int? year,
  }) async {
    final resp = await api.getJson(
      '/api/v1/metadata/search',
      query: {
        'q': query.trim(),
        'kind': kind,
        if (provider != null && provider.isNotEmpty && provider != 'all') 'provider': provider,
        if (year != null && year > 0) 'year': '$year',
      },
    );
    return [
      for (final r in (resp['results'] as List? ?? const []))
        if (r is Map) Map<String, dynamic>.from(r),
    ];
  }

  Future<Map<String, dynamic>> applyManualMatch({
    List<int>? fileIds,
    int? itemId,
    String? sourceId,
    String? pathPrefix,
    required String provider,
    required String externalId,
    required String kind,
    bool createRule = true,
    bool lock = true,
  }) async {
    return api.postJson(
      '/api/v1/library/manual-match',
      body: {
        if (fileIds != null && fileIds.isNotEmpty) 'file_ids': fileIds,
        'item_id': ?itemId,
        if (sourceId != null && sourceId.isNotEmpty) 'source_id': sourceId,
        if (pathPrefix != null && pathPrefix.isNotEmpty) 'path_prefix': pathPrefix,
        'provider': provider,
        'external_id': externalId,
        'kind': kind,
        'create_rule': createRule,
        'lock': lock,
      },
    );
  }

  Future<List<Map<String, dynamic>>> listMatchRules({String? sourceId}) async {
    final resp = await api.getJson(
      '/api/v1/match-rules',
      query: {if (sourceId != null && sourceId.isNotEmpty) 'source_id': sourceId},
    );
    return [
      for (final r in (resp['rules'] as List? ?? const []))
        if (r is Map) Map<String, dynamic>.from(r),
    ];
  }

  Future<void> deleteMatchRule(String ruleId) async {
    await api.deleteJson('/api/v1/match-rules/${Uri.encodeComponent(ruleId)}');
  }
}
