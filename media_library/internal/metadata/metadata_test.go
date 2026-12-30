package metadata

import (
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"ttplay/media_library/internal/db"
	"ttplay/media_library/internal/vault"
)

func openTestMetadataService(t *testing.T) (*Service, *db.Store) {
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
	return NewService(store), store
}

func TestMetadataSearchWorkAndImageCacheProxy(t *testing.T) {
	svc, store := openTestMetadataService(t)
	var apiHits atomic.Int32
	var imgHits atomic.Int32

	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch r.URL.Path {
		case "/3/search/movie":
			apiHits.Add(1)
			_, _ = w.Write([]byte(`{"results":[{"id":693134,"title":"沙丘2","original_title":"Dune: Part Two","release_date":"2024-02-27","poster_path":"/dune2.jpg"}]}`))
		case "/3/movie/693134":
			apiHits.Add(1)
			_, _ = w.Write([]byte(`{
				"id":693134,"title":"沙丘2","original_title":"Dune: Part Two","release_date":"2024-02-27",
				"overview":"续集","runtime":166,"vote_average":8.3,"poster_path":"/dune2.jpg","backdrop_path":"/dune2_bg.jpg",
				"genres":[{"id":878,"name":"科幻"}],
				"belongs_to_collection":{"id":726871,"name":"沙丘系列"},
				"credits":{"cast":[{"id":1190668,"name":"Timothee Chalamet","character":"Paul","profile_path":"/tim.jpg"}]}
			}`))
		case "/t/p/w500/dune2.jpg":
			imgHits.Add(1)
			w.Header().Set("Content-Type", "image/jpeg")
			_, _ = w.Write([]byte("\xff\xd8\xff\xe0FAKEJPEG"))
		default:
			w.WriteHeader(http.StatusNotFound)
		}
	}))
	defer srv.Close()

	key := "test_tmdb_key"
	apiBase := srv.URL + "/3"
	imgBase := srv.URL + "/t/p"
	if _, err := store.UpdateServerSettings(db.ServerSettingsUpdate{
		TmdbAPIKey:    &key,
		TmdbAPIBase:   &apiBase,
		TmdbImageBase: &imgBase,
	}); err != nil {
		t.Fatal(err)
	}

	ctx := context.Background()
	cands, err := svc.Search(ctx, "tmdb", "movie", "沙丘2", 2024, "zh-CN", false)
	if err != nil || len(cands) != 1 || cands[0].ID != "693134" {
		t.Fatalf("unexpected search results: %+v err=%v", cands, err)
	}
	// Second call hits cache
	_, err = svc.Search(ctx, "tmdb", "movie", "沙丘2", 2024, "zh-CN", false)
	if err != nil {
		t.Fatal(err)
	}
	if apiHits.Load() != 1 {
		t.Fatalf("expected cached search (1 upstream hit), got %d", apiHits.Load())
	}

	work, err := svc.GetWork(ctx, "tmdb", "movie", "693134", "zh-CN", false)
	if err != nil || work.Title != "沙丘2" || work.CollectionID == nil || *work.CollectionID != "726871" {
		t.Fatalf("unexpected work: %+v err=%v", work, err)
	}

	// Fetch and disk-cache image
	img1, err := svc.FetchRemoteImage(ctx, "/dune2.jpg", "w500")
	if err != nil || len(img1.Data) == 0 {
		t.Fatalf("fetch image failed: %v", err)
	}
	img2, err := svc.FetchRemoteImage(ctx, "/dune2.jpg", "w500")
	if err != nil || len(img2.Data) != len(img1.Data) {
		t.Fatalf("cached image mismatch: %v", err)
	}
	if imgHits.Load() != 1 {
		t.Fatalf("expected 1 upstream image hit, got %d", imgHits.Load())
	}

	// SSRF protection: reject unapproved hosts
	if _, err := svc.FetchRemoteImage(ctx, "http://127.0.0.1:8080/internal.png", "w500"); err == nil {
		t.Fatal("expected unapproved host to be rejected")
	}
}

func TestMultiSourceFetchersFindAndTmdbErrorStrictness(t *testing.T) {
	svc, store := openTestMetadataService(t)
	var failTmdb atomic.Bool

	mock := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		switch {
		case r.URL.Path == "/3/search/movie":
			if failTmdb.Load() {
				w.WriteHeader(http.StatusInternalServerError)
				return
			}
			_, _ = w.Write([]byte(`{"results":[]}`))
		case r.URL.Path == "/3/find/tt9999999":
			if failTmdb.Load() {
				w.WriteHeader(http.StatusBadGateway)
				return
			}
			_, _ = w.Write([]byte(`{"tv_results":[{"id":230311,"name":"爱情有烟火","original_name":"爱情有烟火","first_air_date":"2026-02-01"}],"movie_results":[]}`))
		case r.URL.Path == "/3/tv/230311":
			_, _ = w.Write([]byte(`{"id":230311,"name":"爱情有烟火","original_name":"爱情有烟火","first_air_date":"2026-02-01","number_of_episodes":40}`))
		case r.URL.Path == "/douban/search/subjects":
			if r.Header.Get("Cookie") != "bid=testcookie" {
				w.WriteHeader(http.StatusForbidden)
				return
			}
			_, _ = w.Write([]byte(`{"subjects":{"items":[{"target_type":"tv","target":{"id":"36283066","title":"爱情有烟火","card_subtitle":"2026 / 中国大陆 / 爱情","cover_url":"https://img9.doubanio.com/p1.jpg"}}]}}`))
		case r.URL.Path == "/douban/tv/36283066":
			_, _ = w.Write([]byte(`{"id":"36283066","title":"爱情有烟火","original_title":"爱情有烟火","aka":["我们住在一起"],"year":"2026","pubdate":["2026-02-01(中国大陆)"],"intro":"租房故事","episodes_count":40,"rating":{"value":7.8},"genres":["剧情","爱情"],"imdb":"tt9999999","pic":{"large":"https://img9.doubanio.com/p1.jpg"}}`))
		case r.URL.Path == "/anilist":
			_, _ = w.Write([]byte(`{"data":{"Page":{"media":[{"id":154587,"title":{"romaji":"Sousou no Frieren","english":"Frieren","native":"葬送のフリーレン"},"seasonYear":2023,"coverImage":{"extraLarge":"https://s4.anilist.co/f.jpg"}}]},"Media":{"id":154587,"title":{"romaji":"Sousou no Frieren","english":"Frieren","native":"葬送のフリーレン"},"synonyms":["葬送的芙莉莲"],"seasonYear":2023,"averageScore":91,"duration":24,"episodes":28,"genres":["Adventure","Fantasy"],"studios":{"nodes":[{"name":"Madhouse"}]}}}}`))
		case r.URL.Path == "/bangumi/v0/subjects/400602":
			_, _ = w.Write([]byte(`{"id":400602,"name":"葬送のフリーレン","name_cn":"葬送的芙莉莲","date":"2023-09-29","eps":28,"summary":"勇者一行...","rating":{"score":8.5},"images":{"large":"https://lain.bgm.tv/pic/cover/l/frieren.jpg"}}`))
		case r.URL.Path == "/imdb/search/titles":
			_, _ = w.Write([]byte(`{"titles":[{"id":"tt1375666","type":"movie","primaryTitle":"Inception","startYear":2010,"primaryImage":{"url":"https://m.media-amazon.com/inc.jpg"}}]}`))
		case r.URL.Path == "/imdb/titles/tt1375666":
			_, _ = w.Write([]byte(`{"id":"tt1375666","type":"movie","primaryTitle":"Inception","originalTitle":"Inception","startYear":2010,"runtimeSeconds":8880,"rating":{"aggregateRating":8.8},"genres":["Sci-Fi"],"primaryImage":{"url":"https://m.media-amazon.com/inc.jpg"}}`))
		case r.URL.Path == "/tvdb/login":
			_, _ = w.Write([]byte(`{"data":{"token":"tvdb-jwt-123"}}`))
		case r.URL.Path == "/tvdb/search":
			if r.Header.Get("Authorization") != "Bearer tvdb-jwt-123" {
				w.WriteHeader(http.StatusUnauthorized)
				return
			}
			_, _ = w.Write([]byte(`{"data":[{"tvdb_id":"12345","name":"Test Series","translations":{"zho":"测试剧集"},"year":"2024"}]}`))
		case r.URL.Path == "/tvdb/series/12345/extended":
			_, _ = w.Write([]byte(`{"data":{"id":12345,"name":"Test Series","firstAired":"2024-03-01","remoteIds":[{"sourceName":"IMDB","id":"tt7777777"},{"sourceName":"TheMovieDB","id":"88888"}]}}`))
		case r.URL.Path == "/tvdb/series/12345/translations/zho":
			_, _ = w.Write([]byte(`{"data":{"name":"测试剧集","overview":"中文简介"}}`))
		case r.URL.Path == "/tvdb/series/12345/episodes/default/zho":
			_, _ = w.Write([]byte(`{"data":{"episodes":[{"seasonNumber":1,"number":1,"name":"第一集","aired":"2024-03-01"}]}}`))
		default:
			w.WriteHeader(http.StatusNotFound)
		}
	}))
	defer mock.Close()

	tmdbKey := "k1"
	tmdbBase := mock.URL + "/3"
	bgmBase := mock.URL + "/bangumi"
	doubanBase := mock.URL + "/douban"
	doubanCookie := "bid=testcookie"
	anilistBase := mock.URL + "/anilist"
	imdbBase := mock.URL + "/imdb"
	tvdbEnabled := true
	tvdbBase := mock.URL + "/tvdb"
	tvdbKey := "tvdb-key"
	if _, err := store.UpdateServerSettings(db.ServerSettingsUpdate{
		TmdbAPIKey:     &tmdbKey,
		TmdbAPIBase:    &tmdbBase,
		BangumiAPIBase: &bgmBase,
		DoubanAPIBase:  &doubanBase,
		DoubanCookie:   &doubanCookie,
		AniListAPIBase: &anilistBase,
		ImdbAPIBase:    &imdbBase,
		TvdbEnabled:    &tvdbEnabled,
		TvdbAPIBase:    &tvdbBase,
		TvdbAPIKey:     &tvdbKey,
	}); err != nil {
		t.Fatal(err)
	}

	ctx := context.Background()

	// 1. Douban search & detail with aka + imdb_id
	dbCands, err := svc.Search(ctx, "douban", "show", "我们住在一起", 0, "zh-CN", false)
	if err != nil || len(dbCands) != 1 || dbCands[0].ID != "36283066" {
		t.Fatalf("douban search failed: %+v err=%v", dbCands, err)
	}
	dbWork, err := svc.GetWork(ctx, "douban", "show", "36283066", "zh-CN", false)
	if err != nil || dbWork.ImdbID == nil || *dbWork.ImdbID != "tt9999999" || len(dbWork.Aliases) == 0 || dbWork.TotalEpisodes == nil || *dbWork.TotalEpisodes != 40 {
		t.Fatalf("unexpected douban work: %+v err=%v", dbWork, err)
	}

	// 2. TMDB FindByExternalID & Show total_episodes
	foundCand, foundKind, err := svc.FindByExternalID(ctx, "imdb_id", "tt9999999", "show", "zh-CN", false)
	if err != nil || foundCand == nil || foundCand.ID != "230311" || foundKind != "show" {
		t.Fatalf("TMDB FindByExternalID failed: cand=%+v kind=%s err=%v", foundCand, foundKind, err)
	}
	tmdbShow, err := svc.GetWork(ctx, "tmdb", "show", "230311", "zh-CN", false)
	if err != nil || tmdbShow.TotalEpisodes == nil || *tmdbShow.TotalEpisodes != 40 {
		t.Fatalf("expected TMDB show total_episodes=40, got %+v err=%v", tmdbShow, err)
	}

	// 3. AniList search & detail + Bangumi total_episodes
	aliCands, err := svc.Search(ctx, "anilist", "show", "Frieren", 0, "zh-CN", false)
	if err != nil || len(aliCands) != 1 || aliCands[0].ID != "154587" {
		t.Fatalf("anilist search failed: %+v err=%v", aliCands, err)
	}
	aliWork, err := svc.GetWork(ctx, "anilist", "show", "154587", "zh-CN", false)
	if err != nil || aliWork.Studio == nil || *aliWork.Studio != "Madhouse" || aliWork.TotalEpisodes == nil || *aliWork.TotalEpisodes != 28 {
		t.Fatalf("anilist work failed: %+v err=%v", aliWork, err)
	}
	bgmWork, err := svc.GetWork(ctx, "bangumi", "show", "400602", "zh-CN", false)
	if err != nil || bgmWork.TotalEpisodes == nil || *bgmWork.TotalEpisodes != 28 {
		t.Fatalf("bangumi work failed: %+v err=%v", bgmWork, err)
	}

	// 4. IMDb text + direct tt-ID search
	imdbCands, err := svc.Search(ctx, "imdb", "movie", "tt1375666", 0, "zh-CN", false)
	if err != nil || len(imdbCands) != 1 || imdbCands[0].Title != "Inception" {
		t.Fatalf("imdb direct search failed: %+v err=%v", imdbCands, err)
	}

	// 5. TheTvDb search, extended + translation + season
	tvCands, err := svc.Search(ctx, "tvdb", "show", "Test", 2024, "zh-CN", false)
	if err != nil || len(tvCands) != 1 || tvCands[0].Title != "测试剧集" {
		t.Fatalf("tvdb search failed: %+v err=%v", tvCands, err)
	}
	tvWork, err := svc.GetWork(ctx, "tvdb", "show", "12345", "zh-CN", false)
	if err != nil || tvWork.TmdbID == nil || *tvWork.TmdbID != "88888" || tvWork.Title != "测试剧集" {
		t.Fatalf("tvdb work failed: %+v err=%v", tvWork, err)
	}
	tvSeason, err := svc.GetSeason(ctx, "tvdb", "12345", 1, "zh-CN", false)
	if err != nil || len(tvSeason.Episodes) != 1 || *tvSeason.Episodes[0].Title != "第一集" {
		t.Fatalf("tvdb season failed: %+v err=%v", tvSeason, err)
	}

	// 6. Strict TMDB error propagation: even after caching an empty TMDB search, a 500 error on refresh MUST NOT return stale empty cache
	empty, err := svc.Search(ctx, "tmdb", "movie", "Unavailable", 2026, "zh-CN", false)
	if err != nil || len(empty) != 0 {
		t.Fatalf("expected empty tmdb search, got %+v err=%v", empty, err)
	}
	failTmdb.Store(true)
	if _, err := svc.Search(ctx, "tmdb", "movie", "Unavailable", 2026, "zh-CN", true); !errors.Is(err, ErrTmdbUpstream) {
		t.Fatalf("expected ErrTmdbUpstream on TMDB failure, got %v", err)
	}
	if _, _, err := svc.FindByExternalID(ctx, "imdb_id", "tt9999999", "show", "zh-CN", true); !errors.Is(err, ErrTmdbUpstream) {
		t.Fatalf("expected ErrTmdbUpstream on FindByExternalID failure, got %v", err)
	}
}

func TestDoubanImageProxyRefererAndAllowlist(t *testing.T) {
	svc, store := openTestMetadataService(t)
	var seenReferer string
	var seenHost string

	proxySrv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		seenReferer = r.Header.Get("Referer")
		seenHost = r.Host
		w.Header().Set("Content-Type", "image/jpeg")
		_, _ = w.Write([]byte("\xff\xd8\xff\xe0DOUBANJPG"))
	}))
	defer proxySrv.Close()

	proxyURL := proxySrv.URL
	if _, err := store.UpdateServerSettings(db.ServerSettingsUpdate{MetadataProxy: &proxyURL}); err != nil {
		t.Fatal(err)
	}

	img, err := svc.FetchRemoteImage(context.Background(), "http://img9.doubanio.com/view/photo/test.jpg", "w500")
	if err != nil {
		t.Fatalf("FetchRemoteImage for doubanio failed: %v", err)
	}
	if len(img.Data) == 0 || !strings.Contains(seenHost, "doubanio.com") {
		t.Fatalf("expected proxied request to doubanio.com, got host=%q", seenHost)
	}
	if seenReferer != "https://movie.douban.com/" {
		t.Fatalf("expected Douban Referer header, got %q", seenReferer)
	}
}

func TestFetchRemoteImageTransientRetryAndNoRetryOn404(t *testing.T) {
	svc, store := openTestMetadataService(t)
	var retryHits atomic.Int32
	var missingHits atomic.Int32

	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch r.URL.Path {
		case "/t/p/w500/flaky.jpg":
			if retryHits.Add(1) == 1 {
				w.WriteHeader(http.StatusBadGateway)
				return
			}
			w.Header().Set("Content-Type", "image/jpeg")
			_, _ = w.Write([]byte("\xff\xd8\xff\xe0OK"))
		case "/t/p/w500/missing.jpg":
			missingHits.Add(1)
			w.WriteHeader(http.StatusNotFound)
		default:
			w.WriteHeader(http.StatusNotFound)
		}
	}))
	defer srv.Close()

	imgBase := srv.URL + "/t/p"
	if _, err := store.UpdateServerSettings(db.ServerSettingsUpdate{TmdbImageBase: &imgBase}); err != nil {
		t.Fatal(err)
	}

	img, err := svc.FetchRemoteImage(context.Background(), "/flaky.jpg", "w500")
	if err != nil || len(img.Data) == 0 {
		t.Fatalf("expected retry to recover from transient 502, got err=%v", err)
	}
	if retryHits.Load() != 2 {
		t.Fatalf("expected 2 upstream hits (1 failure + 1 retry), got %d", retryHits.Load())
	}

	if _, err := svc.FetchRemoteImage(context.Background(), "/missing.jpg", "w500"); !errors.Is(err, ErrNotFound) {
		t.Fatalf("expected ErrNotFound on 404, got %v", err)
	}
	if missingHits.Load() != 1 {
		t.Fatalf("404 must not retry, got %d hits", missingHits.Load())
	}
}

func TestMetadataPermanentCacheAndTmdbStaleFallback(t *testing.T) {
	svc, store := openTestMetadataService(t)
	var failTmdb atomic.Bool
	var workHits atomic.Int32
	var seasonHits atomic.Int32
	var personHits atomic.Int32
	var findHits atomic.Int32

	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if failTmdb.Load() {
			w.WriteHeader(http.StatusBadGateway)
			return
		}
		switch r.URL.Path {
		case "/3/movie/100":
			workHits.Add(1)
			_, _ = w.Write([]byte(`{"id":100,"title":"老电影","release_date":"2020-01-01","status":"Released","credits":{"cast":[{"id":555,"name":"Actor A","profile_path":"/a.jpg"}]}}`))
		case "/3/tv/200":
			workHits.Add(1)
			_, _ = w.Write([]byte(`{"id":200,"name":"连载剧","first_air_date":"2026-12-01","status":"Returning Series"}`))
		case "/3/tv/200/season/1":
			seasonHits.Add(1)
			_, _ = w.Write([]byte(`{"season_number":1,"name":"第1季","episodes":[{"episode_number":1,"name":"E1","air_date":"2026-12-01"}]}`))
		case "/3/person/555":
			personHits.Add(1)
			_, _ = w.Write([]byte(`{"id":555,"name":"Actor A","biography":"bio"}`))
		case "/3/find/tt1234567":
			findHits.Add(1)
			_, _ = w.Write([]byte(`{"movie_results":[{"id":100,"title":"老电影"}]}`))
		default:
			w.WriteHeader(http.StatusNotFound)
		}
	}))
	defer srv.Close()

	key := "k"
	base := srv.URL + "/3"
	if _, err := store.UpdateServerSettings(db.ServerSettingsUpdate{TmdbAPIKey: &key, TmdbAPIBase: &base}); err != nil {
		t.Fatal(err)
	}

	now := int64(1_800_000_000_000)
	svc.SetNowFunc(func() int64 { return now })

	ctx := context.Background()
	if _, err := svc.GetWork(ctx, "tmdb", "movie", "100", "zh-CN", false); err != nil {
		t.Fatal(err)
	}
	if _, err := svc.GetPerson(ctx, "tmdb", "555", "zh-CN", false); err != nil {
		t.Fatal(err)
	}
	if c, _, err := svc.FindByExternalID(ctx, "imdb_id", "tt1234567", "movie", "zh-CN", false); err != nil || c == nil {
		t.Fatalf("FindByExternalID failed: %v", err)
	}
	if _, err := svc.GetWork(ctx, "tmdb", "show", "200", "zh-CN", false); err != nil {
		t.Fatal(err)
	}
	if _, err := svc.GetSeason(ctx, "tmdb", "200", 1, "zh-CN", false); err != nil {
		t.Fatal(err)
	}

	// Completed movie, person, and non-empty find must have expires_at = 0 (permanent).
	var movieExp, personExp, findExp, showExp int64
	_ = store.ReadDB().QueryRow(`SELECT expires_at FROM meta_works_cache WHERE provider='tmdb' AND kind='movie' AND external_id='100'`).Scan(&movieExp)
	_ = store.ReadDB().QueryRow(`SELECT expires_at FROM meta_people_cache WHERE provider='tmdb' AND person_id='555'`).Scan(&personExp)
	_ = store.ReadDB().QueryRow(`SELECT expires_at FROM meta_search_cache WHERE provider='tmdb_find' AND query='tt1234567'`).Scan(&findExp)
	_ = store.ReadDB().QueryRow(`SELECT expires_at FROM meta_works_cache WHERE provider='tmdb' AND kind='show' AND external_id='200'`).Scan(&showExp)
	if movieExp != 0 || personExp != 0 || findExp != 0 {
		t.Fatalf("expected permanent expires_at=0 for movie=%d person=%d find=%d", movieExp, personExp, findExp)
	}
	if showExp <= now {
		t.Fatalf("expected ongoing show to have future soft expires_at, got %d", showExp)
	}

	// Advance clock by 200 days: completed movie / person / find still hit cache without upstream calls!
	now += int64(200) * 24 * int64(time.Hour/time.Millisecond)
	if _, err := svc.GetWork(ctx, "tmdb", "movie", "100", "zh-CN", false); err != nil {
		t.Fatal(err)
	}
	if _, err := svc.GetPerson(ctx, "tmdb", "555", "zh-CN", false); err != nil {
		t.Fatal(err)
	}
	if _, _, err := svc.FindByExternalID(ctx, "imdb_id", "tt1234567", "movie", "zh-CN", false); err != nil {
		t.Fatal(err)
	}
	if workHits.Load() != 2 || personHits.Load() != 1 || findHits.Load() != 1 {
		t.Fatalf("unexpected upstream hits after 200 days: work=%d person=%d find=%d", workHits.Load(), personHits.Load(), findHits.Load())
	}

	// Ongoing show & season are soft-expired; when TMDB fails on normal request, both fall back to stale DB rows.
	failTmdb.Store(true)
	wFallback, err := svc.GetWork(ctx, "tmdb", "show", "200", "zh-CN", false)
	if err != nil || wFallback.Title != "连载剧" {
		t.Fatalf("expected TMDB stale fallback for work, got %+v err=%v", wFallback, err)
	}
	sFallback, err := svc.GetSeason(ctx, "tmdb", "200", 1, "zh-CN", false)
	if err != nil || len(sFallback.Episodes) != 1 {
		t.Fatalf("expected TMDB stale fallback for season, got %+v err=%v", sFallback, err)
	}

	// Manual refresh=true fails with error while keeping old DB cache intact.
	if _, err := svc.GetWork(ctx, "tmdb", "movie", "100", "zh-CN", true); !errors.Is(err, ErrTmdbUpstream) {
		t.Fatalf("expected ErrTmdbUpstream on refresh=true, got %v", err)
	}
	if wAfter, err := svc.GetWork(ctx, "tmdb", "movie", "100", "zh-CN", false); err != nil || wAfter.Title != "老电影" {
		t.Fatalf("expected preserved movie cache after failed refresh, got %+v err=%v", wAfter, err)
	}

	if maxAgeForTTL(0) != 7*24*60*60 {
		t.Fatalf("expected maxAgeForTTL(0) == 7 days, got %d", maxAgeForTTL(0))
	}
	if err := svc.CleanupExpiredCache(); err != nil {
		t.Fatalf("CleanupExpiredCache failed: %v", err)
	}
	if st := svc.CacheStats(); st.Works != 2 || st.Seasons != 1 || st.People != 1 || st.Searches != 1 {
		t.Fatalf("expected works/seasons/people/permanent-find preserved after cleanup, got %+v", st)
	}
}
