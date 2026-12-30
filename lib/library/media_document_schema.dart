import '../database/app_database.dart';

const mediaChangeTimeSql = "CAST(ROUND((julianday('now')-2440587.5)*86400000) AS INTEGER)";

/// SQLite enforces a declared foreign key inside a single file. Record only
/// unresolved cross-file references in TEMP, whose actual FK gives them the
/// same statement/COMMIT boundary as native constraints, including during
/// a deferred archive restore. A valid reference never allocates a row.
Future<void> _installScanForeignKeys(AppDatabase db) async {
  // REPLACE may delete an existing parent before inserting its successor.
  await db.customStatement('PRAGMA recursive_triggers=ON');
  await db.customStatement('CREATE TEMP TABLE IF NOT EXISTS scan_missing_parent(id INTEGER PRIMARY KEY CHECK(0))');
  await db.customStatement('''CREATE TEMP TABLE IF NOT EXISTS scan_invalid_references(
    relation TEXT NOT NULL, child_key TEXT NOT NULL, parent_key TEXT NOT NULL,
    missing INTEGER NOT NULL DEFAULT 1 REFERENCES scan_missing_parent(id),
    PRIMARY KEY(relation,child_key)) WITHOUT ROWID''');
  await db.customStatement(
    'CREATE INDEX IF NOT EXISTS temp.idx_scan_invalid_parent ON scan_invalid_references(relation,parent_key)',
  );
  for (final (child, key, column, parent, onDelete) in const [
    ('library_files', 'id', 'mount_id', 'mounts', 'DELETE FROM library_files'),
    ('library_files', 'id', 'item_id', 'library_catalog_entries', 'UPDATE library_files SET item_id=NULL'),
    ('library_scan_states', 'mount_id', 'mount_id', 'mounts', 'DELETE FROM library_scan_states'),
  ]) {
    final relation = '${child}_$column';
    final changedColumns = {key, column}.join(',');
    final missing = 'NEW.$column IS NOT NULL AND NOT EXISTS(SELECT 1 FROM main.$parent WHERE id=NEW.$column)';
    final remember = "INSERT INTO scan_invalid_references(relation,child_key,parent_key)";
    final forgetChild = "DELETE FROM scan_invalid_references WHERE relation='$relation' AND child_key=OLD.$key;";
    final forgetParent = "DELETE FROM scan_invalid_references WHERE relation='$relation' AND parent_key=NEW.id;";
    for (final (name, event, body) in [
      (
        'child_insert',
        'AFTER INSERT ON scan.$child WHEN $missing',
        "$remember VALUES('$relation',NEW.$key,NEW.$column);",
      ),
      (
        'child_update',
        'AFTER UPDATE OF $changedColumns ON scan.$child WHEN OLD.$key IS NOT NEW.$key OR OLD.$column IS NOT NEW.$column',
        "$forgetChild $remember SELECT '$relation',NEW.$key,NEW.$column WHERE $missing;",
      ),
      ('child_delete', 'AFTER DELETE ON scan.$child', forgetChild),
      ('parent_insert', 'AFTER INSERT ON main.$parent', forgetParent),
      (
        'parent_update',
        'AFTER UPDATE OF id ON main.$parent WHEN OLD.id IS NOT NEW.id',
        "$forgetParent $remember SELECT '$relation',$key,OLD.id FROM scan.$child WHERE $column=OLD.id;",
      ),
      ('parent_delete', 'AFTER DELETE ON main.$parent', '$onDelete WHERE $column=OLD.id;'),
    ]) {
      await db.customStatement('CREATE TEMP TRIGGER IF NOT EXISTS fk_${relation}_$name $event BEGIN $body END');
    }
  }
}

/// Editable movie/show documents and unacknowledged changes from the local scanner.
Future<void> createMediaSchema(AppDatabase db) async {
  for (final sql in const [
    'CREATE TABLE IF NOT EXISTS library_season_details (id INTEGER PRIMARY KEY, payload BLOB NOT NULL)',
    '''CREATE TABLE IF NOT EXISTS library_items (
        id INTEGER PRIMARY KEY, scope TEXT NOT NULL, media_id TEXT NOT NULL, media_type TEXT GENERATED ALWAYS AS (CASE WHEN media_id GLOB '*:show:*' THEN 'show' ELSE 'movie' END) VIRTUAL,
        snapshot TEXT NOT NULL DEFAULT '{}', overlay TEXT NOT NULL DEFAULT '{}', local_details TEXT NOT NULL DEFAULT '{}',
        document TEXT GENERATED ALWAYS AS (CASE WHEN overlay='{}' THEN snapshot ELSE json_patch(snapshot,overlay) END) VIRTUAL,
        library_type TEXT GENERATED ALWAYS AS (COALESCE(json_extract(overlay,'\$.library_type'),json_extract(snapshot,'\$.library_type'),media_type)) VIRTUAL,
        changed_at INTEGER GENERATED ALWAYS AS (COALESCE(json_extract(overlay,'\$.changed_at'),json_extract(snapshot,'\$.changed_at'))) VIRTUAL,
        episode_count INTEGER NOT NULL DEFAULT 0, source_count INTEGER NOT NULL DEFAULT 0, source_ids TEXT NOT NULL DEFAULT '[]',
        server_revision INTEGER NOT NULL DEFAULT 0, pending TEXT NOT NULL DEFAULT '{}',
        sync_mark TEXT, UNIQUE(scope,media_id))''',
    "CREATE INDEX IF NOT EXISTS idx_media_remote_keys ON library_items(scope) WHERE source_ids<>'[]'",
    'CREATE INDEX IF NOT EXISTS idx_media_type ON library_items(scope,media_type,media_id)',
    'CREATE INDEX IF NOT EXISTS idx_media_shelf ON library_items(scope,library_type,media_id)',
    'CREATE INDEX IF NOT EXISTS idx_media_pending ON library_items(scope,media_id) WHERE sync_mark IS NOT NULL',
    'CREATE INDEX IF NOT EXISTS idx_member_apply ON member_sync_records(scope,kind,k) WHERE dirty=1',
    'CREATE TABLE IF NOT EXISTS member_media_projecting (singleton INTEGER PRIMARY KEY)',
  ]) {
    await db.customStatement(sql);
  }
  await createSourceBindingSchema(db);
}

Future<void> createSourceBindingSchema(AppDatabase db) async {
  for (final sql in const [
    '''CREATE TABLE IF NOT EXISTS main.library_source_bindings (
        file_id INTEGER PRIMARY KEY, mount_id TEXT NOT NULL REFERENCES mounts(id) ON DELETE CASCADE,
        path TEXT NOT NULL, remote_id TEXT, item_id INTEGER NOT NULL REFERENCES library_catalog_entries(id) ON DELETE CASCADE,
        locked INTEGER NOT NULL)''',
    'CREATE INDEX IF NOT EXISTS main.idx_source_binding_path ON library_source_bindings(mount_id,path)',
    'CREATE INDEX IF NOT EXISTS main.idx_source_binding_remote ON library_source_bindings(mount_id,remote_id) WHERE remote_id IS NOT NULL',
    'CREATE INDEX IF NOT EXISTS main.idx_source_binding_item ON library_source_bindings(item_id)',
    '''CREATE TABLE IF NOT EXISTS main.member_media_links (
        scope TEXT NOT NULL, fid TEXT NOT NULL, media_id TEXT NOT NULL, source TEXT NOT NULL,
        match_rev INTEGER NOT NULL, needs_apply INTEGER NOT NULL DEFAULT 1, PRIMARY KEY(scope,fid))''',
    '''CREATE TABLE IF NOT EXISTS main.member_media_observed (
        scope TEXT NOT NULL, local_file INTEGER NOT NULL, fid TEXT NOT NULL,
        match_rev INTEGER NOT NULL, facts TEXT NOT NULL, origin TEXT, PRIMARY KEY(scope,local_file))''',
    'CREATE INDEX IF NOT EXISTS main.idx_media_observed_fid ON member_media_observed(scope,fid)',
    'CREATE INDEX IF NOT EXISTS main.idx_media_link_apply ON member_media_links(scope,media_id,fid) WHERE needs_apply=1',
  ]) {
    await db.customStatement(sql);
  }
}

Future<void> ensureSharedScanStateSchema(AppDatabase db) async {
  for (final sql in const [
    '''CREATE TABLE IF NOT EXISTS main.member_scan_states (
        scope TEXT NOT NULL,
        range_key TEXT NOT NULL,
        root_folder_id TEXT NOT NULL,
        baseline_epoch INTEGER NOT NULL DEFAULT 0,
        local_watermark INTEGER,
        synced_watermark INTEGER,
        auto_incremental INTEGER,
        auto_updated_at INTEGER NOT NULL DEFAULT 0,
        remote_updated_at INTEGER NOT NULL DEFAULT 0,
        updated_by TEXT,
        needs_push INTEGER NOT NULL DEFAULT 0,
        PRIMARY KEY (scope, range_key))''',
    '''CREATE TABLE IF NOT EXISTS main.member_known_files (
        scope TEXT NOT NULL,
        range_key TEXT NOT NULL,
        fid TEXT NOT NULL,
        media_id TEXT NOT NULL,
        remote_id TEXT,
        path TEXT NOT NULL,
        parent_dir TEXT NOT NULL,
        size INTEGER,
        mtime INTEGER,
        season INTEGER,
        episode INTEGER,
        locked INTEGER NOT NULL DEFAULT 0,
        PRIMARY KEY (scope, range_key, fid))''',
    'CREATE INDEX IF NOT EXISTS main.idx_member_known_files_media ON member_known_files(scope, media_id)',
    'CREATE INDEX IF NOT EXISTS main.idx_member_known_files_remote ON member_known_files(scope, range_key, remote_id) WHERE remote_id IS NOT NULL',
    'CREATE INDEX IF NOT EXISTS main.idx_member_known_files_dir ON member_known_files(scope, range_key, parent_dir)',
    '''CREATE TABLE IF NOT EXISTS main.member_known_files_meta (
        scope TEXT PRIMARY KEY,
        backfill_version INTEGER NOT NULL DEFAULT 0)''',
  ]) {
    await db.customStatement(sql);
  }
}

Future<void> ensureMusicLibrarySchema(AppDatabase db) async {
  for (final sql in const [
    '''CREATE TABLE IF NOT EXISTS main.library_music_extras (
        item_id INTEGER PRIMARY KEY REFERENCES library_catalog_entries(id) ON DELETE CASCADE,
        album_type TEXT,
        track_artist TEXT,
        isrc TEXT,
        mbid TEXT,
        itunes_id TEXT,
        deezer_id TEXT,
        embedded_cover_path TEXT,
        lyrics_json TEXT,
        lyrics_fetched_at INTEGER,
        extra_json TEXT)''',
    '''CREATE TABLE IF NOT EXISTS main.music_scan_states (
        mount_id TEXT PRIMARY KEY REFERENCES mounts(id) ON DELETE CASCADE,
        scan_id INTEGER NOT NULL DEFAULT 0,
        status TEXT NOT NULL DEFAULT 'idle',
        pending TEXT,
        started_at INTEGER,
        finished_at INTEGER,
        last_error TEXT)''',
  ]) {
    await db.customStatement(sql);
  }
}

/// A TEMP object can refer to tables in both database files. Install the
/// projection and referential actions on every writer, including after reopen.
Future<void> installScanRelations(AppDatabase db) async {
  await ensureSharedScanStateSchema(db);
  await ensureMusicLibrarySchema(db);
  await _installScanForeignKeys(db);
  // The numeric handle is used in existing offline documents. Reserve it in
  // main and reclaim it only for the same source after a cache rebuild.
  const bind = '''INSERT INTO library_source_bindings(file_id,mount_id,path,remote_id,item_id,locked)
    SELECT NEW.id,NEW.mount_id,NEW.path,NEW.remote_id,NEW.item_id,NEW.match_locked
    WHERE NEW.role='video' AND NEW.match_state='matched' AND NEW.item_id IS NOT NULL
    ON CONFLICT(file_id) DO UPDATE SET mount_id=excluded.mount_id,path=excluded.path,
      remote_id=excluded.remote_id,item_id=excluded.item_id,locked=excluded.locked;''';
  await db.customStatement(
    'CREATE TEMP TRIGGER remember_source_insert AFTER INSERT ON scan.library_files BEGIN $bind END',
  );
  await db.customStatement('''CREATE TEMP TRIGGER remember_source_update
    AFTER UPDATE OF mount_id,path,remote_id,item_id,match_locked,match_state,role ON scan.library_files
    WHEN OLD.mount_id IS NOT NEW.mount_id OR OLD.path IS NOT NEW.path OR OLD.remote_id IS NOT NEW.remote_id
      OR OLD.item_id IS NOT NEW.item_id OR OLD.match_locked IS NOT NEW.match_locked
      OR OLD.match_state IS NOT NEW.match_state OR OLD.role IS NOT NEW.role
    BEGIN
      DELETE FROM library_source_bindings WHERE file_id=NEW.id AND
        (NEW.role<>'video' OR NEW.match_state<>'matched' OR NEW.item_id IS NULL);
      $bind
    END''');
  await db.customStatement('''CREATE TEMP TRIGGER forget_deleted_source AFTER DELETE ON scan.library_files
    BEGIN DELETE FROM library_source_bindings WHERE file_id=OLD.id; END''');
  // A main-only backup may later be restored beside a newer copy of the
  // same cache. Verify their last common write before trusting local row ids.
  for (final table in ['library_files', 'library_scan_states']) {
    for (final event in ['INSERT', 'UPDATE', 'DELETE']) {
      final highWater = table == 'library_files' && event == 'INSERT' ? ',high_water=max(high_water,NEW.id)' : '';
      await db.customStatement('''CREATE TEMP TRIGGER stamp_${table}_$event AFTER $event ON scan.$table BEGIN
        UPDATE library_cache_state SET stamp=randomblob(16)$highWater;
        UPDATE scan_cache_stamp SET stamp=(SELECT stamp FROM library_cache_state);
      END''');
    }
  }
  await db.customStatement(
    '''CREATE TEMP VIEW IF NOT EXISTS member_local_media_sources AS SELECT f.id AS local_file,i.id AS leaf,s.id AS show_id,
      CASE i.kind WHEN 'episode' THEN s.work_key ELSE i.work_key END AS media_id,COALESCE(s.library_type,i.library_type) AS shelf,
      COALESCE(o.scope,(SELECT scope FROM member_sync_active),'guest') AS scope,
      COALESCE(obs.fid,'local:'||f.id) AS fid, i.kind AS leaf_kind,
      COALESCE(i.season_number,1) AS sn, i.episode_number AS en,
      json_object('mount',f.mount_id,'path',f.path,'remote',f.remote_id,'size',f.size,
        'mtime',CASE WHEN f.modified_at>0 THEN f.modified_at WHEN f.source_created_at>0 THEN f.source_created_at END,
        'file_key',f.file_key,'version',f.version_label,'season',i.season_number,'episode',i.episode_number,
        'locked',MAX(f.match_locked,i.locked),'local_id',f.id,'duration',f.duration_ms,
        'width',f.width,'height',f.height,'container',f.container,'codec',f.video_codec,'streams',f.streams,'probed',f.probed_at,
        'subtitles',json((SELECT json_group_array(json_object('id',sub.id,'path',sub.path,'remote',sub.remote_id,
          'size',sub.size,'language',sub.language)) FROM library_files sub WHERE sub.owner_file_id=f.id AND sub.role='subtitle'))) AS edit
      FROM library_files f JOIN library_catalog_entries i ON i.id=f.item_id
      LEFT JOIN library_catalog_entries p ON p.id=i.parent_id
      LEFT JOIN library_catalog_entries s ON s.id=COALESCE(i.show_id,p.show_id,p.parent_id)
      LEFT JOIN member_mount_owners o ON o.local_id=f.mount_id
      LEFT JOIN member_media_observed obs ON obs.scope=COALESCE(o.scope,(SELECT scope FROM member_sync_active),'guest') AND obs.local_file=f.id
      WHERE f.mount_id NOT GLOB 'cloud:*' AND f.role='video' AND f.match_state='matched' AND i.library_type<>'pending'
      AND ((i.kind='movie' AND i.work_key IS NOT NULL) OR
           (i.kind='episode' AND s.kind='show' AND s.work_key IS NOT NULL AND i.episode_number IS NOT NULL))''',
  );
  const subtitleList = """(SELECT json_group_array(json_object('id',s.id,'path',s.path,'remote',s.remote_id,
    'size',s.size,'language',s.language)) FROM library_files s WHERE s.owner_file_id=v.local_file AND s.role='subtitle')""";
  String cacheSubtitles(String owner) =>
      """UPDATE library_items SET local_details=json_set(local_details,'\$."'||$owner||'".subtitles',json(
          (SELECT $subtitleList FROM member_local_media_sources v WHERE v.local_file=$owner)))
        WHERE (scope,media_id) IN (SELECT scope,media_id FROM member_local_media_sources WHERE local_file=$owner);""";
  for (final (name, event, condition, owner) in [
    ('insert', 'INSERT', "NEW.role='subtitle'", 'NEW.owner_file_id'),
    ('update', 'UPDATE OF path,owner_file_id,remote_id,language,size', "NEW.role='subtitle'", 'NEW.owner_file_id'),
    ('delete', 'DELETE', "OLD.role='subtitle'", 'OLD.owner_file_id'),
    (
      'old_owner',
      'UPDATE OF owner_file_id',
      "OLD.role='subtitle' AND OLD.owner_file_id IS NOT NEW.owner_file_id",
      'OLD.owner_file_id',
    ),
  ]) {
    await db.customStatement(
      'CREATE TEMP TRIGGER IF NOT EXISTS media_subtitle_$name AFTER $event ON scan.library_files WHEN $condition BEGIN ${cacheSubtitles(owner)} END',
    );
  }
  String stage(String where) =>
      '''
    INSERT INTO library_items(scope,media_id,pending,overlay,sync_mark)
    SELECT scope,media_id,json_object(CAST(local_file AS TEXT),json(
        CASE WHEN fid <> 'local:'||local_file THEN json_object('edit',json(edit))
             WHEN leaf_kind='episode' THEN json_array(sn,en,fid) ELSE json_array(fid) END)),
        CASE WHEN leaf_kind='episode' THEN json_object('media_id',media_id,'library_type',shelf,'changed_at',$mediaChangeTimeSql,'seasons',json_object(CAST(sn AS TEXT),
          json_object(CAST(en AS TEXT),json_object(fid,json(edit)))))
        ELSE json_object('media_id',media_id,'library_type',shelf,'changed_at',$mediaChangeTimeSql,'sources',json_object(fid,json(edit))) END,hex(randomblob(16))
    FROM member_local_media_sources WHERE $where
    ON CONFLICT(scope,media_id) DO UPDATE SET overlay=json_patch(library_items.overlay,excluded.overlay),pending=json_patch(library_items.pending,excluded.pending),sync_mark=excluded.sync_mark;''';
  const columns = [
    'mount_id',
    'file_key',
    'item_id',
    'match_state',
    'match_locked',
    'path',
    'remote_id',
    'size',
    'modified_at',
    'source_created_at',
    'version_label',
    'work_key',
    'role',
  ];
  final changed = columns.map((c) => 'OLD.$c IS NOT NEW.$c').join(' OR ');
  const local = 'NOT EXISTS(SELECT 1 FROM member_media_projecting)';
  // Resolve from the edited leaf or show outwards, using the hierarchy and file indexes.
  // The parent lookup also covers scanner episodes whose show_id has not yet been set.
  String filesForEntry(String entry) =>
      '''local_file IN (SELECT f.id FROM library_files f INDEXED BY idx_library_files_item WHERE f.item_id IN (
        SELECT $entry.id UNION ALL SELECT id FROM library_catalog_entries WHERE $entry.kind='show' AND show_id=$entry.id
        UNION ALL SELECT ep.id FROM library_catalog_entries season
        CROSS JOIN library_catalog_entries ep INDEXED BY idx_library_items_parent ON ep.parent_id=season.id
        WHERE $entry.kind='show' AND (season.parent_id=$entry.id OR season.show_id=$entry.id) AND ep.show_id IS NULL))''';
  // Removing a former placement here changes only the local overlay. This also
  // keeps a guest's document immediately correct when the scraper changes an episode number.
  await db.customStatement("""CREATE TEMP VIEW IF NOT EXISTS member_scan_locations AS
    SELECT *,CASE WHEN leaf_kind='episode' THEN '\$.seasons."'||sn||'"."'||en||'"."'||fid||'"'
      ELSE '\$.sources."'||fid||'"' END AS json_path FROM member_local_media_sources""");
  await db.customStatement(
    """CREATE TEMP TRIGGER IF NOT EXISTS media_remove_location INSTEAD OF DELETE ON temp.member_scan_locations
    BEGIN UPDATE library_items SET overlay=json_set(overlay,OLD.json_path,NULL,'\$.changed_at',$mediaChangeTimeSql),
      pending=json_remove(pending,'\$."'||OLD.local_file||'"') WHERE scope=OLD.scope AND media_id=OLD.media_id; END""",
  );
  await db.customStatement(
    """CREATE TEMP TRIGGER IF NOT EXISTS media_file_reassigned BEFORE UPDATE OF item_id ON scan.library_files
    WHEN $local AND OLD.item_id IS NOT NEW.item_id AND OLD.item_id IS NOT NULL BEGIN
      DELETE FROM member_scan_locations WHERE local_file=OLD.id; END""",
  );
  await db.customStatement("""CREATE TEMP TRIGGER IF NOT EXISTS media_root_reidentified
    BEFORE UPDATE OF work_key,season_number,episode_number ON main.library_catalog_entries
    WHEN $local AND (OLD.work_key IS NOT NEW.work_key OR OLD.season_number IS NOT NEW.season_number
        OR OLD.episode_number IS NOT NEW.episode_number)
    BEGIN DELETE FROM member_scan_locations WHERE ${filesForEntry('OLD')}; END""");
  await db.customStatement(
    """CREATE TEMP TRIGGER IF NOT EXISTS media_shelf_changed AFTER UPDATE OF library_type ON main.library_catalog_entries
    WHEN $local AND OLD.library_type IS NOT NEW.library_type AND NEW.kind IN ('movie','show') AND NEW.library_type<>'pending'
    BEGIN UPDATE library_items SET overlay=json_set(overlay,'\$.library_type',NEW.library_type,'\$.changed_at',$mediaChangeTimeSql),sync_mark=hex(randomblob(16))
      WHERE scope=COALESCE((SELECT scope FROM member_sync_active),'guest') AND media_id=NEW.work_key; END""",
  );
  for (final (event, condition, name) in [
    ('INSERT', local, 'insert'),
    ('UPDATE OF ${columns.join(',')}', '$local AND ($changed)', 'update'),
  ]) {
    await db.customStatement(
      'CREATE TEMP TRIGGER IF NOT EXISTS media_file_$name AFTER $event ON scan.library_files '
      'WHEN $condition BEGIN ${stage('local_file=NEW.id')} END',
    );
  }
  await db.customStatement('''CREATE TEMP TRIGGER IF NOT EXISTS media_work_identity
    AFTER UPDATE OF work_key,locked,season_number,episode_number ON main.library_catalog_entries
    WHEN $local AND (OLD.work_key IS NOT NEW.work_key OR OLD.locked IS NOT NEW.locked OR
      OLD.season_number IS NOT NEW.season_number OR OLD.episode_number IS NOT NEW.episode_number)
    BEGIN ${stage(filesForEntry('NEW'))} END''');
}
