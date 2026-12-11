CREATE TABLE platform_admins (
    id                   TEXT PRIMARY KEY,
    username             TEXT NOT NULL UNIQUE,
    password_salt        TEXT NOT NULL,
    password_hash        TEXT NOT NULL,
    must_change_password INTEGER NOT NULL DEFAULT 1,
    last_login_at        INTEGER,
    last_login_ip        TEXT NOT NULL DEFAULT '',
    created_at           INTEGER NOT NULL,
    updated_at           INTEGER NOT NULL
    );

CREATE TABLE admin_sessions (
    token_id     TEXT PRIMARY KEY,
    admin_id     TEXT NOT NULL REFERENCES platform_admins(id) ON DELETE CASCADE,
    token_hash   TEXT NOT NULL UNIQUE,
    ip           TEXT NOT NULL DEFAULT '',
    user_agent   TEXT NOT NULL DEFAULT '',
    created_at   INTEGER NOT NULL,
    last_used_at INTEGER NOT NULL,
    expires_at   INTEGER NOT NULL
    );

CREATE TABLE server_settings (
    key   TEXT PRIMARY KEY,
    value TEXT NOT NULL
    );

CREATE TABLE invite_codes (
    code       TEXT PRIMARY KEY,
    created_by TEXT NOT NULL,
    max_uses   INTEGER NOT NULL DEFAULT 1,
    used_count INTEGER NOT NULL DEFAULT 0,
    expires_at INTEGER,
    revoked    INTEGER NOT NULL DEFAULT 0,
    note       TEXT NOT NULL DEFAULT '',
    created_at INTEGER NOT NULL
    );

CREATE TABLE audit_logs (
    id           INTEGER PRIMARY KEY AUTOINCREMENT,
    actor_type   TEXT NOT NULL,
    actor_id     TEXT NOT NULL,
    account_id TEXT,
    action       TEXT NOT NULL,
    target_type  TEXT NOT NULL DEFAULT '',
    target_id    TEXT NOT NULL DEFAULT '',
    detail_json  TEXT NOT NULL DEFAULT '{}',
    ip           TEXT NOT NULL DEFAULT '',
    created_at   INTEGER NOT NULL
    );

CREATE TABLE meta_works_cache (
    provider     TEXT NOT NULL,
    kind         TEXT NOT NULL,
    external_id  TEXT NOT NULL,
    lang         TEXT NOT NULL,
    payload_json TEXT NOT NULL,
    status       TEXT NOT NULL DEFAULT '',
    release_date TEXT NOT NULL DEFAULT '',
    fetched_at   INTEGER NOT NULL,
    expires_at   INTEGER NOT NULL,
    PRIMARY KEY (provider, kind, external_id, lang)
    );

CREATE TABLE meta_seasons_cache (
    provider      TEXT NOT NULL,
    external_id   TEXT NOT NULL,
    season_number INTEGER NOT NULL,
    lang          TEXT NOT NULL,
    payload_json  TEXT NOT NULL,
    fetched_at    INTEGER NOT NULL,
    expires_at    INTEGER NOT NULL,
    PRIMARY KEY (provider, external_id, season_number, lang)
    );

CREATE TABLE meta_people_cache (
    provider     TEXT NOT NULL,
    person_id    TEXT NOT NULL,
    name         TEXT NOT NULL,
    profile_path TEXT NOT NULL DEFAULT '',
    extra_json   TEXT NOT NULL DEFAULT '{}',
    fetched_at   INTEGER NOT NULL,
    expires_at   INTEGER NOT NULL,
    PRIMARY KEY (provider, person_id)
    );

CREATE TABLE meta_search_cache (
    cache_key    TEXT PRIMARY KEY,
    provider     TEXT NOT NULL,
    kind         TEXT NOT NULL,
    query        TEXT NOT NULL,
    year         INTEGER NOT NULL DEFAULT 0,
    lang         TEXT NOT NULL,
    payload_json TEXT NOT NULL,
    fetched_at   INTEGER NOT NULL,
    expires_at   INTEGER NOT NULL
    );

CREATE TABLE work_id_links (
    kind           TEXT NOT NULL,
    provider       TEXT NOT NULL,
    external_id    TEXT NOT NULL,
    canonical_key  TEXT NOT NULL,
    implied_season INTEGER NOT NULL DEFAULT 0,
    updated_at     INTEGER NOT NULL,
    PRIMARY KEY (kind, provider, external_id)
    );

CREATE TABLE accounts (
    id                   TEXT PRIMARY KEY,
    username             TEXT NOT NULL UNIQUE,
    email                TEXT UNIQUE,
    password_salt        TEXT NOT NULL,
    password_hash        TEXT NOT NULL,
    must_change_password INTEGER NOT NULL DEFAULT 0,
    status               TEXT NOT NULL DEFAULT 'active',
    delete_after         INTEGER,
    registered_ip        TEXT NOT NULL DEFAULT '',
    last_active_at       INTEGER,
    created_at           INTEGER NOT NULL,
    updated_at           INTEGER NOT NULL
    , recovery_salt TEXT NOT NULL DEFAULT '', recovery_hash TEXT NOT NULL DEFAULT '', nickname TEXT NOT NULL DEFAULT '', avatar TEXT NOT NULL DEFAULT '', next_change_seq INTEGER NOT NULL DEFAULT 0, min_retained_seq INTEGER NOT NULL DEFAULT 0, quota_max_sources INTEGER NOT NULL DEFAULT 20, quota_max_files INTEGER NOT NULL DEFAULT 200000);

CREATE TABLE account_key_wraps (
    id              TEXT PRIMARY KEY,
    account_id    TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    wrap_type       TEXT NOT NULL,
    subject_id      TEXT NOT NULL,
    kdf_alg         TEXT NOT NULL,
    kdf_salt        TEXT NOT NULL,
    kdf_params_json TEXT NOT NULL,
    wrapped_hk      TEXT NOT NULL,
    key_epoch       INTEGER NOT NULL DEFAULT 1,
    created_at      INTEGER NOT NULL,
    updated_at      INTEGER NOT NULL,
    UNIQUE (account_id, wrap_type, subject_id)
    );

CREATE TABLE devices (
    id                   TEXT PRIMARY KEY,
    account_id           TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    device_class         TEXT NOT NULL,
    platform             TEXT NOT NULL DEFAULT '',
    name                 TEXT NOT NULL DEFAULT '',
    app_version          TEXT NOT NULL DEFAULT '',
    last_seen_at         INTEGER NOT NULL,
    created_at           INTEGER NOT NULL,
    last_sync_at         INTEGER,
    last_library_pull_at INTEGER,
    last_library_push_at INTEGER,
    last_library_revision INTEGER NOT NULL DEFAULT 0,
    last_state_sync_at   INTEGER,
    last_change_seq      INTEGER NOT NULL DEFAULT 0
    );

CREATE TABLE sessions (
    token_id     TEXT PRIMARY KEY,
    account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    device_id    TEXT NOT NULL REFERENCES devices(id) ON DELETE CASCADE,
    token_hash   TEXT NOT NULL UNIQUE,
    ip           TEXT NOT NULL DEFAULT '',
    created_at   INTEGER NOT NULL,
    last_used_at INTEGER NOT NULL,
    expires_at   INTEGER NOT NULL
    );

CREATE TABLE qr_login_sessions (
    qr_id            TEXT PRIMARY KEY,
    device_class     TEXT NOT NULL,
    platform         TEXT NOT NULL DEFAULT '',
    device_name      TEXT NOT NULL DEFAULT '',
    ephemeral_pubkey TEXT NOT NULL,
    status           TEXT NOT NULL DEFAULT 'pending',
    account_id TEXT REFERENCES accounts(id) ON DELETE CASCADE,
    encrypted_hk     TEXT,
    issued_token     TEXT,
    expires_at       INTEGER NOT NULL,
    created_at       INTEGER NOT NULL
    , poll_secret_hash TEXT NOT NULL DEFAULT '');

CREATE TABLE watch_progress (
    account_id            TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    progress_key         TEXT NOT NULL,
    work_key             TEXT,
    season_number        INTEGER NOT NULL DEFAULT -1,
    episode_number       INTEGER NOT NULL DEFAULT -1,
    last_file_id         INTEGER,
    position_ms          INTEGER NOT NULL DEFAULT 0,
    duration_ms          INTEGER,
    watched              INTEGER NOT NULL DEFAULT 0,
    play_count           INTEGER NOT NULL DEFAULT 0,
    last_played_at       INTEGER,
    hidden_from_continue INTEGER NOT NULL DEFAULT 0,
    updated_at           INTEGER NOT NULL, last_mutation TEXT NOT NULL DEFAULT '',
    PRIMARY KEY (account_id, progress_key)
    );

CREATE TABLE favorites (
    account_id    TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    work_key     TEXT NOT NULL,
    created_at   INTEGER NOT NULL,
    PRIMARY KEY (account_id, work_key)
    );

CREATE TABLE lists (
    id            TEXT PRIMARY KEY,
    account_id  TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    kind          TEXT NOT NULL,
    title         TEXT NOT NULL,
    summary       TEXT,
    poster_source TEXT,
    tmdb_id       TEXT,
    created_at    INTEGER NOT NULL,
    updated_at    INTEGER NOT NULL
    );

CREATE TABLE list_entries (
    list_id        TEXT NOT NULL REFERENCES lists(id) ON DELETE CASCADE,
    entry_key      TEXT NOT NULL,
    work_key       TEXT NOT NULL,
    season_number  INTEGER NOT NULL DEFAULT -1,
    episode_number INTEGER NOT NULL DEFAULT -1,
    sort_order     INTEGER NOT NULL DEFAULT 0,
    added_at       INTEGER NOT NULL,
    PRIMARY KEY (list_id, entry_key)
    );

CREATE TABLE change_log (
    account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    seq          INTEGER NOT NULL,
    entity       TEXT NOT NULL,
    entity_id    TEXT NOT NULL,
    op           TEXT NOT NULL,
    created_at   INTEGER NOT NULL,
    device_id    TEXT NOT NULL DEFAULT '',
    PRIMARY KEY (account_id, seq)
    );

CREATE TABLE subtitle_search_cache (
    cache_key    TEXT PRIMARY KEY,
    payload_json TEXT NOT NULL,
    fetched_at   INTEGER NOT NULL,
    expires_at   INTEGER NOT NULL
    );

CREATE TABLE subtitle_file_cache (
    cache_key    TEXT PRIMARY KEY,
    provider     TEXT NOT NULL,
    filename     TEXT NOT NULL,
    format       TEXT NOT NULL,
    language     TEXT NOT NULL,
    sha256       TEXT NOT NULL,
    content_utf8 TEXT NOT NULL,
    fetched_at   INTEGER NOT NULL,
    expires_at   INTEGER NOT NULL
    );

CREATE TABLE sync_kv (
    account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    namespace    TEXT NOT NULL,
    item_key     TEXT NOT NULL,
    work_key     TEXT,
    value_json   TEXT NOT NULL DEFAULT '{}',
    updated_at   INTEGER NOT NULL,
    deleted      INTEGER NOT NULL DEFAULT 0,
    PRIMARY KEY (account_id, namespace, item_key)
    );

CREATE TABLE danmaku_search_cache (
    cache_key    TEXT PRIMARY KEY,
    payload_json TEXT NOT NULL,
    fetched_at   INTEGER NOT NULL,
    expires_at   INTEGER NOT NULL
    );

CREATE TABLE danmaku_comment_cache (
    cache_key      TEXT PRIMARY KEY,
    episode_id     TEXT NOT NULL,
    source_url     TEXT NOT NULL DEFAULT '',
    video_duration REAL NOT NULL DEFAULT 0,
    comment_count  INTEGER NOT NULL DEFAULT 0,
    payload_json   TEXT NOT NULL,
    fetched_at     INTEGER NOT NULL,
    expires_at     INTEGER NOT NULL
    );

CREATE TABLE client_logs (
    id           TEXT PRIMARY KEY,
    device_name  TEXT NOT NULL DEFAULT '',
    platform     TEXT NOT NULL DEFAULT '',
    os_version   TEXT NOT NULL DEFAULT '',
    app_version  TEXT NOT NULL DEFAULT '',
    is_tv        INTEGER NOT NULL DEFAULT 0,
    source       TEXT NOT NULL DEFAULT 'logs_screen',
    client_ip    TEXT NOT NULL DEFAULT '',
    size_bytes   INTEGER NOT NULL DEFAULT 0,
    line_count   INTEGER NOT NULL DEFAULT 0,
    preview      TEXT NOT NULL DEFAULT '',
    content      TEXT NOT NULL,
    created_date TEXT NOT NULL,
    created_at   INTEGER NOT NULL
    );

CREATE TABLE account_library_records (
    revision INTEGER PRIMARY KEY AUTOINCREMENT,
    account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    kind TEXT NOT NULL CHECK(kind IN ('media','mount','range','folder','credential','iptv','connection','scan_state')), entity_key TEXT NOT NULL, digest TEXT NOT NULL,
    source_count INTEGER NOT NULL DEFAULT 0 CHECK(source_count>=0),
    ciphertext TEXT NOT NULL, deleted INTEGER NOT NULL CHECK(kind <> 'media' OR deleted=0),
    updated_at INTEGER NOT NULL DEFAULT 0,
    updated_by_device_id TEXT NOT NULL DEFAULT '',
    UNIQUE(account_id, kind, entity_key)
    );

CREATE INDEX idx_admin_sessions_expires ON admin_sessions(expires_at);

CREATE INDEX idx_admin_sessions_admin ON admin_sessions(admin_id);

CREATE INDEX idx_audit_logs_created ON audit_logs(created_at);

CREATE INDEX idx_audit_logs_account ON audit_logs(account_id, created_at);

CREATE INDEX idx_audit_logs_actor ON audit_logs(actor_type, actor_id, created_at);

CREATE INDEX idx_meta_works_expires ON meta_works_cache(expires_at);

CREATE INDEX idx_meta_seasons_expires ON meta_seasons_cache(expires_at);

CREATE INDEX idx_meta_people_expires ON meta_people_cache(expires_at);

CREATE INDEX idx_meta_search_expires ON meta_search_cache(expires_at);

CREATE INDEX idx_work_id_links_canonical ON work_id_links(canonical_key);

CREATE INDEX idx_accounts_status ON accounts(status, delete_after);

CREATE INDEX idx_key_wraps_subject ON account_key_wraps(wrap_type, subject_id);

CREATE INDEX idx_devices_account ON devices(account_id);

CREATE INDEX idx_sessions_expires ON sessions(expires_at);

CREATE INDEX idx_sessions_account ON sessions(account_id);

CREATE INDEX idx_sessions_device ON sessions(device_id);

CREATE INDEX idx_qr_login_expires ON qr_login_sessions(expires_at);

CREATE INDEX idx_mwp_account_work ON watch_progress(account_id, account_id, work_key);

CREATE INDEX idx_subtitle_search_cache_exp ON subtitle_search_cache(expires_at);

CREATE INDEX idx_subtitle_file_cache_exp ON subtitle_file_cache(expires_at);

CREATE INDEX idx_sync_kv_account_work ON sync_kv(account_id, work_key) WHERE work_key IS NOT NULL AND work_key != '';

CREATE INDEX idx_sync_kv_account_updated ON sync_kv(account_id, updated_at);

CREATE INDEX idx_danmaku_search_cache_exp ON danmaku_search_cache(expires_at);

CREATE INDEX idx_danmaku_comment_cache_exp ON danmaku_comment_cache(expires_at);

CREATE INDEX idx_client_logs_created_at ON client_logs(created_at DESC);

CREATE INDEX idx_client_logs_created_date ON client_logs(created_date DESC, created_at DESC);

CREATE INDEX idx_client_logs_device_name ON client_logs(device_name);

CREATE INDEX idx_client_logs_platform ON client_logs(platform);

CREATE INDEX idx_account_library_delta ON account_library_records(account_id,revision);

CREATE INDEX idx_account_library_updated ON account_library_records(account_id, updated_at DESC);

CREATE INDEX idx_progress_played ON watch_progress(account_id,last_played_at);

CREATE INDEX idx_progress_work ON watch_progress(account_id,work_key);

CREATE INDEX idx_lists_account ON lists(account_id,kind);

CREATE UNIQUE INDEX idx_list_tmdb ON lists(account_id,kind,tmdb_id) WHERE tmdb_id IS NOT NULL AND tmdb_id != '';
