package db

import (
	"bytes"
	"compress/gzip"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"fmt"
	"io"
	"io/fs"
	"os"
	"path/filepath"
	"strings"
)

const (
	ArtworkCacheDirName  = "artwork_cache"
	DanmakuCacheDirName  = "danmaku_cache"
	SubtitleCacheDirName = "subtitle_cache"
)

type DiskCacheStats struct {
	Image    ImageCacheSummary `json:"image"`
	Danmaku  ImageCacheSummary `json:"danmaku"`
	Subtitle ImageCacheSummary `json:"subtitle"`
}

func isLowerHexKey(raw string) bool {
	if len(raw) < 16 {
		return false
	}
	for i := 0; i < len(raw); i++ {
		c := raw[i]
		if !((c >= '0' && c <= '9') || (c >= 'a' && c <= 'f')) {
			return false
		}
	}
	return true
}

func safeCacheFileKey(cacheKey string) string {
	trimmed := strings.TrimSpace(cacheKey)
	if isLowerHexKey(trimmed) {
		return trimmed
	}
	sum := sha256.Sum256([]byte(cacheKey))
	return hex.EncodeToString(sum[:])
}

func CacheFilePath(dataDir, subdir, cacheKey, ext string) string {
	safe := safeCacheFileKey(cacheKey)
	return filepath.Join(dataDir, subdir, safe[:2], safe+ext)
}

func DanmakuCommentFilePath(dataDir, cacheKey string) string {
	return CacheFilePath(dataDir, DanmakuCacheDirName, cacheKey, ".json.gz")
}

func SubtitleFilePath(dataDir, cacheKey string) string {
	return CacheFilePath(dataDir, SubtitleCacheDirName, cacheKey, ".txt.gz")
}

func WriteGzipCacheFile(path string, data []byte) error {
	dir := filepath.Dir(path)
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return err
	}
	var buf bytes.Buffer
	gz := gzip.NewWriter(&buf)
	if _, err := gz.Write(data); err != nil {
		_ = gz.Close()
		return err
	}
	if err := gz.Close(); err != nil {
		return err
	}

	tmp, err := os.CreateTemp(dir, ".tmp-*")
	if err != nil {
		return err
	}
	tmpName := tmp.Name()
	cleanup := func() {
		_ = tmp.Close()
		_ = os.Remove(tmpName)
	}
	if _, err := tmp.Write(buf.Bytes()); err != nil {
		cleanup()
		return err
	}
	if err := tmp.Close(); err != nil {
		_ = os.Remove(tmpName)
		return err
	}
	if err := os.Rename(tmpName, path); err != nil {
		_ = os.Remove(tmpName)
		return err
	}
	return nil
}

func ReadGzipCacheFile(path string, maxBytes int64) ([]byte, bool, error) {
	f, err := os.Open(path)
	if err != nil {
		if errors.Is(err, os.ErrNotExist) {
			return nil, false, nil
		}
		return nil, false, err
	}
	defer f.Close()

	gz, err := gzip.NewReader(f)
	if err != nil {
		return nil, false, err
	}
	defer gz.Close()

	if maxBytes > 0 {
		raw, err := io.ReadAll(io.LimitReader(gz, maxBytes+1))
		if err != nil {
			return nil, false, err
		}
		if int64(len(raw)) > maxBytes {
			return nil, false, fmt.Errorf("cache file exceeds max size (%d bytes)", maxBytes)
		}
		return raw, true, nil
	}

	raw, err := io.ReadAll(gz)
	if err != nil {
		return nil, false, err
	}
	return raw, true, nil
}

func RemoveCacheFile(path string) {
	if path == "" {
		return
	}
	_ = os.Remove(path)
}

func ClearCacheDir(dataDir, subdir string) error {
	if strings.TrimSpace(dataDir) == "" || strings.TrimSpace(subdir) == "" {
		return nil
	}
	return os.RemoveAll(filepath.Join(dataDir, subdir))
}

func CacheFileExists(path string) bool {
	if path == "" {
		return false
	}
	info, err := os.Stat(path)
	return err == nil && !info.IsDir() && info.Size() > 0
}

func DirCacheSummary(dir string) ImageCacheSummary {
	var sum ImageCacheSummary
	if strings.TrimSpace(dir) == "" {
		return sum
	}
	_ = filepath.WalkDir(dir, func(path string, d fs.DirEntry, err error) error {
		if err != nil || d.IsDir() {
			return nil
		}
		if strings.HasPrefix(d.Name(), ".tmp-") {
			return nil
		}
		sum.Files++
		if info, sErr := d.Info(); sErr == nil {
			sum.Bytes += info.Size()
		}
		return nil
	})
	return sum
}
