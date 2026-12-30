package subtitles

import (
	"archive/zip"
	"bytes"
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"golang.org/x/text/encoding/simplifiedchinese"
	"golang.org/x/text/encoding/unicode"
	"golang.org/x/text/transform"

	"ttplay/media_library/internal/db"
	"ttplay/media_library/internal/vault"
)

func openTestStore(t *testing.T) *db.Store {
	t.Helper()
	dir := t.TempDir()
	v, err := vault.Open(dir, "")
	if err != nil {
		t.Fatalf("open vault: %v", err)
	}
	st, err := db.Open(dir, v)
	if err != nil {
		t.Fatalf("open test store: %v", err)
	}
	t.Cleanup(func() { _ = st.Close() })
	return st
}

func makeZipBytes(t *testing.T, entries map[string][]byte) []byte {
	t.Helper()
	var buf bytes.Buffer
	zw := zip.NewWriter(&buf)
	for name, content := range entries {
		w, err := zw.Create(name)
		if err != nil {
			t.Fatalf("create zip entry %s: %v", name, err)
		}
		if _, err := w.Write(content); err != nil {
			t.Fatalf("write zip entry %s: %v", name, err)
		}
	}
	if err := zw.Close(); err != nil {
		t.Fatalf("close zip: %v", err)
	}
	return buf.Bytes()
}

func TestDecodeSubtitleToUTF8(t *testing.T) {
	// 1. UTF-8 with BOM
	utf8Bom := append([]byte{0xEF, 0xBB, 0xBF}, []byte("1\n00:00:01,000 --> 00:00:02,000\n你好世界\n")...)
	got, err := DecodeSubtitleToUTF8(utf8Bom)
	if err != nil || got != "1\n00:00:01,000 --> 00:00:02,000\n你好世界\n" {
		t.Fatalf("utf8 bom decode failed: got=%q err=%v", got, err)
	}

	// 2. GB18030
	gbBytes, _, err := transform.Bytes(simplifiedchinese.GB18030.NewEncoder(), []byte("1\n00:00:01,000 --> 00:00:02,000\n中文测试字幕\n"))
	if err != nil {
		t.Fatalf("encode gb18030: %v", err)
	}
	got, err = DecodeSubtitleToUTF8(gbBytes)
	if err != nil || got != "1\n00:00:01,000 --> 00:00:02,000\n中文测试字幕\n" {
		t.Fatalf("gb18030 decode failed: got=%q err=%v", got, err)
	}

	// 3. UTF-16 LE with BOM
	u16Bytes, _, err := transform.Bytes(unicode.UTF16(unicode.LittleEndian, unicode.UseBOM).NewEncoder(), []byte("1\n00:00:01,000 --> 00:00:02,000\nUTF16字幕\n"))
	if err != nil {
		t.Fatalf("encode utf16: %v", err)
	}
	got, err = DecodeSubtitleToUTF8(u16Bytes)
	if err != nil || got != "1\n00:00:01,000 --> 00:00:02,000\nUTF16字幕\n" {
		t.Fatalf("utf16 decode failed: got=%q err=%v", got, err)
	}
}

func TestExtractSubtitleFromZip_PicksBestEpisodeAndBlocksTraversal(t *testing.T) {
	zb := makeZipBytes(t, map[string][]byte{
		"__MACOSX/._Show.S01E02.srt":      []byte("junk"),
		"../../evil/Show.S01E01.srt":      []byte("wrong ep"),
		"subs/Show.S01E02.ENG.srt":        []byte("english ep2"),
		"subs/Show.S01E02.CHS.ENG.ass":    []byte("[Script Info]\n双语ep2"),
		"subs/Show.S01E03.CHS.srt":        []byte("ep3"),
	})

	name, fmtExt, data, err := ExtractSubtitleFromZip(zb, 1, 2, "zh")
	if err != nil {
		t.Fatalf("extract zip failed: %v", err)
	}
	if name != "Show.S01E02.CHS.ENG.ass" || fmtExt != "ass" || string(data) != "[Script Info]\n双语ep2" {
		t.Fatalf("unexpected extracted entry: name=%q fmt=%q data=%q", name, fmtExt, string(data))
	}
}

func TestAllFourProvidersSearchDownloadAndCache(t *testing.T) {
	st := openTestStore(t)

	var osDownloadCalls atomic.Int32
	var subdlDownloadCalls atomic.Int32
	gbSubtitle, _, _ := transform.Bytes(simplifiedchinese.GB18030.NewEncoder(), []byte("1\n00:00:01,000 --> 00:00:03,000\n迅雷中文字幕\n"))

	var srv *httptest.Server
	srv = httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch r.URL.Path {
		case "/xunlei":
			_ = json.NewEncoder(w).Encode(map[string]any{
				"code": 0,
				"data": []map[string]any{
					{
						"cid":  "xl1",
						"url":  srv.URL + "/dl/xunlei.srt",
						"ext":  "srt",
						"name": "Inception.2010.简体中文.srt",
					},
				},
			})
		case "/dl/xunlei.srt":
			_, _ = w.Write(gbSubtitle)

		case "/assrt/sub/search":
			if r.Header.Get("Authorization") != "Bearer assrt-tok" {
				w.WriteHeader(http.StatusUnauthorized)
				return
			}
			_ = json.NewEncoder(w).Encode(map[string]any{
				"status": 0,
				"sub": map[string]any{
					"subs": []map[string]any{
						{
							"id":          101,
							"native_name": "盗梦空间 双语特效",
							"videoname":   "Inception.2010.BluRay",
							"subtype":     "ASS",
							"vote_score":  95,
							"lang":        map[string]any{"langlist": map[string]bool{"langdou": true}},
						},
					},
				},
			})
		case "/assrt/sub/detail":
			_ = json.NewEncoder(w).Encode(map[string]any{
				"status": 0,
				"sub": map[string]any{
					"subs": []map[string]any{
						{
							"id":       101,
							"filename": "Inception.rar",
							"url":      srv.URL + "/dl/Inception.rar",
							"filelist": []map[string]any{
								{"f": "Inception.2010.chs.ass", "s": "1KB", "url": srv.URL + "/dl/assrt.ass"},
							},
						},
					},
				},
			})
		case "/dl/assrt.ass":
			_, _ = w.Write([]byte("[Script Info]\nTitle: Assrt"))

		case "/subdl/subtitles":
			_ = json.NewEncoder(w).Encode(map[string]any{
				"status": true,
				"subtitles": []map[string]any{
					{
						"release_name": "Inception.2010.1080p",
						"name":         "Inception.zh.srt",
						"lang":         "ZH_BG",
						"url":          "/subtitle/123.zip",
					},
				},
			})
		case "/subtitle/123.zip":
			subdlDownloadCalls.Add(1)
			_, _ = w.Write(makeZipBytes(t, map[string][]byte{
				"Inception.2010.chs.srt": []byte("1\n00:00:01,000 --> 00:00:02,000\nSubDL双语\n"),
			}))

		case "/os/subtitles":
			if r.Header.Get("Api-Key") != "os-key" {
				w.WriteHeader(http.StatusUnauthorized)
				return
			}
			_ = json.NewEncoder(w).Encode(map[string]any{
				"data": []map[string]any{
					{
						"id": "555",
						"attributes": map[string]any{
							"language":       "zh-cn",
							"download_count": 320,
							"from_trusted":   true,
							"ratings":        9.0,
							"release":        "Inception.2010.OS",
							"files": []map[string]any{
								{"file_id": 9001, "file_name": "Inception.os.srt"},
							},
						},
					},
				},
			})
		case "/os/download":
			osDownloadCalls.Add(1)
			_ = json.NewEncoder(w).Encode(map[string]any{
				"link":      srv.URL + "/dl/os.srt",
				"file_name": "Inception.os.srt",
			})
		case "/dl/os.srt":
			_, _ = w.Write([]byte("1\n00:00:01,000 --> 00:00:02,000\nOpenSubtitles OK\n"))

		case "/assrt/user/quota":
			_ = json.NewEncoder(w).Encode(map[string]any{
				"status": 0,
				"user":   map[string]any{"quota": 20},
			})
		default:
			w.WriteHeader(http.StatusNotFound)
		}
	}))
	defer srv.Close()

	xlBase := srv.URL + "/xunlei"
	assrtBase := srv.URL + "/assrt"
	assrtTok := "assrt-tok"
	subdlBase := srv.URL + "/subdl"
	subdlKey := "subdl-key"
	osBase := srv.URL + "/os"
	osKey := "os-key"
	if _, err := st.UpdateServerSettings(db.ServerSettingsUpdate{
		XunleiSubAPIBase:     &xlBase,
		AssrtAPIBase:         &assrtBase,
		AssrtToken:           &assrtTok,
		SubDLAPIBase:         &subdlBase,
		SubDLAPIKey:          &subdlKey,
		OpenSubtitlesAPIBase: &osBase,
		OpenSubtitlesAPIKey:  &osKey,
	}); err != nil {
		t.Fatalf("update settings: %v", err)
	}

	svc := NewService(st)
	svc.subdlDownloadBase = srv.URL
	svc.allowLoopbackDownloads = true

	ctx := context.Background()
	res, err := svc.Search(ctx, SearchRequest{
		Title:    "Inception",
		Kind:     "movie",
		TmdbID:   "27205",
		Language: "zh",
	})
	if err != nil {
		t.Fatalf("search failed: %v", err)
	}
	if len(res.Candidates) != 4 {
		t.Fatalf("expected 4 candidates from all providers, got %d (warnings=%v)", len(res.Candidates), res.Warnings)
	}

	byProv := map[string]Candidate{}
	for _, c := range res.Candidates {
		byProv[c.Provider] = c
	}

	// Verify HMAC tamper rejection
	if _, err := svc.Download(ctx, DownloadRequest{
		Provider: ProviderXunlei,
		Token:    byProv[ProviderXunlei].DownloadToken + "tamper",
	}); err == nil {
		t.Fatal("expected tampered token to be rejected")
	}

	// Xunlei GB18030 -> UTF-8
	xlSub, err := svc.Download(ctx, DownloadRequest{
		Provider: ProviderXunlei,
		Token:    byProv[ProviderXunlei].DownloadToken,
		Language: "zh",
	})
	if err != nil || xlSub.Format != "srt" || xlSub.Content != "1\n00:00:01,000 --> 00:00:03,000\n迅雷中文字幕\n" {
		t.Fatalf("xunlei download mismatch: sub=%+v err=%v", xlSub, err)
	}

	// Assrt filelist direct file extraction (bypasses .rar)
	assrtSub, err := svc.Download(ctx, DownloadRequest{
		Provider: ProviderAssrt,
		Token:    byProv[ProviderAssrt].DownloadToken,
		Language: "zh",
	})
	if err != nil || assrtSub.Format != "ass" || assrtSub.Content != "[Script Info]\nTitle: Assrt" {
		t.Fatalf("assrt download mismatch: sub=%+v err=%v", assrtSub, err)
	}

	// SubDL zip extraction + cache
	subdlSub, err := svc.Download(ctx, DownloadRequest{
		Provider: ProviderSubDL,
		Token:    byProv[ProviderSubDL].DownloadToken,
		Language: "zh",
	})
	if err != nil || subdlSub.Content != "1\n00:00:01,000 --> 00:00:02,000\nSubDL双语\n" {
		t.Fatalf("subdl download mismatch: sub=%+v err=%v", subdlSub, err)
	}
	subdlSub2, err := svc.Download(ctx, DownloadRequest{
		Provider: ProviderSubDL,
		Token:    byProv[ProviderSubDL].DownloadToken,
		Language: "zh",
	})
	if err != nil || !subdlSub2.Cached || subdlDownloadCalls.Load() != 1 {
		t.Fatalf("expected subdl file cache hit; cached=%v calls=%d err=%v", subdlSub2.Cached, subdlDownloadCalls.Load(), err)
	}

	// OpenSubtitles singleflight + cache
	var wg sync.WaitGroup
	for range 5 {
		wg.Add(1)
		go func() {
			defer wg.Done()
			got, dlErr := svc.Download(ctx, DownloadRequest{
				Provider: ProviderOpenSubtitles,
				Token:    byProv[ProviderOpenSubtitles].DownloadToken,
				Language: "zh",
			})
			if dlErr != nil || got.Content == "" {
				t.Errorf("concurrent os download failed: %v", dlErr)
			}
		}()
	}
	wg.Wait()
	if osDownloadCalls.Load() != 1 {
		t.Fatalf("expected singleflight to hit upstream once, got %d", osDownloadCalls.Load())
	}

	// Search cache hit
	res2, err := svc.Search(ctx, SearchRequest{
		Title:    "Inception",
		Kind:     "movie",
		TmdbID:   "27205",
		Language: "zh",
	})
	if err != nil || !res2.Cached || len(res2.Candidates) != 4 {
		t.Fatalf("expected cached search result, got cached=%v len=%d err=%v", res2.Cached, len(res2.Candidates), err)
	}

	// Connection test for Assrt
	if _, msg, err := svc.TestProviderConnection(ctx, ProviderAssrt, ProviderTestOverrides{}); err != nil || msg == "" {
		t.Fatalf("expected assrt connection test pass, msg=%q err=%v", msg, err)
	}
}

func TestSubtitleDiskGzipCacheSearchFallbackAndCleanup(t *testing.T) {
	var failUpstream atomic.Bool
	var returnEmpty atomic.Bool
	var searchHits atomic.Int32
	var dlHits atomic.Int32

	var srv *httptest.Server
	srv = httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if failUpstream.Load() {
			w.WriteHeader(http.StatusBadGateway)
			return
		}
		switch r.URL.Path {
		case "/xunlei":
			searchHits.Add(1)
			if returnEmpty.Load() {
				_ = json.NewEncoder(w).Encode(map[string]any{"code": 0, "data": []any{}})
				return
			}
			_ = json.NewEncoder(w).Encode(map[string]any{
				"code": 0,
				"data": []map[string]any{
					{"cid": "c1", "url": srv.URL + "/sub.srt", "ext": "srt", "name": "Movie.chs.srt"},
				},
			})
		case "/sub.srt":
			dlHits.Add(1)
			_, _ = w.Write([]byte("1\n00:00:01,000 --> 00:00:02,000\n永久磁盘字幕\n"))
		default:
			w.WriteHeader(http.StatusNotFound)
		}
	}))
	defer srv.Close()

	st := openTestStore(t)
	trueVal := true
	falseVal := false
	xlBase := srv.URL + "/xunlei"
	if _, err := st.UpdateServerSettings(db.ServerSettingsUpdate{
		XunleiSubEnabled:     &trueVal,
		XunleiSubAPIBase:     &xlBase,
		AssrtEnabled:         &falseVal,
		SubDLEnabled:         &falseVal,
		OpenSubtitlesEnabled: &falseVal,
	}); err != nil {
		t.Fatal(err)
	}
	svc := NewService(st)
	svc.allowLoopbackDownloads = true
	now := int64(1_800_000_000_000)
	svc.SetNowFunc(func() int64 { return now })
	ctx := context.Background()

	// 1. Empty search results must NOT be cached.
	returnEmpty.Store(true)
	emptyRes, err := svc.Search(ctx, SearchRequest{Title: "EmptyTest", Kind: "movie", Language: "zh"})
	if err != nil || len(emptyRes.Candidates) != 0 || emptyRes.Cached {
		t.Fatalf("unexpected empty search result: %+v err=%v", emptyRes, err)
	}
	returnEmpty.Store(false)
	res1, err := svc.Search(ctx, SearchRequest{Title: "EmptyTest", Kind: "movie", Language: "zh"})
	if err != nil || len(res1.Candidates) != 1 || res1.Cached || searchHits.Load() != 2 {
		t.Fatalf("expected non-empty search after uncached empty search, got %+v hits=%d err=%v", res1, searchHits.Load(), err)
	}

	// 2. Download stores gzip file on disk, empty content_utf8 in SQLite, expires_at = 0.
	tok := res1.Candidates[0].DownloadToken
	dl1, err := svc.Download(ctx, DownloadRequest{Provider: ProviderXunlei, Token: tok, Language: "zh"})
	if err != nil || dl1.Cached || dl1.Content == "" {
		t.Fatalf("download failed: %+v err=%v", dl1, err)
	}
	var inlineContent string
	var fileExp int64
	if err := st.ReadDB().QueryRow(`SELECT content_utf8, expires_at FROM subtitle_file_cache LIMIT 1`).Scan(&inlineContent, &fileExp); err != nil {
		t.Fatal(err)
	}
	if inlineContent != "" || fileExp != 0 {
		t.Fatalf("expected empty inline SQLite content and expires_at=0, got len=%d exp=%d", len(inlineContent), fileExp)
	}

	// 3. Stale search fallback when soft-expired (7h > 6h TTL, within 7d retention) & upstream fails on !refresh, while refresh=true returns error.
	now = int64(1_800_000_000_000) + int64(7)*int64(time.Hour/time.Millisecond)
	failUpstream.Store(true)
	resStale, err := svc.Search(ctx, SearchRequest{Title: "EmptyTest", Kind: "movie", Language: "zh"})
	if err != nil || !resStale.Cached || len(resStale.Candidates) != 1 {
		t.Fatalf("expected stale subtitle search fallback, got %+v err=%v", resStale, err)
	}
	if _, err := svc.Search(ctx, SearchRequest{Title: "EmptyTest", Kind: "movie", Language: "zh", Refresh: true}); err == nil {
		t.Fatal("expected Refresh=true to fail when upstream is down")
	}

	// 4. Even 365 days later & after CleanupExpiredCache (which prunes >7d search cache), subtitle file stays cached permanently on disk.
	failUpstream.Store(false)
	now = int64(1_800_000_000_000) + int64(365)*24*int64(time.Hour/time.Millisecond)
	if err := svc.CleanupExpiredCache(); err != nil {
		t.Fatal(err)
	}
	dl2, err := svc.Download(ctx, DownloadRequest{Provider: ProviderXunlei, Token: tok, Language: "zh"})
	if err != nil || !dl2.Cached || dl2.Content != dl1.Content || dlHits.Load() != 1 {
		t.Fatalf("expected permanent disk subtitle cache hit after 365d, got cached=%v hits=%d err=%v", dl2.Cached, dlHits.Load(), err)
	}
	failUpstream.Store(true)

	// 5. Refresh=true download failure must keep existing cached file intact.
	if _, err := svc.Download(ctx, DownloadRequest{Provider: ProviderXunlei, Token: tok, Language: "zh", Refresh: true}); err == nil {
		t.Fatal("expected Refresh=true download to fail when upstream is down")
	}
	dlStillThere, err := svc.Download(ctx, DownloadRequest{Provider: ProviderXunlei, Token: tok, Language: "zh"})
	if err != nil || !dlStillThere.Cached || dlStillThere.Content != dl1.Content {
		t.Fatalf("expected existing cached subtitle preserved, got %+v err=%v", dlStillThere, err)
	}

	// 6. Legacy SQLite row lazy migration to disk gzip.
	legacyKey := buildFileCacheKey(ProviderXunlei, "legacy-tok", 0, 0, "zh")
	if _, err := st.DB().Exec(`INSERT INTO subtitle_file_cache(cache_key,provider,filename,format,language,sha256,content_utf8,fetched_at,expires_at)
		VALUES (?,'xunlei','legacy.srt','srt','zh','abc','legacy-body',100,200)`, legacyKey); err != nil {
		t.Fatal(err)
	}
	if gotLegacy, ok := svc.loadFileCache(legacyKey); !ok || gotLegacy.Content != "legacy-body" {
		t.Fatalf("expected legacy subtitle row to load, got ok=%v sub=%+v", ok, gotLegacy)
	}
	if !db.CacheFileExists(db.SubtitleFilePath(st.DataDir(), legacyKey)) {
		t.Fatal("expected legacy subtitle row to lazily migrate to disk gzip")
	}

	// 7. Stats & ClearCache cleans disk files.
	stats := svc.CacheStats()
	if stats.Files != 2 || stats.DiskBytes == 0 {
		t.Fatalf("unexpected subtitle CacheStats: %+v", stats)
	}
	if _, after, err := svc.ClearCache("all"); err != nil || after.Files != 0 || after.DiskBytes != 0 {
		t.Fatalf("expected ClearCache to remove disk files, got after=%+v err=%v", after, err)
	}
}
