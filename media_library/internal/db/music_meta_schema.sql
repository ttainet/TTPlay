CREATE TABLE IF NOT EXISTS meta_music_artists_cache (
    provider     TEXT NOT NULL,
    external_id  TEXT NOT NULL,
    lang         TEXT NOT NULL,
    name         TEXT NOT NULL DEFAULT '',
    payload_json TEXT NOT NULL,
    fetched_at   INTEGER NOT NULL,
    expires_at   INTEGER NOT NULL,
    PRIMARY KEY (provider, external_id, lang)
);

CREATE TABLE IF NOT EXISTS meta_music_albums_cache (
    provider     TEXT NOT NULL,
    external_id  TEXT NOT NULL,
    lang         TEXT NOT NULL,
    title        TEXT NOT NULL DEFAULT '',
    artist_name  TEXT NOT NULL DEFAULT '',
    release_date TEXT NOT NULL DEFAULT '',
    payload_json TEXT NOT NULL,
    fetched_at   INTEGER NOT NULL,
    expires_at   INTEGER NOT NULL,
    PRIMARY KEY (provider, external_id, lang)
);

CREATE TABLE IF NOT EXISTS meta_music_identify_cache (
    fingerprint_key TEXT PRIMARY KEY,
    matched         INTEGER NOT NULL DEFAULT 0,
    canonical_key   TEXT NOT NULL DEFAULT '',
    payload_json    TEXT NOT NULL,
    fetched_at      INTEGER NOT NULL,
    expires_at      INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS meta_music_search_cache (
    cache_key    TEXT PRIMARY KEY,
    provider     TEXT NOT NULL,
    kind         TEXT NOT NULL,
    query        TEXT NOT NULL,
    artist       TEXT NOT NULL DEFAULT '',
    lang         TEXT NOT NULL,
    payload_json TEXT NOT NULL,
    fetched_at   INTEGER NOT NULL,
    expires_at   INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS meta_music_lyrics_cache (
    cache_key   TEXT PRIMARY KEY,
    provider    TEXT NOT NULL DEFAULT '',
    synced      INTEGER NOT NULL DEFAULT 0,
    lrc_text    TEXT NOT NULL DEFAULT '',
    plain_text  TEXT NOT NULL DEFAULT '',
    fetched_at  INTEGER NOT NULL,
    expires_at  INTEGER NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_meta_music_artists_expires ON meta_music_artists_cache(expires_at);
CREATE INDEX IF NOT EXISTS idx_meta_music_albums_expires ON meta_music_albums_cache(expires_at);
CREATE INDEX IF NOT EXISTS idx_meta_music_identify_expires ON meta_music_identify_cache(expires_at);
CREATE INDEX IF NOT EXISTS idx_meta_music_search_expires ON meta_music_search_cache(expires_at);
CREATE INDEX IF NOT EXISTS idx_meta_music_lyrics_expires ON meta_music_lyrics_cache(expires_at);
