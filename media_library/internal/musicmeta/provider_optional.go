package musicmeta

import (
	"context"
	"encoding/json"
	"fmt"
	"net/url"
	"strings"

	"ttplay/media_library/internal/db"
)

func (s *Service) enrichArtistOptional(ctx context.Context, cfg db.ServerSettings, artist *MusicArtist) {
	if artist == nil || strings.TrimSpace(artist.Name) == "" {
		return
	}
	if cfg.MusicAudioDBEnabled && cfg.MusicAudioDBAPIKey != "" {
		s.enrichFromAudioDB(ctx, cfg, artist)
	}
	if cfg.MusicLastfmEnabled && cfg.MusicLastfmAPIKey != "" && (artist.Bio == nil || len(artist.Genres) == 0) {
		s.enrichFromLastfm(ctx, cfg, artist)
	}
}

func (s *Service) enrichFromAudioDB(ctx context.Context, cfg db.ServerSettings, artist *MusicArtist) {
	base := strings.TrimRight(cfg.MusicAudioDBAPIBase, "/")
	u := fmt.Sprintf("%s/%s/search.php?s=%s", base, url.PathEscape(cfg.MusicAudioDBAPIKey), url.QueryEscape(artist.Name))
	raw, status, err := s.doUpstreamBytes(ctx, "GET", u, cfg.MetadataProxy, nil, nil, "TheAudioDB")
	if err != nil || status != 200 {
		return
	}
	var resp struct {
		Artists []struct {
			StrArtist       string `json:"strArtist"`
			StrBiographyCN  string `json:"strBiographyCN"`
			StrBiographyEN  string `json:"strBiographyEN"`
			StrGenre        string `json:"strGenre"`
			StrCountry      string `json:"strCountryCode"`
			StrArtistThumb  string `json:"strArtistThumb"`
			StrArtistLogo   string `json:"strArtistLogo"`
			StrArtistFanart string `json:"strArtistFanart"`
		} `json:"artists"`
	}
	if json.Unmarshal(raw, &resp) != nil || len(resp.Artists) == 0 {
		return
	}
	a := resp.Artists[0]
	if TextSimilarity(artist.Name, a.StrArtist) < 0.78 {
		return
	}
	if artist.ImageURL == nil {
		artist.ImageURL = strPtr(a.StrArtistThumb)
	}
	if artist.BackdropURL == nil {
		artist.BackdropURL = strPtr(a.StrArtistFanart)
	}
	if artist.LogoURL == nil {
		artist.LogoURL = strPtr(a.StrArtistLogo)
	}
	if artist.Bio == nil {
		artist.Bio = strPtr(firstNonEmptyStr(a.StrBiographyCN, a.StrBiographyEN))
	}
	if len(artist.Genres) == 0 && strings.TrimSpace(a.StrGenre) != "" {
		artist.Genres = []string{strings.TrimSpace(a.StrGenre)}
	}
	if artist.Country == nil {
		artist.Country = strPtr(a.StrCountry)
	}
}

func (s *Service) enrichFromLastfm(ctx context.Context, cfg db.ServerSettings, artist *MusicArtist) {
	base := strings.TrimRight(cfg.MusicLastfmAPIBase, "/")
	q := url.Values{}
	q.Set("method", "artist.getinfo")
	q.Set("artist", artist.Name)
	q.Set("api_key", cfg.MusicLastfmAPIKey)
	q.Set("format", "json")
	if strings.HasPrefix(strings.ToLower(cfg.ScraperLang), "zh") {
		q.Set("lang", "zh")
	}
	raw, status, err := s.doUpstreamBytes(ctx, "GET", base+"/?"+q.Encode(), cfg.MetadataProxy, nil, nil, "LastFM")
	if err != nil || status != 200 {
		return
	}
	var resp struct {
		Artist struct {
			Name string `json:"name"`
			Bio  struct {
				Summary string `json:"summary"`
			} `json:"bio"`
			Tags struct {
				Tag []struct {
					Name string `json:"name"`
				} `json:"tag"`
			} `json:"tags"`
		} `json:"artist"`
	}
	if json.Unmarshal(raw, &resp) != nil || strings.TrimSpace(resp.Artist.Name) == "" {
		return
	}
	if artist.Bio == nil {
		bio := strings.TrimSpace(resp.Artist.Bio.Summary)
		if idx := strings.Index(bio, "<a href="); idx > 0 {
			bio = strings.TrimSpace(bio[:idx])
		}
		artist.Bio = strPtr(bio)
	}
	if len(artist.Genres) == 0 {
		for _, t := range resp.Artist.Tags.Tag {
			if n := strings.TrimSpace(t.Name); n != "" {
				artist.Genres = append(artist.Genres, n)
			}
			if len(artist.Genres) >= 4 {
				break
			}
		}
	}
}
