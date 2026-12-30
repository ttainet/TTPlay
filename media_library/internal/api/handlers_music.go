package api

import (
	"errors"
	"net/http"
	"strconv"
	"strings"

	"ttplay/media_library/internal/musicmeta"
	"ttplay/media_library/internal/security"
)

const maxMusicBatchItems = 50

func writeMusicMetaError(w http.ResponseWriter, r *http.Request, err error) {
	switch {
	case errors.Is(err, musicmeta.ErrInvalidInput):
		writeErrCode(w, r, http.StatusBadRequest, "invalid_input", err.Error())
	case errors.Is(err, musicmeta.ErrNotConfigured):
		writeErrCode(w, r, http.StatusPreconditionFailed, "not_configured", err.Error())
	case errors.Is(err, musicmeta.ErrDisabled):
		writeErrCode(w, r, http.StatusForbidden, "disabled", err.Error())
	case errors.Is(err, musicmeta.ErrNotFound):
		writeErrCode(w, r, http.StatusNotFound, "not_found", err.Error())
	case errors.Is(err, musicmeta.ErrUpstream):
		writeErrCode(w, r, http.StatusBadGateway, "upstream_error", err.Error())
	default:
		writeErrCode(w, r, http.StatusInternalServerError, "internal_error", err.Error())
	}
}

func (s *Server) handleMusicConfig(w http.ResponseWriter, r *http.Request) {
	if s.MusicMeta == nil {
		writeErrCode(w, r, http.StatusServiceUnavailable, "unavailable", "music metadata service unavailable")
		return
	}
	cfg := s.Store.GetServerSettings()
	writeJSON(w, r, http.StatusOK, map[string]any{
		"code":                0,
		"itunes_enabled":      cfg.MusicItunesEnabled,
		"deezer_enabled":      cfg.MusicDeezerEnabled,
		"musicbrainz_enabled": cfg.MusicBrainzEnabled,
		"lrclib_enabled":      cfg.MusicLrclibEnabled,
		"audiodb_enabled":     cfg.MusicAudioDBEnabled && cfg.MusicAudioDBAPIKeySet,
		"lastfm_enabled":      cfg.MusicLastfmEnabled && cfg.MusicLastfmAPIKeySet,
		"enabled_providers":   s.MusicMeta.EnabledProviders(),
		"artwork_proxy_path":  publicMetadataArtworkPath,
		"proxy_images":        cfg.ProxyImages,
		"cache_stats":         s.MusicMeta.CacheStats(),
	})
}

func (s *Server) handleMusicSearch(w http.ResponseWriter, r *http.Request) {
	if s.MusicMeta == nil {
		writeErrCode(w, r, http.StatusServiceUnavailable, "unavailable", "music metadata service unavailable")
		return
	}
	q := r.URL.Query()
	query := strings.TrimSpace(q.Get("q"))
	if query == "" {
		writeErrCode(w, r, http.StatusBadRequest, "invalid_input", "q is required")
		return
	}
	kind := strings.TrimSpace(q.Get("kind"))
	provider := strings.TrimSpace(q.Get("provider"))
	artist := strings.TrimSpace(q.Get("artist"))
	lang := strings.TrimSpace(q.Get("lang"))
	refresh := parseBoolQuery(r, "refresh")

	results, err := s.MusicMeta.Search(r.Context(), provider, kind, query, artist, lang, refresh)
	if err != nil {
		writeMusicMetaError(w, r, err)
		return
	}
	cfg := s.Store.GetServerSettings()
	writeJSON(w, r, http.StatusOK, map[string]any{
		"code":               0,
		"results":            results,
		"artwork_proxy_path": publicMetadataArtworkPath,
		"proxy_images":       cfg.ProxyImages,
	})
}

func (s *Server) handleMusicIdentifyAlbum(w http.ResponseWriter, r *http.Request) {
	if s.MusicMeta == nil {
		writeErrCode(w, r, http.StatusServiceUnavailable, "unavailable", "music metadata service unavailable")
		return
	}
	var req musicmeta.IdentifyAlbumRequest
	if err := decodeJSON(w, r, &req); err != nil {
		writeErrCode(w, r, http.StatusBadRequest, "invalid_input", err.Error())
		return
	}
	req.Refresh = req.Refresh || parseBoolQuery(r, "refresh")
	res, err := s.MusicMeta.IdentifyAlbum(r.Context(), req)
	if err != nil {
		writeMusicMetaError(w, r, err)
		return
	}
	cfg := s.Store.GetServerSettings()
	writeJSON(w, r, http.StatusOK, map[string]any{
		"code":               0,
		"matched":            res.Matched,
		"confidence":         res.Confidence,
		"source":             res.Source,
		"album_key":          res.AlbumKey,
		"artist_key":         res.ArtistKey,
		"album":              res.Album,
		"artist":             res.Artist,
		"artwork_proxy_path": publicMetadataArtworkPath,
		"proxy_images":       cfg.ProxyImages,
	})
}

func (s *Server) handleMusicIdentifyTrack(w http.ResponseWriter, r *http.Request) {
	if s.MusicMeta == nil {
		writeErrCode(w, r, http.StatusServiceUnavailable, "unavailable", "music metadata service unavailable")
		return
	}
	var req musicmeta.IdentifyTrackRequest
	if err := decodeJSON(w, r, &req); err != nil {
		writeErrCode(w, r, http.StatusBadRequest, "invalid_input", err.Error())
		return
	}
	req.Refresh = req.Refresh || parseBoolQuery(r, "refresh")
	res, err := s.MusicMeta.IdentifyTrack(r.Context(), req)
	if err != nil {
		writeMusicMetaError(w, r, err)
		return
	}
	cfg := s.Store.GetServerSettings()
	writeJSON(w, r, http.StatusOK, map[string]any{
		"code":               0,
		"matched":            res.Matched,
		"source":             res.Source,
		"album_key":          res.AlbumKey,
		"artist_key":         res.ArtistKey,
		"album":              res.Album,
		"artist":             res.Artist,
		"track":              res.Track,
		"artwork_proxy_path": publicMetadataArtworkPath,
		"proxy_images":       cfg.ProxyImages,
	})
}

func (s *Server) handleMusicArtist(w http.ResponseWriter, r *http.Request) {
	if s.MusicMeta == nil {
		writeErrCode(w, r, http.StatusServiceUnavailable, "unavailable", "music metadata service unavailable")
		return
	}
	prov := strings.TrimSpace(r.PathValue("provider"))
	id := strings.TrimSpace(r.PathValue("id"))
	cfg := s.Store.GetServerSettings()
	lang := strings.TrimSpace(r.URL.Query().Get("lang"))
	if lang == "" {
		lang = cfg.ScraperLang
	}
	artist, err := s.MusicMeta.GetArtist(r.Context(), prov, id, lang, parseBoolQuery(r, "refresh"))
	if err != nil {
		writeMusicMetaError(w, r, err)
		return
	}
	writeJSON(w, r, http.StatusOK, map[string]any{
		"code":               0,
		"artist":             artist,
		"artwork_proxy_path": publicMetadataArtworkPath,
		"proxy_images":       cfg.ProxyImages,
	})
}

func (s *Server) handleMusicAlbum(w http.ResponseWriter, r *http.Request) {
	if s.MusicMeta == nil {
		writeErrCode(w, r, http.StatusServiceUnavailable, "unavailable", "music metadata service unavailable")
		return
	}
	prov := strings.TrimSpace(r.PathValue("provider"))
	id := strings.TrimSpace(r.PathValue("id"))
	cfg := s.Store.GetServerSettings()
	lang := strings.TrimSpace(r.URL.Query().Get("lang"))
	if lang == "" {
		lang = cfg.ScraperLang
	}
	album, err := s.MusicMeta.GetAlbum(r.Context(), prov, id, lang, parseBoolQuery(r, "refresh"))
	if err != nil {
		writeMusicMetaError(w, r, err)
		return
	}
	writeJSON(w, r, http.StatusOK, map[string]any{
		"code":               0,
		"album":              album,
		"artwork_proxy_path": publicMetadataArtworkPath,
		"proxy_images":       cfg.ProxyImages,
	})
}

func (s *Server) handleMusicBatch(w http.ResponseWriter, r *http.Request) {
	if s.MusicMeta == nil {
		writeErrCode(w, r, http.StatusServiceUnavailable, "unavailable", "music metadata service unavailable")
		return
	}
	var req musicmeta.BatchRequest
	if err := decodeJSON(w, r, &req); err != nil {
		writeErrCode(w, r, http.StatusBadRequest, "invalid_input", err.Error())
		return
	}
	if len(req.Artists) > maxMusicBatchItems || len(req.Albums) > maxMusicBatchItems {
		writeErrCode(w, r, http.StatusBadRequest, "invalid_input", "batch requests may contain at most 50 items per type")
		return
	}
	cfg := s.Store.GetServerSettings()
	if strings.TrimSpace(req.Lang) == "" {
		req.Lang = cfg.ScraperLang
	}
	res := s.MusicMeta.Batch(r.Context(), req)
	writeJSON(w, r, http.StatusOK, map[string]any{
		"code":               0,
		"artists":            res.Artists,
		"albums":             res.Albums,
		"errors":             res.Errors,
		"artwork_proxy_path": publicMetadataArtworkPath,
		"proxy_images":       cfg.ProxyImages,
	})
}

func (s *Server) handleMusicLyrics(w http.ResponseWriter, r *http.Request) {
	if s.MusicMeta == nil {
		writeErrCode(w, r, http.StatusServiceUnavailable, "unavailable", "music metadata service unavailable")
		return
	}
	q := r.URL.Query()
	title := strings.TrimSpace(q.Get("title"))
	if title == "" {
		writeErrCode(w, r, http.StatusBadRequest, "invalid_input", "title is required")
		return
	}
	artist := strings.TrimSpace(q.Get("artist"))
	album := strings.TrimSpace(q.Get("album"))
	durSec, _ := strconv.Atoi(strings.TrimSpace(q.Get("duration")))
	res, err := s.MusicMeta.GetLyrics(r.Context(), artist, title, album, durSec, parseBoolQuery(r, "refresh"))
	if err != nil {
		writeMusicMetaError(w, r, err)
		return
	}
	writeJSON(w, r, http.StatusOK, map[string]any{
		"code":       0,
		"found":      res.Found,
		"provider":   res.Provider,
		"synced":     res.Synced,
		"lrc_text":   res.LrcText,
		"plain_text": res.PlainText,
	})
}

func (s *Server) handleAdminMusicStats(w http.ResponseWriter, r *http.Request) {
	if s.MusicMeta == nil {
		writeErrCode(w, r, http.StatusServiceUnavailable, "unavailable", "music metadata service unavailable")
		return
	}
	writeJSON(w, r, http.StatusOK, map[string]any{
		"code":  0,
		"stats": s.MusicMeta.CacheStats(),
	})
}

func (s *Server) handleAdminClearMusicCache(w http.ResponseWriter, r *http.Request) {
	if s.MusicMeta == nil {
		writeErrCode(w, r, http.StatusServiceUnavailable, "unavailable", "music metadata service unavailable")
		return
	}
	p := AdminPrincipalFromContext(r.Context())
	var req struct {
		Scope string `json:"scope"`
	}
	_ = decodeOptionalJSON(w, r, &req)
	deleted, stats, err := s.MusicMeta.ClearCache(req.Scope)
	if err != nil {
		writeMusicMetaError(w, r, err)
		return
	}
	_ = security.WriteAudit(s.Store, security.AuditEntry{
		ActorType:  "admin",
		ActorID:    p.AdminID,
		Action:     "admin.music_cache_cleared",
		TargetType: "music_cache",
		TargetID:   firstNonEmpty(strings.TrimSpace(req.Scope), "all"),
		Detail:     map[string]any{"deleted": deleted},
		IP:         s.clientIP(r),
	})
	writeJSON(w, r, http.StatusOK, map[string]any{
		"code":    0,
		"deleted": deleted,
		"stats":   stats,
	})
}
