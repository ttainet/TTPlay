package api

import (
	"encoding/json"
	"net/http"
	"net/url"
	"strings"
	"testing"

	"ttplay/media_library/internal/db"
)

func TestMetadataInspectSummaryAndDeferredJSON(t *testing.T) {
	srv, store, _ := newTestAPIServer(t, "")
	token := mustLoginReadyAdmin(t, srv)
	const key = "episode/1?source=a&b"
	body := `[{"text":"` + strings.Repeat("x", 1<<20) + `"}]`
	if _, err := store.DB().Exec(`INSERT INTO danmaku_comment_cache
		(cache_key, episode_id, comment_count, fetched_at, expires_at, payload_json)
		VALUES (?, 'e1', 1000, 2, 10, ?), ('empty', 'e2', 0, 1, 10, '')`, key, body); err != nil {
		t.Fatal(err)
	}
	const base = "/api/admin/metadata/tables/"
	const list = base + "danmaku_comment_cache"
	get := func(path string, wantStatus int) []byte {
		t.Helper()
		res := doJSONReq(srv, http.MethodGet, path, token, "127.0.0.1:2000", nil, nil)
		if res.Code != wantStatus {
			t.Fatalf("%s: HTTP %d, want %d", path, res.Code, wantStatus)
		}
		return res.Body.Bytes()
	}
	raw := get(list+"?view=summary", http.StatusOK)
	var page struct {
		Total int
		Rows  []map[string]any
	}
	if err := json.Unmarshal(raw, &page); err != nil {
		t.Fatal(err)
	}
	if len(raw) > 4096 || page.Total != 2 || len(page.Rows) != 2 ||
		page.Rows[0]["cache_key"] != key || page.Rows[0]["comment_count"] != float64(1000) ||
		page.Rows[0]["payload_json"] != true || page.Rows[1]["payload_json"] != false {
		t.Fatalf("unexpected summary (%d bytes, %d rows)", len(raw), len(page.Rows))
	}
	if err := json.Unmarshal(get(list+"?q=e1&limit=1", http.StatusOK), &page); err != nil || page.Total != 1 ||
		len(page.Rows) != 1 || page.Rows[0]["payload_json"] != body {
		t.Fatal("full list did not retain its original response")
	}
	detail := list + "/row?column=payload_json&cache_key=" + url.QueryEscape(key)
	var value struct{ Value string }
	if err := json.Unmarshal(get(detail, http.StatusOK), &value); err != nil || value.Value != body {
		t.Fatal("deferred JSON differed from the stored body")
	}
	if res := doJSONReq(srv, http.MethodGet, detail, "", "127.0.0.1:2000", nil, nil); res.Code != http.StatusUnauthorized {
		t.Fatalf("detail without admin token: HTTP %d", res.Code)
	}
	get(list+"/row?column=payload_json&cache_key=missing", http.StatusNotFound)
	get(list+"/row?column=episode_id&cache_key=empty", http.StatusBadRequest)
	get(base+"accounts/row?column=payload_json&cache_key=empty", http.StatusBadRequest)

	if _, err := store.DB().Exec(`INSERT INTO meta_seasons_cache
		(provider,external_id,season_number,lang,payload_json,fetched_at,expires_at)
		VALUES ('tmdb','124',2,'en','{"season":2}',1,10)`); err != nil {
		t.Fatal(err)
	}
	const season = base + "meta_seasons_cache/row?column=payload_json&provider=tmdb&external_id=124&season_number=2"
	get(season, http.StatusBadRequest)
	get(season+"&lang=zh", http.StatusNotFound)
	if err := json.Unmarshal(get(season+"&lang=en", http.StatusOK), &value); err != nil || value.Value != `{"season":2}` {
		t.Fatal("deferred JSON did not respect the composite primary key")
	}

	const diskDanmuKey = "disk/ep?id=9"
	const diskDanmuBody = `[{"text":"disk-hello"}]`
	danmuFile := db.DanmakuCommentFilePath(store.DataDir(), diskDanmuKey)
	if err := db.WriteGzipCacheFile(danmuFile, []byte(diskDanmuBody)); err != nil {
		t.Fatal(err)
	}
	if _, err := store.DB().Exec(`INSERT INTO danmaku_comment_cache
		(cache_key, episode_id, comment_count, fetched_at, expires_at, payload_json)
		VALUES (?, 'e-disk', 1, 5, 0, '')`, diskDanmuKey); err != nil {
		t.Fatal(err)
	}
	if err := json.Unmarshal(get(list+"?view=summary&q=e-disk", http.StatusOK), &page); err != nil ||
		len(page.Rows) != 1 || page.Rows[0]["payload_json"] != true {
		t.Fatalf("disk-backed danmaku summary did not detect payload_json on disk: %+v", page.Rows)
	}
	if err := json.Unmarshal(get(list+"/row?column=payload_json&cache_key="+url.QueryEscape(diskDanmuKey), http.StatusOK), &value); err != nil ||
		value.Value != diskDanmuBody {
		t.Fatalf("disk-backed danmaku row mismatch: %q, err=%v", value.Value, err)
	}
	if res := doJSONReq(srv, http.MethodDelete, list+"/row", token, "127.0.0.1:2000", nil, map[string]any{"pk": map[string]string{"cache_key": diskDanmuKey}}); res.Code != http.StatusOK {
		t.Fatalf("delete disk danmaku row: HTTP %d", res.Code)
	}
	if db.CacheFileExists(danmuFile) {
		t.Fatalf("expected danmaku disk cache file %s to be deleted with row", danmuFile)
	}

	const subKey = "sub-disk-1"
	const subBody = "1\n00:00:01,000 --> 00:00:02,000\nhello\n"
	subFile := db.SubtitleFilePath(store.DataDir(), subKey)
	if err := db.WriteGzipCacheFile(subFile, []byte(subBody)); err != nil {
		t.Fatal(err)
	}
	if _, err := store.DB().Exec(`INSERT INTO subtitle_file_cache
		(cache_key, provider, filename, format, language, sha256, content_utf8, fetched_at, expires_at)
		VALUES (?, 'opensubtitles', 'test.srt', 'srt', 'zh', 'deadbeef', '', 10, 0)`, subKey); err != nil {
		t.Fatal(err)
	}
	if err := json.Unmarshal(get(base+"subtitle_file_cache?view=summary", http.StatusOK), &page); err != nil ||
		len(page.Rows) != 1 || page.Rows[0]["content_utf8"] != true {
		t.Fatalf("disk-backed subtitle summary mismatch: %+v", page.Rows)
	}
	if err := json.Unmarshal(get(base+"subtitle_file_cache/row?column=content_utf8&cache_key="+url.QueryEscape(subKey), http.StatusOK), &value); err != nil ||
		value.Value != subBody {
		t.Fatalf("disk-backed subtitle body mismatch: %q, err=%v", value.Value, err)
	}

	var tableList struct {
		Tables []struct {
			Name string `json:"name"`
		} `json:"tables"`
		DanmakuCache struct {
			Files int64 `json:"files"`
			Bytes int64 `json:"bytes"`
		} `json:"danmaku_cache"`
		SubtitleCache struct {
			Files int64 `json:"files"`
			Bytes int64 `json:"bytes"`
		} `json:"subtitle_cache"`
	}
	if err := json.Unmarshal(get("/api/admin/metadata/tables", http.StatusOK), &tableList); err != nil {
		t.Fatal(err)
	}
	seenTables := map[string]bool{}
	for _, tbl := range tableList.Tables {
		seenTables[tbl.Name] = true
	}
	for _, want := range []string{"subtitle_search_cache", "subtitle_file_cache"} {
		if !seenTables[want] {
			t.Fatalf("expected %q in /api/admin/metadata/tables, got %+v", want, tableList.Tables)
		}
	}
	if tableList.DanmakuCache.Files != 0 || tableList.SubtitleCache.Files != 1 || tableList.SubtitleCache.Bytes <= 0 {
		t.Fatalf("unexpected disk cache summaries: danmaku=%+v subtitle=%+v", tableList.DanmakuCache, tableList.SubtitleCache)
	}
	if res := doJSONReq(srv, http.MethodDelete, base+"subtitle_file_cache/row", token, "127.0.0.1:2000", nil, map[string]any{"pk": map[string]string{"cache_key": subKey}}); res.Code != http.StatusOK {
		t.Fatalf("delete disk subtitle row: HTTP %d", res.Code)
	}
	if db.CacheFileExists(subFile) {
		t.Fatalf("expected subtitle disk cache file %s to be deleted with row", subFile)
	}
}
