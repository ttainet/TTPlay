package api

import (
	"compress/gzip"
	"context"
	"encoding/json"
	"errors"
	"io"
	"net"
	"net/http"
	"strconv"
	"strings"
	"sync"
	"time"

	"ttplay/media_library/internal/account"
	"ttplay/media_library/internal/applog"
	"ttplay/media_library/internal/clientlogs"
	"ttplay/media_library/internal/crashes"
	"ttplay/media_library/internal/danmaku"
	"ttplay/media_library/internal/db"
	"ttplay/media_library/internal/drive"
	"ttplay/media_library/internal/events"
	"ttplay/media_library/internal/feed"
	"ttplay/media_library/internal/keyring"
	"ttplay/media_library/internal/library"
	"ttplay/media_library/internal/metadata"
	"ttplay/media_library/internal/musicmeta"
	"ttplay/media_library/internal/platform"
	"ttplay/media_library/internal/security"
	"ttplay/media_library/internal/subtitles"
	"ttplay/media_library/internal/userdata"
)

const (
	maxJSONBodyBytes       = 8 * 1024 * 1024
	currentProtocolVersion = 1
)

// ServerVersion is injected at link time via `-ldflags "-X ttplay/media_library/internal/api.ServerVersion=..."`.
var ServerVersion = "dev"

// CurrentServerVersion returns the trimmed server build version string.
func CurrentServerVersion() string {
	if v := strings.TrimSpace(ServerVersion); v != "" {
		return v
	}
	return "dev"
}

type ctxKey string

const (
	ctxKeyUserPrincipal  ctxKey = "user_principal"
	ctxKeyAdminPrincipal ctxKey = "admin_principal"
)

type Server struct {
	Drive drive.Client
	Store *db.Store
	Meta       *metadata.Service
	MusicMeta  *musicmeta.Service
	Scraper    *library.Scraper
	Hub        *events.Hub
	Plat       *platform.Service
	Acc        *account.Service
	Sub        *subtitles.Service
	Danmu      *danmaku.Service
	UserData   *userdata.Service
	Feed       *feed.Service
	ClientLogs *clientlogs.Service
	Crashes    *crashes.Service
	Mux        http.Handler

	webDir                   string
	allowInsecureCredentials bool
	trustedProxies           []*net.IPNet
	pubRateMu                sync.Mutex
	pubRate                  map[string]*ipRateBucket
	logUploadRateMu          sync.Mutex
	logUploadRate            map[string]*ipRateBucket
	crashIngestRateMu        sync.Mutex
	crashIngestRate          map[string]*ipRateBucket
	metaLimiter              *security.LoginLimiter
}

func (s *Server) SetWebDir(dir string) {
	s.webDir = strings.TrimSpace(dir)
}

func (s *Server) SetAllowInsecureCredentials(allow bool) {
	s.allowInsecureCredentials = allow
}

func (s *Server) SetTrustedProxies(csv string) error {
	nets, err := security.ParseCIDRList(csv)
	if err != nil {
		return err
	}
	s.trustedProxies = nets
	return nil
}

func NewServer(
	store *db.Store,
	metaSvc *metadata.Service,
	scraper *library.Scraper,
	hub *events.Hub,
	platSvc *platform.Service,
	accSvc *account.Service,
) *Server {
	var udSvc *userdata.Service
	var feedSvc *feed.Service
	var subSvc *subtitles.Service
	var danmuSvc *danmaku.Service
	var musicMetaSvc *musicmeta.Service
	var clientLogsSvc *clientlogs.Service
	var crashesSvc *crashes.Service
	if store != nil {
		udSvc = userdata.NewService(store, hub)
		feedSvc = feed.NewService(store, udSvc)
		subSvc = subtitles.NewService(store)
		danmuSvc = danmaku.NewService(store)
		musicMetaSvc = musicmeta.NewService(store)
		clientLogsSvc = clientlogs.NewService(store)
		crashesSvc = crashes.NewService(store)
	}
	s := &Server{
		Drive:           drive.NewClient(),
		Store:           store,
		Meta:            metaSvc,
		MusicMeta:       musicMetaSvc,
		Scraper:         scraper,
		Hub:             hub,
		Plat:            platSvc,
		Acc:             accSvc,
		Sub:             subSvc,
		Danmu:           danmuSvc,
		UserData:        udSvc,
		Feed:            feedSvc,
		ClientLogs:      clientLogsSvc,
		Crashes:         crashesSvc,
		pubRate:         make(map[string]*ipRateBucket),
		logUploadRate:   make(map[string]*ipRateBucket),
		crashIngestRate: make(map[string]*ipRateBucket),
		metaLimiter:     security.NewLoginLimiter(),
	}
	s.Mux = s.buildMux()
	return s
}

func (s *Server) buildMux() http.Handler {
	mux := http.NewServeMux()

	// Health & bootstrap
	mux.HandleFunc("GET /healthz", s.handleHealth)
	mux.HandleFunc("GET /api/v1/health", s.handleHealth)
	mux.HandleFunc("GET /api/v1/public/bootstrap", s.handleBootstrap)

	mux.HandleFunc("GET /api/admin/drive-apps", s.requireAdminReady(s.driveAdmin))
	mux.HandleFunc("PUT /api/admin/drive-apps/{provider}", s.requireAdminReady(s.driveAdmin))
	mux.HandleFunc("POST /api/v1/drive/oauth/{provider}/start", s.requireUser(s.driveStart))
	mux.HandleFunc("GET /api/v1/drive/oauth/{provider}/begin", s.driveBegin)
	mux.HandleFunc("GET /api/v1/drive/oauth/{provider}/callback", s.driveCallback)
	mux.HandleFunc("POST /api/v1/drive/oauth/{provider}/refresh", s.requireUser(s.driveRefresh))
	mux.HandleFunc("DELETE /api/v1/drive/logins/{id}", s.requireUser(s.drivePoll))
	mux.HandleFunc("GET /api/v1/drive/logins/{id}", s.requireUser(s.drivePoll))

	// Public client diagnostic log upload (unauthenticated, independent of allow_public_metadata)
	mux.HandleFunc("POST /logs", s.handleUploadClientLog)
	mux.HandleFunc("POST /api/v1/public/client-logs", s.handleUploadClientLog)

	// Self-hosted Sentry-compatible envelope ingest & CI symbol upload
	mux.HandleFunc("POST /api/{projectId}/envelope/{$}", s.handleSentryEnvelope)
	mux.HandleFunc("POST /api/{projectId}/envelope", s.handleSentryEnvelope)
	mux.HandleFunc("POST /api/v1/crash-symbols/upload", s.handleUploadCrashSymbolToken)

	// Generic public metadata & recognition service (offline clients + authenticated bypass)
	mux.HandleFunc("GET /api/v1/public/metadata/config", s.requirePublicMetadata(s.handlePublicMetadataConfig))
	mux.HandleFunc("GET /api/v1/public/metadata/search", s.requirePublicMetadata(s.handlePublicMetadataSearch))
	mux.HandleFunc("POST /api/v1/public/metadata/identify", s.requirePublicMetadata(s.handlePublicMetadataIdentify))
	mux.HandleFunc("GET /api/v1/public/metadata/work/{provider}/{kind}/{id}", s.requirePublicMetadata(s.handlePublicMetadataWork))
	mux.HandleFunc("GET /api/v1/public/metadata/season/{provider}/{id}/{season}", s.requirePublicMetadata(s.handlePublicMetadataSeason))
	mux.HandleFunc("POST /api/v1/public/metadata/batch", s.requirePublicMetadata(s.handlePublicMetadataBatch))
	mux.HandleFunc("GET /api/v1/public/metadata/artwork", s.requirePublicMetadata(s.handlePublicMetadataArtwork))

	// Public online subtitle search & download proxy (offline clients + authenticated bypass)
	mux.HandleFunc("GET /api/v1/public/subtitles/config", s.requirePublicMetadata(s.handleSubtitlesConfig))
	mux.HandleFunc("GET /api/v1/public/subtitles/search", s.requirePublicMetadata(s.handleSubtitlesSearch))
	mux.HandleFunc("POST /api/v1/public/subtitles/download", s.requirePublicMetadata(s.handleSubtitlesDownload))

	// Authenticated online subtitle search & download proxy
	mux.HandleFunc("GET /api/v1/subtitles/config", s.requireUserMetadataQuota(s.handleSubtitlesConfig))
	mux.HandleFunc("GET /api/v1/subtitles/search", s.requireUserMetadataQuota(s.handleSubtitlesSearch))
	mux.HandleFunc("POST /api/v1/subtitles/download", s.requireUserMetadataQuota(s.handleSubtitlesDownload))

	// Public danmaku search, match & comments proxy (offline clients + authenticated bypass)
	mux.HandleFunc("GET /api/v1/public/danmaku/config", s.requirePublicMetadata(s.handleDanmakuConfig))
	mux.HandleFunc("POST /api/v1/public/danmaku/match", s.requirePublicMetadata(s.handleDanmakuMatch))
	mux.HandleFunc("GET /api/v1/public/danmaku/search", s.requirePublicMetadata(s.handleDanmakuSearch))
	mux.HandleFunc("GET /api/v1/public/danmaku/bangumi/{id}", s.requirePublicMetadata(s.handleDanmakuBangumi))
	mux.HandleFunc("GET /api/v1/public/danmaku/comments", s.requirePublicMetadata(s.handleDanmakuComments))

	// Authenticated danmaku search, match & comments proxy
	mux.HandleFunc("GET /api/v1/danmaku/config", s.requireUserMetadataQuota(s.handleDanmakuConfig))
	mux.HandleFunc("POST /api/v1/danmaku/match", s.requireUserMetadataQuota(s.handleDanmakuMatch))
	mux.HandleFunc("GET /api/v1/danmaku/search", s.requireUserMetadataQuota(s.handleDanmakuSearch))
	mux.HandleFunc("GET /api/v1/danmaku/bangumi/{id}", s.requireUserMetadataQuota(s.handleDanmakuBangumi))
	mux.HandleFunc("GET /api/v1/danmaku/comments", s.requireUserMetadataQuota(s.handleDanmakuComments))

	// Public & authenticated music metadata, identification, and lyrics proxy
	mux.HandleFunc("GET /api/v1/public/music/config", s.requirePublicMetadata(s.handleMusicConfig))
	mux.HandleFunc("GET /api/v1/public/music/search", s.requirePublicMetadata(s.handleMusicSearch))
	mux.HandleFunc("POST /api/v1/public/music/identify-album", s.requirePublicMetadata(s.handleMusicIdentifyAlbum))
	mux.HandleFunc("POST /api/v1/public/music/identify-track", s.requirePublicMetadata(s.handleMusicIdentifyTrack))
	mux.HandleFunc("GET /api/v1/public/music/artist/{provider}/{id}", s.requirePublicMetadata(s.handleMusicArtist))
	mux.HandleFunc("GET /api/v1/public/music/album/{provider}/{id}", s.requirePublicMetadata(s.handleMusicAlbum))
	mux.HandleFunc("POST /api/v1/public/music/batch", s.requirePublicMetadata(s.handleMusicBatch))
	mux.HandleFunc("GET /api/v1/public/music/lyrics", s.requirePublicMetadata(s.handleMusicLyrics))

	mux.HandleFunc("GET /api/v1/music/config", s.requireUserMetadataQuota(s.handleMusicConfig))
	mux.HandleFunc("GET /api/v1/music/search", s.requireUserMetadataQuota(s.handleMusicSearch))
	mux.HandleFunc("POST /api/v1/music/identify-album", s.requireUserMetadataQuota(s.handleMusicIdentifyAlbum))
	mux.HandleFunc("POST /api/v1/music/identify-track", s.requireUserMetadataQuota(s.handleMusicIdentifyTrack))
	mux.HandleFunc("GET /api/v1/music/artist/{provider}/{id}", s.requireUserMetadataQuota(s.handleMusicArtist))
	mux.HandleFunc("GET /api/v1/music/album/{provider}/{id}", s.requireUserMetadataQuota(s.handleMusicAlbum))
	mux.HandleFunc("POST /api/v1/music/batch", s.requireUserMetadataQuota(s.handleMusicBatch))
	mux.HandleFunc("GET /api/v1/music/lyrics", s.requireUserMetadataQuota(s.handleMusicLyrics))

	// User account authentication & recovery
	mux.HandleFunc("POST /api/v1/auth/register", s.handleUserRegister)
	mux.HandleFunc("POST /api/v1/auth/login", s.handleUserLogin)
	mux.HandleFunc("POST /api/v1/auth/logout", s.requireUser(s.handleUserLogout))
	mux.HandleFunc("GET /api/v1/auth/profile", s.requireUser(s.handleCurrentProfile))
	mux.HandleFunc("GET /api/v1/auth/me", s.requireUser(s.handleUserMe))
	mux.HandleFunc("POST /api/v1/auth/change-password", s.requireUser(s.handleUserChangePassword))
	mux.HandleFunc("POST /api/v1/auth/recovery/wrap", s.handleUserRecoveryWrap)
	mux.HandleFunc("POST /api/v1/auth/recovery/reset", s.handleUserRecoveryReset)
	mux.HandleFunc("POST /api/v1/auth/delete-account", s.requireUser(s.handleUserDeleteAccount))

	// QR code E2EE login handshake
	mux.HandleFunc("POST /api/v1/auth/qr", s.handleQrCreate)
	mux.HandleFunc("GET /api/v1/auth/qr/{id}", s.requireUser(s.handleQrGetInfo))
	mux.HandleFunc("POST /api/v1/auth/qr/{id}/scan", s.requireUser(s.handleQrScan))
	mux.HandleFunc("POST /api/v1/auth/qr/{id}/decline", s.requireUser(s.handleQrDecline))
	mux.HandleFunc("POST /api/v1/auth/qr/{id}/cancel", s.handleQrCancel)
	mux.HandleFunc("POST /api/v1/auth/qr/{id}/confirm", s.requireUser(s.handleQrConfirm))
	mux.HandleFunc("POST /api/v1/auth/qr/{id}/poll", s.handleQrPoll)

	// Personal account keys, overview, devices and sessions
	mux.HandleFunc("GET /api/v1/account/overview", s.requireUser(s.handleAccountOverview))
	mux.HandleFunc("GET /api/v1/account/key-wraps", s.requireUser(s.handleListKeyWraps))
	mux.HandleFunc("PUT /api/v1/account/key-wraps", s.requireUser(s.handleUpsertKeyWrap))
	mux.HandleFunc("GET /api/v1/account/devices", s.requireUser(s.handleListDevices))
	mux.HandleFunc("DELETE /api/v1/account/devices/{id}", s.requireUser(s.handleRevokeDevice))
	mux.HandleFunc("GET /api/v1/account/sessions", s.requireUser(s.handleListSessions))
	mux.HandleFunc("DELETE /api/v1/account/sessions/{id}", s.requireUser(s.handleRevokeSession))

	// Authenticated metadata & library identification management (S4)
	mux.HandleFunc("GET /api/v1/metadata/search", s.requireUserMetadataQuota(s.handleUserMetadataSearch))
	mux.HandleFunc("GET /api/v1/metadata/works", s.requireUserMetadataQuota(s.handleUserMetadataWork))
	mux.HandleFunc("GET /api/v1/metadata/works/{provider}/{kind}/{id}", s.requireUserMetadataQuota(s.handleUserMetadataWork))
	mux.HandleFunc("GET /api/v1/metadata/seasons", s.requireUserMetadataQuota(s.handleUserMetadataSeason))
	mux.HandleFunc("GET /api/v1/metadata/seasons/{provider}/{id}/{season}", s.requireUserMetadataQuota(s.handleUserMetadataSeason))
	mux.HandleFunc("GET /api/v1/metadata/people", s.requireUserMetadataQuota(s.handleUserMetadataPerson))
	mux.HandleFunc("GET /api/v1/metadata/people/{provider}/{id}", s.requireUserMetadataQuota(s.handleUserMetadataPerson))
	mux.HandleFunc("POST /api/v1/metadata/identify", s.requireUserMetadataQuota(s.handleUserMetadataIdentify))
	mux.HandleFunc("GET /api/v1/metadata/artwork", s.requireUserOrQueryToken(s.handlePublicMetadataArtwork))

	mux.HandleFunc("GET /api/v1/library/changes", s.requireUser(s.handleGetLibraryChanges))
	mux.HandleFunc("GET /api/v1/events", s.requireUser(s.handleEventsSSE))

	mux.HandleFunc("GET /api/v1/account/library", s.requireUser(s.handleAccountLibrary))
	mux.HandleFunc("POST /api/v1/account/library", s.requireUser(s.handleAccountLibrary))
	mux.HandleFunc("GET /api/v1/progress", s.requireUser(s.handleListProgress))
	mux.HandleFunc("POST /api/v1/progress", s.requireUser(s.handleUpsertProgress))
	mux.HandleFunc("PUT /api/v1/progress", s.requireUser(s.handleUpsertProgress))
	mux.HandleFunc("DELETE /api/v1/progress/{key}", s.requireUser(s.handleDeleteProgress))
	mux.HandleFunc("GET /api/v1/continue-watching", s.requireUser(s.handleListContinueWatching))
	mux.HandleFunc("POST /api/v1/continue-watching/{key}/hide", s.requireUser(s.handleHideContinueWatching))
	mux.HandleFunc("GET /api/v1/favorites", s.requireUser(s.handleListFavorites))
	mux.HandleFunc("PUT /api/v1/favorites/{work_key}", s.requireUser(s.handleAddFavorite))
	mux.HandleFunc("DELETE /api/v1/favorites/{work_key}", s.requireUser(s.handleRemoveFavorite))
	mux.HandleFunc("GET /api/v1/kv", s.requireUser(s.handleListKV))
	mux.HandleFunc("PUT /api/v1/kv/{scope}/{namespace}/{key}", s.requireUser(s.handleUpsertKV))
	mux.HandleFunc("DELETE /api/v1/kv/{scope}/{namespace}/{key}", s.requireUser(s.handleDeleteKV))
	mux.HandleFunc("GET /api/v1/lists", s.requireUser(s.handleListLists))
	mux.HandleFunc("POST /api/v1/lists", s.requireUser(s.handleCreateList))
	mux.HandleFunc("GET /api/v1/lists/{id}", s.requireUser(s.handleGetList))
	mux.HandleFunc("PATCH /api/v1/lists/{id}", s.requireUser(s.handleUpdateList))
	mux.HandleFunc("DELETE /api/v1/lists/{id}", s.requireUser(s.handleDeleteList))
	mux.HandleFunc("POST /api/v1/lists/{id}/entries", s.requireUser(s.handleAddListEntry))
	mux.HandleFunc("DELETE /api/v1/lists/{id}/entries/{entry_key}", s.requireUser(s.handleRemoveListEntry))

	// Platform administrator endpoints (strictly isolated from /api/v1 user sessions)
	mux.HandleFunc("POST /api/admin/auth/login", s.requireAdminIP(s.handleAdminLogin))
	mux.HandleFunc("POST /api/admin/auth/logout", s.requireAdmin(s.handleAdminLogout))
	mux.HandleFunc("GET /api/admin/auth/me", s.requireAdmin(s.handleAdminMe))
	mux.HandleFunc("POST /api/admin/auth/change-password", s.requireAdmin(s.handleAdminChangePassword))

	mux.HandleFunc("GET /api/admin/overview", s.requireAdminReady(s.handleAdminOverview))
	mux.HandleFunc("GET /api/admin/accounts", s.requireAdminReady(s.handleAdminListAccounts))
	mux.HandleFunc("POST /api/admin/accounts", s.requireAdminReady(s.handleAdminCreateAccount))
	mux.HandleFunc("POST /api/admin/accounts/{id}/status", s.requireAdminReady(s.handleAdminSetAccountStatus))
	mux.HandleFunc("POST /api/admin/accounts/{id}/reset-password", s.requireAdminReady(s.handleAdminResetAccountPassword))
	mux.HandleFunc("POST /api/admin/accounts/{id}/force-logout", s.requireAdminReady(s.handleAdminForceLogout))
	mux.HandleFunc("DELETE /api/admin/accounts/{id}", s.requireAdminReady(s.handleAdminScheduleDelete))
	mux.HandleFunc("POST /api/admin/accounts/{id}/restore", s.requireAdminReady(s.handleAdminRestoreAccount))
	mux.HandleFunc("PATCH /api/admin/accounts/{id}/quotas", s.requireAdminReady(s.handleAdminUpdateQuotas))

	mux.HandleFunc("GET /api/admin/invites", s.requireAdminReady(s.handleAdminListInvites))
	mux.HandleFunc("POST /api/admin/invites", s.requireAdminReady(s.handleAdminCreateInvite))
	mux.HandleFunc("DELETE /api/admin/invites/{code}", s.requireAdminReady(s.handleAdminRevokeInvite))

	mux.HandleFunc("GET /api/admin/audit-logs", s.requireAdminReady(s.handleAdminListAuditLogs))
	mux.HandleFunc("GET /api/admin/settings", s.requireAdminReady(s.handleAdminGetSettings))
	mux.HandleFunc("PATCH /api/admin/settings", s.requireAdminReady(s.handleAdminUpdateSettings))
	mux.HandleFunc("POST /api/admin/settings/test-tmdb", s.requireAdminReady(s.handleAdminTestTmdb))
	mux.HandleFunc("POST /api/admin/settings/test-provider", s.requireAdminReady(s.handleAdminTestProvider))
	mux.HandleFunc("POST /api/admin/settings/clear-cache", s.requireAdminReady(s.handleAdminClearMetaCache))
	mux.HandleFunc("GET /api/admin/danmaku/stats", s.requireAdminReady(s.handleAdminDanmakuStats))
	mux.HandleFunc("POST /api/admin/danmaku/clear-cache", s.requireAdminReady(s.handleAdminClearDanmakuCache))
	mux.HandleFunc("GET /api/admin/subtitles/stats", s.requireAdminReady(s.handleAdminSubtitleStats))
	mux.HandleFunc("POST /api/admin/subtitles/clear-cache", s.requireAdminReady(s.handleAdminClearSubtitleCache))
	mux.HandleFunc("GET /api/admin/music/stats", s.requireAdminReady(s.handleAdminMusicStats))
	mux.HandleFunc("POST /api/admin/music/clear-cache", s.requireAdminReady(s.handleAdminClearMusicCache))

	mux.HandleFunc("GET /api/admin/metadata/tables", s.requireAdminReady(s.handleAdminListMetadataTables))
	mux.HandleFunc("GET /api/admin/metadata/tables/{table}", s.requireAdminReady(s.handleAdminQueryMetadataTable))
	mux.HandleFunc("GET /api/admin/metadata/tables/{table}/row", s.requireAdminReady(s.handleAdminGetMetadataJSON))
	mux.HandleFunc("DELETE /api/admin/metadata/tables/{table}/row", s.requireAdminReady(s.handleAdminDeleteMetadataCacheRow))

	mux.HandleFunc("GET /api/admin/logs", s.requireAdminReady(s.handleAdminGetSystemLogs))
	mux.HandleFunc("POST /api/admin/logs/clear", s.requireAdminReady(s.handleAdminClearSystemLogs))
	mux.HandleFunc("GET /api/admin/logs/download", s.requireAdminReady(s.handleAdminDownloadSystemLogs))

	mux.HandleFunc("GET /api/admin/client-logs", s.requireAdminReady(s.handleAdminListClientLogs))
	mux.HandleFunc("GET /api/admin/client-logs/{id}", s.requireAdminReady(s.handleAdminGetClientLog))
	mux.HandleFunc("GET /api/admin/client-logs/{id}/download", s.requireAdminReady(s.handleAdminDownloadClientLog))
	mux.HandleFunc("DELETE /api/admin/client-logs/{id}", s.requireAdminReady(s.handleAdminDeleteClientLog))
	mux.HandleFunc("POST /api/admin/client-logs/prune", s.requireAdminReady(s.handleAdminPruneClientLogs))

	mux.HandleFunc("GET /api/admin/crashes/config", s.requireAdminReady(s.handleAdminCrashConfig))
	mux.HandleFunc("POST /api/admin/crashes/rotate-keys", s.requireAdminReady(s.handleAdminRotateCrashKeys))
	mux.HandleFunc("GET /api/admin/crashes/issues", s.requireAdminReady(s.handleAdminListCrashIssues))
	mux.HandleFunc("DELETE /api/admin/crashes/issues/{fingerprint}", s.requireAdminReady(s.handleAdminDeleteCrashIssue))
	mux.HandleFunc("POST /api/admin/crashes/prune", s.requireAdminReady(s.handleAdminPruneCrashes))
	mux.HandleFunc("GET /api/admin/crashes", s.requireAdminReady(s.handleAdminListCrashEvents))
	mux.HandleFunc("GET /api/admin/crashes/{id}", s.requireAdminReady(s.handleAdminGetCrashEvent))
	mux.HandleFunc("POST /api/admin/crashes/{id}/resymbolicate", s.requireAdminReady(s.handleAdminResymbolicateCrashEvent))
	mux.HandleFunc("DELETE /api/admin/crashes/{id}", s.requireAdminReady(s.handleAdminDeleteCrashEvent))
	mux.HandleFunc("GET /api/admin/crash-symbols", s.requireAdminReady(s.handleAdminListCrashSymbols))
	mux.HandleFunc("POST /api/admin/crash-symbols", s.requireAdminReady(s.handleAdminUploadCrashSymbol))
	mux.HandleFunc("DELETE /api/admin/crash-symbols/{id}", s.requireAdminReady(s.handleAdminDeleteCrashSymbol))

	mux.HandleFunc("GET /", s.handleWebSPA)

	return s.withRequestLogging(s.withProtocolVersionCheck(mux))
}

func UserPrincipalFromContext(ctx context.Context) *account.Principal {
	p, _ := ctx.Value(ctxKeyUserPrincipal).(*account.Principal)
	return p
}

func AdminPrincipalFromContext(ctx context.Context) *platform.AdminPrincipal {
	p, _ := ctx.Value(ctxKeyAdminPrincipal).(*platform.AdminPrincipal)
	return p
}

func bearerToken(r *http.Request) string {
	raw := strings.TrimSpace(r.Header.Get("Authorization"))
	if len(raw) < 7 {
		return ""
	}
	if !strings.EqualFold(raw[:7], "Bearer ") {
		return ""
	}
	return strings.TrimSpace(raw[7:])
}

func (s *Server) requireUser(next http.HandlerFunc) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		if s.Acc == nil {
			writeErrCode(w, r, http.StatusUnauthorized, "unauthorized", "user auth service unavailable")
			return
		}
		tok := bearerToken(r)
		if tok == "" {
			writeErrCode(w, r, http.StatusUnauthorized, "unauthorized", "authentication required")
			return
		}
		p, err := s.Acc.Authenticate(tok)
		if err != nil {
			writeMappedError(w, r, err)
			return
		}
		ctx := context.WithValue(r.Context(), ctxKeyUserPrincipal, p)
		next(w, r.WithContext(ctx))
	}
}

// requireUserOrQueryToken accepts Authorization: Bearer or ?token=... for image
// widgets that cannot attach custom headers to artwork proxy URLs.
func (s *Server) requireUserOrQueryToken(next http.HandlerFunc) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		if s.Acc == nil {
			writeErrCode(w, r, http.StatusUnauthorized, "unauthorized", "user auth service unavailable")
			return
		}
		tok := bearerToken(r)
		if tok == "" {
			tok = strings.TrimSpace(r.URL.Query().Get("token"))
		}
		if tok == "" {
			writeErrCode(w, r, http.StatusUnauthorized, "unauthorized", "authentication required")
			return
		}
		p, err := s.Acc.Authenticate(tok)
		if err != nil {
			writeMappedError(w, r, err)
			return
		}
		ctx := context.WithValue(r.Context(), ctxKeyUserPrincipal, p)
		next(w, r.WithContext(ctx))
	}
}

func (s *Server) requireAdminIP(next http.HandlerFunc) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		if s.Plat == nil {
			writeErrCode(w, r, http.StatusUnauthorized, "unauthorized", "admin auth service unavailable")
			return
		}
		if err := s.Plat.CheckAllowedIP(s.clientIP(r)); err != nil {
			writeMappedError(w, r, err)
			return
		}
		next(w, r)
	}
}

func (s *Server) requireAdmin(next http.HandlerFunc) http.HandlerFunc {
	return s.requireAdminIP(func(w http.ResponseWriter, r *http.Request) {
		tok := bearerToken(r)
		if tok == "" {
			writeErrCode(w, r, http.StatusUnauthorized, "unauthorized", "admin authentication required")
			return
		}
		p, err := s.Plat.Authenticate(tok)
		if err != nil {
			writeMappedError(w, r, err)
			return
		}
		ctx := context.WithValue(r.Context(), ctxKeyAdminPrincipal, p)
		next(w, r.WithContext(ctx))
	})
}

func (s *Server) requireAdminReady(next http.HandlerFunc) http.HandlerFunc {
	return s.requireAdmin(func(w http.ResponseWriter, r *http.Request) {
		p := AdminPrincipalFromContext(r.Context())
		if p == nil {
			writeErrCode(w, r, http.StatusUnauthorized, "unauthorized", "admin authentication required")
			return
		}
		if p.MustChangePassword {
			writeErrCode(w, r, http.StatusForbidden, "password_change_required", "admin must change default password before performing management actions")
			return
		}
		next(w, r)
	})
}

func (s *Server) isTrustedProxy(peer string) bool {
	if len(s.trustedProxies) == 0 {
		return false
	}
	return security.IPAllowed(peer, s.trustedProxies)
}

func peerIP(r *http.Request) string {
	host, _, err := net.SplitHostPort(strings.TrimSpace(r.RemoteAddr))
	if err == nil {
		return host
	}
	return strings.TrimSpace(r.RemoteAddr)
}

func (s *Server) clientIP(r *http.Request) string {
	peer := peerIP(r)
	if s.isTrustedProxy(peer) {
		if xff := r.Header.Get("X-Forwarded-For"); xff != "" {
			first := strings.TrimSpace(strings.SplitN(xff, ",", 2)[0])
			if net.ParseIP(first) != nil {
				return first
			}
		}
	}
	return peer
}

func (s *Server) isSecureTransport(r *http.Request) bool {
	if s.allowInsecureCredentials {
		return true
	}
	if r.TLS != nil {
		return true
	}
	if strings.EqualFold(strings.TrimSpace(r.Header.Get("X-Forwarded-Proto")), "https") {
		peer := peerIP(r)
		ip := net.ParseIP(peer)
		if (ip != nil && ip.IsLoopback()) || s.isTrustedProxy(peer) {
			return true
		}
	}
	return false
}

func (s *Server) requireSecureTransport(w http.ResponseWriter, r *http.Request) bool {
	if s.isSecureTransport(r) {
		return true
	}
	writeErrCode(w, r, http.StatusForbidden, "https_required", "HTTPS is required for credential transport")
	return false
}

func (s *Server) withProtocolVersionCheck(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		p := r.URL.Path
		if strings.HasPrefix(p, "/api/v1/") && p != "/api/v1/public/bootstrap" && p != "/api/v1/health" {
			if raw := strings.TrimSpace(r.Header.Get("X-TTPlay-Client")); raw != "" {
				parts := strings.Split(raw, "/")
				if len(parts) >= 3 {
					if ver, err := strconv.Atoi(strings.TrimSpace(parts[2])); err == nil {
						cfg := s.Store.GetServerSettings()
						if ver < cfg.MinProtocolVersion {
							writeJSON(w, r, http.StatusUpgradeRequired, map[string]any{
								"code":                 http.StatusUpgradeRequired,
								"error":                "upgrade_required",
								"message":              "client protocol version is too old; please upgrade",
								"protocol_version":     currentProtocolVersion,
								"min_protocol_version": cfg.MinProtocolVersion,
							})
							return
						}
					}
				}
			}
		}
		next.ServeHTTP(w, r)
	})
}

type loggingResponseWriter struct {
	http.ResponseWriter
	status      int
	wroteHeader bool
}

func (rw *loggingResponseWriter) WriteHeader(code int) {
	if !rw.wroteHeader {
		rw.status = code
		rw.wroteHeader = true
	}
	rw.ResponseWriter.WriteHeader(code)
}

func (rw *loggingResponseWriter) Write(p []byte) (int, error) {
	if !rw.wroteHeader {
		rw.status = http.StatusOK
		rw.wroteHeader = true
	}
	return rw.ResponseWriter.Write(p)
}

func (rw *loggingResponseWriter) Flush() {
	if f, ok := rw.ResponseWriter.(http.Flusher); ok {
		f.Flush()
	}
}

func (rw *loggingResponseWriter) Unwrap() http.ResponseWriter {
	return rw.ResponseWriter
}

func (s *Server) withRequestLogging(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		lw := &loggingResponseWriter{ResponseWriter: w, status: http.StatusOK}
		start := time.Now()
		next.ServeHTTP(lw, r)
		elapsedMs := time.Since(start).Milliseconds()

		p := r.URL.Path
		st := lw.status

		if !strings.HasPrefix(p, "/api/") {
			if st >= http.StatusInternalServerError {
				applog.Errorf("api", "%s %s -> %d (%dms)", r.Method, p, st, elapsedMs)
			}
			return
		}

		target := p
		if r.URL.RawQuery != "" &&
			!strings.HasPrefix(p, "/api/v1/drive/oauth/") &&
			!strings.HasSuffix(p, "/envelope") &&
			!strings.HasSuffix(p, "/envelope/") &&
			p != "/api/v1/crash-symbols/upload" {
			target += "?" + applog.RedactQuery(r.URL.RawQuery)
		}

		if st < http.StatusBadRequest {
			switch {
			case p == "/healthz", p == "/api/v1/health",
				p == "/api/v1/events",
				p == "/api/admin/logs", p == "/api/admin/logs/download",
				strings.HasPrefix(p, "/api/v1/metadata/artwork"),
				strings.HasPrefix(p, "/api/v1/public/metadata/artwork"):
				return
			}
			if r.Method == http.MethodGet {
				switch p {
				case "/api/v1/library/changes", "/api/v1/library/snapshot", "/api/v1/sources":
					applog.Debugf("api", "%s %s -> %d (%dms)", r.Method, target, st, elapsedMs)
				}
				return
			}
			if r.Method != http.MethodPost && r.Method != http.MethodPut && r.Method != http.MethodPatch && r.Method != http.MethodDelete {
				return
			}
		}

		switch {
		case st >= http.StatusInternalServerError:
			applog.Errorf("api", "%s %s -> %d (%dms)", r.Method, target, st, elapsedMs)
		case st >= http.StatusBadRequest:
			applog.Warnf("api", "%s %s -> %d (%dms)", r.Method, target, st, elapsedMs)
		default:
			applog.Infof("api", "%s %s -> %d (%dms)", r.Method, target, st, elapsedMs)
		}
	})
}

func (s *Server) handleHealth(w http.ResponseWriter, r *http.Request) {
	writeJSON(w, r, http.StatusOK, map[string]any{
		"code":    0,
		"status":  "ok",
		"role":    "media_library",
		"version": CurrentServerVersion(),
	})
}

func (s *Server) handleBootstrap(w http.ResponseWriter, r *http.Request) {
	cfg := s.Store.GetServerSettings()
	writeJSON(w, r, http.StatusOK, map[string]any{
		"code":                 0,
		"server_name":          cfg.ServerName,
		"accent_theme":         cfg.AccentTheme,
		"version":              CurrentServerVersion(),
		"protocol_version":     currentProtocolVersion,
		"min_protocol_version": cfg.MinProtocolVersion,
		"registration_mode":    cfg.RegistrationMode,
	})
}

func decodeJSON(w http.ResponseWriter, r *http.Request, dst any) error {
	var body io.Reader = http.MaxBytesReader(w, r.Body, maxJSONBodyBytes)
	if strings.EqualFold(strings.TrimSpace(r.Header.Get("Content-Encoding")), "gzip") {
		gz, err := gzip.NewReader(body)
		if err != nil {
			return err
		}
		defer gz.Close()
		body = io.LimitReader(gz, maxJSONBodyBytes)
	}
	dec := json.NewDecoder(body)
	return dec.Decode(dst)
}

func decodeOptionalJSON(w http.ResponseWriter, r *http.Request, dst any) error {
	err := decodeJSON(w, r, dst)
	if errors.Is(err, io.EOF) {
		return nil
	}
	return err
}

func writeJSON(w http.ResponseWriter, r *http.Request, status int, v any) {
	raw, err := json.Marshal(v)
	if err != nil {
		http.Error(w, `{"code":500,"message":"marshal error"}`, http.StatusInternalServerError)
		return
	}
	writeRawJSON(w, r, status, raw)
}

// writeRawJSON writes pre-serialized JSON, gzip-compressing larger payloads.
func writeRawJSON(w http.ResponseWriter, r *http.Request, status int, raw []byte) {
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	if len(raw) > 512 {
		w.Header().Add("Vary", "Accept-Encoding")
	}
	if strings.Contains(r.Header.Get("Accept-Encoding"), "gzip") && len(raw) > 512 {
		w.Header().Set("Content-Encoding", "gzip")
		w.WriteHeader(status)
		gz := gzip.NewWriter(w)
		_, _ = gz.Write(raw)
		_ = gz.Close()
		return
	}
	w.WriteHeader(status)
	_, _ = w.Write(raw)
}

func writeErr(w http.ResponseWriter, r *http.Request, status int, msg string) {
	writeJSON(w, r, status, map[string]any{
		"code":    status,
		"message": msg,
	})
}

func writeErrCode(w http.ResponseWriter, r *http.Request, status int, errCode, msg string) {
	writeJSON(w, r, status, map[string]any{
		"code":    status,
		"error":   errCode,
		"message": msg,
	})
}

func writeMappedError(w http.ResponseWriter, r *http.Request, err error) {
	var accRL *account.RateLimitError
	if errors.As(err, &accRL) {
		w.Header().Set("Retry-After", strconv.Itoa(accRL.RetryAfterSec))
		writeErrCode(w, r, http.StatusTooManyRequests, "rate_limited", err.Error())
		return
	}
	var platRL *platform.RateLimitError
	if errors.As(err, &platRL) {
		w.Header().Set("Retry-After", strconv.Itoa(platRL.RetryAfterSec))
		writeErrCode(w, r, http.StatusTooManyRequests, "rate_limited", err.Error())
		return
	}
	switch {
	case errors.Is(err, account.ErrRateLimited), errors.Is(err, platform.ErrRateLimited):
		writeErrCode(w, r, http.StatusTooManyRequests, "rate_limited", err.Error())
	case errors.Is(err, account.ErrUnauthorized), errors.Is(err, platform.ErrUnauthorized):
		writeErrCode(w, r, http.StatusUnauthorized, "unauthorized", err.Error())
	case errors.Is(err, account.ErrInvalidCredentials), errors.Is(err, platform.ErrInvalidCredentials):
		writeErrCode(w, r, http.StatusUnauthorized, "invalid_credentials", err.Error())
	case errors.Is(err, platform.ErrPasswordChangeRequired):
		writeErrCode(w, r, http.StatusForbidden, "password_change_required", err.Error())
	case errors.Is(err, platform.ErrForbiddenIP):
		writeErrCode(w, r, http.StatusForbidden, "forbidden_ip", err.Error())
	case errors.Is(err, account.ErrRegistrationClosed):
		writeErrCode(w, r, http.StatusForbidden, "registration_closed", err.Error())
	case errors.Is(err, account.ErrInvalidInvite):
		writeErrCode(w, r, http.StatusForbidden, "invalid_invite", err.Error())
	case errors.Is(err, account.ErrAccountDisabled):
		writeErrCode(w, r, http.StatusForbidden, "account_disabled", err.Error())
	case errors.Is(err, account.ErrAccountPendingDelete):
		writeErrCode(w, r, http.StatusForbidden, "account_pending_delete", err.Error())
	case errors.Is(err, account.ErrForbidden), errors.Is(err, metadata.ErrDisabled), errors.Is(err, musicmeta.ErrDisabled):
		writeErrCode(w, r, http.StatusForbidden, "forbidden", err.Error())
	case errors.Is(err, account.ErrNotFound), errors.Is(err, platform.ErrNotFound), errors.Is(err, db.ErrNotFound), errors.Is(err, metadata.ErrNotFound), errors.Is(err, musicmeta.ErrNotFound):
		writeErrCode(w, r, http.StatusNotFound, "not_found", err.Error())
	case errors.Is(err, account.ErrConflict), errors.Is(err, platform.ErrConflict), errors.Is(err, db.ErrConflict):
		writeErrCode(w, r, http.StatusConflict, "conflict", err.Error())
	case errors.Is(err, account.ErrInvalidInput), errors.Is(err, platform.ErrInvalidInput), errors.Is(err, keyring.ErrInvalidWrap), errors.Is(err, db.ErrInvalidInput), errors.Is(err, metadata.ErrInvalidInput), errors.Is(err, musicmeta.ErrInvalidInput):
		writeErrCode(w, r, http.StatusBadRequest, "invalid_input", err.Error())
	case errors.Is(err, metadata.ErrNotConfigured), errors.Is(err, musicmeta.ErrNotConfigured):
		writeErrCode(w, r, http.StatusPreconditionFailed, "not_configured", err.Error())
	case errors.Is(err, metadata.ErrUpstream), errors.Is(err, musicmeta.ErrUpstream):
		writeErrCode(w, r, http.StatusBadGateway, "upstream_error", err.Error())
	default:
		writeErrCode(w, r, http.StatusInternalServerError, "internal_error", err.Error())
	}
}
