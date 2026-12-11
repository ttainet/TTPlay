import 'dart:async';
import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../database/app_database.dart';
import '../library/deterministic_keys.dart';
import '../library/member_scan_state_store.dart';
import '../services/credential_vault.dart';
import '../utils/app_logger.dart';
import 'drivers/quark_storage_driver.dart';
import 'storage_mount.dart';

/// CRUD over the persisted [Mounts] table. Secrets are encrypted with
/// [CredentialVault] before they reach the database and decrypted here.
class MountRegistry {
  MountRegistry(this._db);

  final AppDatabase _db;

  static String newId() => const Uuid().v4();

  Stream<List<StorageMount>> watch() {
    return (_db.select(_db.mounts)..orderBy([(t) => OrderingTerm.asc(t.createdAt)])).watch().asyncMap(_decodeAll);
  }

  Future<List<StorageMount>> list() async {
    final rows = await (_db.select(_db.mounts)..orderBy([(t) => OrderingTerm.asc(t.createdAt)])).get();
    return _decodeAll(rows);
  }

  Future<StorageMount?> get(String id) async {
    final row = await (_db.select(_db.mounts)..where((t) => t.id.equals(id))).getSingleOrNull();
    return row == null ? null : (await _decodeAll([row])).firstOrNull;
  }

  /// Returns an existing mount with the same [DeterministicKeys.canonicalSourceKey]
  /// (ignoring [ignoreId] when editing an existing mount), or null if none collides.
  Future<StorageMount?> findDuplicate(StorageMount candidate, {String? ignoreId}) async {
    final targetKey = DeterministicKeys.canonicalSourceKey(candidate);
    if (targetKey == 'quark_pc_anonymous' || targetKey == 'quark:anonymous') return null;
    if (candidate.kind == StorageKind.oauthDrive &&
        (candidate.configString(MountKeys.driveAccount)?.trim().isEmpty ?? true)) {
      return null;
    }
    final candidateOriginalId = candidate.configString('originalMountId');
    for (final existing in await list()) {
      if (ignoreId != null &&
          (existing.id == ignoreId ||
              existing.configString('originalMountId') == ignoreId ||
              existing.id == candidateOriginalId)) {
        continue;
      }
      if (DeterministicKeys.sameCanonicalSourceKey(DeterministicKeys.canonicalSourceKey(existing), targetKey)) {
        return existing;
      }
    }
    return null;
  }

  /// Inserts or replaces [mount]. An existing row keeps its creation time so
  /// editing a mount does not reorder the list.
  Future<void> upsert(StorageMount mount) async {
    final secrets = mount.secrets.isEmpty ? '' : await CredentialVault.protect(jsonEncode(mount.secrets));
    final existing = await (_db.select(_db.mounts)..where((t) => t.id.equals(mount.id))).getSingleOrNull();
    await _db
        .into(_db.mounts)
        .insertOnConflictUpdate(
          MountsCompanion.insert(
            id: mount.id,
            kind: mount.kind.id,
            displayName: mount.displayName,
            configJson: jsonEncode(mount.config),
            secrets: Value(secrets),
            createdAt: existing?.createdAt ?? (mount.createdAt ?? clock.now()).millisecondsSinceEpoch,
          ),
        );
  }

  /// Records an explicit change on a restored connection even if this device
  /// goes offline or signs out immediately afterwards.
  Future<void> saveUserEdit(StorageMount mount) => _db.transaction(() async {
    final prior = await get(mount.id);
    if (prior != null) {
      if (mount.kind == StorageKind.quark) {
        final replacingUnsupportedQuark = !QuarkMode.supported.contains(
          QuarkMode.parse(prior.configString(MountKeys.quarkMode)),
        );
        final priorUid = DeterministicKeys.extractQuarkUid(prior);
        final nextUid = DeterministicKeys.extractQuarkUid(mount);
        if (!replacingUnsupportedQuark && priorUid != null && nextUid != null && priorUid != nextUid) {
          throw StateError('当前授权的夸克账号与这个挂载不一致，请使用原网盘账号。');
        }
      } else if (mount.hasPortableCredentials &&
          DeterministicKeys.canonicalSourceKey(mount) != DeterministicKeys.canonicalSourceKey(prior)) {
        if (mount.kind == StorageKind.oauthDrive) {
          throw StateError('原挂载绑定的网盘账号或目录不可更改，请保存为新来源。');
        }
        throw StateError('主地址或用户名已更改，请保存为新来源。');
      }
      final changedFolders = jsonEncode(prior.folderSelection) != jsonEncode(mount.folderSelection);
      mount = mount.copyWith(
        config: {
          ...mount.config,
          if (prior.config.containsKey('reportedDisplayName'))
            'reportedDisplayName': mount.displayName == prior.displayName
                ? prior.config['reportedDisplayName']
                : mount.displayName,
          if (changedFolders)
            'reportedFolderSelection': mount.folderSelection
          else
            'reportedFolderSelection': ?prior.config['reportedFolderSelection'],
          if (mount.id.startsWith('member:') && mount.displayName != prior.displayName)
            'editedName': mount.displayName
          else
            'editedName': ?prior.config['editedName'],
        },
      );
      if (changedFolders || mount.config.containsKey('editedName')) await registerScan(mount);
    }
    await upsert(mount);
    if (!mount.hasSyncableCredentials ||
        prior == null ||
        jsonEncode(prior.portableCredentials()) == jsonEncode(mount.portableCredentials())) {
      return;
    }
    final row = await _db
        .customSelect(
          """SELECT a.scope,
                    COALESCE(o.range_key, CASE WHEN ? GLOB 'member:*' THEN substr(?, 8) END) AS k,
                    COALESCE(r.rev, 0) AS rev
             FROM member_sync_active a
             LEFT JOIN member_mount_owners o ON o.scope=a.scope AND o.local_id=?
             LEFT JOIN member_sync_records r ON r.scope=a.scope AND r.kind='credential'
               AND r.k=COALESCE(o.range_key, CASE WHEN ? GLOB 'member:*' THEN substr(?, 8) END)""",
          variables: [
            Variable.withString(mount.id),
            Variable.withString(mount.id),
            Variable.withString(mount.id),
            Variable.withString(mount.id),
            Variable.withString(mount.id),
          ],
        )
        .getSingleOrNull();
    final rangeKey = row?.readNullable<String>('k');
    if (row == null || rangeKey == null || rangeKey.isEmpty) return;
    final body = await CredentialVault.protect(jsonEncode(mount.portableCredentials()));
    await _db.customStatement(
      'INSERT INTO member_portable_credentials(scope,range_key,body,op,base_rev) VALUES(?,?,?,?,?) ON CONFLICT(scope,range_key) DO UPDATE SET body=excluded.body,op=excluded.op,base_rev=excluded.base_rev',
      [row.read<String>('scope'), rangeKey, body, newId(), row.read<int>('rev')],
    );
  });

  Future<void> updateScanFolders(String id, StorageMount merged) async {
    final table = _db.mounts;
    final row = await (_db.select(table)..where((m) => m.id.equals(id))).getSingle();
    final config = jsonDecode(row.configJson) as Map<String, dynamic>;
    for (final key in [
      MountKeys.includePaths,
      MountKeys.excludePaths,
      'reportedFolderSelection',
      'reportedDisplayName',
    ]) {
      if (merged.config.containsKey(key)) {
        config[key] = merged.config[key];
      } else {
        config.remove(key);
      }
    }
    await (_db.update(table)..where((m) => m.id.equals(id))).write(
      MountsCompanion(displayName: Value(merged.displayName), configJson: Value(jsonEncode(config))),
    );
  }

  /// Enroll a restored mount so newly scanned media can sync from this device.
  Future<void> registerScan(StorageMount mount) async {
    if (!mount.id.startsWith('member:') || !mount.canScanOnDevice) return;
    final source = mount.configString('accountSourceKey');
    if (source == null) return;
    await _db.customStatement(
      'INSERT OR IGNORE INTO member_mount_owners(local_id,scope,source_key,range_key) SELECT ?,scope,?,? FROM member_sync_active',
      [mount.id, source, mount.id.substring('member:'.length)],
    );
  }

  /// Replaces one secret without touching the rest of the row — used when a
  /// driver reports rotated credentials (Quark session cookie or OAuth tokens).
  Future<void> updateSecret(String id, String key, String value) => _db.transaction(() async {
    final mount = await get(id);
    if (mount == null) return;
    final nextSecrets = {...mount.secrets, key: value};
    final sealed = await CredentialVault.protect(jsonEncode(nextSecrets));
    await (_db.update(_db.mounts)..where((t) => t.id.equals(id))).write(MountsCompanion(secrets: Value(sealed)));
    final updated = mount.copyWith(secrets: nextSecrets);
    if (!updated.hasSyncableCredentials) return;
    final row = await _db
        .customSelect(
          """SELECT a.scope,
                    COALESCE(o.range_key, CASE WHEN ? GLOB 'member:*' THEN substr(?, 8) END) AS k,
                    COALESCE(r.rev, 0) AS rev
             FROM member_sync_active a
             LEFT JOIN member_mount_owners o ON o.scope=a.scope AND o.local_id=?
             LEFT JOIN member_sync_records r ON r.scope=a.scope AND r.kind='credential'
               AND r.k=COALESCE(o.range_key, CASE WHEN ? GLOB 'member:*' THEN substr(?, 8) END)""",
          variables: [
            Variable.withString(id),
            Variable.withString(id),
            Variable.withString(id),
            Variable.withString(id),
            Variable.withString(id),
          ],
        )
        .getSingleOrNull();
    final rangeKey = row?.readNullable<String>('k');
    if (row == null || rangeKey == null || rangeKey.isEmpty) return;
    final body = await CredentialVault.protect(jsonEncode(updated.portableCredentials()));
    await _db.customStatement(
      'INSERT INTO member_portable_credentials(scope,range_key,body,op,base_rev) VALUES(?,?,?,?,?) ON CONFLICT(scope,range_key) DO UPDATE SET body=excluded.body,op=excluded.op,base_rev=excluded.base_rev',
      [row.read<String>('scope'), rangeKey, body, newId(), row.read<int>('rev')],
    );
  });

  Future<bool> updateQuarkOptions(String id, {required bool autoIncrementalScan, bool recordSync = true}) =>
      _db.transaction(() async {
        final mount = await get(id);
        if (mount == null || mount.kind != StorageKind.quark) return false;
        final config = jsonEncode({...mount.config, MountKeys.autoIncrementalScan: autoIncrementalScan});
        await (_db.update(_db.mounts)..where((t) => t.id.equals(id))).write(MountsCompanion(configJson: Value(config)));
        await _db.customStatement(
          'UPDATE member_mount_owners SET synced_config_rev = config_rev '
          'WHERE local_id = ? AND synced_config_rev = config_rev - 1',
          [id],
        );
        if (recordSync) {
          await MemberScanStateStore(_db).recordAutoIncrementalToggle(
            mountId: id,
            rootFolderId: mount.configString(MountKeys.rootFolderId) ?? QuarkStorageDriver.defaultRootFolderId,
            enabled: autoIncrementalScan,
            updatedAtMs: clock.now().millisecondsSinceEpoch,
          );
        }
        return true;
      });

  Future<void> remove(String id) async {
    await (_db.delete(_db.mounts)..where((t) => t.id.equals(id))).go();
  }

  Future<List<StorageMount>> _decodeAll(List<MountRow> rows) async {
    final mounts = (await Future.wait(rows.map(_decode))).whereType<StorageMount>().toList();
    final ids = [
      for (final m in mounts)
        if (m.hasPortableCredentials && !m.id.startsWith('member:')) m.id,
    ];
    if (ids.isEmpty) return mounts;
    // A restored password is visible only while its member is active. The
    // independently saved guest credential stays in the original mount row.
    final cached = await _db.customSelect(
      '''SELECT o.local_id,c.body FROM member_mount_owners o JOIN member_portable_credentials c
         ON c.scope=o.scope AND c.range_key=o.range_key JOIN member_sync_active a ON a.scope=c.scope
         WHERE o.local_id IN (${List.filled(ids.length, '?').join(',')})''',
      variables: ids.map(Variable.withString).toList(),
    ).get();
    final overlay = {for (final r in cached) r.read<String>('local_id'): r.read<String>('body')};
    for (var i = 0; i < mounts.length; i++) {
      final m = mounts[i], body = overlay[m.id];
      if (body == null) continue;
      final clear = await CredentialVault.reveal(body);
      if (clear == null) continue;
      final value = jsonDecode(clear) as Map;
      mounts[i] = m.copyWith(
        config: {
          for (final e in m.config.entries)
            if (!StorageMount.connectionKeys.contains(e.key)) e.key: e.value,
          ...Map<String, dynamic>.from(value['config'] as Map),
        },
        secrets: Map<String, String>.from(value['secrets'] as Map),
      );
    }
    return mounts;
  }

  /// Returns null for rows written by a newer build with a driver this one
  /// does not know. A mount whose secrets cannot be decrypted is still
  /// returned, without them, so the user can re-enter the credentials.
  Future<StorageMount?> _decode(MountRow row) async {
    final kind = StorageKind.fromId(row.kind);
    if (kind == null) {
      appLogger.w('Skipping mount ${row.id} with unknown kind "${row.kind}"');
      return null;
    }

    var config = const <String, Object?>{};
    try {
      final decoded = jsonDecode(row.configJson);
      if (decoded is Map<String, dynamic>) config = decoded;
    } on FormatException {
      appLogger.w('Mount ${row.id} has unreadable config; using defaults');
    }

    var secrets = const <String, String>{};
    if (row.secrets.isNotEmpty) {
      final clear = await CredentialVault.reveal(row.secrets);
      if (clear == null) {
        appLogger.w('Mount ${row.id} secrets could not be decrypted');
      } else {
        try {
          final decoded = jsonDecode(clear);
          if (decoded is Map) {
            secrets = {
              for (final entry in decoded.entries)
                if (entry.key is String && entry.value is String) entry.key as String: entry.value as String,
            };
          }
        } on FormatException {
          appLogger.w('Mount ${row.id} has unreadable secrets');
        }
      }
    }

    return StorageMount(
      id: row.id,
      kind: kind,
      displayName: row.displayName,
      config: config,
      secrets: secrets,
      createdAt: DateTime.fromMillisecondsSinceEpoch(row.createdAt),
    );
  }
}
