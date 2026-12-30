import 'dart:convert';
import 'dart:collection';
import 'dart:math' as math;

import 'package:drift/drift.dart';
import 'package:collection/collection.dart';
import '../database/app_database.dart';
import '../library/deterministic_keys.dart';
import '../library/library_repository.dart';
import '../library/media_classifier.dart';
import '../library/media_document_schema.dart';
import '../library/media_name_parser.dart';
import '../library/member_scan_state_store.dart';
import '../library/member_source_store.dart';
import '../library/scrapers/server_music_metadata_provider.dart';
import '../services/credential_vault.dart';
import '../storage/drivers/quark_storage_driver.dart';
import '../storage/mount_manager.dart';
import '../storage/storage_mount.dart';
import '../storage/storage_path.dart';
import '../utils/app_logger.dart';
import 'cloud_api_client.dart';
import 'cloud_keyring.dart';

part 'member_media_documents.dart';
part 'member_music_documents.dart';

/// Account sources, credentials, and movie/show documents.
/// A persisted digest suppresses unchanged uploads, including a retry whose
/// acknowledgement was lost. Server revisions arbitrate competing edits.
class MemberLibrarySync {
  MemberLibrarySync(this.db, this.mounts, this.api, this.scope, this.device, this.key);
  final AppDatabase db;
  final MountManager mounts;
  final CloudApiClient api;
  final String scope, device;
  final Uint8List key;
  static const _equality = DeepCollectionEquality();
  static const endpoint = '/api/v1/account/library';
  Future<void>? _running;
  bool _pendingConfigRefresh = false;
  bool _closed = false;
  bool changed = false;
  bool scanStateUpdatedFromRemote = false;
  DateTime? lastRemoteScanStateAt;
  String? lastMatchConflict;

  Future<void> run({bool refreshConfig = false}) {
    if (refreshConfig) _pendingConfigRefresh = true;
    return _running ??= _drainRuns().whenComplete(() => _running = null);
  }

  Future<void> _drainRuns() async {
    changed = false;
    scanStateUpdatedFromRemote = false;
    while (true) {
      final wantConfig = _pendingConfigRefresh;
      _pendingConfigRefresh = false;
      await _run(refreshConfig: wantConfig);
      if (!_pendingConfigRefresh) break;
    }
  }

  Future<void> close() async {
    _closed = true;
    try {
      await _running;
    } catch (_) {
      /* A disconnected request can be retried on the next login. */
    }
  }

  void _check() {
    if (_closed) throw StateError('Account session closed');
  }

  String _hash(Object value) => CloudKeyring.computeIdentityKey(key, jsonEncode([scope, value]));
  String _aad(String kind, String id) => 'account-library:v1:$scope:$kind:$id';
  Future<List<QueryRow>> _rows(String sql, [List<String> args = const []]) =>
      db.customSelect(sql, variables: args.map(Variable.withString).toList()).get();

  Future<void> _run({bool refreshConfig = false}) async {
    _check();
    await db.customStatement('INSERT OR IGNORE INTO member_library_device VALUES(1,?)', [device]);
    final originDevice = (await _rows(
      'SELECT id FROM member_library_device WHERE singleton=1',
    )).single.read<String>('id');
    final owners = await _rows('SELECT * FROM member_mount_owners WHERE scope=? AND config_rev!=synced_config_rev', [
      scope,
    ]);
    final edits = await _rows(
      'SELECT range_key,body,op,base_rev FROM member_portable_credentials WHERE scope=? AND op IS NOT NULL',
      [scope],
    );
    final cache = <String, QueryRow>{
      if (owners.isNotEmpty || edits.isNotEmpty)
        for (final row in await _rows(
          "SELECT kind,k,rev,local_digest FROM member_sync_records WHERE scope=? AND kind IN ('mount','range','folder','credential')",
          [scope],
        ))
          '${row.data['kind']}:${row.data['k']}': row,
    };
    await _pull();
    final pending = <Map<String, dynamic>>[];
    Future<void> offer(String kind, String id, Map<String, dynamic> payload, {String? edit, int? base}) async {
      final digest = _hash([kind, id, payload]);
      final row = cache['$kind:$id'];
      if (edit == null && row?.data['local_digest'] == digest) return;
      pending.add({
        'kind': kind,
        'key': id,
        'digest': digest,
        'revision': base ?? row?.data['rev'] ?? 0,
        'ciphertext': await CloudKeyring.encryptCredentialJson(masterKey: key, payload: payload, aad: _aad(kind, id)),
        '_edit': ?edit,
      });
    }

    final editedCredentials = <String>{};
    for (final edit in edits) {
      final clear = await CredentialVault.reveal(edit.read<String>('body'));
      if (clear == null) throw StateError('本机凭据修改无法解锁');
      final rangeKey = edit.read<String>('range_key');
      editedCredentials.add(rangeKey);
      await offer(
        'credential',
        rangeKey,
        jsonDecode(clear) as Map<String, dynamic>,
        edit: edit.read<String>('op'),
        base: edit.read<int>('base_rev'),
      );
    }
    for (final owner in owners) {
      _check();
      final m = await mounts.registry.get(owner.read<String>('local_id'));
      if (m == null) continue;
      var source = owner.readNullable<String>('source_key');
      var authenticatedUid = m.kind == StorageKind.quark ? DeterministicKeys.extractQuarkUid(m) : null;
      if (m.kind == StorageKind.webdav || m.kind == StorageKind.smb || m.kind == StorageKind.oauthDrive) {
        source = _hash(['source', DeterministicKeys.canonicalSourceKey(m)]);
      }
      if (m.kind == StorageKind.quark && authenticatedUid != null) {
        source = _hash([
          'source',
          ['quark', authenticatedUid],
        ]);
      }
      if (source == null) {
        Object origin = [originDevice, m.id];
        if (m.kind == StorageKind.quark) {
          final driver = authenticatedUid == null && m.secret(MountKeys.secretCookie) != null
              ? mounts.driverFor(m)
              : null;
          if (driver is QuarkStorageDriver) {
            try {
              final uid = (await driver.accountInfo()).uid;
              if (uid != null && uid.trim().isNotEmpty && uid != '0') {
                authenticatedUid = uid;
                origin = ['quark', uid];
              }
            } catch (_) {
              /* Independent sources remain distinct without a verified account. */
            }
          }
        }
        source = _hash(['source', origin]);
      }
      final range = _hash([
        'range',
        source,
        m.kind == StorageKind.quark
            ? m.configString(MountKeys.rootFolderId) ?? '0'
            : m.kind == StorageKind.smb
            ? m.configString(MountKeys.rootPath) ?? '/'
            : '/',
      ]);
      await db.customStatement('UPDATE member_mount_owners SET source_key=?,range_key=? WHERE local_id=? AND scope=?', [
        source,
        range,
        m.id,
        scope,
      ]);
      final restored = m.id.startsWith('member:');
      if (!restored || m.config.containsKey('editedName')) {
        await offer('mount', source, {
          'kind': m.kind.id,
          'name': m.displayName,
          if (m.kind == StorageKind.local) 'origin_device': originDevice,
          if (m.kind == StorageKind.quark) 'account_uid': ?authenticatedUid,
        });
      }
      if (!restored) {
        final config = <String, dynamic>{
          if (m.kind == StorageKind.oauthDrive)
            for (final k in [
              MountKeys.driveProvider,
              MountKeys.driveServer,
              MountKeys.driveAccount,
              MountKeys.driveAccountLabel,
              MountKeys.driveRoot,
              MountKeys.driveFolder,
            ])
              if (m.config[k] != null) k: m.config[k],
          for (final k in [MountKeys.rootFolderId, MountKeys.rootFolderPath, MountKeys.quarkMode])
            if (m.kind == StorageKind.quark && m.config[k] != null) k: m.config[k],
          if (m.kind == StorageKind.local && m.hasMusicScope) MountKeys.localContentType: MountContentTypes.music,
        };
        await offer('range', range, {'source': source, 'kind': m.kind.id, 'config': config});
      }
      final contribution = m.config['reportedFolderSelection'] as Map?;
      if (m.kind != StorageKind.local && (!restored || contribution != null)) {
        final selection = contribution ?? m.folderSelection;
        final includes = List<String>.from(selection['includes'] as List? ?? const []);
        final excludes = List<String>.from(selection['excludes'] as List? ?? const []);
        final musicIncludes = List<String>.from(selection['musicIncludes'] as List? ?? const []);
        await offer('folder', _hash(['folders', range, originDevice]), {
          'range': range,
          'includes': includes.isEmpty && musicIncludes.isEmpty ? ['/'] : (includes..sort()),
          'excludes': excludes.isEmpty ? <String>[] : (excludes..sort()),
          if (musicIncludes.isNotEmpty) 'music_includes': musicIncludes..sort(),
        });
      }
      if (!restored && m.hasSyncableCredentials && !editedCredentials.contains(range)) {
        final credPayload = m.portableCredentials();
        if (m.kind == StorageKind.quark && authenticatedUid != null) {
          final secretsMap = credPayload['secrets'] as Map<String, dynamic>;
          secretsMap['verifiedAccountUid'] ??= authenticatedUid;
        }
        await offer('credential', range, credPayload);
      }
    }
    for (var i = 0; i < pending.length; i += 100) {
      _check();
      final batch = pending.skip(i).take(100).toList();
      final reply = await api.postJson(
        endpoint,
        body: {
          'items': [for (final v in batch) Map.of(v)..remove('_edit')],
        },
      );
      final acks = reply['acks'] as List;
      if (acks.length != batch.length) throw const FormatException('Incomplete configuration acknowledgement');
      _check();
      await db.transaction(() async {
        for (var j = 0; j < batch.length; j++) {
          final v = batch[j];
          if (v['_edit'] != null) {
            await db.customStatement(
              'UPDATE member_portable_credentials SET op=NULL WHERE scope=? AND range_key=? AND op=?',
              [scope, v['key'], v['_edit']],
            );
          }
          if (v['_edit'] != null) {
            await db.customStatement(
              "UPDATE member_sync_records SET dirty=1 WHERE scope=? AND kind='credential' AND k=?",
              [scope, v['key']],
            );
          }
          await db.customStatement(
            'INSERT INTO member_sync_records(scope,kind,k,local_digest) VALUES(?,?,?,?) ON CONFLICT(scope,kind,k) DO UPDATE SET local_digest=excluded.local_digest',
            [scope, v['kind'], v['key'], v['digest']],
          );
        }
      });
    }
    for (final owner in owners) {
      await db.customStatement('UPDATE member_mount_owners SET synced_config_rev=? WHERE scope=? AND local_id=?', [
        owner.data['config_rev'],
        scope,
        owner.data['local_id'],
      ]);
    }
    final sourcesUploaded = await _pushSourceEdits();
    if (pending.isNotEmpty || sourcesUploaded) await _pull();
    if (refreshConfig) await _pullConfig();
    await _project(reconcileConfig: refreshConfig);
    await _syncDocuments();
    await _projectMediaLinks();
    await _syncScanStates(reconcileConfig: refreshConfig);
    await _syncMusicDocuments(reconcileConfig: refreshConfig);
  }

  Future<void> _pullConfig() async {
    var cursor = 0;
    while (true) {
      _check();
      final response = await api.getJson(endpoint, query: {'after': '$cursor', 'scope': 'config'});
      final supportsConfigScope = response['scope'] == 'config';
      final page = response['items'] as List;
      if (page.isEmpty) break;
      _check();
      await db.transaction(() async {
        for (final r in page.cast<Map<String, dynamic>>()) {
          final rev = r['revision'] as int;
          if (rev <= cursor) throw const FormatException('Invalid library config cursor');
          cursor = rev;
          final kind = r['kind'] as String?;
          if (kind == null || kind == 'media') continue;
          await db.customStatement(
            '''INSERT INTO member_sync_records(scope,kind,k,rev,body,local_digest,dirty)
               VALUES(?,?,?,?,?,?,1)
               ON CONFLICT(scope,kind,k) DO UPDATE SET
                 rev=excluded.rev,
                 body=excluded.body,
                 local_digest=COALESCE(member_sync_records.local_digest,excluded.local_digest),
                 dirty=CASE
                   WHEN member_sync_records.dirty=1
                     OR member_sync_records.rev!=excluded.rev
                     OR member_sync_records.body IS NOT excluded.body
                   THEN 1
                   ELSE 0
                 END
               WHERE excluded.rev >= member_sync_records.rev''',
            [scope, kind, r['key'], rev, r['deleted'] == true ? null : r['ciphertext'], r['digest']],
          );
        }
      });
      if (!supportsConfigScope || (response['more'] != true && page.length < 100)) break;
    }
  }

  Future<bool> _pull() async {
    var cursor =
        (await _rows('SELECT rev FROM member_sync_cursor WHERE scope=?', [scope])).firstOrNull?.read<int>('rev') ?? 0;
    final initialCursor = cursor;
    bool? hasScans;
    while (true) {
      _check();
      final response = await api.getJson(endpoint, query: {'after': '$cursor'});
      final page = response['items'] as List;
      if (page.isEmpty) break;
      _check();
      await db.transaction(() async {
        for (final r in page.cast<Map<String, dynamic>>()) {
          final rev = r['revision'] as int;
          if (rev <= cursor) throw const FormatException('Invalid library cursor');
          cursor = rev;
          if (r['kind'] == 'media') {
            if (r['deleted'] != true) {
              final doc = await CloudKeyring.decryptCredentialJson(
                masterKey: key,
                ciphertextB64: r['ciphertext'] as String,
                aad: _aad('media', r['key'] as String),
                compressed: true,
              );
              final media = _MediaDocument.decode(doc);
              if (_hash(['media', media.id]) != r['key']) throw const FormatException('Invalid media identity');
              hasScans ??= (await _rows('SELECT 1 FROM member_media_observed WHERE scope=? LIMIT 1', [
                scope,
              ])).isNotEmpty;
              await _installDocument(media, rev, localScans: hasScans!);
            }
            continue;
          }
          await db.customStatement(
            'INSERT INTO member_sync_records(scope,kind,k,rev,body,local_digest,dirty) VALUES(?,?,?,?,?,?,1) ON CONFLICT(scope,kind,k) DO UPDATE SET rev=excluded.rev,body=excluded.body,local_digest=COALESCE(member_sync_records.local_digest,excluded.local_digest),dirty=1',
            [scope, r['kind'], r['key'], rev, r['deleted'] == true ? null : r['ciphertext'], r['digest']],
          );
        }
        await db.customStatement('INSERT OR REPLACE INTO member_sync_cursor VALUES(?,?)', [scope, cursor]);
      });
      if (response['more'] != true && page.length < 100) break;
    }
    if (cursor != initialCursor) db.markTablesUpdated([db.libraryItems]);
    return cursor != initialCursor;
  }

  Future<bool> _pushSourceEdits() async {
    // Snapshot the pending operations. An edit made during a request retains
    // its own op and will be sent against the revision received on this pull.
    final edits = await _rows('SELECT * FROM member_source_configs WHERE scope=? AND op IS NOT NULL', [scope]);
    for (var start = 0; start < edits.length; start += 32) {
      _check();
      final page = edits.skip(start).take(32).toList();
      final items = <Map<String, dynamic>>[];
      for (final row in page) {
        final kind = row.read<String>('kind'), id = row.read<String>('id');
        final k = _hash([kind, id]);
        final sealed = row.readNullable<String>('body');
        final clear = sealed == null ? null : await CredentialVault.reveal(sealed);
        if (sealed != null && clear == null) throw StateError('媒体源配置无法解锁');
        final payload = clear == null ? null : jsonDecode(clear) as Map<String, dynamic>;
        final observed = row.read<int>('revision');
        items.add({
          'kind': kind,
          'key': k,
          'revision': observed,
          'digest': _hash([kind, id, payload]),
          if (payload == null)
            'deleted': true
          else
            'ciphertext': await CloudKeyring.encryptCredentialJson(
              masterKey: key,
              payload: payload,
              aad: _aad(kind, k),
            ),
        });
      }
      final response = await api.postJson(endpoint, body: {'items': items});
      final receipts = response['acks'] as List;
      if (receipts.length != page.length) throw const FormatException('Incomplete source acknowledgement');
      _check();
      await db.transaction(() async {
        for (var i = 0; i < page.length; i++) {
          final row = page[i], receipt = receipts[i];
          if (receipt is! Map || receipt['applied'] is! bool || receipt['revision'] is! int) {
            throw const FormatException('Invalid source acknowledgement');
          }
          await db.customStatement(
            '''UPDATE member_source_configs SET server_key=?,
            op=CASE WHEN op=? THEN NULL ELSE op END
            WHERE scope=? AND kind=? AND id=?''',
            [items[i]['key'], row.data['op'], scope, row.data['kind'], row.data['id']],
          );
          await db.customStatement('UPDATE member_sync_records SET dirty=1 WHERE scope=? AND kind=? AND k=?', [
            scope,
            row.data['kind'],
            items[i]['key'],
          ]);
        }
      });
    }
    return edits.isNotEmpty;
  }

  Future<bool> _projectSources({bool reconcileAll = false}) async {
    var mutated = false;
    await db.transaction(() async {
      final rows = await _rows(
        reconcileAll
            ? "SELECT * FROM member_sync_records WHERE scope=? AND kind IN ('connection','iptv')"
            : "SELECT * FROM member_sync_records WHERE scope=? AND kind IN ('connection','iptv') AND dirty=1",
        [scope],
      );
      for (final row in rows) {
        _check();
        final kind = row.read<String>('kind'), k = row.read<String>('k'), rev = row.read<int>('rev');
        final isDirty = row.read<int>('dirty') == 1;
        if (row.data['body'] == null) {
          final existing = (await _rows(
            'SELECT body,op,revision FROM member_source_configs WHERE scope=? AND kind=? AND server_key=?',
            [scope, kind, k],
          )).firstOrNull;
          if (existing != null) {
            final existingRev = existing.read<int>('revision');
            final existingBody = existing.readNullable<String>('body');
            final existingOp = existing.readNullable<String>('op');
            if (existingRev != rev || (existingOp == null && existingBody != null)) {
              await db.customStatement(
                '''UPDATE member_source_configs SET revision=?,
                body=CASE WHEN op IS NULL THEN NULL ELSE body END WHERE scope=? AND kind=? AND server_key=?''',
                [rev, scope, kind, k],
              );
              if (existingOp == null && existingBody != null) mutated = true;
            }
          }
        } else {
          final payload = await _open(row), id = payload['id'] as String;
          if (_hash([kind, id]) != k) throw const FormatException('Invalid source identity');
          final existing = (await _rows(
            'SELECT body,op,server_key,revision FROM member_source_configs WHERE scope=? AND kind=? AND id=?',
            [scope, kind, id],
          )).firstOrNull;
          final clearJson = jsonEncode(payload);
          var alreadyUpToDate = false;
          if (existing != null &&
              existing.read<int>('revision') == rev &&
              existing.readNullable<String>('server_key') == k) {
            if (existing.readNullable<String>('op') != null) {
              alreadyUpToDate = true;
            } else {
              final existingSealed = existing.readNullable<String>('body');
              if (existingSealed != null && await CredentialVault.reveal(existingSealed) == clearJson) {
                alreadyUpToDate = true;
              }
            }
          }
          if (!alreadyUpToDate) {
            final body = await CredentialVault.protect(clearJson);
            await db.customStatement(
              '''INSERT INTO member_source_configs(scope,kind,id,body,server_key,revision)
              VALUES(?,?,?,?,?,?) ON CONFLICT(scope,kind,id) DO UPDATE SET revision=excluded.revision,
              server_key=excluded.server_key,body=CASE WHEN op IS NULL THEN excluded.body ELSE member_source_configs.body END''',
              [scope, kind, id, body, k, rev],
            );
            if (existing == null || existing.readNullable<String>('op') == null) {
              mutated = true;
            }
          }
        }
        if (isDirty) {
          await db.customStatement('UPDATE member_sync_records SET dirty=0 WHERE scope=? AND kind=? AND k=?', [
            scope,
            kind,
            k,
          ]);
        }
      }
      if (mutated) MemberSourceStore(db).notify();
    });
    return mutated;
  }

  Future<Map<String, dynamic>> _open(QueryRow row) => CloudKeyring.decryptCredentialJson(
    masterKey: key,
    ciphertextB64: row.read<String>('body'),
    aad: _aad(row.read<String>('kind'), row.read<String>('k')),
  );
  Future<void> _project({bool reconcileConfig = false}) async {
    final dirty = await _rows('SELECT kind FROM member_sync_records WHERE scope=? AND dirty=1 GROUP BY kind', [scope]);
    final missingMountProjection = (await _rows(
      """SELECT 1 FROM member_sync_records r
         WHERE r.scope=? AND r.kind='range' AND r.body IS NOT NULL
           AND NOT EXISTS (SELECT 1 FROM mounts m WHERE m.id = 'member:' || r.k)
           AND NOT EXISTS (
             SELECT 1 FROM member_mount_owners o JOIN mounts m ON m.id=o.local_id
             WHERE o.scope=? AND o.range_key=r.k AND m.kind='local'
           )
         LIMIT 1""",
      [scope, scope],
    )).isNotEmpty;
    if (dirty.isEmpty && !reconcileConfig && !missingMountProjection) return;
    _check();
    final kinds = dirty.map((r) => r.read<String>('kind')).toSet();
    var mutated = false;
    if (reconcileConfig || kinds.contains('iptv') || kinds.contains('connection')) {
      mutated |= await _projectSources(reconcileAll: reconcileConfig);
    }
    if (reconcileConfig ||
        missingMountProjection ||
        kinds.any((k) => k == 'mount' || k == 'range' || k == 'folder' || k == 'credential')) {
      final rows = await _rows(
        "SELECT * FROM member_sync_records WHERE scope=? AND kind IN ('mount','range','folder','credential')",
        [scope],
      );
      final byType = <String, Map<String, Map<String, dynamic>>>{};
      for (final row in rows) {
        if (row.data['body'] == null) continue;
        (byType[row.read<String>('kind')] ??= {})[row.read<String>('k')] = await _open(row);
      }
      final activeRanges = {
        for (final entry in (byType['range'] ?? {}).entries)
          if (byType['mount']?.containsKey(entry.value['source']) == true) 'member:${entry.key}',
      };
      final existingMounts = await _rows("SELECT id FROM mounts WHERE id GLOB 'member:*'");
      for (final previous in existingMounts) {
        final id = previous.read<String>('id');
        if (!activeRanges.contains(id)) {
          await mounts.dropCachedDriver(id);
          await mounts.registry.remove(id);
          mutated = true;
        }
      }
      final owned = {
        for (final r in await _rows(
          "SELECT range_key,local_id FROM member_mount_owners WHERE scope=? AND local_id NOT GLOB 'member:*'",
          [scope],
        ))
          r.data['range_key']: r.read<String>('local_id'),
      };
      final skippedRecords = <String>{};
      for (final mountEntry in (byType['mount'] ?? {}).entries) {
        if (StorageKind.fromId(mountEntry.value['kind'] as String) == null) {
          skippedRecords.add('mount:${mountEntry.key}');
        }
      }
      for (final e in (byType['range'] ?? {}).entries) {
        final range = e.value, sourceKey = range['source'] as String?, source = byType['mount']?[sourceKey];
        if (source == null) continue;
        final kind = StorageKind.fromId(source['kind'] as String);
        if (kind == null) {
          if (sourceKey != null) skippedRecords.add('mount:$sourceKey');
          skippedRecords.add('range:${e.key}');
          skippedRecords.add('credential:${e.key}');
          for (final folderEntry in (byType['folder'] ?? {}).entries) {
            if (folderEntry.value['range'] == e.key) {
              skippedRecords.add('folder:${folderEntry.key}');
            }
          }
          continue;
        }
        final credential = byType['credential']?[e.key];
        final id = 'member:${e.key}';
        final existing = await mounts.registry.get(id);
        final original = owned[e.key] == null ? null : await mounts.registry.get(owned[e.key]!);
        // Keep the original mounted source independent. On this device the
        // account mirror only supplies versions absent from the local index.
        if (original != null && kind == StorageKind.local) continue;
        if (original != null) {
          if (original.hasPortableCredentials &&
              credential != null &&
              !_equality.equals(original.portableCredentials(), credential)) {
            final sealed = await CredentialVault.protect(jsonEncode(credential));
            await db.customStatement(
              'INSERT INTO member_portable_credentials(scope,range_key,body) VALUES(?,?,?) ON CONFLICT(scope,range_key) DO UPDATE SET body=excluded.body WHERE member_portable_credentials.op IS NULL',
              [scope, e.key, sealed],
            );
            await mounts.dropCachedDriver(original.id);
            mutated = true;
          }
        }
        final folders = byType['folder']?.values.where((f) => f['range'] == e.key).toList() ?? [];
        final includes = {for (final f in folders) ...((f['includes'] as List?) ?? const []).cast<String>()};
        final musicIncludes = {
          for (final f in folders) ...((f['music_includes'] as List?) ?? const []).cast<String>(),
        };
        final excludes = folders.isEmpty
            ? <String>{}
            : folders.map((f) => ((f['excludes'] as List?) ?? const []).cast<String>().toSet()).reduce((a, b) => a.intersection(b));
        final config = <String, Object?>{
          'accountSourceKey': range['source'],
          'reportedFolderSelection': ?existing?.config['reportedFolderSelection'],
          if (original != null) 'originalMountId': original.id,
          if (kind == StorageKind.local) 'originDevice': ?source['origin_device'],
          if (kind == StorageKind.local) MountKeys.rootPath: ?existing?.config[MountKeys.rootPath],
          if (kind == StorageKind.quark) 'linkedQuarkUid': ?source['account_uid'],
          if (kind == StorageKind.quark && existing?.config.containsKey(MountKeys.autoIncrementalScan) == true)
            MountKeys.autoIncrementalScan: existing!.config[MountKeys.autoIncrementalScan],
          ...Map<String, dynamic>.from(range['config'] as Map),
          if (includes.isNotEmpty && !includes.contains('/')) MountKeys.includePaths: includes.toList()..sort(),
          if (musicIncludes.isNotEmpty) MountKeys.musicIncludePaths: musicIncludes.toList()..sort(),
          if (excludes.isNotEmpty) MountKeys.excludePaths: excludes.toList()..sort(),
          ...?(credential?['config'] as Map?)?.cast<String, Object?>(),
        };
        if (original != null) {
          // Show the account union but report only the directories selected here.
          final merged = original.copyWith(
            displayName: source['name'] as String,
            config: {
              for (final entry in original.config.entries)
                if (entry.key != MountKeys.includePaths &&
                    entry.key != MountKeys.musicIncludePaths &&
                    entry.key != MountKeys.excludePaths &&
                    entry.key != 'reportedFolderSelection')
                  entry.key: entry.value,
              'reportedDisplayName': original.config['reportedDisplayName'] ?? original.displayName,
              'reportedFolderSelection': original.config['reportedFolderSelection'] ?? original.folderSelection,
              MountKeys.includePaths: ?config[MountKeys.includePaths],
              MountKeys.musicIncludePaths: ?config[MountKeys.musicIncludePaths],
              MountKeys.excludePaths: ?config[MountKeys.excludePaths],
            },
          );
          if (original.displayName != merged.displayName || !_equality.equals(original.config, merged.config)) {
            // Preserve the device-owned credential under the account overlay.
            await mounts.registry.updateScanFolders(original.id, merged);
            mutated = true;
          }
        }
        // A device may have independently authorized this cloud drive.
        final deviceBound = kind == StorageKind.quark || kind == StorageKind.local;
        final secrets = credential == null
            ? (deviceBound ? original?.secrets ?? existing?.secrets ?? <String, String>{} : <String, String>{})
            : Map<String, String>.from(credential['secrets'] as Map);
        var projectedMountWrite = false;
        if (existing == null ||
            existing.displayName != source['name'] ||
            !_equality.equals(existing.config, config) ||
            !_equality.equals(existing.secrets, secrets)) {
          await mounts.dropCachedDriver(id);
          await mounts.registry.upsert(
            StorageMount(id: id, kind: kind, displayName: source['name'] as String, config: config, secrets: secrets),
          );
          mutated = true;
          projectedMountWrite = existing != null;
        }
        // A downloaded file can be matched manually before this device scans the mount.
        await db.customStatement(
          'INSERT OR IGNORE INTO member_mount_owners(local_id,scope,source_key,range_key,synced_config_rev) VALUES(?,?,?,?,0)',
          [id, scope, range['source'], e.key],
        );
        if (projectedMountWrite) {
          await db.customStatement(
            'UPDATE member_mount_owners SET synced_config_rev = config_rev '
            'WHERE local_id = ? AND scope = ? AND synced_config_rev = config_rev - 1',
            [id, scope],
          );
        }
      }
      if (skippedRecords.isEmpty) {
        await db.customStatement(
          "UPDATE member_sync_records SET dirty=0 WHERE scope=? AND kind IN ('mount','range','folder','credential')",
          [scope],
        );
      } else {
        for (final row in rows) {
          if (row.read<int>('dirty') != 1) continue;
          final rKind = row.read<String>('kind'), rKey = row.read<String>('k');
          if (skippedRecords.contains('$rKind:$rKey')) continue;
          await db.customStatement('UPDATE member_sync_records SET dirty=0 WHERE scope=? AND kind=? AND k=?', [
            scope,
            rKind,
            rKey,
          ]);
        }
      }
    }
    if (!mutated) return;
    changed = true;
    db.markTablesUpdated([db.libraryItems, db.libraryFiles, db.mounts]);
  }

  Future<void> _syncScanStates({bool reconcileConfig = false}) async {
    await _applyRemoteScanStates(reconcileConfig: reconcileConfig);
    await _seedLocalQuarkScanStates();
    await _pushScanStates();
  }

  static int? _parseQuarkCheckpointWatermark(String? checkpoint, String rootFolderId) {
    if (checkpoint == null || !checkpoint.startsWith('$rootFolderId:')) return null;
    return int.tryParse(checkpoint.substring(rootFolderId.length + 1));
  }

  Future<void> _applyRemoteScanStates({bool reconcileConfig = false}) async {
    final rows = await _rows(
      '''SELECT * FROM member_sync_records
         WHERE scope=? AND kind='scan_state'
           AND (dirty=1 OR ?=1 OR NOT EXISTS (
             SELECT 1 FROM main.member_scan_states s WHERE s.scope=member_sync_records.scope AND s.range_key=member_sync_records.k
           ))''',
      [scope, reconcileConfig ? '1' : '0'],
    );
    if (rows.isEmpty) return;

    final store = MemberScanStateStore(db);
    var mutated = false;
    final nowMs = DateTime.now().millisecondsSinceEpoch;

    for (final row in rows) {
      _check();
      final rangeKey = row.read<String>('k');
      final isDirty = row.read<int>('dirty') == 1;
      if (row.data['body'] == null) {
        if (isDirty) {
          await db.customStatement(
            "UPDATE member_sync_records SET dirty=0 WHERE scope=? AND kind='scan_state' AND k=?",
            [scope, rangeKey],
          );
        }
        continue;
      }
      final Map<String, dynamic> remotePayload;
      try {
        remotePayload = await _open(row);
      } catch (e) {
        appLogger.w('MemberLibrarySync: failed to decrypt scan_state $rangeKey: $e');
        continue;
      }

      final rawRoot = (remotePayload['root_folder_id'] as String?)?.trim();
      final rootFolderId = (rawRoot != null && rawRoot.isNotEmpty) ? rawRoot : QuarkStorageDriver.defaultRootFolderId;
      final remoteEpoch = (remotePayload['baseline_epoch'] as num?)?.toInt() ?? 0;
      final remoteWatermark = (remotePayload['quark_watermark'] as num?)?.toInt();
      final remoteAuto = remotePayload['auto_incremental_scan'] is bool
          ? remotePayload['auto_incremental_scan'] as bool
          : null;
      final remoteAutoUpdatedAt = (remotePayload['auto_updated_at'] as num?)?.toInt() ?? 0;
      final remoteUpdatedAt = (remotePayload['updated_at'] as num?)?.toInt() ?? 0;
      final updatedBy = (remotePayload['updated_by'] as String?)?.trim();
      final clampedRemoteAt = (remoteUpdatedAt > 0 && remoteUpdatedAt <= nowMs) ? remoteUpdatedAt : nowMs;

      final local = await store.getScanState(scope, rangeKey);
      final localEpoch = local?.baselineEpoch ?? 0;
      final mergedEpoch = math.max(localEpoch, remoteEpoch);

      int? mergedLocalWm = local?.localWatermark;
      int? mergedSyncedWm = local?.syncedWatermark;
      if (remoteWatermark != null) {
        if (remoteEpoch > localEpoch) {
          mergedLocalWm = remoteWatermark;
          mergedSyncedWm = remoteWatermark;
        } else if (remoteEpoch == localEpoch) {
          mergedLocalWm = mergedLocalWm == null ? remoteWatermark : math.max(mergedLocalWm, remoteWatermark);
          mergedSyncedWm = mergedSyncedWm == null ? remoteWatermark : math.max(mergedSyncedWm, remoteWatermark);
        }
      }

      bool? mergedAuto = local?.autoIncremental;
      var mergedAutoUpdatedAt = local?.autoUpdatedAt ?? 0;
      if (remoteAuto != null && (mergedAuto == null || remoteAutoUpdatedAt > mergedAutoUpdatedAt)) {
        mergedAuto = remoteAuto;
        mergedAutoUpdatedAt = remoteAutoUpdatedAt;
      }

      final mergedRemoteUpdatedAt = math.max(local?.remoteUpdatedAt ?? 0, remoteUpdatedAt);
      final keepNeedsPush =
          (local?.needsPush == true) ||
          localEpoch > remoteEpoch ||
          (mergedSyncedWm != null && (remoteWatermark == null || mergedSyncedWm > remoteWatermark)) ||
          (mergedAuto != null && mergedAutoUpdatedAt > remoteAutoUpdatedAt);

      await db.customStatement(
        '''INSERT INTO main.member_scan_states
           (scope,range_key,root_folder_id,baseline_epoch,local_watermark,synced_watermark,auto_incremental,auto_updated_at,remote_updated_at,updated_by,needs_push)
           VALUES(?,?,?,?,?,?,?,?,?,?,?)
           ON CONFLICT(scope,range_key) DO UPDATE SET
             root_folder_id=excluded.root_folder_id,
             baseline_epoch=excluded.baseline_epoch,
             local_watermark=excluded.local_watermark,
             synced_watermark=excluded.synced_watermark,
             auto_incremental=excluded.auto_incremental,
             auto_updated_at=excluded.auto_updated_at,
             remote_updated_at=excluded.remote_updated_at,
             updated_by=excluded.updated_by,
             needs_push=excluded.needs_push''',
        [
          scope,
          rangeKey,
          rootFolderId,
          mergedEpoch,
          mergedLocalWm,
          mergedSyncedWm,
          mergedAuto == null ? null : (mergedAuto ? 1 : 0),
          mergedAutoUpdatedAt,
          mergedRemoteUpdatedAt,
          updatedBy ?? local?.updatedBy,
          keepNeedsPush ? 1 : 0,
        ],
      );

      final ownerRows = await _rows(
        '''SELECT o.local_id FROM member_mount_owners o
           JOIN mounts m ON m.id=o.local_id
           WHERE o.scope=? AND o.range_key=? AND m.kind='quark' ''',
        [scope, rangeKey],
      );
      for (final ownerRow in ownerRows) {
        final mountId = ownerRow.read<String>('local_id');
        final mount = await mounts.registry.get(mountId);
        if (mount == null || mount.kind != StorageKind.quark) continue;
        final mountRoot = mount.configString(MountKeys.rootFolderId) ?? QuarkStorageDriver.defaultRootFolderId;

        if (mountRoot == rootFolderId && mergedSyncedWm != null && mergedEpoch > 0) {
          final scanState = await (db.select(
            db.libraryScanStates,
          )..where((t) => t.mountId.equals(mountId))).getSingleOrNull();
          final checkpointStr = '$rootFolderId:$mergedSyncedWm';
          if (scanState == null) {
            await db
                .into(db.libraryScanStates)
                .insert(
                  LibraryScanStatesCompanion.insert(
                    mountId: mountId,
                    scanId: const Value(1),
                    status: const Value('idle'),
                    startedAt: Value(clampedRemoteAt),
                    finishedAt: Value(clampedRemoteAt),
                    quarkCheckpoint: Value(checkpointStr),
                  ),
                );
            mutated = true;
          } else {
            final localScanWm = _parseQuarkCheckpointWatermark(scanState.quarkCheckpoint, rootFolderId);
            if (localScanWm == null || mergedSyncedWm > localScanWm || remoteEpoch > localEpoch) {
              final existingFinished = scanState.finishedAt ?? 0;
              final nextFinished = math.max(existingFinished, clampedRemoteAt);
              await (db.update(db.libraryScanStates)..where((t) => t.mountId.equals(mountId))).write(
                LibraryScanStatesCompanion(
                  status: scanState.status == 'running' ? const Value.absent() : const Value('idle'),
                  finishedAt: Value(nextFinished),
                  lastError: const Value(null),
                  quarkCheckpoint: Value(checkpointStr),
                ),
              );
              mutated = true;
            } else if (updatedBy != null && updatedBy != device && clampedRemoteAt > (scanState.finishedAt ?? 0)) {
              await (db.update(db.libraryScanStates)..where((t) => t.mountId.equals(mountId))).write(
                LibraryScanStatesCompanion(finishedAt: Value(clampedRemoteAt)),
              );
            }
          }
        }

        if (mergedAuto != null && mount.configBool(MountKeys.autoIncrementalScan) != mergedAuto) {
          await mounts.registry.updateQuarkOptions(mountId, autoIncrementalScan: mergedAuto, recordSync: false);
          mutated = true;
        }
      }

      if (isDirty && updatedBy != null && updatedBy != device) {
        scanStateUpdatedFromRemote = true;
        final at = DateTime.fromMillisecondsSinceEpoch(clampedRemoteAt);
        if (lastRemoteScanStateAt == null || at.isAfter(lastRemoteScanStateAt!)) {
          lastRemoteScanStateAt = at;
        }
      }

      if (isDirty) {
        await db.customStatement("UPDATE member_sync_records SET dirty=0 WHERE scope=? AND kind='scan_state' AND k=?", [
          scope,
          rangeKey,
        ]);
      }
    }

    if (mutated) {
      changed = true;
      db.markTablesUpdated([db.mounts, db.libraryScanStates]);
    }
  }

  Future<void> _seedLocalQuarkScanStates() async {
    final owners = await _rows(
      '''SELECT o.local_id, o.range_key
         FROM member_mount_owners o
         JOIN mounts m ON m.id=o.local_id
         WHERE o.scope=? AND o.range_key IS NOT NULL AND m.kind='quark'
         ORDER BY o.local_id GLOB 'member:*', o.local_id''',
      [scope],
    );
    if (owners.isEmpty) return;

    final store = MemberScanStateStore(db);
    for (final row in owners) {
      final mountId = row.read<String>('local_id');
      final rangeKey = row.read<String>('range_key');
      final mount = await mounts.registry.get(mountId);
      if (mount == null || mount.kind != StorageKind.quark) continue;
      final rootFolderId = mount.configString(MountKeys.rootFolderId) ?? QuarkStorageDriver.defaultRootFolderId;
      final autoInc = mount.configBool(MountKeys.autoIncrementalScan);
      final existing = await store.getScanState(scope, rangeKey);
      final scanState = await (db.select(
        db.libraryScanStates,
      )..where((t) => t.mountId.equals(mountId))).getSingleOrNull();
      final localWm = _parseQuarkCheckpointWatermark(scanState?.quarkCheckpoint, rootFolderId);

      if (localWm != null && (existing == null || existing.syncedWatermark == null)) {
        final hasPendingVideos = (await _rows(
          "SELECT 1 FROM library_files WHERE mount_id=? AND role='video' AND match_state='pending' LIMIT 1",
          [mountId],
        )).isNotEmpty;
        if (!hasPendingVideos) {
          await store.recordFullScanBaseline(
            mountId: mountId,
            rootFolderId: rootFolderId,
            watermark: localWm,
            autoIncremental: autoInc,
          );
        }
      } else if (existing == null && autoInc && !mountId.startsWith('member:')) {
        await store.recordAutoIncrementalToggle(
          mountId: mountId,
          rootFolderId: rootFolderId,
          enabled: true,
          updatedAtMs: DateTime.now().millisecondsSinceEpoch,
        );
      }
    }
  }

  Future<void> _pushScanStates() async {
    final hasPendingMedia = (await _rows(
      'SELECT 1 FROM library_items WHERE scope=? AND sync_mark IS NOT NULL LIMIT 1',
      [scope],
    )).isNotEmpty;

    for (var attempt = 0; attempt < 2; attempt++) {
      _check();
      final pendingRows = await _rows('SELECT * FROM main.member_scan_states WHERE scope=? AND needs_push=1', [scope]);
      if (pendingRows.isEmpty) return;

      final items = <Map<String, dynamic>>[];
      final meta = <({String rangeKey, bool clearNeedsPush, Map<String, dynamic> payload})>[];

      for (final rawRow in pendingRows) {
        final rangeKey = rawRow.read<String>('range_key');
        final rootFolderId = rawRow.read<String>('root_folder_id');
        final localEpoch = rawRow.read<int>('baseline_epoch');
        final localSyncedWm = rawRow.readNullable<int>('synced_watermark');
        final rawAuto = rawRow.readNullable<int>('auto_incremental');
        final localAuto = rawAuto == null ? null : rawAuto == 1;
        final localAutoAt = rawRow.read<int>('auto_updated_at');

        final record = (await _rows(
          "SELECT rev, body FROM member_sync_records WHERE scope=? AND kind='scan_state' AND k=?",
          [scope, rangeKey],
        )).firstOrNull;
        final remoteRev = record?.read<int>('rev') ?? 0;
        Map<String, dynamic>? remotePayload;
        if (record != null && record.data['body'] != null) {
          try {
            remotePayload = await _open(record);
          } catch (_) {
            remotePayload = null;
          }
        }
        final remoteRoot = (remotePayload?['root_folder_id'] as String?)?.trim();
        final remoteEpoch = (remotePayload?['baseline_epoch'] as num?)?.toInt() ?? 0;
        final remoteWm = (remotePayload?['quark_watermark'] as num?)?.toInt();
        final remoteAuto = remotePayload?['auto_incremental_scan'] is bool
            ? remotePayload!['auto_incremental_scan'] as bool
            : null;
        final remoteAutoAt = (remotePayload?['auto_updated_at'] as num?)?.toInt() ?? 0;

        final epochToSend = math.max(localEpoch, remoteEpoch);
        int? watermarkToSend;
        if (hasPendingMedia) {
          watermarkToSend = remoteWm;
        } else if (epochToSend > remoteEpoch) {
          watermarkToSend = localSyncedWm;
        } else if (localSyncedWm != null && remoteWm != null) {
          watermarkToSend = math.max(localSyncedWm, remoteWm);
        } else {
          watermarkToSend = localSyncedWm ?? remoteWm;
        }

        final bool? autoToSend;
        final int autoAtToSend;
        if (remoteAuto == null || (localAuto != null && localAutoAt > remoteAutoAt)) {
          autoToSend = localAuto;
          autoAtToSend = localAutoAt;
        } else {
          autoToSend = remoteAuto;
          autoAtToSend = remoteAutoAt;
        }

        if (watermarkToSend == null && autoToSend == null) {
          await db.customStatement('UPDATE main.member_scan_states SET needs_push=0 WHERE scope=? AND range_key=?', [
            scope,
            rangeKey,
          ]);
          continue;
        }

        final sameAsRemote =
            remotePayload != null &&
            remoteRoot == rootFolderId &&
            remoteEpoch == epochToSend &&
            remoteWm == watermarkToSend &&
            remoteAuto == autoToSend &&
            remoteAutoAt == autoAtToSend;
        final canClearPush = !hasPendingMedia || localSyncedWm == null || localSyncedWm == watermarkToSend;
        if (sameAsRemote) {
          if (canClearPush) {
            await db.customStatement('UPDATE main.member_scan_states SET needs_push=0 WHERE scope=? AND range_key=?', [
              scope,
              rangeKey,
            ]);
          }
          continue;
        }

        final payload = <String, dynamic>{
          'range': rangeKey,
          'root_folder_id': rootFolderId,
          'baseline_epoch': epochToSend,
          'quark_watermark': ?watermarkToSend,
          'auto_incremental_scan': ?autoToSend,
          if (autoAtToSend > 0) 'auto_updated_at': autoAtToSend,
          'updated_by': device,
          'updated_at': DateTime.now().millisecondsSinceEpoch,
        };
        final digest = _hash(['scan_state', rangeKey, payload]);
        final ciphertext = await CloudKeyring.encryptCredentialJson(
          masterKey: key,
          payload: payload,
          aad: _aad('scan_state', rangeKey),
        );
        items.add({
          'kind': 'scan_state',
          'key': rangeKey,
          'digest': digest,
          'revision': remoteRev,
          'ciphertext': ciphertext,
        });
        meta.add((rangeKey: rangeKey, clearNeedsPush: canClearPush, payload: payload));
      }

      if (items.isEmpty) return;

      final Map<String, dynamic> reply;
      try {
        _check();
        reply = await api.postJson(endpoint, body: {'items': items});
      } on CloudApiException catch (e) {
        if (e.statusCode == 400) {
          appLogger.w('MemberLibrarySync: server rejected scan_state (${e.message}), skipping');
          return;
        }
        rethrow;
      }
      _check();
      final acks = reply['acks'] as List;
      if (acks.length != items.length) throw const FormatException('Incomplete scan_state acknowledgement');

      var hasConflict = false;
      await db.transaction(() async {
        for (var i = 0; i < items.length; i++) {
          final ack = acks[i] as Map;
          final applied = ack['applied'] == true;
          final rev = ack['revision'] as int;
          final item = items[i];
          final entry = meta[i];
          if (applied) {
            await db.customStatement(
              '''INSERT INTO member_sync_records(scope,kind,k,rev,body,local_digest,dirty)
                 VALUES(?,'scan_state',?,?,?,?,0)
                 ON CONFLICT(scope,kind,k) DO UPDATE SET
                   rev=excluded.rev,body=excluded.body,local_digest=excluded.local_digest,dirty=0''',
              [scope, entry.rangeKey, rev, item['ciphertext'], item['digest']],
            );
            if (entry.clearNeedsPush) {
              await db.customStatement(
                'UPDATE main.member_scan_states SET needs_push=0 WHERE scope=? AND range_key=?',
                [scope, entry.rangeKey],
              );
            }
          } else {
            hasConflict = true;
          }
        }
      });

      if (!hasConflict) return;
      await _pull();
      await _applyRemoteScanStates();
    }
  }
}
