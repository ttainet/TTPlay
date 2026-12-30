import 'dart:convert';
import 'package:drift/drift.dart';

import '../database/app_database.dart';
import '../services/credential_vault.dart';
import 'member_source_store.dart';
import 'media_document_schema.dart';

/// Keeps member-owned viewing state separate from the always-mounted device library.
/// The working tables are used by the player and by Drift subscriptions. Switching
/// a member replaces only those personal rows, never a device's files or mounts.
class LibraryAccountState {
  LibraryAccountState(this.db);

  final AppDatabase db;
  static const guest = 'guest';
  static const _tables = [
    'library_lists',
    'library_list_items',
    'work_watch_states',
    'library_user_states',
    'library_settings',
  ];

  static Future<void> createSchema(AppDatabase db) async {
    await MemberSourceStore.createSchema(db);
    await db.customStatement('CREATE TABLE IF NOT EXISTS account_library_scopes (scope TEXT PRIMARY KEY)');
    await db.customStatement(
      'CREATE TABLE IF NOT EXISTS cloud_catalog_items (item_id INTEGER PRIMARY KEY REFERENCES library_catalog_entries(id) ON DELETE CASCADE)',
    );
    await db.customStatement(
      'CREATE TABLE IF NOT EXISTS member_mount_owners (local_id TEXT PRIMARY KEY REFERENCES mounts(id) ON DELETE CASCADE, scope TEXT NOT NULL, source_key TEXT, range_key TEXT, config_rev INTEGER NOT NULL DEFAULT 0, synced_config_rev INTEGER NOT NULL DEFAULT -1)',
    );
    await db.customStatement(
      'CREATE TABLE IF NOT EXISTS member_library_device(singleton INTEGER PRIMARY KEY CHECK(singleton=1), id TEXT NOT NULL)',
    );
    await db.customStatement(
      'CREATE TABLE IF NOT EXISTS member_portable_credentials(scope TEXT NOT NULL, range_key TEXT NOT NULL, body TEXT NOT NULL, op TEXT, base_rev INTEGER NOT NULL DEFAULT 0,PRIMARY KEY(scope,range_key))',
    );
    await db.customStatement(
      """CREATE TRIGGER IF NOT EXISTS member_source_updated AFTER UPDATE OF display_name,kind,config_json,secrets ON mounts
      BEGIN UPDATE member_mount_owners SET config_rev=config_rev+1 WHERE local_id=NEW.id; END""",
    );
    await db.customStatement(
      'CREATE TABLE IF NOT EXISTS guest_import_owner (singleton INTEGER PRIMARY KEY, scope TEXT NOT NULL)',
    );
    await db.customStatement(
      'CREATE TABLE IF NOT EXISTS member_sync_outbox (scope TEXT NOT NULL,kind TEXT NOT NULL,k TEXT NOT NULL,op TEXT NOT NULL,body TEXT NOT NULL,base_rev INTEGER NOT NULL,failure TEXT, PRIMARY KEY(scope,kind,k))',
    );
    await db.customStatement(
      'CREATE TABLE IF NOT EXISTS member_watch_revisions (scope TEXT NOT NULL,k TEXT NOT NULL,rev INTEGER NOT NULL,PRIMARY KEY(scope,k))',
    );
    await db.customStatement(
      'CREATE TABLE IF NOT EXISTS member_sync_active (singleton INTEGER PRIMARY KEY CHECK(singleton=1), scope TEXT NOT NULL)',
    );
    await db.customStatement(
      """CREATE TRIGGER IF NOT EXISTS member_mount_created AFTER INSERT ON mounts
      WHEN NEW.id NOT GLOB 'member:*' AND NEW.id NOT GLOB 'cloud:*'
      BEGIN INSERT OR IGNORE INTO member_mount_owners(local_id,scope) SELECT NEW.id,scope FROM member_sync_active; END""",
    );
    await db.customStatement(
      'CREATE TABLE IF NOT EXISTS member_sync_records (scope TEXT NOT NULL,kind TEXT NOT NULL,k TEXT NOT NULL,rev INTEGER NOT NULL DEFAULT 0,applied_rev INTEGER NOT NULL DEFAULT 0,local_digest TEXT,body TEXT,dirty INTEGER NOT NULL DEFAULT 0,PRIMARY KEY(scope,kind,k))',
    );
    await db.customStatement(
      'CREATE TABLE IF NOT EXISTS member_sync_cursor (scope TEXT PRIMARY KEY,rev INTEGER NOT NULL)',
    );
    await createMediaSchema(db);
    for (final table in _tables) {
      await db.customStatement("CREATE TABLE IF NOT EXISTS scoped_$table AS SELECT '' AS scope, * FROM $table WHERE 0");
      await db.customStatement('CREATE INDEX IF NOT EXISTS idx_scoped_${table}_owner ON scoped_$table(scope)');
    }
  }

  String _filter(String table) => table == 'library_settings' ? "(key GLOB 'kv:*' OR key GLOB 'cloud-list-*')" : '1';

  Future<void> _protectPending(String scope, {required bool lock}) async {
    if (scope == guest) return;
    final rows = await db
        .customSelect('SELECT op,body FROM member_sync_outbox WHERE scope=?', variables: [Variable.withString(scope)])
        .get();
    for (final row in rows) {
      final body = row.read<String>('body');
      if (CredentialVault.isProtected(body) == lock) continue;
      final value = lock ? await CredentialVault.protect(body) : await CredentialVault.reveal(body);
      if (value == null) throw StateError('本机待传记录无法解锁');
      await db.customStatement('UPDATE member_sync_outbox SET body=? WHERE scope=? AND op=?', [
        value,
        scope,
        row.read<String>('op'),
      ]);
    }
  }

  Future<int> pruneEmptyProjectedItems() async {
    return db.transaction(() async {
      final deletedLeafs = await db.customUpdate(
        "DELETE FROM library_catalog_entries WHERE id IN (SELECT item_id FROM cloud_catalog_items) AND kind IN ('movie', 'episode') AND NOT EXISTS "
        "(SELECT 1 FROM library_files f WHERE f.item_id = library_catalog_entries.id AND f.role = 'video') "
        "AND NOT EXISTS(SELECT 1 FROM library_source_bindings b WHERE b.item_id=library_catalog_entries.id)",
        updates: {db.libraryItems},
        updateKind: UpdateKind.delete,
      );
      final deletedSeasons = await db.customUpdate(
        "DELETE FROM library_catalog_entries WHERE id IN (SELECT item_id FROM cloud_catalog_items) AND kind = 'season' AND NOT EXISTS "
        '(SELECT 1 FROM library_catalog_entries c WHERE c.parent_id = library_catalog_entries.id)',
        updates: {db.libraryItems},
        updateKind: UpdateKind.delete,
      );
      final deletedShows = await db.customUpdate(
        "DELETE FROM library_catalog_entries WHERE id IN (SELECT item_id FROM cloud_catalog_items) AND kind = 'show' AND NOT EXISTS "
        '(SELECT 1 FROM library_catalog_entries c WHERE c.parent_id = library_catalog_entries.id)',
        updates: {db.libraryItems},
        updateKind: UpdateKind.delete,
      );
      return deletedLeafs + deletedSeasons + deletedShows;
    });
  }

  Future<void> save(String scope) async {
    await _protectPending(scope, lock: true);
    for (final table in _tables) {
      await db.customStatement('DELETE FROM scoped_$table WHERE scope = ?', [scope]);
      await db.customStatement('INSERT INTO scoped_$table SELECT ?, * FROM $table WHERE ${_filter(table)}', [scope]);
    }
    await db.customStatement('INSERT OR IGNORE INTO account_library_scopes VALUES (?)', [scope]);
  }

  Future<bool> has(String scope) async =>
      await db
          .customSelect('SELECT 1 FROM account_library_scopes WHERE scope = ?', variables: [Variable.withString(scope)])
          .getSingleOrNull() !=
      null;

  Future<void> restore(String scope) async {
    await _protectPending(scope, lock: false);
    for (final table in _tables.reversed) {
      await db.customStatement('DELETE FROM $table WHERE ${_filter(table)}');
    }
    for (final table in _tables) {
      final info = await db.customSelect('PRAGMA table_info($table)').get();
      final columns = info.map((row) => '"${row.read<String>('name')}"').join(',');
      final filter = switch (table) {
        'library_user_states' || 'library_list_items' => ' AND item_id IN (SELECT id FROM library_catalog_entries)',
        _ => '',
      };
      await db.customStatement(
        'INSERT INTO $table ($columns) SELECT $columns FROM scoped_$table WHERE scope = ?$filter',
        [scope],
      );
    }
    db.markTablesUpdated([
      db.libraryLists,
      db.libraryListItems,
      db.workWatchStates,
      db.libraryUserStates,
      db.librarySettings,
    ]);
  }

  Future<void> removeCloudCatalog() async {
    final originals = await db.customSelect('''SELECT m.id,m.config_json,m.display_name FROM mounts m
      JOIN member_mount_owners o ON o.local_id=m.id JOIN member_sync_active a ON a.scope=o.scope
      WHERE m.id NOT GLOB 'member:*' ''').get();
    for (final row in originals) {
      final config = jsonDecode(row.read<String>('config_json')) as Map<String, dynamic>;
      final selection = config.remove('reportedFolderSelection') as Map?;
      if (selection == null) continue;
      final name = config.remove('reportedDisplayName') ?? row.data['display_name'];
      for (final (key, field) in [
        ('includePaths', 'includes'),
        ('excludePaths', 'excludes'),
        ('musicIncludePaths', 'musicIncludes'),
      ]) {
        final paths = (selection[field] as List?) ?? const [];
        if (paths.isEmpty) {
          config.remove(key);
        } else {
          config[key] = paths;
        }
      }
      await db.customStatement('UPDATE mounts SET config_json=?,display_name=? WHERE id=?', [
        jsonEncode(config),
        name,
        row.data['id'],
      ]);
    }
    await db.customUpdate(
      "DELETE FROM mounts WHERE id GLOB 'cloud:*' OR id GLOB 'member:*'",
      updates: {db.mounts, db.libraryFiles},
    );
    // Keep a projected title and its ancestors if this device subsequently
    // acquired a local file for it. Local titles never need reconstructing.
    await db.customUpdate(
      '''
      WITH RECURSIVE keep(id) AS (
        SELECT item_id FROM library_files WHERE item_id IS NOT NULL
        UNION SELECT item_id FROM library_source_bindings
        UNION SELECT i.parent_id FROM library_catalog_entries i JOIN keep ON i.id=keep.id WHERE i.parent_id IS NOT NULL
        UNION SELECT i.show_id FROM library_catalog_entries i JOIN keep ON i.id=keep.id WHERE i.show_id IS NOT NULL
      ) DELETE FROM library_catalog_entries WHERE id IN (SELECT item_id FROM cloud_catalog_items)
        AND id NOT IN (SELECT id FROM keep)
    ''',
      updates: {db.libraryItems, db.libraryListItems, db.libraryWorkBindings, db.libraryUserStates},
    );
    await db.customStatement(
      'UPDATE member_media_links SET needs_apply=1 WHERE scope IN (SELECT scope FROM member_sync_active)',
    );
    await db.customStatement('DELETE FROM cloud_catalog_items');
    await db.customStatement(
      'UPDATE member_sync_records SET dirty=1 WHERE body IS NOT NULL AND scope IN (SELECT scope FROM member_sync_active)',
    );
    await db.customStatement('DELETE FROM member_known_files WHERE scope IN (SELECT scope FROM member_sync_active)');
    await db.customStatement(
      'DELETE FROM member_known_files_meta WHERE scope IN (SELECT scope FROM member_sync_active)',
    );
    await db.customStatement('DELETE FROM member_scan_states WHERE scope IN (SELECT scope FROM member_sync_active)');
    await db.customUpdate(
      "DELETE FROM library_settings WHERE key GLOB 'cloud-projection-seq:*'",
      updates: {db.librarySettings},
    );
  }
}
