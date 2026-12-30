package musicmeta

import (
	"context"
	"encoding/json"
	"fmt"
	"net/url"
	"strings"

	"ttplay/media_library/internal/db"
)

const mbUserAgent = "TTPlayMediaServer/1.0 (https://github.com/ttplay)"

type mbArtistCredit struct {
	Name   string `json:"name"`
	Artist struct {
		ID       string `json:"id"`
		Name     string `json:"name"`
		SortName string `json:"sort-name"`
		Country  string `json:"country"`
	} `json:"artist"`
}

type mbReleaseGroup struct {
	ID               string           `json:"id"`
	Title            string           `json:"title"`
	PrimaryType      string           `json:"primary-type"`
	SecondaryTypes   []string         `json:"secondary-types"`
	FirstReleaseDate string           `json:"first-release-date"`
	ArtistCredit     []mbArtistCredit `json:"artist-credit"`
	Releases         []struct {
		ID         string `json:"id"`
		Status     string `json:"status"`
		Date       string `json:"date"`
		TrackCount int    `json:"track-count"`
	} `json:"releases"`
	Genres []struct {
		Name string `json:"name"`
	} `json:"genres"`
}

type mbRelease struct {
	ID           string           `json:"id"`
	Title        string           `json:"title"`
	Date         string           `json:"date"`
	ArtistCredit []mbArtistCredit `json:"artist-credit"`
	ReleaseGroup *mbReleaseGroup  `json:"release-group"`
	Media        []struct {
		Position int `json:"position"`
		Tracks   []struct {
			Number    string `json:"number"`
			Position  int    `json:"position"`
			Title     string `json:"title"`
			Length    int64  `json:"length"`
			Recording struct {
				ID           string           `json:"id"`
				Title        string           `json:"title"`
				Length       int64            `json:"length"`
				ISRCs        []string         `json:"isrcs"`
				ArtistCredit []mbArtistCredit `json:"artist-credit"`
			} `json:"recording"`
		} `json:"tracks"`
	} `json:"media"`
}

type mbArtist struct {
	ID       string `json:"id"`
	Name     string `json:"name"`
	SortName string `json:"sort-name"`
	Country  string `json:"country"`
	Genres   []struct {
		Name string `json:"name"`
	} `json:"genres"`
}

func joinMBArtistCredit(credits []mbArtistCredit) (name string, primaryID string) {
	if len(credits) == 0 {
		return "", ""
	}
	var names []string
	for _, c := range credits {
		if primaryID == "" && strings.TrimSpace(c.Artist.ID) != "" {
			primaryID = strings.TrimSpace(c.Artist.ID)
		}
		n := strings.TrimSpace(c.Name)
		if n == "" {
			n = strings.TrimSpace(c.Artist.Name)
		}
		if n != "" {
			names = append(names, n)
		}
	}
	return strings.Join(names, ", "), primaryID
}

func mapMBAlbumType(primary string, secondary []string) string {
	for _, sec := range secondary {
		switch strings.ToLower(strings.TrimSpace(sec)) {
		case "live":
			return "live"
		case "compilation", "soundtrack":
			return "compilation"
		}
	}
	switch strings.ToLower(strings.TrimSpace(primary)) {
	case "single":
		return "single"
	case "ep":
		return "ep"
	default:
		return "album"
	}
}

func coverArtArchiveFrontURL(releaseGroupID string) *string {
	id := strings.TrimSpace(releaseGroupID)
	if id == "" {
		return nil
	}
	u := "https://coverartarchive.org/release-group/" + id + "/front-500"
	return &u
}

func (s *Service) mbGetJSON(ctx context.Context, cfg db.ServerSettings, path string, query url.Values, target any) error {
	if !cfg.MusicBrainzEnabled {
		return ErrDisabled
	}
	if err := s.mbLimiter.wait(ctx); err != nil {
		return fmt.Errorf("%w: %v", ErrUpstream, err)
	}
	base := strings.TrimRight(cfg.MusicBrainzAPIBase, "/")
	q := url.Values{}
	for k, vals := range query {
		for _, v := range vals {
			q.Add(k, v)
		}
	}
	q.Set("fmt", "json")
	u := base + path + "?" + q.Encode()
	raw, status, err := s.doUpstreamBytes(ctx, "GET", u, cfg.MetadataProxy, map[string]string{
		"User-Agent": mbUserAgent,
	}, nil, "MusicBrainz")
	if err != nil {
		return err
	}
	if status == 404 {
		return ErrNotFound
	}
	if err := json.Unmarshal(raw, target); err != nil {
		return fmt.Errorf("%w: invalid MusicBrainz JSON: %v", ErrUpstream, err)
	}
	return nil
}

func (s *Service) searchMusicBrainz(ctx context.Context, cfg db.ServerSettings, kind, query, artist string) ([]MusicCandidate, error) {
	q := url.Values{}
	q.Set("limit", "15")
	escapedTitle := strings.ReplaceAll(strings.TrimSpace(query), `"`, `\"`)
	escapedArtist := strings.ReplaceAll(strings.TrimSpace(artist), `"`, `\"`)

	switch strings.ToLower(strings.TrimSpace(kind)) {
	case "artist":
		q.Set("query", fmt.Sprintf(`artist:"%s"`, escapedTitle))
		var resp struct {
			Artists []mbArtist `json:"artists"`
		}
		if err := s.mbGetJSON(ctx, cfg, "/artist", q, &resp); err != nil {
			return nil, err
		}
		out := make([]MusicCandidate, 0, len(resp.Artists))
		for _, a := range resp.Artists {
			if a.ID == "" || strings.TrimSpace(a.Name) == "" {
				continue
			}
			out = append(out, MusicCandidate{
				Source: "mb",
				Kind:   "artist",
				ID:     a.ID,
				Title:  strings.TrimSpace(a.Name),
				Artist: strings.TrimSpace(a.Name),
			})
		}
		return out, nil
	case "track", "song":
		qStr := fmt.Sprintf(`recording:"%s"`, escapedTitle)
		if escapedArtist != "" {
			qStr += fmt.Sprintf(` AND artist:"%s"`, escapedArtist)
		}
		q.Set("query", qStr)
		var resp struct {
			Recordings []struct {
				ID           string           `json:"id"`
				Title        string           `json:"title"`
				Length       int64            `json:"length"`
				ArtistCredit []mbArtistCredit `json:"artist-credit"`
				Releases     []struct {
					ID           string          `json:"id"`
					Title        string          `json:"title"`
					Date         string          `json:"date"`
					ReleaseGroup *mbReleaseGroup `json:"release-group"`
				} `json:"releases"`
			} `json:"recordings"`
		}
		if err := s.mbGetJSON(ctx, cfg, "/recording", q, &resp); err != nil {
			return nil, err
		}
		out := make([]MusicCandidate, 0, len(resp.Recordings))
		for _, rec := range resp.Recordings {
			if rec.ID == "" || strings.TrimSpace(rec.Title) == "" {
				continue
			}
			artName, artID := joinMBArtistCredit(rec.ArtistCredit)
			var albTitle, albID string
			var yr *int
			var cover *string
			if len(rec.Releases) > 0 {
				rel := rec.Releases[0]
				albTitle = rel.Title
				if rel.ReleaseGroup != nil && rel.ReleaseGroup.ID != "" {
					albID = rel.ReleaseGroup.ID
					cover = coverArtArchiveFrontURL(albID)
				} else {
					albID = rel.ID
				}
				_, yr = parseItunesReleaseYear(rel.Date)
			}
			var dur *int64
			if rec.Length > 0 {
				d := rec.Length
				dur = &d
			}
			out = append(out, MusicCandidate{
				Source:     "mb",
				Kind:       "track",
				ID:         rec.ID,
				Title:      strings.TrimSpace(rec.Title),
				Artist:     artName,
				ArtistID:   artID,
				Album:      albTitle,
				AlbumID:    albID,
				Year:       yr,
				DurationMs: dur,
				CoverURL:   cover,
			})
		}
		return out, nil
	default:
		qStr := fmt.Sprintf(`releasegroup:"%s"`, escapedTitle)
		if escapedArtist != "" {
			qStr += fmt.Sprintf(` AND artist:"%s"`, escapedArtist)
		}
		q.Set("query", qStr)
		var resp struct {
			ReleaseGroups []mbReleaseGroup `json:"release-groups"`
		}
		if err := s.mbGetJSON(ctx, cfg, "/release-group", q, &resp); err != nil {
			return nil, err
		}
		out := make([]MusicCandidate, 0, len(resp.ReleaseGroups))
		for _, rg := range resp.ReleaseGroups {
			if rg.ID == "" || strings.TrimSpace(rg.Title) == "" {
				continue
			}
			artName, artID := joinMBArtistCredit(rg.ArtistCredit)
			_, yr := parseItunesReleaseYear(rg.FirstReleaseDate)
			out = append(out, MusicCandidate{
				Source:    "mb",
				Kind:      "album",
				ID:        rg.ID,
				Title:     strings.TrimSpace(rg.Title),
				Artist:    artName,
				ArtistID:  artID,
				Year:      yr,
				CoverURL:  coverArtArchiveFrontURL(rg.ID),
				AlbumType: mapMBAlbumType(rg.PrimaryType, rg.SecondaryTypes),
			})
		}
		return out, nil
	}
}

func (s *Service) fetchMusicBrainzArtist(ctx context.Context, cfg db.ServerSettings, id string) (MusicArtist, error) {
	q := url.Values{}
	q.Set("inc", "genres")
	var raw mbArtist
	if err := s.mbGetJSON(ctx, cfg, "/artist/"+url.PathEscape(id), q, &raw); err != nil {
		return MusicArtist{}, err
	}
	if raw.ID == "" || strings.TrimSpace(raw.Name) == "" {
		return MusicArtist{}, ErrNotFound
	}
	genres := make([]string, 0, len(raw.Genres))
	for _, g := range raw.Genres {
		if n := strings.TrimSpace(g.Name); n != "" {
			genres = append(genres, n)
		}
	}
	return MusicArtist{
		Provider:   "mb",
		ExternalID: raw.ID,
		ArtistKey:  BuildCanonicalKey("mb", "artist", raw.ID),
		Name:       strings.TrimSpace(raw.Name),
		SortName:   strings.TrimSpace(raw.SortName),
		Genres:     genres,
		Country:    strPtr(raw.Country),
		Mbid:       strPtr(raw.ID),
	}, nil
}

func (s *Service) fetchMusicBrainzAlbum(ctx context.Context, cfg db.ServerSettings, rgID string) (MusicAlbum, error) {
	q := url.Values{}
	q.Set("inc", "artists+releases+genres")
	var rg mbReleaseGroup
	if err := s.mbGetJSON(ctx, cfg, "/release-group/"+url.PathEscape(rgID), q, &rg); err != nil {
		return MusicAlbum{}, err
	}
	if rg.ID == "" || strings.TrimSpace(rg.Title) == "" {
		return MusicAlbum{}, ErrNotFound
	}
	artName, artID := joinMBArtistCredit(rg.ArtistCredit)
	relDate, yr := parseItunesReleaseYear(rg.FirstReleaseDate)
	genres := make([]string, 0, len(rg.Genres))
	for _, g := range rg.Genres {
		if n := strings.TrimSpace(g.Name); n != "" {
			genres = append(genres, n)
		}
	}
	var releaseID string
	for _, r := range rg.Releases {
		if strings.EqualFold(r.Status, "Official") {
			releaseID = r.ID
			break
		}
	}
	if releaseID == "" && len(rg.Releases) > 0 {
		releaseID = rg.Releases[0].ID
	}

	var tracks []MusicTrack
	discCount := 1
	if releaseID != "" {
		rq := url.Values{}
		rq.Set("inc", "recordings+artist-credits+isrcs")
		var rel mbRelease
		if err := s.mbGetJSON(ctx, cfg, "/release/"+url.PathEscape(releaseID), rq, &rel); err == nil {
			if len(rel.Media) > 0 {
				discCount = len(rel.Media)
			}
			for _, med := range rel.Media {
				dn := med.Position
				if dn <= 0 {
					dn = 1
				}
				for idx, tr := range med.Tracks {
					tn := tr.Position
					if tn <= 0 {
						tn = idx + 1
					}
					tTitle := strings.TrimSpace(tr.Title)
					if tTitle == "" {
						tTitle = strings.TrimSpace(tr.Recording.Title)
					}
					tArtist, _ := joinMBArtistCredit(tr.Recording.ArtistCredit)
					if tArtist == "" {
						tArtist = artName
					}
					var dur *int64
					l := tr.Length
					if l <= 0 {
						l = tr.Recording.Length
					}
					if l > 0 {
						dur = &l
					}
					var isrc *string
					if len(tr.Recording.ISRCs) > 0 {
						isrc = strPtr(tr.Recording.ISRCs[0])
					}
					tracks = append(tracks, MusicTrack{
						Number:     tn,
						DiscNumber: dn,
						Title:      tTitle,
						Artist:     tArtist,
						DurationMs: dur,
						ISRC:       isrc,
						Mbid:       strPtr(tr.Recording.ID),
						ExternalID: tr.Recording.ID,
					})
				}
			}
		}
	}

	var artKey string
	if artID != "" {
		artKey = BuildCanonicalKey("mb", "artist", artID)
	}
	return MusicAlbum{
		Provider:    "mb",
		ExternalID:  rg.ID,
		AlbumKey:    BuildCanonicalKey("mb", "album", rg.ID),
		Title:       strings.TrimSpace(rg.Title),
		ArtistName:  artName,
		ArtistID:    artID,
		ArtistKey:   artKey,
		AlbumType:   mapMBAlbumType(rg.PrimaryType, rg.SecondaryTypes),
		Year:        yr,
		ReleaseDate: relDate,
		Genres:      genres,
		CoverURL:    coverArtArchiveFrontURL(rg.ID),
		TrackCount:  len(tracks),
		DiscCount:   discCount,
		Mbid:        strPtr(rg.ID),
		Tracks:      tracks,
	}, nil
}

func (s *Service) lookupMBByISRC(ctx context.Context, cfg db.ServerSettings, isrc string) (string, error) {
	clean := strings.ToUpper(strings.TrimSpace(isrc))
	if !cfg.MusicBrainzEnabled || clean == "" {
		return "", nil
	}
	var resp struct {
		Recordings []struct {
			Releases []struct {
				ReleaseGroup *mbReleaseGroup `json:"release-group"`
			} `json:"releases"`
		} `json:"recordings"`
	}
	q := url.Values{}
	q.Set("inc", "releases+release-groups")
	if err := s.mbGetJSON(ctx, cfg, "/isrc/"+url.PathEscape(clean), q, &resp); err != nil {
		if err == ErrNotFound {
			return "", nil
		}
		return "", err
	}
	for _, rec := range resp.Recordings {
		for _, rel := range rec.Releases {
			if rel.ReleaseGroup != nil && strings.TrimSpace(rel.ReleaseGroup.ID) != "" {
				return strings.TrimSpace(rel.ReleaseGroup.ID), nil
			}
		}
	}
	return "", nil
}
