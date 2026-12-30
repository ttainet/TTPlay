package musicmeta

import (
	"bytes"
	"context"
	"crypto/sha256"
	"database/sql"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"strconv"
	"strings"
	"sync"
	"time"

	"ttplay/media_library/internal/applog"
	"ttplay/media_library/internal/db"
	"ttplay/media_library/internal/metadata"
)

type sfCall struct {
	wg  sync.WaitGroup
	val any
	err error
}

type sfGroup struct {
	mu sync.Mutex
	m  map[string]*sfCall
}

func (g *sfGroup) Do(key string, fn func() (any, error)) (any, error) {
	g.mu.Lock()
	if g.m == nil {
		g.m = make(map[string]*sfCall)
	}
	if c, ok := g.m[key]; ok {
		g.mu.Unlock()
		c.wg.Wait()
		return c.val, c.err
	}
	c := &sfCall{}
	c.wg.Add(1)
	g.m[key] = c
	g.mu.Unlock()

	defer func() {
		g.mu.Lock()
		delete(g.m, key)
		g.mu.Unlock()
		c.wg.Done()
	}()

	c.val, c.err = fn()
	return c.val, c.err
}

type intervalLimiter struct {
	mu       sync.Mutex
	interval time.Duration
	last     time.Time
}

func (l *intervalLimiter) setInterval(d time.Duration) {
	l.mu.Lock()
	l.interval = d
	l.mu.Unlock()
}

func (l *intervalLimiter) wait(ctx context.Context) error {
	l.mu.Lock()
	interval := l.interval
	if interval <= 0 {
		l.mu.Unlock()
		return nil
	}
	now := time.Now()
	next := l.last.Add(interval)
	var sleep time.Duration
	if next.After(now) {
		sleep = next.Sub(now)
		l.last = next
	} else {
		l.last = now
	}
	l.mu.Unlock()

	if sleep <= 0 {
		return nil
	}
	timer := time.NewTimer(sleep)
	defer timer.Stop()
	select {
	case <-ctx.Done():
		return ctx.Err()
	case <-timer.C:
		return nil
	}
}

type Service struct {
	store         *db.Store
	flight        *sfGroup
	httpMu        sync.Mutex
	httpClients   map[string]*http.Client
	nowFn         func() int64
	itunesLimiter intervalLimiter
	mbLimiter     intervalLimiter
	cooldownMu    sync.Mutex
	cooldownUntil map[string]time.Time
}

func NewService(store *db.Store) *Service {
	s := &Service{
		store:         store,
		flight:        &sfGroup{},
		httpClients:   make(map[string]*http.Client),
		nowFn:         func() int64 { return time.Now().UnixMilli() },
		cooldownUntil: make(map[string]time.Time),
	}
	// iTunes <= 15 req/min (~4s spacing), MusicBrainz <= 1 req/s (1050ms spacing)
	s.itunesLimiter.setInterval(4 * time.Second)
	s.mbLimiter.setInterval(1050 * time.Millisecond)
	return s
}

func (s *Service) SetNowFunc(fn func() int64) {
	if fn != nil {
		s.nowFn = fn
	}
}

// SetRateLimitsForTest overrides upstream pacing intervals for deterministic unit tests.
func (s *Service) SetRateLimitsForTest(itunes, mb time.Duration) {
	s.itunesLimiter.setInterval(itunes)
	s.mbLimiter.setInterval(mb)
}

func normalizeLang(raw string) string {
	t := strings.TrimSpace(raw)
	if t == "" {
		return "zh-CN"
	}
	return t
}

func NormalizeProvider(raw string) string {
	p := strings.ToLower(strings.TrimSpace(raw))
	switch p {
	case "musicbrainz", "mb":
		return "mb"
	case "audiodb":
		return "theaudiodb"
	case "last.fm":
		return "lastfm"
	default:
		return p
	}
}

func computeExpiresAt(now, ttlMs int64) int64 {
	if ttlMs <= 0 {
		return 0
	}
	return now + ttlMs
}

func isCacheFresh(expiresAt, now int64) bool {
	return expiresAt == 0 || expiresAt > now
}

func computeAlbumTTLMs(album MusicAlbum, now int64) int64 {
	if album.CoverURL == nil || strings.TrimSpace(*album.CoverURL) == "" || len(album.Tracks) == 0 {
		return albumPartialTTLMs
	}
	if album.ReleaseDate != nil {
		if t, err := time.Parse("2006-01-02", strings.TrimSpace(*album.ReleaseDate)); err == nil {
			if time.UnixMilli(now).Sub(t) >= 90*24*time.Hour {
				return albumPermanentTTLMs
			}
			return albumRecentTTLMs
		}
	}
	if album.Year != nil && *album.Year > 0 && *album.Year < time.UnixMilli(now).Year() {
		return albumPermanentTTLMs
	}
	return albumRecentTTLMs
}

func computeArtistTTLMs(artist MusicArtist) int64 {
	if artist.ImageURL == nil || strings.TrimSpace(*artist.ImageURL) == "" {
		return artistPartialTTLMs
	}
	return artistFullTTLMs
}

func (s *Service) httpClientForProxy(proxyRaw string) (*http.Client, error) {
	proxyKey := strings.TrimSpace(proxyRaw)
	s.httpMu.Lock()
	defer s.httpMu.Unlock()
	if cli, ok := s.httpClients[proxyKey]; ok {
		return cli, nil
	}
	tr := http.DefaultTransport.(*http.Transport).Clone()
	if proxyKey != "" {
		proxyURL, err := db.ParseProxyURL(proxyKey)
		if err != nil {
			return nil, fmt.Errorf("%w: %v", ErrUpstream, err)
		}
		tr.Proxy = http.ProxyURL(proxyURL)
	}
	cli := &http.Client{
		Timeout:   upstreamRequestTimeout,
		Transport: tr,
	}
	s.httpClients[proxyKey] = cli
	return cli, nil
}

func (s *Service) checkCooldown(service string) error {
	s.cooldownMu.Lock()
	until := s.cooldownUntil[service]
	s.cooldownMu.Unlock()
	now := time.UnixMilli(s.nowFn())
	if until.After(now) {
		return fmt.Errorf("%w: %s is in cooldown", ErrUpstream, service)
	}
	return nil
}

func (s *Service) setCooldown(service string, d time.Duration) {
	s.cooldownMu.Lock()
	s.cooldownUntil[service] = time.UnixMilli(s.nowFn()).Add(d)
	s.cooldownMu.Unlock()
}

func (s *Service) doUpstreamBytes(
	ctx context.Context,
	method string,
	rawURL string,
	proxyRaw string,
	headers map[string]string,
	reqBody any,
	service string,
) ([]byte, int, error) {
	if err := s.checkCooldown(service); err != nil {
		return nil, 0, err
	}
	cli, err := s.httpClientForProxy(proxyRaw)
	if err != nil {
		return nil, 0, err
	}
	ctx, cancel := context.WithTimeout(ctx, upstreamRequestTimeout)
	defer cancel()

	var bodyReader io.Reader
	if reqBody != nil {
		b, err := json.Marshal(reqBody)
		if err != nil {
			return nil, 0, err
		}
		bodyReader = bytes.NewReader(b)
	}
	req, err := http.NewRequestWithContext(ctx, method, rawURL, bodyReader)
	if err != nil {
		return nil, 0, fmt.Errorf("%w: invalid %s url: %v", ErrUpstream, service, err)
	}
	req.Header.Set("Accept", "application/json")
	if reqBody != nil {
		req.Header.Set("Content-Type", "application/json")
	}
	for k, v := range headers {
		req.Header.Set(k, v)
	}

	start := time.Now()
	resp, err := cli.Do(req)
	if err != nil {
		applog.Warnf("musicmeta", "%s 请求失败 (%dms): %s -> %s", service, time.Since(start).Milliseconds(), applog.RedactURL(rawURL), applog.RedactURL(err.Error()))
		return nil, 0, fmt.Errorf("%w: %s request failed: %v", ErrUpstream, service, err)
	}
	defer resp.Body.Close()

	if resp.StatusCode == http.StatusNotFound {
		return nil, http.StatusNotFound, nil
	}
	if resp.StatusCode == http.StatusTooManyRequests {
		s.setCooldown(service, 45*time.Second)
		applog.Warnf("musicmeta", "%s 触发限流 HTTP 429", service)
		return nil, resp.StatusCode, fmt.Errorf("%w: %s rate limited", ErrUpstream, service)
	}
	if resp.StatusCode >= 500 {
		s.setCooldown(service, 15*time.Second)
		return nil, resp.StatusCode, fmt.Errorf("%w: %s returned HTTP %d", ErrUpstream, service, resp.StatusCode)
	}
	if resp.StatusCode >= 400 {
		return nil, resp.StatusCode, fmt.Errorf("%w: %s returned HTTP %d", ErrUpstream, service, resp.StatusCode)
	}
	raw, err := io.ReadAll(io.LimitReader(resp.Body, metaUpstreamBodyLimit))
	if err != nil {
		return nil, resp.StatusCode, fmt.Errorf("%w: read %s response failed: %v", ErrUpstream, service, err)
	}
	return raw, resp.StatusCode, nil
}

func (s *Service) CacheStats() CacheStats {
	var st CacheStats
	if s.store == nil {
		return st
	}
	rdb := s.store.ReadDB()
	_ = rdb.QueryRow(`SELECT COUNT(*) FROM meta_music_artists_cache`).Scan(&st.Artists)
	_ = rdb.QueryRow(`SELECT COUNT(*) FROM meta_music_albums_cache`).Scan(&st.Albums)
	_ = rdb.QueryRow(`SELECT COUNT(*) FROM meta_music_identify_cache`).Scan(&st.Identify)
	_ = rdb.QueryRow(`SELECT COUNT(*) FROM meta_music_search_cache`).Scan(&st.Searches)
	_ = rdb.QueryRow(`SELECT COUNT(*) FROM meta_music_lyrics_cache`).Scan(&st.Lyrics)
	return st
}

func (s *Service) ClearCache(scope string) (int64, CacheStats, error) {
	norm := strings.ToLower(strings.TrimSpace(scope))
	if norm == "" {
		norm = "all"
	}
	var tables []string
	switch norm {
	case "all":
		tables = []string{
			"meta_music_artists_cache",
			"meta_music_albums_cache",
			"meta_music_identify_cache",
			"meta_music_search_cache",
			"meta_music_lyrics_cache",
		}
	case "artists", "music:artists":
		tables = []string{"meta_music_artists_cache"}
	case "albums", "music:albums":
		tables = []string{"meta_music_albums_cache"}
	case "identify", "music:identify":
		tables = []string{"meta_music_identify_cache"}
	case "search", "music:search":
		tables = []string{"meta_music_search_cache"}
	case "lyrics", "music:lyrics":
		tables = []string{"meta_music_lyrics_cache"}
	default:
		return 0, CacheStats{}, fmt.Errorf("%w: unknown music cache scope %q", ErrInvalidInput, scope)
	}
	var deleted int64
	for _, tbl := range tables {
		res, err := s.store.DB().Exec(`DELETE FROM ` + tbl)
		if err != nil {
			return deleted, CacheStats{}, err
		}
		n, _ := res.RowsAffected()
		deleted += n
	}
	applog.Infof("musicmeta", "已清理音乐元数据缓存 scope=%s 删除=%d 条", norm, deleted)
	return deleted, s.CacheStats(), nil
}

func (s *Service) CleanupExpiredCache() error {
	if s.store == nil {
		return nil
	}
	cutoff := s.nowFn() - searchPruneAgeMs
	for _, tbl := range []string{"meta_music_search_cache", "meta_music_identify_cache", "meta_music_lyrics_cache"} {
		if _, err := s.store.DB().Exec(`DELETE FROM `+tbl+` WHERE expires_at > 0 AND expires_at <= ?`, cutoff); err != nil {
			return err
		}
	}
	return nil
}

func (s *Service) EnabledProviders() []string {
	cfg := s.store.GetServerSettings()
	var out []string
	if cfg.MusicItunesEnabled {
		out = append(out, "itunes")
	}
	if cfg.MusicDeezerEnabled {
		out = append(out, "deezer")
	}
	if cfg.MusicBrainzEnabled {
		out = append(out, "mb")
	}
	if cfg.MusicLrclibEnabled {
		out = append(out, "lrclib")
	}
	if cfg.MusicAudioDBEnabled && cfg.MusicAudioDBAPIKey != "" {
		out = append(out, "theaudiodb")
	}
	if cfg.MusicLastfmEnabled && cfg.MusicLastfmAPIKey != "" {
		out = append(out, "lastfm")
	}
	return out
}

func (s *Service) Search(ctx context.Context, provider, kind, query, artist, lang string, refresh bool) ([]MusicCandidate, error) {
	q := strings.TrimSpace(query)
	if q == "" {
		return nil, fmt.Errorf("%w: q is required", ErrInvalidInput)
	}
	k := strings.ToLower(strings.TrimSpace(kind))
	if k == "" {
		k = "album"
	}
	switch k {
	case "artist", "album", "track", "song":
		if k == "song" {
			k = "track"
		}
	default:
		return nil, fmt.Errorf("%w: invalid kind %q", ErrInvalidInput, kind)
	}
	prov := NormalizeProvider(provider)
	if prov == "" {
		prov = "all"
	}
	effLang := normalizeLang(lang)
	art := strings.TrimSpace(artist)
	ckRaw := fmt.Sprintf("p=%s|k=%s|q=%s|a=%s|l=%s", prov, k, strings.ToLower(q), strings.ToLower(art), strings.ToLower(effLang))
	sum := sha256.Sum256([]byte(ckRaw))
	cacheKey := hex.EncodeToString(sum[:])

	now := s.nowFn()
	if !refresh {
		var payload string
		var expiresAt int64
		err := s.store.ReadDB().QueryRowContext(
			ctx,
			`SELECT payload_json, expires_at FROM meta_music_search_cache WHERE cache_key = ?`,
			cacheKey,
		).Scan(&payload, &expiresAt)
		if err == nil && isCacheFresh(expiresAt, now) {
			var cached []MusicCandidate
			if json.Unmarshal([]byte(payload), &cached) == nil {
				return cached, nil
			}
		}
	}

	val, sfErr := s.flight.Do("msearch:"+cacheKey, func() (any, error) {
		cfg := s.store.GetServerSettings()
		var providers []string
		if prov == "all" {
			if cfg.MusicItunesEnabled {
				providers = append(providers, "itunes")
			}
			if cfg.MusicDeezerEnabled {
				providers = append(providers, "deezer")
			}
			if cfg.MusicBrainzEnabled {
				providers = append(providers, "mb")
			}
		} else {
			providers = []string{prov}
		}
		if len(providers) == 0 {
			return []MusicCandidate{}, nil
		}

		perProv := make([][]MusicCandidate, len(providers))
		errs := make([]error, len(providers))
		var wg sync.WaitGroup
		for i, p := range providers {
			wg.Add(1)
			go func(idx int, pName string) {
				defer wg.Done()
				switch pName {
				case "itunes":
					perProv[idx], errs[idx] = s.searchItunes(ctx, cfg, k, q, art, effLang)
				case "deezer":
					perProv[idx], errs[idx] = s.searchDeezer(ctx, cfg, k, q, art)
				case "mb":
					perProv[idx], errs[idx] = s.searchMusicBrainz(ctx, cfg, k, q, art)
				default:
					errs[idx] = fmt.Errorf("%w: unknown music provider %q", ErrInvalidInput, pName)
				}
			}(i, p)
		}
		wg.Wait()

		var merged []MusicCandidate
		var lastErr error
		for i := range providers {
			if errs[i] != nil {
				lastErr = errs[i]
				continue
			}
			merged = append(merged, perProv[i]...)
		}
		if len(merged) == 0 && lastErr != nil {
			return nil, lastErr
		}
		if merged == nil {
			merged = []MusicCandidate{}
		}

		ttl := searchHitTTLMs
		if len(merged) == 0 {
			ttl = searchEmptyTTLMs
		}
		if encoded, mErr := json.Marshal(merged); mErr == nil {
			nowWrite := s.nowFn()
			_, _ = s.store.DB().Exec(`
				INSERT INTO meta_music_search_cache(cache_key, provider, kind, query, artist, lang, payload_json, fetched_at, expires_at)
				VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
				ON CONFLICT(cache_key) DO UPDATE SET
					payload_json = excluded.payload_json,
					fetched_at   = excluded.fetched_at,
					expires_at   = excluded.expires_at`,
				cacheKey, prov, k, q, art, effLang, string(encoded), nowWrite, computeExpiresAt(nowWrite, ttl),
			)
		}
		return merged, nil
	})
	if sfErr != nil {
		return nil, sfErr
	}
	return val.([]MusicCandidate), nil
}

func (s *Service) GetArtist(ctx context.Context, provider, id, lang string, refresh bool) (MusicArtist, error) {
	prov := NormalizeProvider(provider)
	extID := strings.TrimSpace(id)
	if prov == "" || extID == "" {
		return MusicArtist{}, fmt.Errorf("%w: provider and id are required", ErrInvalidInput)
	}
	effLang := normalizeLang(lang)
	now := s.nowFn()
	if !refresh {
		var payload string
		var expiresAt int64
		err := s.store.ReadDB().QueryRowContext(
			ctx,
			`SELECT payload_json, expires_at FROM meta_music_artists_cache WHERE provider = ? AND external_id = ? AND lang = ?`,
			prov, extID, effLang,
		).Scan(&payload, &expiresAt)
		if err == nil && isCacheFresh(expiresAt, now) {
			var cached MusicArtist
			if json.Unmarshal([]byte(payload), &cached) == nil {
				return cached, nil
			}
		}
	}

	val, sfErr := s.flight.Do(fmt.Sprintf("martist:%s:%s:%s", prov, extID, effLang), func() (any, error) {
		cfg := s.store.GetServerSettings()
		var artist MusicArtist
		var err error
		switch prov {
		case "itunes":
			artist, err = s.fetchItunesArtist(ctx, cfg, extID, effLang)
		case "deezer":
			artist, err = s.fetchDeezerArtist(ctx, cfg, extID)
		case "mb":
			artist, err = s.fetchMusicBrainzArtist(ctx, cfg, extID)
		default:
			return nil, fmt.Errorf("%w: unknown music provider %q", ErrInvalidInput, prov)
		}
		if err != nil {
			return nil, err
		}

		// Enrich missing artist portrait from Deezer when primary source is iTunes or MusicBrainz.
		if artist.ImageURL == nil && prov != "deezer" && cfg.MusicDeezerEnabled {
			if dz, dzErr := s.lookupDeezerArtistByName(ctx, cfg, artist.Name); dzErr == nil && dz != nil {
				if artist.ImageURL == nil {
					artist.ImageURL = dz.ImageURL
				}
				if artist.DeezerID == nil {
					artist.DeezerID = dz.DeezerID
				}
			}
		}
		s.enrichArtistOptional(ctx, cfg, &artist)

		if encoded, mErr := json.Marshal(artist); mErr == nil {
			nowWrite := s.nowFn()
			ttl := computeArtistTTLMs(artist)
			_, _ = s.store.DB().Exec(`
				INSERT INTO meta_music_artists_cache(provider, external_id, lang, name, payload_json, fetched_at, expires_at)
				VALUES (?, ?, ?, ?, ?, ?, ?)
				ON CONFLICT(provider, external_id, lang) DO UPDATE SET
					name         = excluded.name,
					payload_json = excluded.payload_json,
					fetched_at   = excluded.fetched_at,
					expires_at   = excluded.expires_at`,
				prov, extID, effLang, artist.Name, string(encoded), nowWrite, computeExpiresAt(nowWrite, ttl),
			)
		}
		return artist, nil
	})
	if sfErr != nil {
		return MusicArtist{}, sfErr
	}
	return val.(MusicArtist), nil
}

func (s *Service) GetAlbum(ctx context.Context, provider, id, lang string, refresh bool) (MusicAlbum, error) {
	prov := NormalizeProvider(provider)
	extID := strings.TrimSpace(id)
	if prov == "" || extID == "" {
		return MusicAlbum{}, fmt.Errorf("%w: provider and id are required", ErrInvalidInput)
	}
	effLang := normalizeLang(lang)
	now := s.nowFn()
	if !refresh {
		var payload string
		var expiresAt int64
		err := s.store.ReadDB().QueryRowContext(
			ctx,
			`SELECT payload_json, expires_at FROM meta_music_albums_cache WHERE provider = ? AND external_id = ? AND lang = ?`,
			prov, extID, effLang,
		).Scan(&payload, &expiresAt)
		if err == nil && isCacheFresh(expiresAt, now) {
			var cached MusicAlbum
			if json.Unmarshal([]byte(payload), &cached) == nil {
				return cached, nil
			}
		}
	}

	val, sfErr := s.flight.Do(fmt.Sprintf("malbum:%s:%s:%s", prov, extID, effLang), func() (any, error) {
		cfg := s.store.GetServerSettings()
		var album MusicAlbum
		var err error
		switch prov {
		case "itunes":
			album, err = s.fetchItunesAlbum(ctx, cfg, extID, effLang)
		case "deezer":
			album, err = s.fetchDeezerAlbum(ctx, cfg, extID)
		case "mb":
			album, err = s.fetchMusicBrainzAlbum(ctx, cfg, extID)
		default:
			return nil, fmt.Errorf("%w: unknown music provider %q", ErrInvalidInput, prov)
		}
		if err != nil {
			return nil, err
		}
		if encoded, mErr := json.Marshal(album); mErr == nil {
			nowWrite := s.nowFn()
			ttl := computeAlbumTTLMs(album, nowWrite)
			relDate := ""
			if album.ReleaseDate != nil {
				relDate = *album.ReleaseDate
			}
			_, _ = s.store.DB().Exec(`
				INSERT INTO meta_music_albums_cache(provider, external_id, lang, title, artist_name, release_date, payload_json, fetched_at, expires_at)
				VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
				ON CONFLICT(provider, external_id, lang) DO UPDATE SET
					title        = excluded.title,
					artist_name  = excluded.artist_name,
					release_date = excluded.release_date,
					payload_json = excluded.payload_json,
					fetched_at   = excluded.fetched_at,
					expires_at   = excluded.expires_at`,
				prov, extID, effLang, album.Title, album.ArtistName, relDate, string(encoded), nowWrite, computeExpiresAt(nowWrite, ttl),
			)
		}
		return album, nil
	})
	if sfErr != nil {
		return MusicAlbum{}, sfErr
	}
	return val.(MusicAlbum), nil
}

func (s *Service) IdentifyAlbum(ctx context.Context, req IdentifyAlbumRequest) (IdentifyAlbumResult, error) {
	if strings.TrimSpace(req.Album) == "" && strings.TrimSpace(req.Mbid) == "" {
		return IdentifyAlbumResult{}, fmt.Errorf("%w: album or mbid is required", ErrInvalidInput)
	}
	fp := BuildAlbumFingerprint(req)
	now := s.nowFn()
	if !req.Refresh {
		var payload string
		var expiresAt int64
		err := s.store.ReadDB().QueryRowContext(
			ctx,
			`SELECT payload_json, expires_at FROM meta_music_identify_cache WHERE fingerprint_key = ?`,
			fp,
		).Scan(&payload, &expiresAt)
		if err == nil && isCacheFresh(expiresAt, now) {
			var cached IdentifyAlbumResult
			if json.Unmarshal([]byte(payload), &cached) == nil {
				return cached, nil
			}
		}
	}

	val, sfErr := s.flight.Do("mident:"+fp, func() (any, error) {
		cfg := s.store.GetServerSettings()
		effLang := normalizeLang(req.Lang)
		out := IdentifyAlbumResult{Matched: false}

		// 1. Direct MBID or ISRC exact hit
		if mbid := strings.TrimSpace(req.Mbid); mbid != "" && cfg.MusicBrainzEnabled {
			if alb, err := s.GetAlbum(ctx, "mb", mbid, effLang, req.Refresh); err == nil {
				out = s.buildIdentifySuccess(ctx, cfg, alb, 0.99, effLang, req.Refresh)
			}
		}
		if !out.Matched && cfg.MusicBrainzEnabled {
			for _, tr := range req.Tracks {
				if strings.TrimSpace(tr.ISRC) == "" {
					continue
				}
				if rgID, err := s.lookupMBByISRC(ctx, cfg, tr.ISRC); err == nil && rgID != "" {
					if alb, aErr := s.GetAlbum(ctx, "mb", rgID, effLang, req.Refresh); aErr == nil {
						out = s.buildIdentifySuccess(ctx, cfg, alb, 0.96, effLang, req.Refresh)
						break
					}
				}
			}
		}

		// 2. Language-aware search & candidate scoring
		if !out.Matched && strings.TrimSpace(req.Album) != "" {
			queryArtist := strings.TrimSpace(req.Artist)
			if IsVariousArtists(queryArtist) {
				queryArtist = ""
			}
			isCJK := ContainsCJK(req.Album) || ContainsCJK(queryArtist)

			providerOrder := []string{"itunes", "deezer", "mb"}
			if !isCJK {
				providerOrder = []string{"itunes", "mb", "deezer"}
			}

			var bestAlbum *MusicAlbum
			bestScore := 0.0
			for _, prov := range providerOrder {
				cands, err := s.Search(ctx, prov, "album", req.Album, queryArtist, effLang, req.Refresh)
				if err != nil || len(cands) == 0 {
					continue
				}
				checked := 0
				for _, c := range cands {
					if TextSimilarity(req.Album, c.Title) < 0.45 {
						continue
					}
					if checked >= 3 {
						break
					}
					checked++
					alb, aErr := s.GetAlbum(ctx, prov, c.ID, effLang, req.Refresh)
					if aErr != nil {
						continue
					}
					score := ScoreAlbumCandidate(req, alb)
					if score > bestScore {
						bestScore = score
						albCopy := alb
						bestAlbum = &albCopy
					}
					if bestScore >= 0.93 {
						break
					}
				}
				if bestScore >= albumAcceptThreshold {
					break
				}
			}
			if bestAlbum != nil && bestScore >= albumAcceptThreshold {
				out = s.buildIdentifySuccess(ctx, cfg, *bestAlbum, bestScore, effLang, req.Refresh)
			}
		}

		ttl := identifyMissTTLMs
		if out.Matched {
			ttl = identifyHitTTLMs
		}
		if encoded, mErr := json.Marshal(out); mErr == nil {
			nowWrite := s.nowFn()
			_, _ = s.store.DB().Exec(`
				INSERT INTO meta_music_identify_cache(fingerprint_key, matched, canonical_key, payload_json, fetched_at, expires_at)
				VALUES (?, ?, ?, ?, ?, ?)
				ON CONFLICT(fingerprint_key) DO UPDATE SET
					matched       = excluded.matched,
					canonical_key = excluded.canonical_key,
					payload_json  = excluded.payload_json,
					fetched_at    = excluded.fetched_at,
					expires_at    = excluded.expires_at`,
				fp, boolToInt(out.Matched), out.AlbumKey, string(encoded), nowWrite, computeExpiresAt(nowWrite, ttl),
			)
		}
		return out, nil
	})
	if sfErr != nil {
		return IdentifyAlbumResult{}, sfErr
	}
	return val.(IdentifyAlbumResult), nil
}

func (s *Service) buildIdentifySuccess(ctx context.Context, cfg db.ServerSettings, alb MusicAlbum, confidence float64, lang string, refresh bool) IdentifyAlbumResult {
	var artistPtr *MusicArtist
	if alb.ArtistID != "" {
		if art, err := s.GetArtist(ctx, alb.Provider, alb.ArtistID, lang, refresh); err == nil {
			artistPtr = &art
		}
	}
	if artistPtr == nil && strings.TrimSpace(alb.ArtistName) != "" && !IsVariousArtists(alb.ArtistName) {
		if dz, err := s.lookupDeezerArtistByName(ctx, cfg, alb.ArtistName); err == nil && dz != nil {
			artistPtr = dz
			alb.ArtistKey = dz.ArtistKey
			alb.ArtistID = dz.ExternalID
		}
	}
	if artistPtr != nil && alb.ArtistKey == "" {
		alb.ArtistKey = artistPtr.ArtistKey
	}
	return IdentifyAlbumResult{
		Matched:    true,
		Confidence: confidence,
		Source:     alb.Provider,
		AlbumKey:   alb.AlbumKey,
		ArtistKey:  alb.ArtistKey,
		Album:      &alb,
		Artist:     artistPtr,
	}
}

func (s *Service) IdentifyTrack(ctx context.Context, req IdentifyTrackRequest) (IdentifyTrackResult, error) {
	if strings.TrimSpace(req.Title) == "" {
		return IdentifyTrackResult{}, fmt.Errorf("%w: title is required", ErrInvalidInput)
	}
	effLang := normalizeLang(req.Lang)
	cfg := s.store.GetServerSettings()

	if strings.TrimSpace(req.ISRC) != "" && cfg.MusicBrainzEnabled {
		if rgID, err := s.lookupMBByISRC(ctx, cfg, req.ISRC); err == nil && rgID != "" {
			if alb, aErr := s.GetAlbum(ctx, "mb", rgID, effLang, req.Refresh); aErr == nil {
				res := s.buildIdentifySuccess(ctx, cfg, alb, 0.95, effLang, req.Refresh)
				var matchedTrack *MusicTrack
				for i := range alb.Tracks {
					if TextSimilarity(req.Title, alb.Tracks[i].Title) >= 0.72 {
						tr := alb.Tracks[i]
						matchedTrack = &tr
						break
					}
				}
				return IdentifyTrackResult{
					Matched:   true,
					Source:    res.Source,
					AlbumKey:  res.AlbumKey,
					ArtistKey: res.ArtistKey,
					Album:     res.Album,
					Artist:    res.Artist,
					Track:     matchedTrack,
				}, nil
			}
		}
	}

	cands, err := s.Search(ctx, "all", "track", req.Title, req.Artist, effLang, req.Refresh)
	if err != nil {
		return IdentifyTrackResult{}, err
	}
	var bestCand *MusicCandidate
	bestScore := 0.0
	for i := range cands {
		c := &cands[i]
		score := TextSimilarity(req.Title, c.Title) * 0.55
		if strings.TrimSpace(req.Artist) != "" {
			score += TextSimilarity(req.Artist, c.Artist) * 0.35
		} else {
			score += 0.2
		}
		if req.DurationMs > 0 && c.DurationMs != nil && *c.DurationMs > 0 {
			diff := req.DurationMs - *c.DurationMs
			if diff < 0 {
				diff = -diff
			}
			if diff <= 3500 {
				score += 0.10
			}
		}
		if score > bestScore {
			bestScore = score
			bestCand = c
		}
	}
	if bestCand == nil || bestScore < 0.75 {
		return IdentifyTrackResult{Matched: false}, nil
	}

	out := IdentifyTrackResult{
		Matched: true,
		Source:  bestCand.Source,
		Track: &MusicTrack{
			Title:      bestCand.Title,
			Artist:     bestCand.Artist,
			DurationMs: bestCand.DurationMs,
			ExternalID: bestCand.ID,
		},
	}
	if bestCand.AlbumID != "" {
		if alb, aErr := s.GetAlbum(ctx, bestCand.Source, bestCand.AlbumID, effLang, req.Refresh); aErr == nil {
			res := s.buildIdentifySuccess(ctx, cfg, alb, bestScore, effLang, req.Refresh)
			out.AlbumKey = res.AlbumKey
			out.ArtistKey = res.ArtistKey
			out.Album = res.Album
			out.Artist = res.Artist
			return out, nil
		}
	}
	if bestCand.ArtistID != "" {
		if art, aErr := s.GetArtist(ctx, bestCand.Source, bestCand.ArtistID, effLang, req.Refresh); aErr == nil {
			out.Artist = &art
			out.ArtistKey = art.ArtistKey
		}
	}
	return out, nil
}

func (s *Service) GetLyrics(ctx context.Context, artist, title, album string, durationSec int, refresh bool) (MusicLyrics, error) {
	cleanTitle := strings.TrimSpace(title)
	if cleanTitle == "" {
		return MusicLyrics{}, fmt.Errorf("%w: title is required", ErrInvalidInput)
	}
	cacheKey := BuildLyricsCacheKey(artist, cleanTitle, album, durationSec)
	now := s.nowFn()
	if !refresh {
		var prov, lrc, plain string
		var syncedInt int
		var expiresAt int64
		err := s.store.ReadDB().QueryRowContext(
			ctx,
			`SELECT provider, synced, lrc_text, plain_text, expires_at FROM meta_music_lyrics_cache WHERE cache_key = ?`,
			cacheKey,
		).Scan(&prov, &syncedInt, &lrc, &plain, &expiresAt)
		if err == nil && isCacheFresh(expiresAt, now) {
			found := strings.TrimSpace(lrc) != "" || strings.TrimSpace(plain) != ""
			return MusicLyrics{
				Found:     found,
				Provider:  prov,
				Synced:    syncedInt != 0,
				LrcText:   lrc,
				PlainText: plain,
			}, nil
		}
	}

	val, sfErr := s.flight.Do("mlyrics:"+cacheKey, func() (any, error) {
		cfg := s.store.GetServerSettings()
		res, err := s.fetchLrclibLyrics(ctx, cfg, artist, cleanTitle, album, durationSec)
		if err != nil {
			return nil, err
		}
		ttl := lyricsMissTTLMs
		if res.Found {
			if res.Synced {
				ttl = lyricsSyncedTTLMs
			} else {
				ttl = lyricsPlainTTLMs
			}
		}
		nowWrite := s.nowFn()
		_, _ = s.store.DB().Exec(`
			INSERT INTO meta_music_lyrics_cache(cache_key, provider, synced, lrc_text, plain_text, fetched_at, expires_at)
			VALUES (?, ?, ?, ?, ?, ?, ?)
			ON CONFLICT(cache_key) DO UPDATE SET
				provider   = excluded.provider,
				synced     = excluded.synced,
				lrc_text   = excluded.lrc_text,
				plain_text = excluded.plain_text,
				fetched_at = excluded.fetched_at,
				expires_at = excluded.expires_at`,
			cacheKey, res.Provider, boolToInt(res.Synced), res.LrcText, res.PlainText, nowWrite, computeExpiresAt(nowWrite, ttl),
		)
		return res, nil
	})
	if sfErr != nil {
		return MusicLyrics{}, sfErr
	}
	return val.(MusicLyrics), nil
}

func (s *Service) Batch(ctx context.Context, req BatchRequest) BatchResult {
	res := BatchResult{
		Artists: make(map[string]MusicArtist),
		Albums:  make(map[string]MusicAlbum),
		Errors:  make(map[string]string),
	}
	defaultLang := normalizeLang(req.Lang)
	var mu sync.Mutex
	var wg sync.WaitGroup
	sem := make(chan struct{}, 4)

	for _, ref := range req.Artists {
		prov := NormalizeProvider(ref.Provider)
		id := strings.TrimSpace(ref.ID)
		if prov == "" || id == "" {
			continue
		}
		lang := normalizeLang(ref.Lang)
		if strings.TrimSpace(ref.Lang) == "" {
			lang = defaultLang
		}
		k := BuildCanonicalKey(prov, "artist", id)
		wg.Add(1)
		go func(key, p, extID, l string) {
			defer wg.Done()
			sem <- struct{}{}
			defer func() { <-sem }()
			art, err := s.GetArtist(ctx, p, extID, l, req.Refresh)
			mu.Lock()
			defer mu.Unlock()
			if err != nil {
				res.Errors[key] = err.Error()
			} else {
				res.Artists[key] = art
			}
		}(k, prov, id, lang)
	}

	for _, ref := range req.Albums {
		prov := NormalizeProvider(ref.Provider)
		id := strings.TrimSpace(ref.ID)
		if prov == "" || id == "" {
			continue
		}
		lang := normalizeLang(ref.Lang)
		if strings.TrimSpace(ref.Lang) == "" {
			lang = defaultLang
		}
		k := BuildCanonicalKey(prov, "album", id)
		wg.Add(1)
		go func(key, p, extID, l string) {
			defer wg.Done()
			sem <- struct{}{}
			defer func() { <-sem }()
			alb, err := s.GetAlbum(ctx, p, extID, l, req.Refresh)
			mu.Lock()
			defer mu.Unlock()
			if err != nil {
				res.Errors[key] = err.Error()
			} else {
				res.Albums[key] = alb
			}
		}(k, prov, id, lang)
	}

	wg.Wait()
	if len(res.Errors) == 0 {
		res.Errors = nil
	}
	return res
}

// ParseMusicArtworkWorkKey parses `<itunes|deezer|mb>:<artist|album>:<id>`.
func ParseMusicArtworkWorkKey(raw string) (provider, kind, externalID string, ok bool) {
	parts := strings.SplitN(strings.TrimSpace(raw), ":", 3)
	if len(parts) != 3 {
		return "", "", "", false
	}
	p := NormalizeProvider(parts[0])
	k := strings.ToLower(strings.TrimSpace(parts[1]))
	id := strings.TrimSpace(parts[2])
	switch p {
	case "itunes", "deezer", "mb":
	default:
		return "", "", "", false
	}
	if (k != "artist" && k != "album") || id == "" {
		return "", "", "", false
	}
	return p, k, id, true
}

func (s *Service) ResolveMusicArtwork(ctx context.Context, workKey, artType, lang string) (metadata.ResolvedWorkArtwork, error) {
	prov, kind, extID, ok := ParseMusicArtworkWorkKey(workKey)
	if !ok {
		return metadata.ResolvedWorkArtwork{}, fmt.Errorf("%w: invalid music artwork work_key %q", ErrInvalidInput, workKey)
	}
	effType := strings.ToLower(strings.TrimSpace(artType))
	if kind == "album" {
		alb, err := s.GetAlbum(ctx, prov, extID, lang, false)
		if err != nil {
			return metadata.ResolvedWorkArtwork{}, err
		}
		src := ""
		if alb.CoverURL != nil {
			src = strings.TrimSpace(*alb.CoverURL)
		}
		if src == "" {
			return metadata.ResolvedWorkArtwork{}, ErrNotFound
		}
		return metadata.ResolvedWorkArtwork{Src: src, MaxAgeSec: 7 * 24 * 60 * 60}, nil
	}
	art, err := s.GetArtist(ctx, prov, extID, lang, false)
	if err != nil {
		return metadata.ResolvedWorkArtwork{}, err
	}
	var src string
	switch effType {
	case "backdrop":
		if art.BackdropURL != nil {
			src = strings.TrimSpace(*art.BackdropURL)
		}
		if src == "" && art.ImageURL != nil {
			src = strings.TrimSpace(*art.ImageURL)
		}
	case "logo":
		if art.LogoURL != nil {
			src = strings.TrimSpace(*art.LogoURL)
		}
	default:
		if art.ImageURL != nil {
			src = strings.TrimSpace(*art.ImageURL)
		}
	}
	if src == "" {
		return metadata.ResolvedWorkArtwork{}, ErrNotFound
	}
	return metadata.ResolvedWorkArtwork{Src: src, MaxAgeSec: 7 * 24 * 60 * 60}, nil
}

func (s *Service) TestProviderConnection(ctx context.Context, provider string, ov ProviderTestOverrides) (int64, string, error) {
	prov := NormalizeProvider(provider)
	cfg := s.store.GetServerSettings()
	if ov.MetadataProxy != nil {
		cfg.MetadataProxy = strings.TrimSpace(*ov.MetadataProxy)
	}
	start := time.Now()
	switch prov {
	case "itunes":
		cfg.MusicItunesEnabled = true
		if ov.APIBase != nil && strings.TrimSpace(*ov.APIBase) != "" {
			cfg.MusicItunesAPIBase = db.NormalizeBaseURL(*ov.APIBase, db.DefaultMusicItunesAPIBase)
		}
		cands, err := s.searchItunes(ctx, cfg, "album", "范特西", "周杰伦", "zh-CN")
		if err != nil {
			return 0, "", err
		}
		return time.Since(start).Milliseconds(), fmt.Sprintf("iTunes 连通正常，返回 %d 条测试结果", len(cands)), nil
	case "deezer":
		cfg.MusicDeezerEnabled = true
		if ov.APIBase != nil && strings.TrimSpace(*ov.APIBase) != "" {
			cfg.MusicDeezerAPIBase = db.NormalizeBaseURL(*ov.APIBase, db.DefaultMusicDeezerAPIBase)
		}
		cands, err := s.searchDeezer(ctx, cfg, "artist", "Taylor Swift", "")
		if err != nil {
			return 0, "", err
		}
		return time.Since(start).Milliseconds(), fmt.Sprintf("Deezer 连通正常，返回 %d 条测试结果", len(cands)), nil
	case "mb":
		cfg.MusicBrainzEnabled = true
		if ov.APIBase != nil && strings.TrimSpace(*ov.APIBase) != "" {
			cfg.MusicBrainzAPIBase = db.NormalizeBaseURL(*ov.APIBase, db.DefaultMusicBrainzAPIBase)
		}
		cands, err := s.searchMusicBrainz(ctx, cfg, "album", "Abbey Road", "The Beatles")
		if err != nil {
			return 0, "", err
		}
		return time.Since(start).Milliseconds(), fmt.Sprintf("MusicBrainz 连通正常，返回 %d 条测试结果", len(cands)), nil
	case "lrclib":
		cfg.MusicLrclibEnabled = true
		if ov.APIBase != nil && strings.TrimSpace(*ov.APIBase) != "" {
			cfg.MusicLrclibAPIBase = db.NormalizeBaseURL(*ov.APIBase, db.DefaultMusicLrclibAPIBase)
		}
		lyr, err := s.fetchLrclibLyrics(ctx, cfg, "周杰伦", "晴天", "叶惠美", 269)
		if err != nil {
			return 0, "", err
		}
		return time.Since(start).Milliseconds(), fmt.Sprintf("LRCLIB 连通正常 (found=%v synced=%v)", lyr.Found, lyr.Synced), nil
	case "theaudiodb":
		cfg.MusicAudioDBEnabled = true
		if ov.APIBase != nil && strings.TrimSpace(*ov.APIBase) != "" {
			cfg.MusicAudioDBAPIBase = db.NormalizeBaseURL(*ov.APIBase, db.DefaultMusicAudioDBAPIBase)
		}
		if ov.APIKey != nil && strings.TrimSpace(*ov.APIKey) != "" {
			cfg.MusicAudioDBAPIKey = strings.TrimSpace(*ov.APIKey)
		}
		if cfg.MusicAudioDBAPIKey == "" {
			return 0, "", ErrNotConfigured
		}
		dummy := MusicArtist{Name: "Coldplay"}
		s.enrichFromAudioDB(ctx, cfg, &dummy)
		return time.Since(start).Milliseconds(), "TheAudioDB 连通正常", nil
	case "lastfm":
		cfg.MusicLastfmEnabled = true
		if ov.APIBase != nil && strings.TrimSpace(*ov.APIBase) != "" {
			cfg.MusicLastfmAPIBase = db.NormalizeBaseURL(*ov.APIBase, db.DefaultMusicLastfmAPIBase)
		}
		if ov.APIKey != nil && strings.TrimSpace(*ov.APIKey) != "" {
			cfg.MusicLastfmAPIKey = strings.TrimSpace(*ov.APIKey)
		}
		if cfg.MusicLastfmAPIKey == "" {
			return 0, "", ErrNotConfigured
		}
		dummy := MusicArtist{Name: "Coldplay"}
		s.enrichFromLastfm(ctx, cfg, &dummy)
		return time.Since(start).Milliseconds(), "Last.fm 连通正常", nil
	default:
		return 0, "", fmt.Errorf("%w: unknown music provider %q", ErrInvalidInput, provider)
	}
}

func IsKnownProvider(raw string) bool {
	switch NormalizeProvider(raw) {
	case "itunes", "deezer", "mb", "lrclib", "theaudiodb", "lastfm":
		return true
	default:
		return false
	}
}

func boolToInt(b bool) int {
	if b {
		return 1
	}
	return 0
}

// Unused import guards for sql / url / strconv when refactored.
var (
	_ = sql.ErrNoRows
	_ = url.QueryEscape
	_ = strconv.Itoa
	_ = errors.Is
)
