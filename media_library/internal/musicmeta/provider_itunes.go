package musicmeta

import (
	"context"
	"encoding/json"
	"fmt"
	"net/url"
	"strconv"
	"strings"

	"ttplay/media_library/internal/db"
)

type itunesSearchResp struct {
	ResultCount int               `json:"resultCount"`
	Results     []itunesRawRecord `json:"results"`
}

type itunesRawRecord struct {
	WrapperType            string `json:"wrapperType"`
	Kind                   string `json:"kind"`
	ArtistID               int64  `json:"artistId"`
	CollectionID           int64  `json:"collectionId"`
	TrackID                int64  `json:"trackId"`
	ArtistName             string `json:"artistName"`
	CollectionName         string `json:"collectionName"`
	CollectionCensoredName string `json:"collectionCensoredName"`
	TrackName              string `json:"trackName"`
	TrackCensoredName      string `json:"trackCensoredName"`
	ArtworkUrl100          string `json:"artworkUrl100"`
	ArtworkUrl60           string `json:"artworkUrl60"`
	PrimaryGenreName       string `json:"primaryGenreName"`
	ReleaseDate            string `json:"releaseDate"`
	TrackCount             int    `json:"trackCount"`
	DiscCount              int    `json:"discCount"`
	DiscNumber             int    `json:"discNumber"`
	TrackNumber            int    `json:"trackNumber"`
	TrackTimeMillis        int64  `json:"trackTimeMillis"`
	Country                string `json:"country"`
}

func upgradeItunesArtwork(raw string) *string {
	u := strings.TrimSpace(raw)
	if u == "" {
		return nil
	}
	for _, old := range []string{"100x100bb", "60x60bb", "30x30bb"} {
		if strings.Contains(u, old) {
			u = strings.ReplaceAll(u, old, "600x600bb")
			break
		}
	}
	return strPtr(u)
}

func parseItunesReleaseYear(raw string) (*string, *int) {
	trimmed := strings.TrimSpace(raw)
	if len(trimmed) < 4 {
		return nil, nil
	}
	dateStr := trimmed
	if len(dateStr) >= 10 {
		dateStr = dateStr[:10]
	}
	var yrPtr *int
	if y, err := strconv.Atoi(trimmed[:4]); err == nil && y > 1900 && y < 2100 {
		yrPtr = &y
	}
	return strPtr(dateStr), yrPtr
}

func itunesCountriesForQuery(query, lang string) []string {
	if ContainsCJK(query) {
		if strings.HasPrefix(strings.ToLower(lang), "ja") {
			return []string{"jp", "cn", "us"}
		}
		if strings.Contains(strings.ToLower(lang), "tw") || strings.Contains(strings.ToLower(lang), "hk") {
			return []string{"tw", "cn", "us"}
		}
		return []string{"cn", "tw", "us"}
	}
	return []string{"us"}
}

func inferItunesAlbumType(title string, trackCount int) string {
	low := strings.ToLower(title)
	switch {
	case strings.Contains(low, " - single") || strings.HasSuffix(low, "(single)"):
		return "single"
	case strings.Contains(low, " - ep") || strings.HasSuffix(low, "(ep)"):
		return "ep"
	case strings.Contains(low, "(live") || strings.Contains(low, "live at ") || strings.Contains(low, "演唱会"):
		return "live"
	case trackCount > 0 && trackCount <= 3:
		return "single"
	case trackCount >= 4 && trackCount <= 6:
		return "ep"
	default:
		return "album"
	}
}

func cleanItunesCollectionTitle(raw string) string {
	s := strings.TrimSpace(raw)
	for _, suf := range []string{" - Single", " - EP"} {
		if strings.HasSuffix(s, suf) {
			return strings.TrimSpace(strings.TrimSuffix(s, suf))
		}
	}
	return s
}

func (s *Service) itunesGetJSON(ctx context.Context, cfg db.ServerSettings, path string, query url.Values) (itunesSearchResp, error) {
	if !cfg.MusicItunesEnabled {
		return itunesSearchResp{}, ErrDisabled
	}
	if err := s.itunesLimiter.wait(ctx); err != nil {
		return itunesSearchResp{}, fmt.Errorf("%w: %v", ErrUpstream, err)
	}
	base := strings.TrimRight(cfg.MusicItunesAPIBase, "/")
	u := base + path
	if len(query) > 0 {
		u += "?" + query.Encode()
	}
	raw, status, err := s.doUpstreamBytes(ctx, "GET", u, cfg.MetadataProxy, map[string]string{
		"User-Agent": "TTPlayMediaServer/1.0",
	}, nil, "iTunes")
	if err != nil {
		return itunesSearchResp{}, err
	}
	if status == 404 {
		return itunesSearchResp{}, ErrNotFound
	}
	var out itunesSearchResp
	if err := json.Unmarshal(raw, &out); err != nil {
		return itunesSearchResp{}, fmt.Errorf("%w: invalid iTunes JSON: %v", ErrUpstream, err)
	}
	return out, nil
}

func (s *Service) searchItunes(ctx context.Context, cfg db.ServerSettings, kind, query, artist, lang string) ([]MusicCandidate, error) {
	entity := "album"
	switch strings.ToLower(strings.TrimSpace(kind)) {
	case "artist":
		entity = "musicArtist"
	case "track", "song":
		entity = "musicTrack"
	}
	term := strings.TrimSpace(query)
	if strings.TrimSpace(artist) != "" && !strings.Contains(strings.ToLower(term), strings.ToLower(strings.TrimSpace(artist))) {
		term = strings.TrimSpace(artist) + " " + term
	}
	countries := itunesCountriesForQuery(term, lang)
	var lastErr error
	for _, country := range countries {
		q := url.Values{}
		q.Set("media", "music")
		q.Set("entity", entity)
		q.Set("country", country)
		q.Set("limit", "15")
		q.Set("term", term)
		resp, err := s.itunesGetJSON(ctx, cfg, "/search", q)
		if err != nil {
			lastErr = err
			continue
		}
		if len(resp.Results) == 0 {
			continue
		}
		var out []MusicCandidate
		for _, r := range resp.Results {
			switch entity {
			case "musicArtist":
				if r.ArtistID <= 0 || strings.TrimSpace(r.ArtistName) == "" {
					continue
				}
				out = append(out, MusicCandidate{
					Source: "itunes",
					Kind:   "artist",
					ID:     strconv.FormatInt(r.ArtistID, 10),
					Title:  strings.TrimSpace(r.ArtistName),
					Artist: strings.TrimSpace(r.ArtistName),
				})
			case "musicTrack":
				if r.TrackID <= 0 || strings.TrimSpace(r.TrackName) == "" {
					continue
				}
				_, year := parseItunesReleaseYear(r.ReleaseDate)
				var dur *int64
				if r.TrackTimeMillis > 0 {
					d := r.TrackTimeMillis
					dur = &d
				}
				out = append(out, MusicCandidate{
					Source:     "itunes",
					Kind:       "track",
					ID:         strconv.FormatInt(r.TrackID, 10),
					Title:      strings.TrimSpace(r.TrackName),
					Artist:     strings.TrimSpace(r.ArtistName),
					Album:      cleanItunesCollectionTitle(r.CollectionName),
					AlbumID:    nonZeroID(r.CollectionID),
					ArtistID:   nonZeroID(r.ArtistID),
					Year:       year,
					DurationMs: dur,
					CoverURL:   upgradeItunesArtwork(r.ArtworkUrl100),
				})
			default:
				if r.CollectionID <= 0 || strings.TrimSpace(r.CollectionName) == "" {
					continue
				}
				_, year := parseItunesReleaseYear(r.ReleaseDate)
				out = append(out, MusicCandidate{
					Source:     "itunes",
					Kind:       "album",
					ID:         strconv.FormatInt(r.CollectionID, 10),
					Title:      cleanItunesCollectionTitle(r.CollectionName),
					Artist:     strings.TrimSpace(r.ArtistName),
					ArtistID:   nonZeroID(r.ArtistID),
					Year:       year,
					TrackCount: r.TrackCount,
					CoverURL:   upgradeItunesArtwork(r.ArtworkUrl100),
					AlbumType:  inferItunesAlbumType(r.CollectionName, r.TrackCount),
				})
			}
		}
		if len(out) > 0 {
			return out, nil
		}
	}
	if lastErr != nil {
		return nil, lastErr
	}
	return nil, nil
}

func (s *Service) fetchItunesAlbum(ctx context.Context, cfg db.ServerSettings, id, lang string) (MusicAlbum, error) {
	countries := []string{"cn", "tw", "us", "jp"}
	if !strings.HasPrefix(strings.ToLower(lang), "zh") {
		countries = []string{"us", "cn", "jp"}
	}
	var lastErr error
	for _, country := range countries {
		q := url.Values{}
		q.Set("id", id)
		q.Set("entity", "song")
		q.Set("country", country)
		resp, err := s.itunesGetJSON(ctx, cfg, "/lookup", q)
		if err != nil {
			lastErr = err
			continue
		}
		if len(resp.Results) == 0 {
			continue
		}
		var col *itunesRawRecord
		var tracks []MusicTrack
		discSet := map[int]bool{}
		for i := range resp.Results {
			rec := &resp.Results[i]
			if rec.WrapperType == "collection" || (col == nil && rec.CollectionName != "") {
				col = rec
			}
			if rec.WrapperType == "track" || rec.Kind == "song" {
				dn := rec.DiscNumber
				if dn <= 0 {
					dn = 1
				}
				tn := rec.TrackNumber
				if tn <= 0 {
					tn = len(tracks) + 1
				}
				discSet[dn] = true
				var dur *int64
				if rec.TrackTimeMillis > 0 {
					d := rec.TrackTimeMillis
					dur = &d
				}
				tracks = append(tracks, MusicTrack{
					Number:     tn,
					DiscNumber: dn,
					Title:      strings.TrimSpace(rec.TrackName),
					Artist:     strings.TrimSpace(rec.ArtistName),
					DurationMs: dur,
					ExternalID: nonZeroID(rec.TrackID),
				})
			}
		}
		if col == nil {
			continue
		}
		relDate, year := parseItunesReleaseYear(col.ReleaseDate)
		var genres []string
		if g := strings.TrimSpace(col.PrimaryGenreName); g != "" {
			genres = []string{g}
		}
		discCount := col.DiscCount
		if discCount <= 0 {
			discCount = max(1, len(discSet))
		}
		trackCount := col.TrackCount
		if trackCount <= 0 {
			trackCount = len(tracks)
		}
		extID := nonZeroID(col.CollectionID)
		if extID == "" {
			extID = id
		}
		artID := nonZeroID(col.ArtistID)
		var artKey string
		if artID != "" {
			artKey = BuildCanonicalKey("itunes", "artist", artID)
		}
		return MusicAlbum{
			Provider:    "itunes",
			ExternalID:  extID,
			AlbumKey:    BuildCanonicalKey("itunes", "album", extID),
			Title:       cleanItunesCollectionTitle(col.CollectionName),
			ArtistName:  strings.TrimSpace(col.ArtistName),
			ArtistID:    artID,
			ArtistKey:   artKey,
			AlbumType:   inferItunesAlbumType(col.CollectionName, trackCount),
			Year:        year,
			ReleaseDate: relDate,
			Genres:      genres,
			CoverURL:    upgradeItunesArtwork(col.ArtworkUrl100),
			TrackCount:  trackCount,
			DiscCount:   discCount,
			ItunesID:    strPtr(extID),
			Tracks:      tracks,
		}, nil
	}
	if lastErr != nil {
		return MusicAlbum{}, lastErr
	}
	return MusicAlbum{}, ErrNotFound
}

func (s *Service) fetchItunesArtist(ctx context.Context, cfg db.ServerSettings, id, lang string) (MusicArtist, error) {
	q := url.Values{}
	q.Set("id", id)
	if strings.HasPrefix(strings.ToLower(lang), "zh") {
		q.Set("country", "cn")
	} else {
		q.Set("country", "us")
	}
	resp, err := s.itunesGetJSON(ctx, cfg, "/lookup", q)
	if err != nil {
		return MusicArtist{}, err
	}
	if len(resp.Results) == 0 {
		return MusicArtist{}, ErrNotFound
	}
	rec := resp.Results[0]
	if strings.TrimSpace(rec.ArtistName) == "" {
		return MusicArtist{}, ErrNotFound
	}
	var genres []string
	if g := strings.TrimSpace(rec.PrimaryGenreName); g != "" {
		genres = []string{g}
	}
	extID := nonZeroID(rec.ArtistID)
	if extID == "" {
		extID = id
	}
	return MusicArtist{
		Provider:   "itunes",
		ExternalID: extID,
		ArtistKey:  BuildCanonicalKey("itunes", "artist", extID),
		Name:       strings.TrimSpace(rec.ArtistName),
		Genres:     genres,
		ItunesID:   strPtr(extID),
	}, nil
}

func nonZeroID(v int64) string {
	if v <= 0 {
		return ""
	}
	return strconv.FormatInt(v, 10)
}

func strPtr(s string) *string {
	t := strings.TrimSpace(s)
	if t == "" {
		return nil
	}
	return &t
}
