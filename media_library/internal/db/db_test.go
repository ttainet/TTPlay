package db

import (
	"database/sql"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"ttplay/media_library/internal/vault"
)

func openTestStore(t *testing.T) *Store {
	t.Helper()
	dir := t.TempDir()
	v, err := vault.Open(dir, "")
	if err != nil {
		t.Fatalf("open vault: %v", err)
	}
	s, err := Open(dir, v)
	if err != nil {
		t.Fatalf("open db: %v", err)
	}
	t.Cleanup(func() { _ = s.Close() })
	return s
}

func TestMigrationsIdempotencyAndAllTables(t *testing.T) {
	dir := t.TempDir()
	v, err := vault.Open(dir, "")
	if err != nil {
		t.Fatalf("open vault: %v", err)
	}
	s1, err := Open(dir, v)
	if err != nil {
		t.Fatalf("first open: %v", err)
	}
	if _, err := os.Stat(filepath.Join(dir, "library.db")); err != nil {
		t.Fatalf("expected library.db file: %v", err)
	}
	ver, err := s1.SchemaVersion()
	if err != nil || ver != 17 {
		_ = s1.Close()
		t.Fatalf("schema version = %d, err = %v, want 17", ver, err)
	}
	_ = s1.Close()

	// Reopening must be idempotent without failing on existing tables/indexes.
	s2, err := Open(dir, v)
	if err != nil {
		t.Fatalf("second open: %v", err)
	}
	defer s2.Close()
	ver2, err := s2.SchemaVersion()
	if err != nil || ver2 != 17 {
		t.Fatalf("schema version on reopen = %d, err = %v, want 17", ver2, err)
	}

	expectedTables := []string{
		"schema_migrations", "drive_apps", "drive_logins",
		"platform_admins", "admin_sessions", "server_settings", "invite_codes", "audit_logs",
		"meta_works_cache", "meta_seasons_cache", "meta_people_cache", "meta_search_cache",
		"meta_music_artists_cache", "meta_music_albums_cache", "meta_music_identify_cache",
		"meta_music_search_cache", "meta_music_lyrics_cache",
		"subtitle_search_cache", "subtitle_file_cache",
		"danmaku_search_cache", "danmaku_comment_cache",
		"client_logs",
		"crash_events", "crash_symbols",
		"work_id_links", "accounts", "account_key_wraps", "devices", "sessions", "qr_login_sessions", "account_library_records", "watch_progress", "favorites",
		"sync_kv", "lists", "list_entries", "change_log",
	}
	var stale int
	if err := s2.ReadDB().QueryRow("SELECT COUNT(*) FROM sqlite_master WHERE name IN ('sources','media_items','identify_queue','account_login_tickets','drive_accounts')").Scan(&stale); err != nil || stale != 0 {
		t.Fatal("obsolete schema", stale, err)
	}
	for _, tbl := range expectedTables {
		var name string
		if err := s2.ReadDB().QueryRow(`SELECT name FROM sqlite_master WHERE type='table' AND name = ?`, tbl).Scan(&name); err != nil {
			t.Fatalf("missing table %s: %v", tbl, err)
		}
	}

	// Verify the identity and revision columns used by private account sync.
	for _, checkSQL := range []string{
		`SELECT account_id,device_id FROM sessions LIMIT 0`,
		`SELECT last_sync_at,last_library_pull_at,last_library_push_at,last_library_revision,last_state_sync_at,last_change_seq FROM devices LIMIT 0`,
		`SELECT recovery_salt, recovery_hash FROM accounts LIMIT 0`,
		`SELECT poll_secret_hash FROM qr_login_sessions LIMIT 0`,
		`SELECT revision,entity_key,digest,deleted,updated_at,updated_by_device_id FROM account_library_records LIMIT 0`,
		`SELECT device_id FROM change_log LIMIT 0`,
	} {
		if _, err := s2.ReadDB().Exec(checkSQL); err != nil {
			t.Fatalf("account schema column check failed (%s): %v", checkSQL, err)
		}
	}
}

func TestMigrationV11ToV12(t *testing.T) {
	dir := t.TempDir()
	dbPath := filepath.Join(dir, "library.db")
	rawDB, err := sql.Open("sqlite", dbPath)
	if err != nil {
		t.Fatalf("open raw sqlite: %v", err)
	}
	_, err = rawDB.Exec(`
		CREATE TABLE schema_migrations(version INTEGER PRIMARY KEY, name TEXT NOT NULL, applied_at INTEGER NOT NULL);
		INSERT INTO schema_migrations VALUES (11, 'account_local_first', 1000);
		CREATE TABLE accounts (
			id TEXT PRIMARY KEY,
			username TEXT NOT NULL UNIQUE,
			email TEXT UNIQUE,
			password_salt TEXT NOT NULL,
			password_hash TEXT NOT NULL,
			must_change_password INTEGER NOT NULL DEFAULT 0,
			status TEXT NOT NULL DEFAULT 'active',
			delete_after INTEGER,
			registered_ip TEXT NOT NULL DEFAULT '',
			last_active_at INTEGER,
			created_at INTEGER NOT NULL,
			updated_at INTEGER NOT NULL,
			recovery_salt TEXT NOT NULL DEFAULT '',
			recovery_hash TEXT NOT NULL DEFAULT '',
			nickname TEXT NOT NULL DEFAULT '',
			avatar TEXT NOT NULL DEFAULT '',
			next_change_seq INTEGER NOT NULL DEFAULT 0,
			min_retained_seq INTEGER NOT NULL DEFAULT 0,
			quota_max_sources INTEGER NOT NULL DEFAULT 20,
			quota_max_files INTEGER NOT NULL DEFAULT 200000
		);
		CREATE TABLE devices (
			id TEXT PRIMARY KEY,
			account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
			device_class TEXT NOT NULL,
			platform TEXT NOT NULL DEFAULT '',
			name TEXT NOT NULL DEFAULT '',
			app_version TEXT NOT NULL DEFAULT '',
			last_seen_at INTEGER NOT NULL,
			created_at INTEGER NOT NULL
		);
		CREATE TABLE account_library_records (
			revision INTEGER PRIMARY KEY AUTOINCREMENT,
			account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
			kind TEXT NOT NULL CHECK(kind IN ('media','mount','range','folder','credential','iptv','connection')),
			entity_key TEXT NOT NULL,
			digest TEXT NOT NULL,
			source_count INTEGER NOT NULL DEFAULT 0 CHECK(source_count>=0),
			ciphertext TEXT NOT NULL,
			deleted INTEGER NOT NULL CHECK(kind <> 'media' OR deleted=0),
			UNIQUE(account_id, kind, entity_key)
		);
		CREATE TABLE change_log (
			account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
			seq INTEGER NOT NULL,
			entity TEXT NOT NULL,
			entity_id TEXT NOT NULL,
			op TEXT NOT NULL,
			created_at INTEGER NOT NULL,
			PRIMARY KEY (account_id, seq)
		);
		INSERT INTO accounts(id, username, password_salt, password_hash, created_at, updated_at, next_change_seq)
		VALUES ('acc-1', 'alice', 'salt', 'hash', 1000, 1000, 1);
		INSERT INTO devices(id, account_id, device_class, platform, name, app_version, last_seen_at, created_at)
		VALUES ('dev-1', 'acc-1', 'desktop', 'Windows', 'Desk', '2.26.34', 2000, 1000);
		INSERT INTO account_library_records(account_id, kind, entity_key, digest, source_count, ciphertext, deleted)
		VALUES ('acc-1', 'media', 'k1', 'd1', 2, 'cipher', 0);
		INSERT INTO change_log(account_id, seq, entity, entity_id, op, created_at)
		VALUES ('acc-1', 1, 'progress', 'tmdb:movie:1', 'upsert', 1500);
	`)
	_ = rawDB.Close()
	if err != nil {
		t.Fatalf("seed v11 db: %v", err)
	}

	v, err := vault.Open(dir, "")
	if err != nil {
		t.Fatalf("open vault: %v", err)
	}
	store, err := Open(dir, v)
	if err != nil {
		t.Fatalf("upgrade v11 -> v12: %v", err)
	}
	defer store.Close()

	ver, err := store.SchemaVersion()
	if err != nil || ver != 17 {
		t.Fatalf("schema version = %d, err = %v, want 17", ver, err)
	}

	var lastSync sql.NullInt64
	var lastLibRev, lastChangeSeq int64
	if err := store.ReadDB().QueryRow(
		`SELECT last_sync_at, last_library_revision, last_change_seq FROM devices WHERE id = 'dev-1'`,
	).Scan(&lastSync, &lastLibRev, &lastChangeSeq); err != nil {
		t.Fatalf("query upgraded device: %v", err)
	}
	if lastSync.Valid || lastLibRev != 0 || lastChangeSeq != 0 {
		t.Fatalf("unexpected upgraded device defaults: sync=%v rev=%d seq=%d", lastSync, lastLibRev, lastChangeSeq)
	}

	var updatedAt int64
	var updatedBy string
	if err := store.ReadDB().QueryRow(
		`SELECT updated_at, updated_by_device_id FROM account_library_records WHERE entity_key = 'k1'`,
	).Scan(&updatedAt, &updatedBy); err != nil {
		t.Fatalf("query upgraded record: %v", err)
	}
	if updatedAt != 0 || updatedBy != "" {
		t.Fatalf("unexpected upgraded record defaults: updatedAt=%d updatedBy=%q", updatedAt, updatedBy)
	}

	var logDevID string
	if err := store.ReadDB().QueryRow(
		`SELECT device_id FROM change_log WHERE account_id = 'acc-1' AND seq = 1`,
	).Scan(&logDevID); err != nil {
		t.Fatalf("query upgraded change_log: %v", err)
	}
	if logDevID != "" {
		t.Fatalf("unexpected change_log device_id: %q", logDevID)
	}
}

func TestSettingsEncryptionAndInspectableTablesAllowlist(t *testing.T) {
	s := openTestStore(t)

	apiKey := "v3-secret-tmdb-key-9988"
	regMode := RegistrationModeInvite
	minProto := 2
	updated, err := s.UpdateServerSettings(ServerSettingsUpdate{
		TmdbAPIKey:         &apiKey,
		RegistrationMode:   &regMode,
		MinProtocolVersion: &minProto,
	})
	if err != nil {
		t.Fatalf("update settings: %v", err)
	}
	if !updated.TmdbAPIKeySet || updated.TmdbAPIKey != apiKey || updated.TmdbAPIKeyMasked != "****9988" {
		t.Fatalf("unexpected tmdb key state: %+v", updated)
	}
	if updated.ServerName != DefaultServerName || updated.RegistrationMode != RegistrationModeInvite || updated.MinProtocolVersion != 2 {
		t.Fatalf("unexpected v1 settings: %+v", updated)
	}

	rawStored := s.GetSetting("tmdb_api_key_enc", "")
	if rawStored == "" || rawStored == apiKey {
		t.Fatalf("tmdb_api_key_enc was not encrypted: %q", rawStored)
	}

	// Reject invalid registration_mode or source_add_policy_json
	badMode := "everyone"
	if _, err := s.UpdateServerSettings(ServerSettingsUpdate{RegistrationMode: &badMode}); err == nil {
		t.Fatal("expected error for invalid registration_mode")
	}
	badPolicy := "not-json"
	if _, err := s.UpdateServerSettings(ServerSettingsUpdate{SourceAddPolicyJSON: &badPolicy}); err == nil {
		t.Fatal("expected error for invalid source_add_policy_json")
	}

	// Inspectable tables must only include public metadata tables (D8).
	tables, _, err := s.ListInspectableTables()
	if err != nil {
		t.Fatalf("list inspectable tables: %v", err)
	}
	if len(tables) != 14 {
		t.Fatalf("expected 14 public inspectable tables, got %d", len(tables))
	}
	for _, tbl := range tables {
		if tbl.Group != "cache" && tbl.Group != "link" {
			t.Fatalf("unexpected inspectable table group: %+v", tbl)
		}
	}

	// Danmu comment cache hours supports -1 (permanent), 0 (off), and rejects < -1.
	negOne := -1
	if updated, err := s.UpdateServerSettings(ServerSettingsUpdate{DanmuCommentCacheHours: &negOne}); err != nil || updated.DanmuCommentCacheHours != -1 {
		t.Fatalf("expected danmu_comment_cache_hours=-1 to be accepted, got %+v err=%v", updated.DanmuCommentCacheHours, err)
	}
	if got := s.GetServerSettings(); got.DanmuCommentCacheHours != -1 {
		t.Fatalf("expected persisted danmu_comment_cache_hours=-1, got %d", got.DanmuCommentCacheHours)
	}
	badNeg := -2
	if _, err := s.UpdateServerSettings(ServerSettingsUpdate{DanmuCommentCacheHours: &badNeg}); err == nil {
		t.Fatal("expected danmu_comment_cache_hours=-2 to be rejected")
	}
	for _, forbidden := range []string{"media_items", "media_files", "accounts", "sources", "source_credentials"} {
		if _, err := s.QueryInspectableTable(t.Context(), forbidden, "", 10, 0, false); err == nil {
			t.Fatalf("querying private table %q must fail", forbidden)
		}
	}
}

func TestMigrationV13ToV14(t *testing.T) {
	dir := t.TempDir()
	dbPath := filepath.Join(dir, "library.db")
	rawDB, err := sql.Open("sqlite", dbPath)
	if err != nil {
		t.Fatalf("open raw sqlite: %v", err)
	}
	if _, err := rawDB.Exec(accountSchema); err != nil {
		t.Fatalf("exec accountSchema: %v", err)
	}
	for _, stmt := range []string{
		`CREATE TABLE schema_migrations(version INTEGER PRIMARY KEY,name TEXT NOT NULL,applied_at INTEGER NOT NULL)`,
		`INSERT INTO schema_migrations VALUES (13,'oauth_drives',1000)`,
		`CREATE TABLE drive_apps (provider TEXT PRIMARY KEY, settings TEXT NOT NULL)`,
		`CREATE TABLE drive_accounts (id TEXT PRIMARY KEY, owner TEXT NOT NULL, provider TEXT NOT NULL, subject TEXT NOT NULL, label TEXT NOT NULL, tokens TEXT NOT NULL)`,
		`CREATE TABLE drive_logins (id TEXT PRIMARY KEY, owner TEXT NOT NULL, provider TEXT NOT NULL, state TEXT NOT NULL UNIQUE, verifier TEXT NOT NULL, status TEXT NOT NULL, expires INTEGER NOT NULL, result TEXT NOT NULL DEFAULT '', nonce TEXT NOT NULL DEFAULT '', expected TEXT NOT NULL DEFAULT '')`,
		`INSERT INTO drive_apps VALUES ('quark-fn', 'sealed')`,
		`INSERT INTO drive_accounts VALUES ('acc-1', 'u1', 'quark-fn', 'sub-1', 'User', 'secret-token')`,
	} {
		if _, err := rawDB.Exec(stmt); err != nil {
			t.Fatalf("seed v13 stmt %q: %v", stmt, err)
		}
	}
	_ = rawDB.Close()

	v, err := vault.Open(dir, "")
	if err != nil {
		t.Fatalf("open vault: %v", err)
	}
	store, err := Open(dir, v)
	if err != nil {
		t.Fatalf("migrate v13 -> v14: %v", err)
	}
	defer store.Close()

	ver, err := store.SchemaVersion()
	if err != nil || ver != 17 {
		t.Fatalf("schema version = %d, err = %v, want 17", ver, err)
	}
	var count int
	if err := store.ReadDB().QueryRow("SELECT COUNT(*) FROM sqlite_master WHERE type='table' AND name='drive_accounts'").Scan(&count); err != nil || count != 0 {
		t.Fatalf("drive_accounts should be dropped, count=%d err=%v", count, err)
	}
	for _, kept := range []string{"drive_apps", "drive_logins", "crash_events", "crash_symbols"} {
		if err := store.ReadDB().QueryRow("SELECT COUNT(*) FROM sqlite_master WHERE type='table' AND name=?", kept).Scan(&count); err != nil || count != 1 {
			t.Fatalf("%s should be preserved, count=%d err=%v", kept, count, err)
		}
	}
}

func TestMigrationV14ToV15(t *testing.T) {
	dir := t.TempDir()
	dbPath := filepath.Join(dir, "library.db")
	rawDB, err := sql.Open("sqlite", dbPath)
	if err != nil {
		t.Fatalf("open raw sqlite: %v", err)
	}
	if _, err := rawDB.Exec(accountSchema); err != nil {
		t.Fatalf("exec accountSchema: %v", err)
	}
	if _, err := rawDB.Exec(driveSchema); err != nil {
		t.Fatalf("exec driveSchema: %v", err)
	}
	for _, stmt := range []string{
		`CREATE TABLE schema_migrations(version INTEGER PRIMARY KEY,name TEXT NOT NULL,applied_at INTEGER NOT NULL)`,
		`INSERT INTO schema_migrations VALUES (14,'stateless_oauth_drives',1000)`,
		`INSERT INTO drive_apps VALUES ('quark-fn', 'sealed')`,
	} {
		if _, err := rawDB.Exec(stmt); err != nil {
			t.Fatalf("seed v14 stmt %q: %v", stmt, err)
		}
	}
	_ = rawDB.Close()

	v, err := vault.Open(dir, "")
	if err != nil {
		t.Fatalf("open vault: %v", err)
	}
	store, err := Open(dir, v)
	if err != nil {
		t.Fatalf("migrate v14 -> v15: %v", err)
	}
	defer store.Close()

	ver, err := store.SchemaVersion()
	if err != nil || ver != 17 {
		t.Fatalf("schema version = %d, err = %v, want 17", ver, err)
	}
	for _, tbl := range []string{"drive_apps", "drive_logins", "crash_events", "crash_symbols"} {
		var count int
		if err := store.ReadDB().QueryRow("SELECT COUNT(*) FROM sqlite_master WHERE type='table' AND name=?", tbl).Scan(&count); err != nil || count != 1 {
			t.Fatalf("missing table %s after v14 -> v15 migration: count=%d err=%v", tbl, count, err)
		}
	}
	var val string
	if err := store.ReadDB().QueryRow(`SELECT settings FROM drive_apps WHERE provider='quark-fn'`).Scan(&val); err != nil || val != "sealed" {
		t.Fatalf("existing drive_apps row modified or lost: val=%q err=%v", val, err)
	}
}

func TestMigrationV15ToV16(t *testing.T) {
	dir := t.TempDir()
	dbPath := filepath.Join(dir, "library.db")
	rawDB, err := sql.Open("sqlite", dbPath)
	if err != nil {
		t.Fatalf("open raw sqlite: %v", err)
	}
	// Seed a v15 schema with the legacy 7-kind CHECK constraint.
	legacySchema := strings.Replace(
		accountSchema,
		"CHECK(kind IN ('media','mount','range','folder','credential','iptv','connection','scan_state'))",
		"CHECK(kind IN ('media','mount','range','folder','credential','iptv','connection'))",
		1,
	)
	for _, stmt := range []string{
		legacySchema,
		driveSchema,
		crashSchema,
		`CREATE TABLE schema_migrations(version INTEGER PRIMARY KEY,name TEXT NOT NULL,applied_at INTEGER NOT NULL)`,
		`INSERT INTO schema_migrations VALUES (15,'crash_reports_and_symbols',1000)`,
		`INSERT INTO accounts(id,username,password_salt,password_hash,created_at,updated_at) VALUES ('acc-1','alice','s','h',1000,1000)`,
		`INSERT INTO account_library_records(revision,account_id,kind,entity_key,digest,source_count,ciphertext,deleted,updated_at,updated_by_device_id) VALUES (5,'acc-1','media','k1','d1',2,'cipher',0,1500,'dev-1')`,
	} {
		if _, err := rawDB.Exec(stmt); err != nil {
			t.Fatalf("seed v15 stmt: %v", err)
		}
	}
	_ = rawDB.Close()

	v, err := vault.Open(dir, "")
	if err != nil {
		t.Fatalf("open vault: %v", err)
	}
	store, err := Open(dir, v)
	if err != nil {
		t.Fatalf("migrate v15 -> v16: %v", err)
	}
	defer store.Close()

	ver, err := store.SchemaVersion()
	if err != nil || ver != 17 {
		t.Fatalf("schema version = %d, err = %v, want 17", ver, err)
	}
	var keptRev int64
	var keptKey string
	if err := store.ReadDB().QueryRow(`SELECT revision, entity_key FROM account_library_records WHERE account_id='acc-1' AND kind='media'`).Scan(&keptRev, &keptKey); err != nil || keptRev != 5 || keptKey != "k1" {
		t.Fatalf("existing media record lost or altered: rev=%d key=%q err=%v", keptRev, keptKey, err)
	}
	res, err := store.DB().Exec(`INSERT INTO account_library_records(account_id,kind,entity_key,digest,source_count,ciphertext,deleted) VALUES ('acc-1','scan_state','r1','d2',0,'cipher2',0)`)
	if err != nil {
		t.Fatalf("insert scan_state after migration failed: %v", err)
	}
	newRev, err := res.LastInsertId()
	if err != nil || newRev <= 5 {
		t.Fatalf("expected new revision > 5, got %d err=%v", newRev, err)
	}
	if _, err := store.DB().Exec(`INSERT INTO account_library_records(account_id,kind,entity_key,digest,source_count,ciphertext,deleted) VALUES ('acc-1','music','m1','d3',1,'cipher3',0)`); err != nil {
		t.Fatalf("insert music after migration failed: %v", err)
	}
}
