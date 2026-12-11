part of 'member_library_sync.dart';

typedef _Json = Map<String, dynamic>;

// In memory the stable file identity makes merging independent episode edits cheap.
// The encrypted wire representation and library_items.document share the same shape.
class _MediaDocument {
  _MediaDocument(this.id) : shelf = id.contains(':show:') ? 'show' : 'movie';
  String shelf;
  int? changedAt;
  int? sourceAddedAt;
  final String id;
  final sources = SplayTreeMap<String, _Json>();

  int? get maxSourceMtime {
    int? latest;
    for (final src in sources.values) {
      final mtime = (src['mtime'] as num?)?.toInt();
      if (mtime != null && mtime > 0 && (latest == null || mtime > latest)) {
        latest = mtime;
      }
    }
    return latest;
  }

  void refreshSourceAddedAt() {
    sourceAddedAt = maxSourceMtime ?? (sources.isEmpty ? null : 0);
  }

  static _MediaDocument decode(_Json json) {
    final result = _MediaDocument(json['media_id'] as String);
    result.changedAt = json['changed_at'] as int?;
    final rawSourceAdded = (json['source_added_at'] as num?)?.toInt();
    result.sourceAddedAt = rawSourceAdded != null && rawSourceAdded >= 0 ? rawSourceAdded : null;
    result.shelf = json['library_type'] as String? ?? result.shelf;
    void read(Map? entries, int? season, int? episode) {
      for (final entry in (entries ?? const {}).entries) {
        result.sources[entry.key as String] = {
          ...Map<String, dynamic>.from(entry.value as Map),
          'season': ?season,
          'episode': ?episode,
        };
      }
    }

    read(json['sources'] as Map?, null, null);
    for (final season in (json['seasons'] as Map? ?? const {}).entries) {
      for (final episode in (season.value as Map).entries) {
        read(episode.value as Map, int.parse(season.key as String), int.parse(episode.key as String));
      }
    }
    return result;
  }

  _Json encode() {
    final movies = <String, dynamic>{}, seasons = <String, Map<String, _Json>>{};
    for (final entry in sources.entries) {
      final facts = Map.of(entry.value);
      final season = facts.remove('season'), episode = facts.remove('episode');
      if (episode == null) {
        movies[entry.key] = facts;
      } else {
        ((seasons['${season ?? 1}'] ??= {})['$episode'] ??= {})[entry.key] = facts;
      }
    }
    final effectiveSourceAdded = maxSourceMtime ?? (sources.isEmpty ? null : sourceAddedAt);
    return {
      'media_id': id,
      'changed_at': ?changedAt,
      'source_added_at': ?effectiveSourceAdded,
      'library_type': shelf,
      if (seasons.isNotEmpty) 'seasons': seasons,
      if (movies.isNotEmpty) 'sources': movies,
    };
  }
}

class _DocumentEdit {
  _DocumentEdit(this.document, this.revision, this.imported);
  final bool imported;
  final newLocalFiles = <String, int>{};
  final editedSources = <String>{};
  final _MediaDocument document;
  final int revision;
  bool changed = false;

  void markChanged(int at) {
    changed = true;
    if (at > (document.changedAt ?? 0)) document.changedAt = at;
  }
}

extension _MediaSync on MemberLibrarySync {
  Future<_DocumentEdit> _readDocument(String id) async {
    final row = (await _rows(
      "SELECT snapshot AS document,server_revision,source_ids<>'[]' AS imported FROM library_items WHERE scope=? AND media_id=?",
      [scope, id],
    )).firstOrNull;
    final raw = row?.data['document'];
    return _DocumentEdit(
      raw == null || raw == '{}' ? _MediaDocument(id) : _MediaDocument.decode(jsonDecode(raw as String)),
      row?.read<int>('server_revision') ?? 0,
      row?.data['imported'] == 1,
    );
  }

  // Only physically scanned sources have a reverse match index on this device.
  // A restore on an empty device writes just the movie/show document.
  Future<void> _installDocument(_MediaDocument doc, int revision, {_DocumentEdit? sent, bool localScans = true}) async {
    final payload = doc.encode();
    final affected = sent == null ? doc.sources.keys : sent.editedSources.where(doc.sources.containsKey);
    if (localScans && affected.isNotEmpty) {
      final locals = await _rows(
        'SELECT a.fid,l.media_id,l.source FROM member_media_observed a LEFT JOIN member_media_links l '
        'ON l.scope=a.scope AND l.fid=a.fid WHERE a.scope=? AND a.fid IN (SELECT value FROM json_each(?))',
        [scope, jsonEncode(affected.toList())],
      );
      if (locals.isNotEmpty) {
        await db.batch((batch) {
          for (final row in locals) {
            final fid = row.read<String>('fid'), src = doc.sources[fid]!;
            final old = row.data['source'] == null ? null : jsonDecode(row.read<String>('source'));
            if (row.data['media_id'] == doc.id && MemberLibrarySync._equality.equals(old, src)) continue;
            final assignmentChanged =
                row.data['media_id'] != doc.id ||
                old?['season'] != src['season'] ||
                old?['episode'] != src['episode'] ||
                old?['locked'] != src['locked'];
            final original = sent?.newLocalFiles[fid] ?? 0;
            batch.customStatement(
              """INSERT INTO member_media_links(scope,fid,media_id,source,match_rev,needs_apply)
            VALUES(?,?,?,?,?,?) ON CONFLICT(scope,fid) DO UPDATE SET media_id=excluded.media_id,
            source=excluded.source,needs_apply=1,match_rev=CASE WHEN ? THEN excluded.match_rev ELSE match_rev END""",
              [scope, fid, doc.id, jsonEncode(src), revision, original == 0 ? 1 : 0, assignmentChanged ? 1 : 0],
            );
            if (original != 0) {
              batch.customStatement('UPDATE member_media_observed SET match_rev=? WHERE scope=? AND local_file=?', [
                revision,
                scope,
                original,
              ]);
            }
          }
        });
      }
    }
    final seasons = payload['seasons'] as Map?;
    final episodes = seasons?.values.fold<int>(0, (n, v) => n + (v as Map).length) ?? 0;
    await db.customStatement(
      """INSERT INTO library_items(scope,media_id,snapshot,server_revision,episode_count,source_ids,source_count)
         VALUES(?,?,?,?,?,?,?) ON CONFLICT(scope,media_id) DO UPDATE SET source_count=excluded.source_count,snapshot=excluded.snapshot,
         overlay=CASE WHEN sync_mark IS NULL THEN '{}' ELSE overlay END,server_revision=excluded.server_revision,episode_count=excluded.episode_count,source_ids=excluded.source_ids
         WHERE excluded.server_revision>library_items.server_revision""",
      [
        scope,
        doc.id,
        jsonEncode(payload),
        revision,
        episodes,
        sent == null || sent.imported
            ? jsonEncode(doc.sources.keys.map((k) => k.substring(0, 8)).toSet().toList())
            : '[]',
        doc.sources.length,
      ],
    );
    await MemberScanStateStore(db).syncKnownFilesForDocument(scope: scope, mediaId: doc.id, sources: doc.sources);
    final docSourceAdded = (payload['source_added_at'] as num?)?.toInt();
    if (docSourceAdded != null) {
      await db.customStatement(
        """UPDATE library_catalog_entries
           SET source_added_at=?
           WHERE work_key=? AND kind IN ('movie','show')
             AND COALESCE(source_added_at,-1)<>?
             AND NOT EXISTS (
               SELECT 1 FROM library_catalog_entries leaf
               JOIN library_files f ON f.item_id=leaf.id AND f.role='video'
               WHERE leaf.id=library_catalog_entries.id OR leaf.show_id=library_catalog_entries.id
             )""",
        [docSourceAdded, doc.id, docSourceAdded],
      );
    }
    changed = true;
  }

  Future<void> _backfillMissingSourceTimes() async {
    await db.customStatement(
      '''INSERT INTO library_items(scope,media_id,pending,overlay,sync_mark)
         SELECT v.scope,v.media_id,
           json_object(CAST(v.local_file AS TEXT),json(
             CASE WHEN v.fid <> 'local:'||v.local_file THEN json_object('edit',json(v.edit))
                  WHEN v.leaf_kind='episode' THEN json_array(v.sn,v.en,v.fid) ELSE json_array(v.fid) END)),
           CASE WHEN v.leaf_kind='episode' THEN json_object('media_id',v.media_id,'library_type',v.shelf,'changed_at',$mediaChangeTimeSql,'seasons',json_object(CAST(v.sn AS TEXT),
             json_object(CAST(v.en AS TEXT),json_object(v.fid,json(v.edit)))))
           ELSE json_object('media_id',v.media_id,'library_type',v.shelf,'changed_at',$mediaChangeTimeSql,'sources',json_object(v.fid,json(v.edit))) END,
           hex(randomblob(16))
         FROM member_local_media_sources v
         JOIN library_items d ON d.scope=v.scope AND d.media_id=v.media_id
         JOIN member_mount_owners o ON o.local_id=json_extract(v.edit,'\$.mount') AND o.scope=v.scope AND o.range_key IS NOT NULL
         LEFT JOIN member_media_observed obs ON obs.scope=v.scope AND obs.local_file=v.local_file
         WHERE v.scope=?
           AND d.sync_mark IS NULL
           AND d.snapshot<>'{}'
           AND json_extract(v.edit,'\$.mtime') > 0
           AND (
             COALESCE(json_extract(d.snapshot,'\$.source_added_at'),0) <= 0
             OR (obs.local_file IS NOT NULL AND COALESCE(json_extract(obs.facts,'\$.mtime'),0) <= 0)
           )
         ON CONFLICT(scope,media_id) DO UPDATE SET
           overlay=json_patch(library_items.overlay,excluded.overlay),
           pending=json_patch(library_items.pending,excluded.pending),
           sync_mark=excluded.sync_mark''',
      [scope],
    );
  }

  Future<void> _syncDocuments() async {
    await _backfillMissingSourceTimes();
    final owners = {
      for (final r in await _rows(
        'SELECT o.local_id,o.source_key,o.range_key,m.kind FROM member_mount_owners o JOIN mounts m ON m.id=o.local_id WHERE o.scope=?',
        [scope],
      ))
        r.read<String>('local_id'): r,
    };
    Map<String, List<String>>? remoteOwners;
    var importedDocs = (await _rows("SELECT 1 FROM library_items WHERE scope=? AND source_ids<>'[]' LIMIT 1", [
      scope,
    ])).isNotEmpty;
    var after = '';
    final rows = <QueryRow>[];
    while (true) {
      _check();
      if (rows.isEmpty) {
        rows.addAll(
          await _rows(
            "SELECT media_id,sync_mark,pending,overlay FROM library_items WHERE scope=? AND sync_mark IS NOT NULL AND media_id>? ORDER BY media_id LIMIT 32",
            [scope, after],
          ),
        );
        if (rows.isEmpty) return;
      }
      final edits = <String, _DocumentEdit>{};
      Future<_DocumentEdit> load(String id) async => edits[id] ??= await _readDocument(id);
      // Two overlapping mounts can observe the same Quark fid before the first upload.
      final batchTargets = <String, String>{};
      final completed = <QueryRow>[];
      var estimatedBytes = 0;
      Future<int> stageWork(QueryRow row) async {
        final id = row.read<String>('media_id');
        final current = await load(id);
        final overlay = jsonDecode(row.read<String>('overlay')) as _Json;
        final editTime = overlay['changed_at'] as int? ?? DateTime.now().millisecondsSinceEpoch;
        final pending = <String, _Json>{};
        for (final entry in (jsonDecode(row.read<String>('pending')) as _Json).entries) {
          // Scanned edits point at the same source the offline catalog displays.
          // Restored-only moves carry additional conflict information of their own.
          final raw = switch (entry.value) {
            [final String fid] => overlay['sources']?[fid],
            [final int season, final int episode, final String fid] =>
              overlay['seasons']?['$season']?['$episode']?[fid],
            {'edit': final Map<String, dynamic> edit} => edit,
            _ => null,
          };
          if (raw is! _Json) throw const FormatException('Invalid pending media source');
          pending[entry.key] = raw;
        }
        final shelf = overlay['library_type'] as String?;
        if (shelf != null && shelf != current.document.shelf) {
          current.document.shelf = shelf;
          current.markChanged(editTime);
        }
        String sourceId(_Json raw) {
          final key = raw['file_key'] as String?;
          if (key != null && key.startsWith('member:')) return key.substring(7);
          final owner = owners[raw['mount']];
          if (owner == null || owner.data['range_key'] == null) throw StateError('来源尚未就绪');
          return _hash([
            'file',
            owner.data['source_key'],
            if (owner.data['kind'] == 'quark' && raw['remote'] != null)
              raw['remote']
            else
              [owner.data['range_key'], raw['path']],
          ]);
        }

        final ids = {for (final e in pending.entries) e.key: sourceId(e.value)};
        final knownFiles = {
          for (final r in await _rows(
            'SELECT fid,media_id,source,match_rev FROM member_media_links WHERE scope=? AND fid IN (SELECT value FROM json_each(?))',
            [scope, jsonEncode(ids.values.toList())],
          ))
            r.read<String>('fid'): r,
        };
        final observations = {
          for (final r in await _rows(
            'SELECT local_file,facts,match_rev FROM member_media_observed WHERE scope=? AND local_file IN (SELECT value FROM json_each(?))',
            [scope, jsonEncode(ids.keys.toList())],
          ))
            r.read<int>('local_file').toString(): r,
        };
        final scanned = <List<Object?>>[];
        for (final entry in pending.entries) {
          final localId = entry.key, raw = entry.value, fid = ids[localId]!;
          final owner = owners[raw['mount']];
          final range = owner?.data['range_key'] ?? raw['range'], kind = owner?.data['kind'];
          final key = raw['file_key'] as String?;
          final rawMtime = (raw['mtime'] as num?)?.toInt();
          final mtime = rawMtime != null && rawMtime > 0 ? rawMtime : null;
          final facts = <String, dynamic>{
            'range': range,
            'path': kind == 'local' ? '/device-file-$fid' : raw['path'],
            if (raw['remote'] != null && (kind == 'quark' || localId.startsWith('remote:'))) 'remote': raw['remote'],
            if (raw['size'] != null) 'size': raw['size'],
            if (raw['version'] != null) 'version': raw['version'],
            'mtime': ?mtime,
          };
          final incoming = <String, dynamic>{
            ...facts,
            if (raw['season'] != null) 'season': raw['season'],
            if (raw['episode'] != null) 'episode': raw['episode'],
            if (raw['locked'] == 1) 'locked': true,
          };
          var known = knownFiles[fid]?.data;
          if (known == null) {
            final candidates = <String>[id, if (raw['previous_media'] case final String previous) previous];
            if (importedDocs && !current.document.sources.containsKey(fid)) {
              var ownerIndex = remoteOwners;
              if (ownerIndex == null) {
                ownerIndex = {};
                for (final row in await _rows(
                  "SELECT media_id,source_ids FROM library_items WHERE scope=? AND source_ids<>'[]'",
                  [scope],
                )) {
                  for (final prefix in jsonDecode(row.read<String>('source_ids')) as List) {
                    (ownerIndex[prefix as String] ??= []).add(row.read<String>('media_id'));
                  }
                }
                remoteOwners = ownerIndex;
              }
              candidates.addAll(ownerIndex[fid.substring(0, 8)] ?? const []);
            }
            for (final candidate in candidates.toSet()) {
              final previous = await load(candidate), src = previous.document.sources[fid];
              if (src == null) continue;
              known = {'media_id': candidate, 'source': jsonEncode(src), 'match_rev': previous.revision};
              if (!localId.startsWith('remote:')) {
                await db.customStatement(
                  'INSERT OR IGNORE INTO member_media_links(scope,fid,media_id,source,match_rev,needs_apply) VALUES(?,?,?,?,?,1)',
                  [scope, fid, candidate, known['source'], previous.revision],
                );
              }
              break;
            }
          }
          final observed = observations[localId];
          final stagedTarget = batchTargets[fid];
          final prior = stagedTarget == null
              ? (known == null ? null : jsonDecode(known['source'] as String) as _Json)
              : edits[stagedTarget]!.document.sources[fid];
          final previousId = stagedTarget ?? known?['media_id'] as String?;
          final sameTarget =
              previousId == id && prior?['season'] == incoming['season'] && prior?['episode'] == incoming['episode'];
          final localLocked = incoming['locked'] == true, remoteLocked = prior?['locked'] == true;
          final remoteEdit = raw['previous_media'] as String?;
          final differentBase =
              remoteEdit != previousId ||
              raw['previous_locked'] != remoteLocked ||
              raw['season'] != (prior?['season']) ||
              raw['episode'] != (prior?['episode']);
          final staleManual =
              remoteLocked &&
              !sameTarget &&
              (stagedTarget != null ||
                  (remoteEdit != null ? differentBase : (observed?.data['match_rev'] ?? 0) != known?['match_rev']));
          var target = id, result = incoming;
          if (prior != null) {
            final upgradesNfo = previousId != null && previousId.startsWith('nfo:') && !id.startsWith('nfo:');
            final keepRemote = !upgradesNfo && !sameTarget && (!localLocked || staleManual);
            if (!upgradesNfo && staleManual && localLocked) {
              lastMatchConflict = '「${raw['path']}」有两个人工匹配，已采用先同步的匹配。';
            }
            final unchangedFacts =
                observed != null &&
                MemberLibrarySync._equality.equals(jsonDecode(observed.read<String>('facts')), facts);
            // Remote placement and locally observed path/size have independent lifetimes.
            final selectedFacts = unchangedFacts || observed == null ? Map.of(prior) : Map.of(facts);
            if (selectedFacts['mtime'] == null && facts['mtime'] != null) {
              selectedFacts['mtime'] = facts['mtime'];
            } else if (selectedFacts['mtime'] == null &&
                prior['mtime'] != null &&
                selectedFacts['size'] == prior['size']) {
              selectedFacts['mtime'] = prior['mtime'];
            }
            final placement = keepRemote ? prior : incoming;
            selectedFacts.remove('season');
            selectedFacts.remove('episode');
            selectedFacts.remove('locked');
            result = {
              ...selectedFacts,
              if (placement['season'] != null) 'season': placement['season'],
              if (placement['episode'] != null) 'episode': placement['episode'],
              if (keepRemote ? remoteLocked : localLocked || (remoteLocked && sameTarget)) 'locked': true,
            };
            if (keepRemote) target = previousId!;
          }
          batchTargets[fid] = target;
          final destination = await load(target);
          if (!MemberLibrarySync._equality.equals(destination.document.sources[fid], result)) {
            destination.document.sources[fid] = result;
            destination.document.refreshSourceAddedAt();
            destination.editedSources.add(fid);
            destination.markChanged(editTime);
          } else if (destination.document.maxSourceMtime case final maxMtime?
              when destination.document.sourceAddedAt != maxMtime) {
            destination.document.sourceAddedAt = maxMtime;
            destination.markChanged(editTime);
          }
          if (previousId != null && previousId != target) {
            final previous = await load(previousId);
            previous.document.sources.remove(fid);
            previous.document.refreshSourceAddedAt();
            previous.markChanged(editTime);
          }
          if (!raw['mount'].toString().startsWith('member:') || key?.startsWith('member:') != true) {
            if (known == null) {
              destination.newLocalFiles.update(
                fid,
                (other) => other == int.parse(localId) ? other : 0,
                ifAbsent: () => stagedTarget == null ? int.parse(localId) : 0,
              );
            }
            scanned.add([scope, int.parse(localId), fid, known?['match_rev'] ?? 0, jsonEncode(facts), jsonEncode(raw)]);
          }
          // Project even a digest hit when an independently mounted source has just appeared.
          if (known != null && !localId.startsWith('remote:')) {
            await db.customStatement('UPDATE member_media_links SET needs_apply=1 WHERE scope=? AND fid=?', [
              scope,
              fid,
            ]);
          }
        }
        if (scanned.isNotEmpty) {
          await db.batch((batch) {
            for (final args in scanned) {
              batch.customStatement(
                '''INSERT INTO member_media_observed(scope,local_file,fid,match_rev,facts,origin) VALUES(?,?,?,?,?,?)
              ON CONFLICT(scope,local_file) DO UPDATE SET fid=excluded.fid,origin=excluded.origin''',
                args,
              );
            }
          });
        }
        return jsonEncode(current.document.encode()).length;
      }

      // Stage one bounded upload batch per disk commit. Keep the network
      // request outside so an offline device never holds the database lock.
      await db.transaction(() async {
        for (final row in rows) {
          estimatedBytes += await stageWork(row);
          completed.add(row);
          if (estimatedBytes > 512 * 1024 || edits.length >= 48) break;
        }
      });
      final changed = edits.values
          .where((e) => e.changed && (e.revision > 0 || e.document.sources.isNotEmpty))
          .toList();
      if (changed.isNotEmpty) {
        final cursor =
            (await _rows('SELECT rev FROM member_sync_cursor WHERE scope=?', [scope])).firstOrNull?.read<int>('rev') ??
            0;
        final outgoing = <Map<String, dynamic>>[];
        for (final edit in changed) {
          final payload = edit.document.encode(), id = _hash(['media', edit.document.id]);
          outgoing.add({
            'kind': 'media',
            'source_count': edit.document.sources.length,
            'key': id,
            'revision': edit.revision,
            'digest': _hash(['media', id, payload]),
            'ciphertext': await CloudKeyring.encryptCredentialJson(
              masterKey: key,
              payload: payload,
              aad: _aad('media', id),
              compressed: true,
            ),
          });
        }
        _check();
        final reply = await api.postJson(MemberLibrarySync.endpoint, body: {'after': cursor, 'items': outgoing});
        _check();
        if (reply['retry'] == true) {
          if (!await _pull()) throw StateError('媒体版本已变化，等待下次同步');
          remoteOwners = null;
          importedDocs = true;
          rows.clear();
          continue;
        }
        final acks = reply['acks'] as List;
        if (acks.length != changed.length || acks.any((a) => a['applied'] != true)) {
          if (!await _pull()) throw StateError('媒体版本冲突，等待下次同步');
          remoteOwners = null;
          importedDocs = true;
          rows.clear();
          continue;
        }
        await db.transaction(() async {
          var last = cursor;
          for (var i = 0; i < changed.length; i++) {
            final rev = acks[i]['revision'] as int;
            await _installDocument(changed[i].document, rev, sent: changed[i]);
            if (rev > last) last = rev;
          }
          await db.customStatement('INSERT OR REPLACE INTO member_sync_cursor VALUES(?,?)', [scope, last]);
          await _finishDocuments(completed);
        });
      } else {
        await db.transaction(() => _finishDocuments(completed));
      }
      after = completed.last.read<String>('media_id');
      rows.removeRange(0, completed.length);
    }
  }

  Future<void> _finishDocuments(List<QueryRow> rows) async {
    for (final row in rows) {
      await db.customStatement(
        "UPDATE library_items SET pending='{}',overlay='{}',sync_mark=NULL WHERE scope=? AND media_id=? AND sync_mark=?",
        [scope, row.data['media_id'], row.data['sync_mark']],
      );
    }
  }

  Future<int> _catalogEntry(
    String wk,
    String kind,
    String title, {
    int? parent,
    int? show,
    int? season,
    int? episode,
    String? provider,
    String? external,
    bool locked = false,
  }) async {
    final existing = (await _rows('SELECT id FROM library_catalog_entries WHERE work_key=?', [wk])).firstOrNull;
    if (existing != null) return existing.read<int>('id');
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.customStatement(
      '''INSERT INTO library_catalog_entries(work_key,kind,library_type,title,sort_title,
      parent_id,show_id,season_number,episode_number,tmdb_id,bangumi_id,douban_id,imdb_id,tvdb_id,metadata_source,locked,added_at,updated_at,scraped_at)
      VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)''',
      [
        wk,
        kind,
        kind == 'movie' ? 'movie' : 'show',
        title,
        title.toLowerCase(),
        parent,
        show,
        season,
        episode,
        if (provider == 'tmdb') external else null,
        if (provider == 'bangumi') external else null,
        if (provider == 'douban') external else null,
        if (provider == 'imdb') external else null,
        if (provider == 'tvdb') external else null,
        provider,
        locked ? 1 : 0,
        now,
        now,
        now,
      ],
    );
    return (await _rows(
      'INSERT INTO cloud_catalog_items VALUES(last_insert_rowid()) RETURNING item_id',
    )).single.read<int>('item_id');
  }

  Future<int> _leaf(String media, _Json src, Map<String, int> cache) async {
    final episode = src['episode'] as int?, season = src['season'] as int? ?? 1;
    final leaf = episode == null ? media : '$media:s$season:e$episode';
    if (cache.containsKey(leaf)) return cache[leaf]!;
    final parts = media.split(':');
    final kind = episode == null ? 'movie' : 'show';
    final root = cache[media] ??= await _catalogEntry(
      media,
      kind,
      media,
      provider: parts.first,
      external: parts.last,
      locked: kind == 'movie' && src['locked'] == true,
    );
    if (episode == null) return root;
    final sk = '$media:s$season';
    final parent = cache[sk] ??= await _catalogEntry(
      sk,
      'season',
      'Season $season',
      parent: root,
      show: root,
      season: season,
    );
    return cache[leaf] = await _catalogEntry(
      leaf,
      'episode',
      'Episode $episode',
      parent: parent,
      show: root,
      season: season,
      episode: episode,
    );
  }

  Future<void> _projectMediaLinks() async {
    var after = '', afterMedia = '';
    while (true) {
      _check();
      final page = await _rows(
        'SELECT fid,media_id,source,match_rev FROM member_media_links WHERE scope=? AND needs_apply=1 AND (media_id,fid)>(?,?) ORDER BY media_id,fid LIMIT 200',
        [scope, afterMedia, after],
      );
      if (page.isEmpty) return;
      final cache = <String, int>{};
      await db.transaction(() async {
        await db.customStatement('INSERT INTO member_media_projecting VALUES(1)');
        final applied = <String>[];

        for (final row in page) {
          afterMedia = row.read<String>('media_id');
          after = row.read<String>('fid');
          final src = jsonDecode(row.read<String>('source')) as _Json,
              media = row.read<String>('media_id'),
              matchRev = row.read<int>('match_rev');
          final observed = await _rows(
            '''SELECT f.id,f.path,f.size,f.remote_id,f.version_label,f.file_key,f.mount_id,f.item_id,f.match_locked,
            f.modified_at,f.source_created_at,
            o.range_key,m.kind,1 AS scanned FROM member_media_observed a JOIN library_files f ON f.id=a.local_file
            JOIN member_mount_owners o ON o.local_id=f.mount_id JOIN mounts m ON m.id=f.mount_id
            WHERE a.scope=?1 AND a.fid=?2
            UNION ALL SELECT b.file_id,b.path,NULL,b.remote_id,NULL,json_extract(a.origin,'\$.file_key'),
              b.mount_id,b.item_id,b.locked,NULL,NULL,NULL,NULL,0
              FROM member_media_observed a JOIN library_source_bindings b ON b.file_id=a.local_file
              WHERE a.scope=?1 AND a.fid=?2 AND NOT EXISTS(SELECT 1 FROM library_files WHERE id=b.file_id)''',
            [scope, after],
          );
          // An edit made while the previous POST was in flight belongs to the next pass.
          var deferred = false;
          for (final f in observed) {
            final pending = await _rows(
              '''SELECT 1 FROM library_items d WHERE scope=? AND sync_mark IS NOT NULL
              AND json_type(d.pending,'\$."'||?||'"') IS NOT NULL LIMIT 1''',
              [scope, f.data['id'].toString()],
            );
            if (pending.isNotEmpty) {
              deferred = true;
              break;
            }
          }
          if (deferred) continue;

          final original = observed.where((f) => f.data['file_key'] != 'member:$after').toList();
          if (original.isNotEmpty) {
            final leaf = await _leaf(media, src, cache), locked = src['locked'] == true ? 1 : 0;
            for (final f in original) {
              final id = f.read<int>('id');
              if (f.read<int>('scanned') == 0) {
                await db.customStatement('UPDATE library_source_bindings SET item_id=?,locked=? WHERE file_id=?', [
                  leaf,
                  locked,
                  id,
                ]);
                await db.customStatement(
                  'UPDATE member_media_observed SET match_rev=? WHERE scope=? AND local_file=?',
                  [matchRev, scope, id],
                );
                continue;
              }
              if (f.data['item_id'] != leaf || f.data['match_locked'] != locked) {
                await db.customStatement(
                  "UPDATE library_files SET item_id=?,work_key=?,match_state='matched',match_locked=?,sync_season_number=?,sync_episode_number=? WHERE id=?",
                  [leaf, media, locked, src['season'], src['episode'], id],
                );
              }
              final rawModifiedAt = f.data['modified_at'] as int?;
              final rawCreatedAt = f.data['source_created_at'] as int?;
              final mtime = rawModifiedAt != null && rawModifiedAt > 0
                  ? rawModifiedAt
                  : (rawCreatedAt != null && rawCreatedAt > 0 ? rawCreatedAt : null);
              final facts = {
                'range': f.data['range_key'],
                'path': f.data['kind'] == 'local' ? '/device-file-$after' : f.data['path'],
                if (f.data['kind'] == 'quark' && f.data['remote_id'] != null) 'remote': f.data['remote_id'],
                if (f.data['size'] != null) 'size': f.data['size'],
                if (f.data['version_label'] != null) 'version': f.data['version_label'],
                'mtime': ?mtime,
              };
              await db.customStatement(
                'UPDATE member_media_observed SET match_rev=?,facts=? WHERE scope=? AND local_file=?',
                [matchRev, jsonEncode(facts), scope, id],
              );
            }
          }
          applied.add(after);
        }
        if (applied.isNotEmpty) {
          final slots = List.filled(applied.length, '?').join(',');
          await db.customStatement('UPDATE member_media_links SET needs_apply=0 WHERE scope=? AND fid IN ($slots)', [
            scope,
            ...applied,
          ]);
        }
        await db.customStatement('DELETE FROM member_media_projecting');
      });
      changed = true;
      db.markTablesUpdated([db.libraryFiles, db.libraryItems]);
    }
  }
}
