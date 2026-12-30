package api

import (
	"bytes"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"

	"ttplay/media_library/internal/db"
)

func TestPublicAndAdminMusicEndpoints(t *testing.T) {
	srv, store, _ := newTestAPIServer(t, "")
	srv.MusicMeta.SetRateLimitsForTest(0, 0)

	// Fake PNG bytes (1x1 transparent)
	pngBytes := []byte{
		0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
		0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
		0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
		0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
		0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
		0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
		0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
		0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
		0x42, 0x60, 0x82,
	}

	var mzSrv *httptest.Server
	mzSrv = httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path == "/cover.png" {
			w.Header().Set("Content-Type", "image/png")
			_, _ = w.Write(pngBytes)
			return
		}
		w.Header().Set("Content-Type", "application/json")
		switch r.URL.Path {
		case "/search":
			_ = json.NewEncoder(w).Encode(map[string]any{
				"resultCount": 1,
				"results": []map[string]any{{
					"wrapperType":    "collection",
					"artistId":       501,
					"collectionId":   601,
					"artistName":     "陈奕迅",
					"collectionName": "U87",
					"artworkUrl100":  "https://is1-ssl.mzstatic.com/cover.png",
					"releaseDate":    "2005-06-07T07:00:00Z",
					"trackCount":     1,
				}},
			})
		case "/lookup":
			_ = json.NewEncoder(w).Encode(map[string]any{
				"resultCount": 2,
				"results": []map[string]any{
					{
						"wrapperType":    "collection",
						"artistId":       501,
						"collectionId":   601,
						"artistName":     "陈奕迅",
						"collectionName": "U87",
						"artworkUrl100":  "https://is1-ssl.mzstatic.com/cover.png",
						"releaseDate":    "2005-06-07T07:00:00Z",
						"trackCount":     1,
					},
					{
						"wrapperType":     "track",
						"kind":            "song",
						"trackId":         701,
						"artistName":      "陈奕迅",
						"trackName":       "浮夸",
						"discNumber":      1,
						"trackNumber":     1,
						"trackTimeMillis": 284000,
					},
				},
			})
		}
	}))
	defer mzSrv.Close()

	lrcSrv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		_ = json.NewEncoder(w).Encode(map[string]any{
			"id":           10,
			"trackName":    "浮夸",
			"artistName":   "陈奕迅",
			"syncedLyrics": "[00:12.34] 有人问我",
		})
	}))
	defer lrcSrv.Close()

	dzFalse := false
	mbFalse := false
	itBase := mzSrv.URL
	lrcBase := lrcSrv.URL
	if _, err := store.UpdateServerSettings(db.ServerSettingsUpdate{
		MusicItunesAPIBase: &itBase,
		MusicLrclibAPIBase: &lrcBase,
		MusicDeezerEnabled: &dzFalse,
		MusicBrainzEnabled: &mbFalse,
	}); err != nil {
		t.Fatal(err)
	}

	// 1. Config
	rec := httptest.NewRecorder()
	srv.Mux.ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "/api/v1/public/music/config", nil))
	if rec.Code != http.StatusOK {
		t.Fatalf("config status = %d body=%s", rec.Code, rec.Body.String())
	}

	// 2. Identify album
	body, _ := json.Marshal(map[string]any{
		"album":       "U87",
		"artist":      "陈奕迅",
		"track_count": 1,
		"tracks": []map[string]any{{
			"title":           "浮夸",
			"track_number":    1,
			"duration_ms":     284000,
		}},
	})
	rec = httptest.NewRecorder()
	req := httptest.NewRequest(http.MethodPost, "/api/v1/public/music/identify-album", bytes.NewReader(body))
	req.Header.Set("Content-Type", "application/json")
	srv.Mux.ServeHTTP(rec, req)
	if rec.Code != http.StatusOK {
		t.Fatalf("identify-album status = %d body=%s", rec.Code, rec.Body.String())
	}
	var identResp struct {
		Matched  bool   `json:"matched"`
		AlbumKey string `json:"album_key"`
	}
	if err := json.Unmarshal(rec.Body.Bytes(), &identResp); err != nil || !identResp.Matched || identResp.AlbumKey != "itunes:album:601" {
		t.Fatalf("unexpected identify response: %s err=%v", rec.Body.String(), err)
	}

	// 3. Batch lookup
	batchBody, _ := json.Marshal(map[string]any{
		"albums": []map[string]any{{"provider": "itunes", "id": "601"}},
	})
	rec = httptest.NewRecorder()
	req = httptest.NewRequest(http.MethodPost, "/api/v1/public/music/batch", bytes.NewReader(batchBody))
	req.Header.Set("Content-Type", "application/json")
	srv.Mux.ServeHTTP(rec, req)
	if rec.Code != http.StatusOK {
		t.Fatalf("batch status = %d body=%s", rec.Code, rec.Body.String())
	}

	// 4. Lyrics
	rec = httptest.NewRecorder()
	srv.Mux.ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "/api/v1/public/music/lyrics?artist=陈奕迅&title=浮夸&duration=284", nil))
	if rec.Code != http.StatusOK {
		t.Fatalf("lyrics status = %d body=%s", rec.Code, rec.Body.String())
	}
	var lyrResp struct {
		Found  bool `json:"found"`
		Synced bool `json:"synced"`
	}
	if err := json.Unmarshal(rec.Body.Bytes(), &lyrResp); err != nil || !lyrResp.Found || !lyrResp.Synced {
		t.Fatalf("unexpected lyrics response: %s", rec.Body.String())
	}

	// 5. Admin stats & clear cache
	adminTok := mustLoginReadyAdmin(t, srv)
	rec = httptest.NewRecorder()
	req = httptest.NewRequest(http.MethodGet, "/api/admin/music/stats", nil)
	req.Header.Set("Authorization", "Bearer "+adminTok)
	srv.Mux.ServeHTTP(rec, req)
	if rec.Code != http.StatusOK {
		t.Fatalf("admin music stats status = %d body=%s", rec.Code, rec.Body.String())
	}

	rec = httptest.NewRecorder()
	req = httptest.NewRequest(http.MethodPost, "/api/admin/music/clear-cache", bytes.NewReader([]byte(`{"scope":"all"}`)))
	req.Header.Set("Authorization", "Bearer "+adminTok)
	req.Header.Set("Content-Type", "application/json")
	srv.Mux.ServeHTTP(rec, req)
	if rec.Code != http.StatusOK {
		t.Fatalf("admin clear music cache status = %d body=%s", rec.Code, rec.Body.String())
	}
}
