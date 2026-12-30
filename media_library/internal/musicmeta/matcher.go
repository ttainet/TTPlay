package musicmeta

import (
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"math"
	"regexp"
	"sort"
	"strings"
	"unicode"
)

const albumAcceptThreshold = 0.78

var (
	editionSuffixPattern = regexp.MustCompile(`(?i)\s*[\(\[【]([^)\]】]*(?:deluxe|remaster|edition|version|explicit|clean|live|bonus|flac|mp3|hi-res|24bit|dsd|aac|ape|wav)[^)\]】]*)[\)\]】]`)
	multiSpacePattern    = regexp.MustCompile(`\s+`)
	punctuationPattern   = regexp.MustCompile(`[^\p{L}\p{N}\s]+`)
)

func ContainsCJK(s string) bool {
	for _, r := range s {
		if unicode.In(r, unicode.Han, unicode.Hiragana, unicode.Katakana, unicode.Hangul) {
			return true
		}
	}
	return false
}

func NormalizeMusicText(raw string) string {
	s := strings.TrimSpace(raw)
	if s == "" {
		return ""
	}
	// Strip trailing/inline edition brackets such as "(Deluxe Edition)" or "[24bit]".
	s = editionSuffixPattern.ReplaceAllString(s, " ")
	s = strings.ToLower(s)
	// Basic full-width ASCII normalization
	var b strings.Builder
	b.Grow(len(s))
	for _, r := range s {
		switch {
		case r >= 0xFF01 && r <= 0xFF5E:
			b.WriteRune(r - 0xFEE0)
		case r == 0x3000:
			b.WriteRune(' ')
		default:
			b.WriteRune(r)
		}
	}
	s = punctuationPattern.ReplaceAllString(b.String(), " ")
	s = multiSpacePattern.ReplaceAllString(strings.TrimSpace(s), " ")
	return s
}

func IsVariousArtists(raw string) bool {
	n := NormalizeMusicText(raw)
	switch n {
	case "", "various artists", "various", "va", "v a", "群星", "合辑", "合集", "オムニバス":
		return n != ""
	default:
		return false
	}
}

// TextSimilarity computes normalized Dice-coefficient similarity over runes/bigrams.
func TextSimilarity(a, b string) float64 {
	na := NormalizeMusicText(a)
	nb := NormalizeMusicText(b)
	if na == "" || nb == "" {
		return 0
	}
	if na == nb {
		return 1.0
	}
	if strings.Contains(na, nb) || strings.Contains(nb, na) {
		shorter := float64(min(len([]rune(na)), len([]rune(nb))))
		longer := float64(max(len([]rune(na)), len([]rune(nb))))
		if longer > 0 {
			return 0.78 + 0.20*(shorter/longer)
		}
	}
	ra := []rune(na)
	rb := []rune(nb)
	if len(ra) < 2 || len(rb) < 2 {
		if na == nb {
			return 1
		}
		return 0
	}
	bigramsA := make(map[string]int, len(ra)-1)
	for i := 0; i < len(ra)-1; i++ {
		bg := string(ra[i : i+2])
		bigramsA[bg]++
	}
	var intersection int
	totalB := len(rb) - 1
	for i := 0; i < len(rb)-1; i++ {
		bg := string(rb[i : i+2])
		if cnt := bigramsA[bg]; cnt > 0 {
			intersection++
			bigramsA[bg] = cnt - 1
		}
	}
	return (2.0 * float64(intersection)) / float64((len(ra)-1)+totalB)
}

func BuildAlbumFingerprint(req IdentifyAlbumRequest) string {
	var parts []string
	parts = append(parts, "artist="+NormalizeMusicText(req.Artist))
	parts = append(parts, "album="+NormalizeMusicText(req.Album))
	if req.Year != nil && *req.Year > 0 {
		parts = append(parts, fmt.Sprintf("year=%d", *req.Year))
	}
	tc := req.TrackCount
	if tc <= 0 {
		tc = len(req.Tracks)
	}
	parts = append(parts, fmt.Sprintf("tracks=%d", tc))
	if strings.TrimSpace(req.Mbid) != "" {
		parts = append(parts, "mbid="+strings.ToLower(strings.TrimSpace(req.Mbid)))
	}
	var isrcs []string
	for _, tr := range req.Tracks {
		if code := strings.ToUpper(strings.TrimSpace(tr.ISRC)); code != "" {
			isrcs = append(isrcs, code)
		}
	}
	sort.Strings(isrcs)
	if len(isrcs) > 0 {
		parts = append(parts, "isrcs="+strings.Join(isrcs, ","))
	}
	parts = append(parts, "lang="+normalizeLang(req.Lang))
	sum := sha256.Sum256([]byte(strings.Join(parts, "|")))
	return hex.EncodeToString(sum[:])
}

func BuildLyricsCacheKey(artist, title, album string, durationSec int) string {
	bucket := 0
	if durationSec > 0 {
		bucket = (durationSec + 1) / 2
	}
	raw := fmt.Sprintf("a=%s|t=%s|al=%s|d=%d",
		NormalizeMusicText(artist),
		NormalizeMusicText(title),
		NormalizeMusicText(album),
		bucket,
	)
	sum := sha256.Sum256([]byte(raw))
	return hex.EncodeToString(sum[:])
}

func ScoreAlbumCandidate(req IdentifyAlbumRequest, cand MusicAlbum) float64 {
	albumSim := TextSimilarity(req.Album, cand.Title)
	if albumSim < 0.45 {
		return albumSim * 0.5
	}

	var artistSim float64
	if strings.TrimSpace(req.Artist) == "" || IsVariousArtists(req.Artist) && IsVariousArtists(cand.ArtistName) {
		artistSim = 0.9
	} else {
		artistSim = TextSimilarity(req.Artist, cand.ArtistName)
	}

	reqCount := req.TrackCount
	if reqCount <= 0 {
		reqCount = len(req.Tracks)
	}
	candCount := cand.TrackCount
	if candCount <= 0 {
		candCount = len(cand.Tracks)
	}
	countScore := 0.5
	if reqCount > 0 && candCount > 0 {
		diff := math.Abs(float64(reqCount - candCount))
		maxC := math.Max(float64(reqCount), float64(candCount))
		countScore = math.Max(0, 1.0-(diff/maxC))
	}

	durationScore := 0.5
	if len(req.Tracks) > 0 && len(cand.Tracks) > 0 {
		matchedDur := 0
		compared := 0
		for _, rt := range req.Tracks {
			if rt.DurationMs <= 0 {
				continue
			}
			for _, ct := range cand.Tracks {
				if ct.DurationMs == nil || *ct.DurationMs <= 0 {
					continue
				}
				samePos := rt.TrackNo > 0 && ct.Number == rt.TrackNo && (rt.DiscNumber <= 0 || ct.DiscNumber == rt.DiscNumber)
				sameName := rt.Title != "" && TextSimilarity(rt.Title, ct.Title) >= 0.72
				if !samePos && !sameName {
					continue
				}
				compared++
				if math.Abs(float64(rt.DurationMs-*ct.DurationMs)) <= 3500 {
					matchedDur++
				}
				break
			}
		}
		if compared > 0 {
			durationScore = float64(matchedDur) / float64(compared)
		}
	}

	yearBonus := 0.0
	if req.Year != nil && cand.Year != nil && *req.Year > 0 && *cand.Year > 0 {
		diff := *req.Year - *cand.Year
		if diff < 0 {
			diff = -diff
		}
		if diff == 0 {
			yearBonus = 0.04
		} else if diff > 2 {
			yearBonus = -0.06
		}
	}

	score := albumSim*0.42 + artistSim*0.35 + countScore*0.10 + durationScore*0.13 + yearBonus
	if score > 1 {
		score = 1
	}
	if score < 0 {
		score = 0
	}
	return score
}

func BuildCanonicalKey(provider, kind, externalID string) string {
	return strings.ToLower(strings.TrimSpace(provider)) + ":" + strings.ToLower(strings.TrimSpace(kind)) + ":" + strings.TrimSpace(externalID)
}
