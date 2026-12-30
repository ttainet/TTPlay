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

type deezerArtist struct {
	ID         int64  `json:"id"`
	Name       string `json:"name"`
	PictureXL  string `json:"picture_xl"`
	PictureBig string `json:"picture_big"`
	PictureMed string `json:"picture_medium"`
}

type deezerAlbum struct {
	ID          int64        `json:"id"`
	Title       string       `json:"title"`
	CoverXL     string       `json:"cover_xl"`
	CoverBig    string       `json:"cover_big"`
	CoverMed    string       `json:"cover_medium"`
	ReleaseDate string       `json:"release_date"`
	NbTracks    int          `json:"nb_tracks"`
	RecordType  string       `json:"record_type"`
	Artist      deezerArtist `json:"artist"`
	Genres      struct {
		Data []struct {
			Name string `json:"name"`
		} `json:"data"`
	} `json:"genres"`
	Tracks struct {
		Data []deezerTrack `json:"data"`
	} `json:"tracks"`
}

type deezerTrack struct {
	ID            int64        `json:"id"`
	Title         string       `json:"title"`
	Duration      int64        `json:"duration"`
	TrackPosition int          `json:"track_position"`
	DiskNumber    int          `json:"disk_number"`
	ISRC          string       `json:"isrc"`
	Artist        deezerArtist `json:"artist"`
	Album         deezerAlbum  `json:"album"`
}

func firstNonEmptyStr(vals ...string) string {
	for _, v := range vals {
		if t := strings.TrimSpace(v); t != "" {
			return t
		}
	}
	return ""
}

func mapDeezerRecordType(raw string, trackCount int) string {
	switch strings.ToLower(strings.TrimSpace(raw)) {
	case "single":
		return "single"
	case "ep":
		return "ep"
	case "compile", "compilation":
		return "compilation"
	case "live":
		return "live"
	default:
		return inferItunesAlbumType("", trackCount)
	}
}

func (s *Service) deezerGetJSON(ctx context.Context, cfg db.ServerSettings, path string, query url.Values, target any) error {
	if !cfg.MusicDeezerEnabled {
		return ErrDisabled
	}
	base := strings.TrimRight(cfg.MusicDeezerAPIBase, "/")
	u := base + path
	if len(query) > 0 {
		u += "?" + query.Encode()
	}
	raw, status, err := s.doUpstreamBytes(ctx, "GET", u, cfg.MetadataProxy, map[string]string{
		"User-Agent": "TTPlayMediaServer/1.0",
	}, nil, "Deezer")
	if err != nil {
		return err
	}
	if status == 404 {
		return ErrNotFound
	}
	if err := json.Unmarshal(raw, target); err != nil {
		return fmt.Errorf("%w: invalid Deezer JSON: %v", ErrUpstream, err)
	}
	return nil
}

func (s *Service) searchDeezer(ctx context.Context, cfg db.ServerSettings, kind, query, artist string) ([]MusicCandidate, error) {
	term := strings.TrimSpace(query)
	if strings.TrimSpace(artist) != "" && !strings.Contains(strings.ToLower(term), strings.ToLower(strings.TrimSpace(artist))) {
		term = strings.TrimSpace(artist) + " " + term
	}
	q := url.Values{}
	q.Set("q", term)
	q.Set("limit", "15")

	switch strings.ToLower(strings.TrimSpace(kind)) {
	case "artist":
		var resp struct {
			Data []deezerArtist `json:"data"`
		}
		if err := s.deezerGetJSON(ctx, cfg, "/search/artist", q, &resp); err != nil {
			return nil, err
		}
		out := make([]MusicCandidate, 0, len(resp.Data))
		for _, a := range resp.Data {
			if a.ID <= 0 || strings.TrimSpace(a.Name) == "" {
				continue
			}
			out = append(out, MusicCandidate{
				Source:   "deezer",
				Kind:     "artist",
				ID:       strconv.FormatInt(a.ID, 10),
				Title:    strings.TrimSpace(a.Name),
				Artist:   strings.TrimSpace(a.Name),
				CoverURL: strPtr(firstNonEmptyStr(a.PictureXL, a.PictureBig, a.PictureMed)),
			})
		}
		return out, nil
	case "track", "song":
		var resp struct {
			Data []deezerTrack `json:"data"`
		}
		if err := s.deezerGetJSON(ctx, cfg, "/search/track", q, &resp); err != nil {
			return nil, err
		}
		out := make([]MusicCandidate, 0, len(resp.Data))
		for _, t := range resp.Data {
			if t.ID <= 0 || strings.TrimSpace(t.Title) == "" {
				continue
			}
			var dur *int64
			if t.Duration > 0 {
				d := t.Duration * 1000
				dur = &d
			}
			out = append(out, MusicCandidate{
				Source:     "deezer",
				Kind:       "track",
				ID:         strconv.FormatInt(t.ID, 10),
				Title:      strings.TrimSpace(t.Title),
				Artist:     strings.TrimSpace(t.Artist.Name),
				Album:      strings.TrimSpace(t.Album.Title),
				AlbumID:    nonZeroID(t.Album.ID),
				ArtistID:   nonZeroID(t.Artist.ID),
				DurationMs: dur,
				CoverURL:   strPtr(firstNonEmptyStr(t.Album.CoverXL, t.Album.CoverBig, t.Album.CoverMed)),
			})
		}
		return out, nil
	default:
		var resp struct {
			Data []deezerAlbum `json:"data"`
		}
		if err := s.deezerGetJSON(ctx, cfg, "/search/album", q, &resp); err != nil {
			return nil, err
		}
		out := make([]MusicCandidate, 0, len(resp.Data))
		for _, a := range resp.Data {
			if a.ID <= 0 || strings.TrimSpace(a.Title) == "" {
				continue
			}
			_, yr := parseItunesReleaseYear(a.ReleaseDate)
			out = append(out, MusicCandidate{
				Source:     "deezer",
				Kind:       "album",
				ID:         strconv.FormatInt(a.ID, 10),
				Title:      strings.TrimSpace(a.Title),
				Artist:     strings.TrimSpace(a.Artist.Name),
				ArtistID:   nonZeroID(a.Artist.ID),
				Year:       yr,
				TrackCount: a.NbTracks,
				CoverURL:   strPtr(firstNonEmptyStr(a.CoverXL, a.CoverBig, a.CoverMed)),
				AlbumType:  mapDeezerRecordType(a.RecordType, a.NbTracks),
			})
		}
		return out, nil
	}
}

func (s *Service) fetchDeezerArtist(ctx context.Context, cfg db.ServerSettings, id string) (MusicArtist, error) {
	var raw deezerArtist
	if err := s.deezerGetJSON(ctx, cfg, "/artist/"+url.PathEscape(id), nil, &raw); err != nil {
		return MusicArtist{}, err
	}
	if raw.ID <= 0 || strings.TrimSpace(raw.Name) == "" {
		return MusicArtist{}, ErrNotFound
	}
	extID := strconv.FormatInt(raw.ID, 10)
	return MusicArtist{
		Provider:   "deezer",
		ExternalID: extID,
		ArtistKey:  BuildCanonicalKey("deezer", "artist", extID),
		Name:       strings.TrimSpace(raw.Name),
		ImageURL:   strPtr(firstNonEmptyStr(raw.PictureXL, raw.PictureBig, raw.PictureMed)),
		DeezerID:   strPtr(extID),
	}, nil
}

func (s *Service) fetchDeezerAlbum(ctx context.Context, cfg db.ServerSettings, id string) (MusicAlbum, error) {
	var raw deezerAlbum
	if err := s.deezerGetJSON(ctx, cfg, "/album/"+url.PathEscape(id), nil, &raw); err != nil {
		return MusicAlbum{}, err
	}
	if raw.ID <= 0 || strings.TrimSpace(raw.Title) == "" {
		return MusicAlbum{}, ErrNotFound
	}
	extID := strconv.FormatInt(raw.ID, 10)
	relDate, yr := parseItunesReleaseYear(raw.ReleaseDate)
	genres := make([]string, 0, len(raw.Genres.Data))
	for _, g := range raw.Genres.Data {
		if name := strings.TrimSpace(g.Name); name != "" {
			genres = append(genres, name)
		}
	}
	tracks := make([]MusicTrack, 0, len(raw.Tracks.Data))
	discSet := map[int]bool{}
	for idx, tr := range raw.Tracks.Data {
		dn := tr.DiskNumber
		if dn <= 0 {
			dn = 1
		}
		tn := tr.TrackPosition
		if tn <= 0 {
			tn = idx + 1
		}
		discSet[dn] = true
		var dur *int64
		if tr.Duration > 0 {
			d := tr.Duration * 1000
			dur = &d
		}
		tracks = append(tracks, MusicTrack{
			Number:     tn,
			DiscNumber: dn,
			Title:      strings.TrimSpace(tr.Title),
			Artist:     strings.TrimSpace(tr.Artist.Name),
			DurationMs: dur,
			ISRC:       strPtr(tr.ISRC),
			ExternalID: nonZeroID(tr.ID),
		})
	}
	trackCount := raw.NbTracks
	if trackCount <= 0 {
		trackCount = len(tracks)
	}
	artID := nonZeroID(raw.Artist.ID)
	var artKey string
	if artID != "" {
		artKey = BuildCanonicalKey("deezer", "artist", artID)
	}
	return MusicAlbum{
		Provider:    "deezer",
		ExternalID:  extID,
		AlbumKey:    BuildCanonicalKey("deezer", "album", extID),
		Title:       strings.TrimSpace(raw.Title),
		ArtistName:  strings.TrimSpace(raw.Artist.Name),
		ArtistID:    artID,
		ArtistKey:   artKey,
		AlbumType:   mapDeezerRecordType(raw.RecordType, trackCount),
		Year:        yr,
		ReleaseDate: relDate,
		Genres:      genres,
		CoverURL:    strPtr(firstNonEmptyStr(raw.CoverXL, raw.CoverBig, raw.CoverMed)),
		TrackCount:  trackCount,
		DiscCount:   max(1, len(discSet)),
		DeezerID:    strPtr(extID),
		Tracks:      tracks,
	}, nil
}

// lookupDeezerArtistByName finds the best matching Deezer artist image for an artist name.
func (s *Service) lookupDeezerArtistByName(ctx context.Context, cfg db.ServerSettings, artistName string) (*MusicArtist, error) {
	if !cfg.MusicDeezerEnabled || strings.TrimSpace(artistName) == "" || IsVariousArtists(artistName) {
		return nil, nil
	}
	cands, err := s.searchDeezer(ctx, cfg, "artist", artistName, "")
	if err != nil || len(cands) == 0 {
		return nil, err
	}
	bestIdx := -1
	bestScore := 0.0
	for i, c := range cands {
		sim := TextSimilarity(artistName, c.Title)
		if sim > bestScore {
			bestScore = sim
			bestIdx = i
		}
	}
	if bestIdx < 0 || bestScore < 0.80 {
		return nil, nil
	}
	art, err := s.fetchDeezerArtist(ctx, cfg, cands[bestIdx].ID)
	if err != nil {
		return nil, err
	}
	return &art, nil
}
