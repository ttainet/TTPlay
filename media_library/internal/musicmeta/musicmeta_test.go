package musicmeta

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"sync/atomic"
	"testing"

	"ttplay/media_library/internal/db"
	"ttplay/media_library/internal/vault"
)

func openTestStore(t *testing.T) *db.Store {
	t.Helper()
	dir := t.TempDir()
	v, err := vault.Open(dir, "")
	if err != nil {
		t.Fatal(err)
	}
	store, err := db.Open(dir, v)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = store.Close() })
	return store
}

func TestIdentifyAlbumCachesAndEnrichesArtist(t *testing.T) {
	store := openTestStore(t)

	var itunesHits atomic.Int32
	itunesSrv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		itunesHits.Add(1)
		w.Header().Set("Content-Type", "application/json")
		switch r.URL.Path {
		case "/search":
			_ = json.NewEncoder(w).Encode(map[string]any{
				"resultCount": 1,
				"results": []map[string]any{{
					"wrapperType":      "collection",
					"artistId":         101,
					"collectionId":     202,
					"artistName":       "周杰伦",
					"collectionName":   "范特西",
					"artworkUrl100":    "https://is1-ssl.mzstatic.com/image/thumb/100x100bb.jpg",
					"primaryGenreName": "Mandopop",
					"releaseDate":      "2001-09-14T07:00:00Z",
					"trackCount":       10,
				}},
			})
		case "/lookup":
			id := r.URL.Query().Get("id")
			if id == "101" {
				_ = json.NewEncoder(w).Encode(map[string]any{
					"resultCount": 1,
					"results": []map[string]any{{
						"wrapperType":      "artist",
						"artistId":         101,
						"artistName":       "周杰伦",
						"primaryGenreName": "Mandopop",
					}},
				})
				return
			}
			_ = json.NewEncoder(w).Encode(map[string]any{
				"resultCount": 3,
				"results": []map[string]any{
					{
						"wrapperType":      "collection",
						"artistId":         101,
						"collectionId":     202,
						"artistName":       "周杰伦",
						"collectionName":   "范特西",
						"artworkUrl100":    "https://is1-ssl.mzstatic.com/image/thumb/100x100bb.jpg",
						"primaryGenreName": "Mandopop",
						"releaseDate":      "2001-09-14T07:00:00Z",
						"trackCount":       2,
						"discCount":        1,
					},
					{
						"wrapperType":     "track",
						"kind":            "song",
						"trackId":         301,
						"artistName":      "周杰伦",
						"trackName":       "爱在西元前",
						"discNumber":      1,
						"trackNumber":     1,
						"trackTimeMillis": 234000,
					},
					{
						"wrapperType":     "track",
						"kind":            "song",
						"trackId":         302,
						"artistName":      "周杰伦",
						"trackName":       "简单爱",
						"discNumber":      1,
						"trackNumber":     2,
						"trackTimeMillis": 271000,
					},
				},
			})
		}
	}))
	defer itunesSrv.Close()

	deezerSrv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		switch r.URL.Path {
		case "/search/artist":
			_ = json.NewEncoder(w).Encode(map[string]any{
				"data": []map[string]any{{
					"id":          888,
					"name":        "周杰伦",
					"picture_big": "https://e-cdns-images.dzcdn.net/images/artist/jay/500x500.jpg",
				}},
			})
		case "/artist/888":
			_ = json.NewEncoder(w).Encode(map[string]any{
				"id":          888,
				"name":        "周杰伦",
				"picture_big": "https://e-cdns-images.dzcdn.net/images/artist/jay/500x500.jpg",
			})
		default:
			_ = json.NewEncoder(w).Encode(map[string]any{"data": []any{}})
		}
	}))
	defer deezerSrv.Close()

	mbFalse := false
	itBase := itunesSrv.URL
	dzBase := deezerSrv.URL
	if _, err := store.UpdateServerSettings(db.ServerSettingsUpdate{
		MusicItunesAPIBase: &itBase,
		MusicDeezerAPIBase: &dzBase,
		MusicBrainzEnabled: &mbFalse,
	}); err != nil {
		t.Fatal(err)
	}

	svc := NewService(store)
	svc.SetRateLimitsForTest(0, 0)

	req := IdentifyAlbumRequest{
		Album:      "范特西 (Deluxe Edition)",
		Artist:     "周杰伦",
		TrackCount: 2,
		Tracks: []IdentifyTrackHint{
			{Title: "爱在西元前", TrackNo: 1, DurationMs: 234500},
			{Title: "简单爱", TrackNo: 2, DurationMs: 270800},
		},
	}

	res1, err := svc.IdentifyAlbum(context.Background(), req)
	if err != nil {
		t.Fatalf("IdentifyAlbum failed: %v", err)
	}
	if !res1.Matched || res1.Album == nil || res1.AlbumKey != "itunes:album:202" {
		t.Fatalf("unexpected identify result: %+v", res1)
	}
	if res1.Album.CoverURL == nil || *res1.Album.CoverURL != "https://is1-ssl.mzstatic.com/image/thumb/600x600bb.jpg" {
		t.Fatalf("expected upgraded 600x600 cover, got %v", res1.Album.CoverURL)
	}
	if res1.Artist == nil || res1.Artist.ImageURL == nil {
		t.Fatalf("expected Deezer-enriched artist portrait, got %+v", res1.Artist)
	}

	hitsAfterFirst := itunesHits.Load()
	res2, err := svc.IdentifyAlbum(context.Background(), req)
	if err != nil {
		t.Fatal(err)
	}
	if !res2.Matched || itunesHits.Load() != hitsAfterFirst {
		t.Fatalf("expected second IdentifyAlbum to hit cache (hits %d -> %d)", hitsAfterFirst, itunesHits.Load())
	}

	stats := svc.CacheStats()
	if stats.Identify != 1 || stats.Albums != 1 || stats.Artists != 1 {
		t.Fatalf("unexpected cache stats: %+v", stats)
	}
}

func TestLyricsCacheAndMissNegativeCache(t *testing.T) {
	store := openTestStore(t)
	var hits atomic.Int32
	lrcSrv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		hits.Add(1)
		w.Header().Set("Content-Type", "application/json")
		if r.URL.Query().Get("track_name") == "晴天" {
			_ = json.NewEncoder(w).Encode(map[string]any{
				"id":           1,
				"trackName":    "晴天",
				"artistName":   "周杰伦",
				"syncedLyrics": "[00:01.00] 故事的小黄花",
				"plainLyrics":  "故事的小黄花",
			})
			return
		}
		if r.URL.Path == "/get" {
			w.WriteHeader(http.StatusNotFound)
			return
		}
		_, _ = w.Write([]byte("[]"))
	}))
	defer lrcSrv.Close()

	base := lrcSrv.URL
	if _, err := store.UpdateServerSettings(db.ServerSettingsUpdate{MusicLrclibAPIBase: &base}); err != nil {
		t.Fatal(err)
	}
	svc := NewService(store)

	l1, err := svc.GetLyrics(context.Background(), "周杰伦", "晴天", "叶惠美", 269, false)
	if err != nil || !l1.Found || !l1.Synced {
		t.Fatalf("expected synced lyrics, got %+v err=%v", l1, err)
	}
	l2, err := svc.GetLyrics(context.Background(), "周杰伦", "晴天", "叶惠美", 270, false)
	if err != nil || !l2.Found || hits.Load() != 1 {
		t.Fatalf("expected 2s bucket cache hit, hits=%d", hits.Load())
	}

	miss1, err := svc.GetLyrics(context.Background(), "Unknown", "Instrumental", "", 180, false)
	if err != nil || miss1.Found {
		t.Fatalf("expected miss, got %+v err=%v", miss1, err)
	}
	hitsBeforeSecondMiss := hits.Load()
	miss2, err := svc.GetLyrics(context.Background(), "Unknown", "Instrumental", "", 180, false)
	if err != nil || miss2.Found || hits.Load() != hitsBeforeSecondMiss {
		t.Fatalf("expected negative cache hit on miss")
	}

	deleted, _, err := svc.ClearCache("lyrics")
	if err != nil || deleted != 2 {
		t.Fatalf("expected ClearCache(lyrics) to delete 2 rows, got %d err=%v", deleted, err)
	}
}
