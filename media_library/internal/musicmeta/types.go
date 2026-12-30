package musicmeta

import (
	"errors"
	"time"
)

var (
	ErrNotConfigured = errors.New("music metadata provider is not configured")
	ErrDisabled      = errors.New("music metadata provider is disabled")
	ErrNotFound      = errors.New("music metadata not found")
	ErrUpstream      = errors.New("music metadata upstream request failed")
	ErrInvalidInput  = errors.New("invalid music metadata query parameters")
)

const (
	upstreamRequestTimeout = 8 * time.Second
	metaUpstreamBodyLimit  = 8 * 1024 * 1024

	artistFullTTLMs      int64 = 30 * 24 * 60 * 60 * 1000
	artistPartialTTLMs   int64 = 7 * 24 * 60 * 60 * 1000
	albumRecentTTLMs     int64 = 7 * 24 * 60 * 60 * 1000
	albumPartialTTLMs    int64 = 24 * 60 * 60 * 1000
	albumPermanentTTLMs  int64 = 0
	identifyHitTTLMs     int64 = 30 * 24 * 60 * 60 * 1000
	identifyMissTTLMs    int64 = 24 * 60 * 60 * 1000
	searchHitTTLMs       int64 = 7 * 24 * 60 * 60 * 1000
	searchEmptyTTLMs     int64 = 60 * 60 * 1000
	lyricsSyncedTTLMs    int64 = 0
	lyricsPlainTTLMs     int64 = 30 * 24 * 60 * 60 * 1000
	lyricsMissTTLMs      int64 = 7 * 24 * 60 * 60 * 1000
	searchPruneAgeMs     int64 = 30 * 24 * 60 * 60 * 1000
)

type CacheStats struct {
	Artists  int64 `json:"artists"`
	Albums   int64 `json:"albums"`
	Identify int64 `json:"identify"`
	Searches int64 `json:"searches"`
	Lyrics   int64 `json:"lyrics"`
}

type MusicArtist struct {
	Provider    string   `json:"provider"`
	ExternalID  string   `json:"external_id"`
	ArtistKey   string   `json:"artist_key"`
	Name        string   `json:"name"`
	SortName    string   `json:"sort_name,omitempty"`
	ImageURL    *string  `json:"image_url,omitempty"`
	BackdropURL *string  `json:"backdrop_url,omitempty"`
	LogoURL     *string  `json:"logo_url,omitempty"`
	Bio         *string  `json:"bio,omitempty"`
	Genres      []string `json:"genres,omitempty"`
	Country     *string  `json:"country,omitempty"`
	Mbid        *string  `json:"mbid,omitempty"`
	ItunesID    *string  `json:"itunes_id,omitempty"`
	DeezerID    *string  `json:"deezer_id,omitempty"`
}

type MusicTrack struct {
	Number      int     `json:"number"`
	DiscNumber  int     `json:"disc_number"`
	Title       string  `json:"title"`
	Artist      string  `json:"artist,omitempty"`
	DurationMs  *int64  `json:"duration_ms,omitempty"`
	ISRC        *string `json:"isrc,omitempty"`
	Mbid        *string `json:"mbid,omitempty"`
	ExternalID  string  `json:"external_id,omitempty"`
}

type MusicAlbum struct {
	Provider    string       `json:"provider"`
	ExternalID  string       `json:"external_id"`
	AlbumKey    string       `json:"album_key"`
	Title       string       `json:"title"`
	ArtistName  string       `json:"artist_name"`
	ArtistID    string       `json:"artist_id,omitempty"`
	ArtistKey   string       `json:"artist_key,omitempty"`
	AlbumType   string       `json:"album_type"` // album | single | ep | live | compilation
	Year        *int         `json:"year,omitempty"`
	ReleaseDate *string      `json:"release_date,omitempty"`
	Genres      []string     `json:"genres,omitempty"`
	CoverURL    *string      `json:"cover_url,omitempty"`
	Summary     *string      `json:"summary,omitempty"`
	TrackCount  int          `json:"track_count,omitempty"`
	DiscCount   int          `json:"disc_count,omitempty"`
	Mbid        *string      `json:"mbid,omitempty"`
	ItunesID    *string      `json:"itunes_id,omitempty"`
	DeezerID    *string      `json:"deezer_id,omitempty"`
	Tracks      []MusicTrack `json:"tracks,omitempty"`
}

type MusicCandidate struct {
	Source      string  `json:"source"`
	Kind        string  `json:"kind"` // artist | album | track
	ID          string  `json:"id"`
	Title       string  `json:"title"`
	Artist      string  `json:"artist,omitempty"`
	Album       string  `json:"album,omitempty"`
	AlbumID     string  `json:"album_id,omitempty"`
	ArtistID    string  `json:"artist_id,omitempty"`
	Year        *int    `json:"year,omitempty"`
	TrackCount  int     `json:"track_count,omitempty"`
	DurationMs  *int64  `json:"duration_ms,omitempty"`
	CoverURL    *string `json:"cover_url,omitempty"`
	AlbumType   string  `json:"album_type,omitempty"`
}

type MusicLyrics struct {
	Found     bool   `json:"found"`
	Provider  string `json:"provider,omitempty"`
	Synced    bool   `json:"synced"`
	LrcText   string `json:"lrc_text,omitempty"`
	PlainText string `json:"plain_text,omitempty"`
}

type IdentifyTrackHint struct {
	Title      string `json:"title"`
	DiscNumber int    `json:"disc_number,omitempty"`
	TrackNo    int    `json:"track_number,omitempty"`
	DurationMs int64  `json:"duration_ms,omitempty"`
	ISRC       string `json:"isrc,omitempty"`
	Mbid       string `json:"mbid,omitempty"`
}

type IdentifyAlbumRequest struct {
	Album      string              `json:"album"`
	Artist     string              `json:"artist"`
	Year       *int                `json:"year,omitempty"`
	TrackCount int                 `json:"track_count,omitempty"`
	Mbid       string              `json:"mbid,omitempty"`
	Tracks     []IdentifyTrackHint `json:"tracks,omitempty"`
	Lang       string              `json:"lang,omitempty"`
	Refresh    bool                `json:"refresh,omitempty"`
}

type IdentifyAlbumResult struct {
	Matched    bool         `json:"matched"`
	Confidence float64      `json:"confidence,omitempty"`
	Source     string       `json:"source,omitempty"`
	AlbumKey   string       `json:"album_key,omitempty"`
	ArtistKey  string       `json:"artist_key,omitempty"`
	Album      *MusicAlbum  `json:"album,omitempty"`
	Artist     *MusicArtist `json:"artist,omitempty"`
}

type IdentifyTrackRequest struct {
	Title      string `json:"title"`
	Artist     string `json:"artist"`
	Album      string `json:"album,omitempty"`
	DurationMs int64  `json:"duration_ms,omitempty"`
	ISRC       string `json:"isrc,omitempty"`
	Mbid       string `json:"mbid,omitempty"`
	Lang       string `json:"lang,omitempty"`
	Refresh    bool   `json:"refresh,omitempty"`
}

type IdentifyTrackResult struct {
	Matched   bool         `json:"matched"`
	Source    string       `json:"source,omitempty"`
	AlbumKey  string       `json:"album_key,omitempty"`
	ArtistKey string       `json:"artist_key,omitempty"`
	Album     *MusicAlbum  `json:"album,omitempty"`
	Artist    *MusicArtist `json:"artist,omitempty"`
	Track     *MusicTrack  `json:"track,omitempty"`
}

type BatchLookupRef struct {
	Provider string `json:"provider"`
	ID       string `json:"id"`
	Lang     string `json:"lang,omitempty"`
}

type BatchRequest struct {
	Lang    string           `json:"lang,omitempty"`
	Refresh bool             `json:"refresh,omitempty"`
	Artists []BatchLookupRef `json:"artists,omitempty"`
	Albums  []BatchLookupRef `json:"albums,omitempty"`
}

type BatchResult struct {
	Artists map[string]MusicArtist `json:"artists"`
	Albums  map[string]MusicAlbum  `json:"albums"`
	Errors  map[string]string      `json:"errors,omitempty"`
}

type ProviderTestOverrides struct {
	APIKey        *string `json:"api_key,omitempty"`
	APIBase       *string `json:"api_base,omitempty"`
	MetadataProxy *string `json:"metadata_proxy,omitempty"`
}
