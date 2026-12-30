package musicmeta

import (
	"context"
	"encoding/json"
	"fmt"
	"math"
	"net/url"
	"strconv"
	"strings"

	"ttplay/media_library/internal/db"
)

type lrclibItem struct {
	ID           int64   `json:"id"`
	TrackName    string  `json:"trackName"`
	ArtistName   string  `json:"artistName"`
	AlbumName    string  `json:"albumName"`
	Duration     float64 `json:"duration"`
	Instrumental bool    `json:"instrumental"`
	PlainLyrics  string  `json:"plainLyrics"`
	SyncedLyrics string  `json:"syncedLyrics"`
}

func (s *Service) fetchLrclibLyrics(ctx context.Context, cfg db.ServerSettings, artist, title, album string, durationSec int) (MusicLyrics, error) {
	if !cfg.MusicLrclibEnabled {
		return MusicLyrics{}, ErrDisabled
	}
	base := strings.TrimRight(cfg.MusicLrclibAPIBase, "/")

	toLyrics := func(item lrclibItem) MusicLyrics {
		lrc := strings.TrimSpace(item.SyncedLyrics)
		plain := strings.TrimSpace(item.PlainLyrics)
		if lrc == "" && plain == "" {
			return MusicLyrics{Found: false}
		}
		return MusicLyrics{
			Found:     true,
			Provider:  "lrclib",
			Synced:    lrc != "",
			LrcText:   lrc,
			PlainText: plain,
		}
	}

	// 1. Exact /api/get when track & artist & duration are available.
	if strings.TrimSpace(title) != "" && strings.TrimSpace(artist) != "" && durationSec > 0 {
		q := url.Values{}
		q.Set("artist_name", strings.TrimSpace(artist))
		q.Set("track_name", strings.TrimSpace(title))
		if strings.TrimSpace(album) != "" {
			q.Set("album_name", strings.TrimSpace(album))
		}
		q.Set("duration", strconv.Itoa(durationSec))
		raw, status, err := s.doUpstreamBytes(ctx, "GET", base+"/get?"+q.Encode(), cfg.MetadataProxy, map[string]string{
			"User-Agent": mbUserAgent,
		}, nil, "LRCLIB")
		if err == nil && status == 200 {
			var item lrclibItem
			if json.Unmarshal(raw, &item) == nil {
				if out := toLyrics(item); out.Found {
					return out, nil
				}
				if item.Instrumental {
					return MusicLyrics{Found: false}, nil
				}
			}
		}
	}

	// 2. Fallback /api/search
	sq := url.Values{}
	sq.Set("track_name", strings.TrimSpace(title))
	if strings.TrimSpace(artist) != "" {
		sq.Set("artist_name", strings.TrimSpace(artist))
	}
	raw, status, err := s.doUpstreamBytes(ctx, "GET", base+"/search?"+sq.Encode(), cfg.MetadataProxy, map[string]string{
		"User-Agent": mbUserAgent,
	}, nil, "LRCLIB")
	if err != nil {
		return MusicLyrics{}, err
	}
	if status == 404 {
		return MusicLyrics{Found: false}, nil
	}
	var items []lrclibItem
	if err := json.Unmarshal(raw, &items); err != nil {
		return MusicLyrics{}, fmt.Errorf("%w: invalid LRCLIB JSON: %v", ErrUpstream, err)
	}
	var best *lrclibItem
	bestScore := -1.0
	for i := range items {
		it := &items[i]
		if strings.TrimSpace(it.SyncedLyrics) == "" && strings.TrimSpace(it.PlainLyrics) == "" {
			continue
		}
		score := TextSimilarity(title, it.TrackName) * 0.55
		if strings.TrimSpace(artist) != "" {
			score += TextSimilarity(artist, it.ArtistName) * 0.35
		} else {
			score += 0.20
		}
		if strings.TrimSpace(it.SyncedLyrics) != "" {
			score += 0.12
		}
		if durationSec > 0 && it.Duration > 0 {
			if math.Abs(it.Duration-float64(durationSec)) <= 4 {
				score += 0.08
			} else {
				score -= 0.12
			}
		}
		if score > bestScore {
			bestScore = score
			best = it
		}
	}
	if best == nil || bestScore < 0.55 {
		return MusicLyrics{Found: false}, nil
	}
	return toLyrics(*best), nil
}
