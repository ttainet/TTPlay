package api

import (
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
	"time"
	"ttplay/media_library/internal/account"
	"ttplay/media_library/internal/db"
	"ttplay/media_library/internal/events"
	"ttplay/media_library/internal/library"
	"ttplay/media_library/internal/metadata"
	"ttplay/media_library/internal/platform"
	"ttplay/media_library/internal/security"
	"ttplay/media_library/internal/userdata"
	"ttplay/media_library/internal/vault"
)

func TestAccountLibraryIsolationAndRetry(t *testing.T) {
	srv, _, _ := newTestAPIServer(t, "")
	a, accountA, _ := mustRegisterAndLoginDevice(t, srv, "private_a", db.DeviceClassDesktop, "10.1.1.1:4000", true)
	b, accountB, _ := mustRegisterAndLoginDevice(t, srv, "private_b", db.DeviceClassDesktop, "10.1.1.2:4000", true)
	path := "/api/v1/account/library"
	item := userdata.LibraryRecord{Kind: "mount", Key: strings.Repeat("a", 64), Digest: strings.Repeat("b", 64), Ciphertext: base64.StdEncoding.EncodeToString(make([]byte, 32))}
	post := func() userdata.LibraryAck {
		res := doJSONReq(srv, http.MethodPost, path, a, "", nil, map[string]any{"items": []userdata.LibraryRecord{item}})
		var out struct{ Acks []userdata.LibraryAck }
		if res.Code != 200 || json.Unmarshal(res.Body.Bytes(), &out) != nil || len(out.Acks) != 1 {
			t.Fatal(res.Code, res.Body.String())
		}
		return out.Acks[0]
	}
	profile := doJSONReq(srv, http.MethodGet, "/api/v1/auth/profile", a, "", nil, nil)
	if profile.Code != 200 || !strings.Contains(profile.Body.String(), accountA) || strings.Contains(profile.Body.String(), accountB) {
		t.Fatal("account profile", profile.Body.String())
	}
	cached := doJSONReq(srv, http.MethodGet, "/api/v1/auth/profile", a, "", map[string]string{"If-None-Match": profile.Header().Get("ETag")}, nil)
	if cached.Code != http.StatusNotModified {
		t.Fatal("account profile cache", cached.Code)
	}
	first := post()
	if !first.Applied || post() != first {
		t.Fatal("retry allocated a revision")
	}
	item.Digest = strings.Repeat("c", 64)
	if r := post(); r.Applied || r.Revision != first.Revision {
		t.Fatal("stale writer replaced source")
	}
	other := doJSONReq(srv, http.MethodGet, path, b, "", nil, nil)
	if other.Code != 200 || !strings.Contains(other.Body.String(), `"items":[]`) {
		t.Fatal(other.Body.String())
	}
	if items, err := srv.UserData.AccountLibraryPage(&account.Principal{AccountID: accountB}, 0); err != nil || len(items) > 0 {
		t.Fatal("account isolation", items, err)
	}
	item.Revision = first.Revision
	item.Deleted = true
	item.Ciphertext = ""
	removed := post()
	rows, err := srv.UserData.AccountLibraryPage(&account.Principal{AccountID: accountA}, first.Revision)
	if err != nil || len(rows) != 1 || !rows[0].Deleted || rows[0].Revision != removed.Revision {
		t.Fatal("delta after deletion", rows, err)
	}
}

func TestMediaRecordsOnlyAcceptUpserts(t *testing.T) {
	srv, _, _ := newTestAPIServer(t, "")
	_, accountID, _ := mustRegisterAndLoginDevice(t, srv, "media_upserts", db.DeviceClassDesktop, "10.1.1.5:4000", true)
	p := &account.Principal{AccountID: accountID}
	for _, kind := range []string{"media"} {
		item := userdata.LibraryRecord{Kind: kind, Key: strings.Repeat("1", 64), Digest: strings.Repeat("2", 64), Ciphertext: base64.StdEncoding.EncodeToString(make([]byte, 33))}
		merge := func() userdata.LibraryAck {
			t.Helper()
			acks, err := srv.UserData.MergeAccountLibrary(p, []userdata.LibraryRecord{item})
			if err != nil || len(acks) != 1 || !acks[0].Applied {
				t.Fatal(acks, err)
			}
			return acks[0]
		}
		first := merge()
		if merge() != first {
			t.Fatalf("%s duplicate allocated a revision", kind)
		}
		item.Revision = first.Revision
		item.Deleted = true
		item.Ciphertext = ""
		if _, err := srv.UserData.MergeAccountLibrary(p, []userdata.LibraryRecord{item}); !errors.Is(err, userdata.ErrInvalidInput) {
			t.Fatalf("%s deletion returned %v", kind, err)
		}
		if delta, err := srv.UserData.AccountLibraryPage(p, first.Revision); err != nil || len(delta) != 0 {
			t.Fatal(delta, err)
		}
	}
	rows, err := srv.UserData.AccountLibraryPage(p, 0)
	if err != nil || len(rows) != 1 || rows[0].Deleted {
		t.Fatal(rows, err)
	}
}

func TestMediaDocumentPagesAndConcurrentCursor(t *testing.T) {
	srv, _, _ := newTestAPIServer(t, "")
	_, accountID, _ := mustRegisterAndLoginDevice(t, srv, "long_series", db.DeviceClassDesktop, "10.1.1.5:4000", true)
	p := &account.Principal{AccountID: accountID}
	payload := base64.StdEncoding.EncodeToString(make([]byte, 600<<10))
	var records []userdata.LibraryRecord
	for i := 0; i < 4; i++ {
		records = append(records, userdata.LibraryRecord{Kind: "media", Key: fmt.Sprintf("%064x", i),
			Digest: strings.Repeat("b", 64), SourceCount: 1000, Ciphertext: payload})
	}
	acks, err := srv.UserData.MergeAccountLibrary(p, records, 0)
	if err != nil {
		t.Fatal(err)
	}
	// A short page can still have a successor when documents are large.
	page, more, err := srv.UserData.AccountLibraryPageWithLimit(p, 0)
	if err != nil || !more || len(page) != 2 {
		t.Fatalf("first page size=%d more=%v err=%v", len(page), more, err)
	}
	tail, more, err := srv.UserData.AccountLibraryPageWithLimit(p, page[1].Revision)
	if err != nil || more || len(tail) != 2 || tail[1].Revision != acks[3].Revision {
		t.Fatalf("tail size=%d more=%v err=%v", len(tail), more, err)
	}
	records[0].Revision = acks[0].Revision
	records[0].Digest = strings.Repeat("c", 64)
	if _, err := srv.UserData.MergeAccountLibrary(p, records[:1], page[1].Revision); !errors.Is(err, userdata.ErrLibraryAdvanced) {
		t.Fatalf("stale device did not pull intervening writes: %v", err)
	}
	// A reassignment writes the old and new documents together. One incorrect
	// base version must roll back the other document in the same transaction.
	records[1].Digest = strings.Repeat("d", 64)
	if _, err := srv.UserData.MergeAccountLibrary(p, records[:2], acks[3].Revision); !errors.Is(err, userdata.ErrLibraryAdvanced) {
		t.Fatal(err)
	}
	delta, err := srv.UserData.AccountLibraryPage(p, acks[3].Revision)
	if err != nil || len(delta) != 0 {
		t.Fatalf("partial conflict commit: %d records, %v", len(delta), err)
	}
}

func TestAccountLibraryConfigScope(t *testing.T) {
	srv, _, _ := newTestAPIServer(t, "")
	tok, accountID, devID := mustRegisterAndLoginDevice(t, srv, "config_scope", db.DeviceClassDesktop, "10.1.1.8:4000", true)
	cipher := base64.StdEncoding.EncodeToString(make([]byte, 32))
	digest := strings.Repeat("d", 64)
	records := []userdata.LibraryRecord{
		{Kind: "mount", Key: fmt.Sprintf("%064x", 1), Digest: digest, Ciphertext: cipher},
		{Kind: "media", Key: fmt.Sprintf("%064x", 2), Digest: digest, Ciphertext: cipher, SourceCount: 1},
		{Kind: "range", Key: fmt.Sprintf("%064x", 3), Digest: digest, Ciphertext: cipher},
		{Kind: "folder", Key: fmt.Sprintf("%064x", 4), Digest: digest, Ciphertext: cipher},
		{Kind: "credential", Key: fmt.Sprintf("%064x", 5), Digest: digest, Ciphertext: cipher},
		{Kind: "iptv", Key: fmt.Sprintf("%064x", 6), Digest: digest, Ciphertext: cipher},
		{Kind: "connection", Key: fmt.Sprintf("%064x", 7), Digest: digest, Ciphertext: cipher},
	}
	res := doJSONReq(srv, http.MethodPost, "/api/v1/account/library", tok, "", nil, map[string]any{"items": records})
	if res.Code != http.StatusOK {
		t.Fatalf("post status=%d body=%s", res.Code, res.Body.String())
	}
	var postOut struct{ Acks []userdata.LibraryAck }
	if err := json.Unmarshal(res.Body.Bytes(), &postOut); err != nil || len(postOut.Acks) != len(records) {
		t.Fatalf("acks err=%v body=%s", err, res.Body.String())
	}
	// Mark one config record deleted to confirm tombstones appear under scope=config.
	delRes := doJSONReq(srv, http.MethodPost, "/api/v1/account/library", tok, "", nil, map[string]any{
		"items": []userdata.LibraryRecord{{
			Kind:     "iptv",
			Key:      records[5].Key,
			Digest:   strings.Repeat("e", 64),
			Revision: postOut.Acks[5].Revision,
			Deleted:  true,
		}},
	})
	if delRes.Code != http.StatusOK {
		t.Fatalf("delete status=%d body=%s", delRes.Code, delRes.Body.String())
	}

	// Pin device cursor to 0 beforehand and verify scope=config leaves last_library_revision untouched.
	if _, err := srv.Store.DB().Exec(`UPDATE devices SET last_library_revision = 0 WHERE id = ? AND account_id = ?`, devID, accountID); err != nil {
		t.Fatal(err)
	}

	cfgRes := doJSONReq(srv, http.MethodGet, "/api/v1/account/library?after=0&scope=config", tok, "", nil, nil)
	if cfgRes.Code != http.StatusOK {
		t.Fatalf("config get status=%d body=%s", cfgRes.Code, cfgRes.Body.String())
	}
	var cfgOut struct {
		Scope string                   `json:"scope"`
		Items []userdata.LibraryRecord `json:"items"`
		More  bool                     `json:"more"`
	}
	if err := json.Unmarshal(cfgRes.Body.Bytes(), &cfgOut); err != nil {
		t.Fatal(err)
	}
	if cfgOut.Scope != "config" || cfgOut.More {
		t.Fatalf("unexpected scope/more: %+v", cfgOut)
	}
	seenKinds := make(map[string]bool)
	var sawDeletedIptv bool
	for _, it := range cfgOut.Items {
		if it.Kind == "media" {
			t.Fatalf("scope=config leaked media record: %+v", it)
		}
		seenKinds[it.Kind] = true
		if it.Kind == "iptv" && it.Deleted {
			sawDeletedIptv = true
		}
	}
	for _, want := range []string{"mount", "range", "folder", "credential", "iptv", "connection"} {
		if !seenKinds[want] {
			t.Fatalf("missing kind %q in config scope: %+v", want, cfgOut.Items)
		}
	}
	if !sawDeletedIptv {
		t.Fatalf("expected deleted iptv tombstone in scope=config: %+v", cfgOut.Items)
	}

	var devRev int64
	if err := srv.Store.ReadDB().QueryRow(`SELECT last_library_revision FROM devices WHERE id = ? AND account_id = ?`, devID, accountID).Scan(&devRev); err != nil {
		t.Fatal(err)
	}
	if devRev != 0 {
		t.Fatalf("expected scope=config not to overwrite device last_library_revision, got %d", devRev)
	}

	// Verify after pagination within scope=config.
	tailRes := doJSONReq(srv, http.MethodGet, fmt.Sprintf("/api/v1/account/library?after=%d&scope=config", postOut.Acks[4].Revision), tok, "", nil, nil)
	if tailRes.Code != http.StatusOK {
		t.Fatalf("tail status=%d body=%s", tailRes.Code, tailRes.Body.String())
	}
	var tailOut struct {
		Items []userdata.LibraryRecord `json:"items"`
	}
	if err := json.Unmarshal(tailRes.Body.Bytes(), &tailOut); err != nil {
		t.Fatal(err)
	}
	if len(tailOut.Items) != 2 || tailOut.Items[0].Kind != "connection" || tailOut.Items[1].Kind != "iptv" {
		t.Fatalf("unexpected tail items: %+v", tailOut.Items)
	}

	badRes := doJSONReq(srv, http.MethodGet, "/api/v1/account/library?scope=unknown", tok, "", nil, nil)
	if badRes.Code != http.StatusBadRequest {
		t.Fatalf("expected 400 for invalid scope, got %d body=%s", badRes.Code, badRes.Body.String())
	}
}

func TestAccountLibraryScanState(t *testing.T) {
	srv, _, _ := newTestAPIServer(t, "")
	tokA, _, _ := mustRegisterAndLoginDevice(t, srv, "scan_state_a", db.DeviceClassDesktop, "10.1.2.1:4000", true)
	tokB, _, _ := mustRegisterAndLoginDevice(t, srv, "scan_state_b", db.DeviceClassDesktop, "10.1.2.2:4000", true)

	cipher1 := base64.StdEncoding.EncodeToString(make([]byte, 32))
	cipher2 := base64.StdEncoding.EncodeToString(make([]byte, 40))
	key := strings.Repeat("a", 64)
	digest1 := strings.Repeat("b", 64)
	digest2 := strings.Repeat("c", 64)

	// 1. Create initial scan_state record
	res1 := doJSONReq(srv, http.MethodPost, "/api/v1/account/library", tokA, "", nil, map[string]any{
		"items": []userdata.LibraryRecord{{
			Kind:       "scan_state",
			Key:        key,
			Digest:     digest1,
			Ciphertext: cipher1,
		}},
	})
	if res1.Code != http.StatusOK {
		t.Fatalf("initial post status=%d body=%s", res1.Code, res1.Body.String())
	}
	var out1 struct{ Acks []userdata.LibraryAck }
	if err := json.Unmarshal(res1.Body.Bytes(), &out1); err != nil || len(out1.Acks) != 1 || !out1.Acks[0].Applied {
		t.Fatalf("unexpected ack1: %v body=%s", err, res1.Body.String())
	}
	rev1 := out1.Acks[0].Revision

	// 2. Stale revision must be rejected (applied=false)
	staleRes := doJSONReq(srv, http.MethodPost, "/api/v1/account/library", tokA, "", nil, map[string]any{
		"items": []userdata.LibraryRecord{{
			Kind:       "scan_state",
			Key:        key,
			Digest:     digest2,
			Ciphertext: cipher2,
			Revision:   0,
		}},
	})
	var staleOut struct{ Acks []userdata.LibraryAck }
	if staleRes.Code != http.StatusOK || json.Unmarshal(staleRes.Body.Bytes(), &staleOut) != nil || len(staleOut.Acks) != 1 || staleOut.Acks[0].Applied || staleOut.Acks[0].Revision != rev1 {
		t.Fatalf("expected conflict ack with rev=%d, got status=%d body=%s", rev1, staleRes.Code, staleRes.Body.String())
	}

	// 3. Matching revision succeeds
	res2 := doJSONReq(srv, http.MethodPost, "/api/v1/account/library", tokA, "", nil, map[string]any{
		"items": []userdata.LibraryRecord{{
			Kind:       "scan_state",
			Key:        key,
			Digest:     digest2,
			Ciphertext: cipher2,
			Revision:   rev1,
		}},
	})
	var out2 struct{ Acks []userdata.LibraryAck }
	if res2.Code != http.StatusOK || json.Unmarshal(res2.Body.Bytes(), &out2) != nil || len(out2.Acks) != 1 || !out2.Acks[0].Applied || out2.Acks[0].Revision <= rev1 {
		t.Fatalf("expected update ack, got status=%d body=%s", res2.Code, res2.Body.String())
	}
	rev2 := out2.Acks[0].Revision

	// 4. Returned by both scope=config and full pull
	for _, url := range []string{"/api/v1/account/library?after=0&scope=config", "/api/v1/account/library?after=0"} {
		getRes := doJSONReq(srv, http.MethodGet, url, tokA, "", nil, nil)
		var getOut struct {
			Items []userdata.LibraryRecord `json:"items"`
		}
		if getRes.Code != http.StatusOK || json.Unmarshal(getRes.Body.Bytes(), &getOut) != nil {
			t.Fatalf("get %s failed: %d %s", url, getRes.Code, getRes.Body.String())
		}
		if len(getOut.Items) != 1 || getOut.Items[0].Kind != "scan_state" || getOut.Items[0].Key != key || getOut.Items[0].Revision != rev2 || getOut.Items[0].Digest != digest2 {
			t.Fatalf("unexpected items from %s: %+v", url, getOut.Items)
		}
	}

	// 5. Account B cannot see Account A's scan_state
	otherRes := doJSONReq(srv, http.MethodGet, "/api/v1/account/library?after=0&scope=config", tokB, "", nil, nil)
	var otherOut struct {
		Items []userdata.LibraryRecord `json:"items"`
	}
	if otherRes.Code != http.StatusOK || json.Unmarshal(otherRes.Body.Bytes(), &otherOut) != nil || len(otherOut.Items) != 0 {
		t.Fatalf("expected empty items for account B, got %d %s", otherRes.Code, otherRes.Body.String())
	}
}

func TestAccountProgressCursorAndConflicts(t *testing.T) {
	srv, _, _ := newTestAPIServer(t, "")
	_, progressAccountID, _ := mustRegisterAndLoginDevice(t, srv, "progress_cursor", db.DeviceClassDesktop, "10.2.1.1:4000", true)
	p := &account.Principal{AccountID: progressAccountID}
	for i := 0; i < 505; i++ {
		if _, err := srv.UserData.UpsertProgress(p, userdata.UpsertProgressRequest{WorkKey: fmt.Sprintf("tmdb:movie:%04d", i), PositionMs: 20000}); err != nil {
			t.Fatal(err)
		}
	}
	page, key, err := srv.UserData.ProgressPage(p, "", 500)
	if err != nil || len(page) != 500 || key == "" {
		t.Fatal(len(page), key, err)
	}
	row := page[0]
	base := row.UpdatedAt
	req := userdata.UpsertProgressRequest{WorkKey: row.WorkKey, PositionMs: 35000, BaseUpdatedAt: &base, MutationID: "view-2"}
	ack, err := srv.UserData.UpsertProgress(p, req)
	if err != nil || ack.PositionMs != 35000 {
		t.Fatal(ack, err)
	}
	repeat, err := srv.UserData.UpsertProgress(p, req)
	if err != nil || repeat.UpdatedAt != ack.UpdatedAt {
		t.Fatal("duplicate", repeat, err)
	}
	zero := int64(0)
	req.BaseUpdatedAt = &zero
	req.MutationID = "guest"
	req.PositionMs = 20000
	imported, err := srv.UserData.UpsertProgress(p, req)
	if err != nil || imported.PositionMs != 35000 {
		t.Fatal("guest replaced progress", imported, err)
	}
	tail, end, err := srv.UserData.ProgressPage(p, key, 500)
	if err != nil || end != "" || len(tail) != 5 || tail[0].ProgressKey <= key {
		t.Fatal(len(tail), end, err)
	}
}
func TestFlutterAccountLibraryRoundTrip(t *testing.T) {
	runFlutterAccountLibrary(t, "test/library_cloud/member_library_round_trip_test.dart")
}

func TestFlutterQuarkSharedIncrementalAcceptance(t *testing.T) {
	flutter := os.Getenv("TTPLAY_TEST_FLUTTER")
	if flutter == "" {
		t.Skip("set TTPLAY_TEST_FLUTTER to the Flutter executable for the cross-client acceptance test")
	}

	dir := t.TempDir()
	v, err := vault.Open(dir, "")
	if err != nil {
		t.Fatal(err)
	}
	seedStore, err := db.Open(dir, v)
	if err != nil {
		t.Fatal(err)
	}
	for _, stmt := range []string{
		`CREATE TABLE account_library_records_v15 (
			revision INTEGER PRIMARY KEY AUTOINCREMENT,
			account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
			kind TEXT NOT NULL CHECK(kind IN ('media','mount','range','folder','credential','iptv','connection')),
			entity_key TEXT NOT NULL,
			digest TEXT NOT NULL,
			source_count INTEGER NOT NULL DEFAULT 0 CHECK(source_count>=0),
			ciphertext TEXT NOT NULL,
			deleted INTEGER NOT NULL CHECK(kind <> 'media' OR deleted=0),
			updated_at INTEGER NOT NULL DEFAULT 0,
			updated_by_device_id TEXT NOT NULL DEFAULT '',
			UNIQUE(account_id, kind, entity_key)
		)`,
		`DROP TABLE account_library_records`,
		`ALTER TABLE account_library_records_v15 RENAME TO account_library_records`,
		`CREATE INDEX idx_account_library_delta ON account_library_records(account_id,revision)`,
		`CREATE INDEX idx_account_library_updated ON account_library_records(account_id, updated_at DESC)`,
		`INSERT INTO accounts(id,username,password_salt,password_hash,created_at,updated_at) VALUES ('legacy-acc','legacy_user','s','h',1000,1000)`,
		`INSERT INTO account_library_records(revision,account_id,kind,entity_key,digest,source_count,ciphertext,deleted,updated_at,updated_by_device_id) VALUES (5,'legacy-acc','media','legacy-k1','d1',1,'cipher1',0,1500,'dev-legacy')`,
		`DELETE FROM schema_migrations WHERE version >= 16`,
	} {
		if _, err := seedStore.DB().Exec(stmt); err != nil {
			_ = seedStore.Close()
			t.Fatalf("seed legacy v15 stmt: %v", err)
		}
	}
	if err := seedStore.Close(); err != nil {
		t.Fatal(err)
	}

	// Reopen via real db.Open to verify live v15 -> v16 migration before serving requests.
	store, err := db.Open(dir, v)
	if err != nil {
		t.Fatalf("live v15->v16 reopen failed: %v", err)
	}
	defer func() { _ = store.Close() }()

	ver, err := store.SchemaVersion()
	if err != nil || ver != 16 {
		t.Fatalf("expected schema v16 after live reopen, got %d err=%v", ver, err)
	}
	var keptRev int64
	var keptKey string
	if err := store.ReadDB().QueryRow(`SELECT revision, entity_key FROM account_library_records WHERE account_id='legacy-acc' AND kind='media'`).Scan(&keptRev, &keptKey); err != nil || keptRev != 5 || keptKey != "legacy-k1" {
		t.Fatalf("legacy media row not preserved across migration: rev=%d key=%q err=%v", keptRev, keptKey, err)
	}

	limiter := security.NewLoginLimiter()
	platSvc, err := platform.NewService(store, limiter, "")
	if err != nil {
		t.Fatal(err)
	}
	if _, err := platSvc.EnsureDefaultAdmin("", ""); err != nil {
		t.Fatal(err)
	}
	accSvc := account.NewService(store, limiter)
	now := time.Now()
	platSvc.SetClock(func() time.Time { return now })
	accSvc.SetClock(func() time.Time { return now })

	metaSvc := metadata.NewService(store)
	scraper := library.NewScraper(store, metaSvc)
	hub := events.NewHub()
	srv := NewServer(store, metaSvc, scraper, hub, platSvc, accSvc)
	srv.Acc.SetClock(time.Now)

	server := httptest.NewServer(srv.Mux)
	defer server.Close()

	cmd := exec.Command(flutter, "test", "--no-pub", "--reporter", "expanded", "test/library_cloud/quark_shared_incremental_acceptance_test.dart")
	cmd.Dir = filepath.Join("..", "..", "..")
	cmd.Env = append(os.Environ(), "TTPLAY_TEST_MEMBER_SERVER="+server.URL)
	cmd.Stdout, cmd.Stderr = os.Stdout, os.Stderr
	if err := cmd.Run(); err != nil {
		t.Fatal(err)
	}
}

func TestFlutterAccountLibraryScale(t *testing.T) {
	if os.Getenv("TTPLAY_TEST_LIBRARY_SCALE") == "" {
		t.Skip("set TTPLAY_TEST_LIBRARY_SCALE to a comma-separated list of file counts")
	}
	runFlutterAccountLibrary(t, "test/library_cloud/member_library_scale_test.dart")
}

func runFlutterAccountLibrary(t *testing.T, testFile string) {
	t.Helper()
	flutter := os.Getenv("TTPLAY_TEST_FLUTTER")
	if flutter == "" {
		t.Skip("set TTPLAY_TEST_FLUTTER to the Flutter executable for the cross-client integration test")
	}
	srv, _, _ := newTestAPIServer(t, "")
	srv = NewServer(srv.Store, srv.Meta, srv.Scraper, srv.Hub, srv.Plat, srv.Acc)
	srv.Acc.SetClock(time.Now)
	server := httptest.NewServer(srv.Mux)
	defer server.Close()
	cmd := exec.Command(flutter, "test", "--no-pub", "--reporter", "expanded", testFile)
	cmd.Dir = filepath.Join("..", "..", "..")
	cmd.Env = append(os.Environ(), "TTPLAY_TEST_MEMBER_SERVER="+server.URL)
	cmd.Stdout, cmd.Stderr = os.Stdout, os.Stderr
	if err := cmd.Run(); err != nil {
		t.Fatal(err)
	}
}
