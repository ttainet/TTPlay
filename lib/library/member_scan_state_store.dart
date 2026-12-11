import 'dart:convert';
import 'dart:math' as math;

import 'package:clock/clock.dart';
import 'package:drift/drift.dart';

import '../database/app_database.dart';
import '../storage/storage_path.dart';

class MemberKnownFile {
  const MemberKnownFile({
    required this.fid,
    required this.mediaId,
    this.remoteId,
    required this.path,
    required this.parentDir,
    this.size,
    this.mtime,
    this.season,
    this.episode,
    this.locked = false,
  });

  final String fid;
  final String mediaId;
  final String? remoteId;
  final String path;
  final String parentDir;
  final int? size;
  final int? mtime;
  final int? season;
  final int? episode;
  final bool locked;
}

class MemberScanStateRow {
  const MemberScanStateRow({
    required this.scope,
    required this.rangeKey,
    required this.rootFolderId,
    required this.baselineEpoch,
    this.localWatermark,
    this.syncedWatermark,
    this.autoIncremental,
    required this.autoUpdatedAt,
    required this.remoteUpdatedAt,
    this.updatedBy,
    required this.needsPush,
  });

  final String scope;
  final String rangeKey;
  final String rootFolderId;
  final int baselineEpoch;
  final int? localWatermark;
  final int? syncedWatermark;
  final bool? autoIncremental;
  final int autoUpdatedAt;
  final int remoteUpdatedAt;
  final String? updatedBy;
  final bool needsPush;
}

/// Manages shared Quark incremental watermarks (`main.member_scan_states`) and
/// the cloud-known file index (`main.member_known_files`) used to avoid
/// rescanning already-synced files on devices without local `library_files`.
class MemberScanStateStore {
  MemberScanStateStore(this.db);

  final AppDatabase db;

  Future<String?> activeScope() async {
    final row = await db.customSelect('SELECT scope FROM member_sync_active WHERE singleton=1').getSingleOrNull();
    final scope = row?.readNullable<String>('scope')?.trim();
    return scope == null || scope.isEmpty ? null : scope;
  }

  Future<String?> rangeKeyForMount(String mountId, {String? scope}) async {
    if (mountId.startsWith('member:')) {
      final rangeKey = mountId.substring('member:'.length).trim();
      return rangeKey.isEmpty ? null : rangeKey;
    }
    final active = scope ?? await activeScope();
    if (active == null) return null;
    final row = await db
        .customSelect(
          'SELECT range_key FROM member_mount_owners WHERE local_id=? AND scope=?',
          variables: [Variable.withString(mountId), Variable.withString(active)],
        )
        .getSingleOrNull();
    final rangeKey = row?.readNullable<String>('range_key')?.trim();
    return rangeKey == null || rangeKey.isEmpty ? null : rangeKey;
  }

  Future<MemberScanStateRow?> getScanState(String scope, String rangeKey) async {
    final row = await db
        .customSelect(
          'SELECT * FROM main.member_scan_states WHERE scope=? AND range_key=?',
          variables: [Variable.withString(scope), Variable.withString(rangeKey)],
        )
        .getSingleOrNull();
    return row == null ? null : _decodeScanState(row);
  }

  Future<void> syncKnownFilesForDocument({
    required String scope,
    required String mediaId,
    required Map<String, Map<String, dynamic>> sources,
  }) async {
    final inserts = <List<Object?>>[];
    for (final entry in sources.entries) {
      final src = entry.value;
      final rangeKey = (src['range'] as String?)?.trim();
      final rawPath = (src['path'] as String?)?.trim();
      if (rangeKey == null || rangeKey.isEmpty || rawPath == null || rawPath.isEmpty) {
        continue;
      }
      final normPath = StoragePath.normalize(rawPath);
      final parentDir = StoragePath.parent(normPath);
      final remote = (src['remote'] as String?)?.trim();
      final remoteId = remote == null || remote.isEmpty ? null : remote;
      final size = (src['size'] as num?)?.toInt();
      final mtime = (src['mtime'] as num?)?.toInt();
      final season = (src['season'] as num?)?.toInt();
      final episode = (src['episode'] as num?)?.toInt();
      final locked = (src['locked'] == true || src['locked'] == 1) ? 1 : 0;
      inserts.add([
        scope,
        rangeKey,
        entry.key,
        mediaId,
        remoteId,
        normPath,
        parentDir,
        size,
        mtime,
        season,
        episode,
        locked,
      ]);
    }

    await db.batch((batch) {
      batch.customStatement('DELETE FROM main.member_known_files WHERE scope=? AND media_id=?', [scope, mediaId]);
      for (final args in inserts) {
        batch.customStatement('''INSERT OR REPLACE INTO main.member_known_files
             (scope,range_key,fid,media_id,remote_id,path,parent_dir,size,mtime,season,episode,locked)
             VALUES(?,?,?,?,?,?,?,?,?,?,?,?)''', args);
      }
    });
  }

  Future<void> ensureKnownFilesBackfilled(String scope) async {
    final meta = await db
        .customSelect(
          'SELECT backfill_version FROM main.member_known_files_meta WHERE scope=?',
          variables: [Variable.withString(scope)],
        )
        .getSingleOrNull();
    if ((meta?.read<int>('backfill_version') ?? 0) >= 1) return;

    final rows = await db
        .customSelect(
          "SELECT media_id, document FROM library_items WHERE scope=? AND snapshot<>'{}'",
          variables: [Variable.withString(scope)],
        )
        .get();

    final inserts = <List<Object?>>[];
    for (final row in rows) {
      final mediaId = row.read<String>('media_id');
      final rawDoc = row.read<String>('document');
      final Object? decoded;
      try {
        decoded = jsonDecode(rawDoc);
      } on FormatException {
        continue;
      }
      if (decoded is! Map) continue;

      void collect(Map? entries, int? season, int? episode) {
        if (entries == null) return;
        for (final entry in entries.entries) {
          final fid = entry.key;
          final rawSrc = entry.value;
          if (fid is! String || rawSrc is! Map) continue;
          final rangeKey = (rawSrc['range'] as String?)?.trim();
          final rawPath = (rawSrc['path'] as String?)?.trim();
          if (rangeKey == null || rangeKey.isEmpty || rawPath == null || rawPath.isEmpty) {
            continue;
          }
          final normPath = StoragePath.normalize(rawPath);
          final parentDir = StoragePath.parent(normPath);
          final remote = (rawSrc['remote'] as String?)?.trim();
          final remoteId = remote == null || remote.isEmpty ? null : remote;
          final size = (rawSrc['size'] as num?)?.toInt();
          final mtime = (rawSrc['mtime'] as num?)?.toInt();
          final locked = (rawSrc['locked'] == true || rawSrc['locked'] == 1) ? 1 : 0;
          inserts.add([
            scope,
            rangeKey,
            fid,
            mediaId,
            remoteId,
            normPath,
            parentDir,
            size,
            mtime,
            season,
            episode,
            locked,
          ]);
        }
      }

      collect(decoded['sources'] as Map?, null, null);
      final seasons = decoded['seasons'] as Map?;
      if (seasons != null) {
        for (final seasonEntry in seasons.entries) {
          final seasonNum = int.tryParse('${seasonEntry.key}');
          final episodes = seasonEntry.value;
          if (seasonNum == null || episodes is! Map) continue;
          for (final epEntry in episodes.entries) {
            final epNum = int.tryParse('${epEntry.key}');
            final sources = epEntry.value;
            if (epNum == null || sources is! Map) continue;
            collect(sources, seasonNum, epNum);
          }
        }
      }
    }

    await db.transaction(() async {
      final recheck = await db
          .customSelect(
            'SELECT backfill_version FROM main.member_known_files_meta WHERE scope=?',
            variables: [Variable.withString(scope)],
          )
          .getSingleOrNull();
      if ((recheck?.read<int>('backfill_version') ?? 0) >= 1) return;
      if (inserts.isNotEmpty) {
        await db.batch((batch) {
          for (final args in inserts) {
            batch.customStatement('''INSERT OR REPLACE INTO main.member_known_files
                 (scope,range_key,fid,media_id,remote_id,path,parent_dir,size,mtime,season,episode,locked)
                 VALUES(?,?,?,?,?,?,?,?,?,?,?,?)''', args);
          }
        });
      }
      await db.customStatement(
        'INSERT OR REPLACE INTO main.member_known_files_meta(scope,backfill_version) VALUES(?,1)',
        [scope],
      );
    });
  }

  Future<Map<String, MemberKnownFile>> knownFilesByRemoteId(String mountId) async {
    final scope = await activeScope();
    if (scope == null) return const {};
    final rangeKey = await rangeKeyForMount(mountId, scope: scope);
    if (rangeKey == null) return const {};
    await ensureKnownFilesBackfilled(scope);
    final rows = await db
        .customSelect(
          'SELECT * FROM main.member_known_files WHERE scope=? AND range_key=? AND remote_id IS NOT NULL',
          variables: [Variable.withString(scope), Variable.withString(rangeKey)],
        )
        .get();
    return {for (final r in rows) r.read<String>('remote_id'): _decodeKnownFile(r)};
  }

  Future<List<MemberKnownFile>> knownFilesInDirectory(String mountId, String dirPath) async {
    final scope = await activeScope();
    if (scope == null) return const [];
    final rangeKey = await rangeKeyForMount(mountId, scope: scope);
    if (rangeKey == null) return const [];
    await ensureKnownFilesBackfilled(scope);
    final normDir = StoragePath.normalize(dirPath);
    final rows = await db
        .customSelect(
          'SELECT * FROM main.member_known_files WHERE scope=? AND range_key=? AND parent_dir=?',
          variables: [Variable.withString(scope), Variable.withString(rangeKey), Variable.withString(normDir)],
        )
        .get();
    return [for (final r in rows) _decodeKnownFile(r)];
  }

  Future<void> recordFullScanBaseline({
    required String mountId,
    required String rootFolderId,
    required int watermark,
    required bool autoIncremental,
  }) async {
    final scope = await activeScope();
    if (scope == null) return;
    final rangeKey = await rangeKeyForMount(mountId, scope: scope);
    if (rangeKey == null) return;

    final existing = await getScanState(scope, rangeKey);
    final rootChanged = existing != null && existing.rootFolderId != rootFolderId;
    final nextEpoch = rootChanged ? existing.baselineEpoch + 1 : math.max(existing?.baselineEpoch ?? 0, 1);
    final nextLocal = rootChanged ? watermark : math.max(existing?.localWatermark ?? -1, watermark);
    final nextSynced = rootChanged ? watermark : math.max(existing?.syncedWatermark ?? -1, watermark);
    final nextAuto = existing?.autoIncremental ?? autoIncremental;
    final nextAutoUpdatedAt = existing != null
        ? existing.autoUpdatedAt
        : (autoIncremental ? clock.now().millisecondsSinceEpoch : 0);

    await db.customStatement(
      '''INSERT INTO main.member_scan_states
         (scope,range_key,root_folder_id,baseline_epoch,local_watermark,synced_watermark,auto_incremental,auto_updated_at,remote_updated_at,updated_by,needs_push)
         VALUES(?,?,?,?,?,?,?,?,?,?,1)
         ON CONFLICT(scope,range_key) DO UPDATE SET
           root_folder_id=excluded.root_folder_id,
           baseline_epoch=excluded.baseline_epoch,
           local_watermark=excluded.local_watermark,
           synced_watermark=excluded.synced_watermark,
           auto_incremental=COALESCE(member_scan_states.auto_incremental,excluded.auto_incremental),
           auto_updated_at=CASE
             WHEN member_scan_states.auto_incremental IS NULL THEN excluded.auto_updated_at
             ELSE member_scan_states.auto_updated_at
           END,
           needs_push=1''',
      [
        scope,
        rangeKey,
        rootFolderId,
        nextEpoch,
        nextLocal,
        nextSynced,
        nextAuto ? 1 : 0,
        nextAutoUpdatedAt,
        existing?.remoteUpdatedAt ?? 0,
        existing?.updatedBy,
      ],
    );
  }

  Future<void> recordIncrementalWatermark({
    required String mountId,
    required String rootFolderId,
    required int localWatermark,
    required int safeSharedWatermark,
  }) async {
    final scope = await activeScope();
    if (scope == null) return;
    final rangeKey = await rangeKeyForMount(mountId, scope: scope);
    if (rangeKey == null) return;

    final existing = await getScanState(scope, rangeKey);
    final nextEpoch = math.max(existing?.baselineEpoch ?? 0, 1);
    final nextLocal = math.max(existing?.localWatermark ?? -1, localWatermark);
    final nextSynced = math.max(existing?.syncedWatermark ?? -1, safeSharedWatermark);
    final shouldPush =
        existing == null ||
        existing.needsPush ||
        nextSynced > (existing.syncedWatermark ?? -1) ||
        nextEpoch > existing.baselineEpoch;

    await db.customStatement(
      '''INSERT INTO main.member_scan_states
         (scope,range_key,root_folder_id,baseline_epoch,local_watermark,synced_watermark,auto_incremental,auto_updated_at,remote_updated_at,updated_by,needs_push)
         VALUES(?,?,?,?,?,?,?,?,?,?,?)
         ON CONFLICT(scope,range_key) DO UPDATE SET
           root_folder_id=excluded.root_folder_id,
           baseline_epoch=excluded.baseline_epoch,
           local_watermark=excluded.local_watermark,
           synced_watermark=excluded.synced_watermark,
           needs_push=excluded.needs_push''',
      [
        scope,
        rangeKey,
        rootFolderId,
        nextEpoch,
        nextLocal,
        nextSynced,
        existing?.autoIncremental == null ? null : (existing!.autoIncremental! ? 1 : 0),
        existing?.autoUpdatedAt ?? 0,
        existing?.remoteUpdatedAt ?? 0,
        existing?.updatedBy,
        shouldPush ? 1 : 0,
      ],
    );
  }

  Future<void> recordAutoIncrementalToggle({
    required String mountId,
    required String rootFolderId,
    required bool enabled,
    required int updatedAtMs,
  }) async {
    final scope = await activeScope();
    if (scope == null) return;
    final rangeKey = await rangeKeyForMount(mountId, scope: scope);
    if (rangeKey == null) return;

    final existing = await getScanState(scope, rangeKey);
    await db.customStatement(
      '''INSERT INTO main.member_scan_states
         (scope,range_key,root_folder_id,baseline_epoch,local_watermark,synced_watermark,auto_incremental,auto_updated_at,remote_updated_at,updated_by,needs_push)
         VALUES(?,?,?,?,?,?,?,?,?,?,1)
         ON CONFLICT(scope,range_key) DO UPDATE SET
           auto_incremental=excluded.auto_incremental,
           auto_updated_at=excluded.auto_updated_at,
           needs_push=1''',
      [
        scope,
        rangeKey,
        existing?.rootFolderId ?? rootFolderId,
        existing?.baselineEpoch ?? 0,
        existing?.localWatermark,
        existing?.syncedWatermark,
        enabled ? 1 : 0,
        updatedAtMs,
        existing?.remoteUpdatedAt ?? 0,
        existing?.updatedBy,
      ],
    );
  }

  static MemberKnownFile _decodeKnownFile(QueryRow row) => MemberKnownFile(
    fid: row.read<String>('fid'),
    mediaId: row.read<String>('media_id'),
    remoteId: row.readNullable<String>('remote_id'),
    path: row.read<String>('path'),
    parentDir: row.read<String>('parent_dir'),
    size: row.readNullable<int>('size'),
    mtime: row.readNullable<int>('mtime'),
    season: row.readNullable<int>('season'),
    episode: row.readNullable<int>('episode'),
    locked: row.read<int>('locked') == 1,
  );

  static MemberScanStateRow _decodeScanState(QueryRow row) {
    final rawAuto = row.readNullable<int>('auto_incremental');
    return MemberScanStateRow(
      scope: row.read<String>('scope'),
      rangeKey: row.read<String>('range_key'),
      rootFolderId: row.read<String>('root_folder_id'),
      baselineEpoch: row.read<int>('baseline_epoch'),
      localWatermark: row.readNullable<int>('local_watermark'),
      syncedWatermark: row.readNullable<int>('synced_watermark'),
      autoIncremental: rawAuto == null ? null : rawAuto == 1,
      autoUpdatedAt: row.read<int>('auto_updated_at'),
      remoteUpdatedAt: row.read<int>('remote_updated_at'),
      updatedBy: row.readNullable<String>('updated_by'),
      needsPush: row.read<int>('needs_push') == 1,
    );
  }
}
