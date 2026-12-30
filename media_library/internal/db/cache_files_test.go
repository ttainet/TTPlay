package db

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestDiskGzipCacheHelpers(t *testing.T) {
	dir := t.TempDir()

	// Unsafe key with '/', '?', '&' must sanitize cleanly into hex path
	unsafeKey := "episode/1?source=a&b"
	danmuPath := DanmakuCommentFilePath(dir, unsafeKey)
	if strings.Contains(filepath.Base(danmuPath), "?") || strings.Contains(filepath.Base(danmuPath), "&") {
		t.Fatalf("unsafe key leaked into filename: %s", danmuPath)
	}

	payload := []byte(`{"episode_id":"1","comments":[{"cid":1,"text":"hello"}]}`)
	if err := WriteGzipCacheFile(danmuPath, payload); err != nil {
		t.Fatalf("WriteGzipCacheFile failed: %v", err)
	}
	if !CacheFileExists(danmuPath) {
		t.Fatalf("expected CacheFileExists to be true for %s", danmuPath)
	}

	got, ok, err := ReadGzipCacheFile(danmuPath, 1024*1024)
	if err != nil || !ok || string(got) != string(payload) {
		t.Fatalf("ReadGzipCacheFile mismatch: ok=%v err=%v got=%q", ok, err, string(got))
	}

	// Exceeding maxBytes must error
	if _, _, err := ReadGzipCacheFile(danmuPath, 10); err == nil {
		t.Fatal("expected size limit error")
	}

	// Missing file returns ok=false, err=nil
	if _, ok, err := ReadGzipCacheFile(SubtitleFilePath(dir, "missing"), 1024); err != nil || ok {
		t.Fatalf("expected missing file (false, nil), got ok=%v err=%v", ok, err)
	}

	// Valid hex key keeps key prefix directly
	hexKey := "0123456789abcdef0123456789abcdef"
	subPath := SubtitleFilePath(dir, hexKey)
	if !strings.HasSuffix(filepath.ToSlash(subPath), "/01/"+hexKey+".txt.gz") {
		t.Fatalf("unexpected subtitle path for hex key: %s", subPath)
	}
	if err := WriteGzipCacheFile(subPath, []byte("subtitle-body")); err != nil {
		t.Fatalf("WriteGzipCacheFile subtitle failed: %v", err)
	}

	// Leftover .tmp-* file should be ignored by DirCacheSummary
	_ = os.WriteFile(filepath.Join(filepath.Dir(subPath), ".tmp-ignored"), []byte("tmp"), 0o644)
	sum := DirCacheSummary(filepath.Join(dir, SubtitleCacheDirName))
	if sum.Files != 1 || sum.Bytes == 0 {
		t.Fatalf("unexpected DirCacheSummary: %+v", sum)
	}

	RemoveCacheFile(danmuPath)
	if CacheFileExists(danmuPath) {
		t.Fatalf("expected file removed: %s", danmuPath)
	}

	if err := ClearCacheDir(dir, SubtitleCacheDirName); err != nil {
		t.Fatalf("ClearCacheDir failed: %v", err)
	}
	sumAfter := DirCacheSummary(filepath.Join(dir, SubtitleCacheDirName))
	if sumAfter.Files != 0 || sumAfter.Bytes != 0 {
		t.Fatalf("expected cleared dir summary to be 0, got %+v", sumAfter)
	}
}
