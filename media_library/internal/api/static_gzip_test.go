package api

import (
	"bytes"
	"compress/gzip"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"testing"
)

func TestGzipStaticCached(t *testing.T) {
	data := bytes.Repeat([]byte("console.log('ttplay');\n"), 500)
	gz := gzipStaticCached("assets/test.js", 1, data)
	if gz == nil || len(gz) >= len(data) {
		t.Fatalf("expected compressed output, got %d bytes for %d input", len(gz), len(data))
	}
	zr, err := gzip.NewReader(bytes.NewReader(gz))
	if err != nil {
		t.Fatalf("gzip reader: %v", err)
	}
	plain, err := io.ReadAll(zr)
	if err != nil || !bytes.Equal(plain, data) {
		t.Fatalf("round trip mismatch err=%v", err)
	}
	if again := gzipStaticCached("assets/test.js", 1, data); &again[0] != &gz[0] {
		t.Fatalf("expected cached slice to be reused")
	}
	changed := append(bytes.Repeat([]byte("x"), 10), data...)
	if fresh := gzipStaticCached("assets/test.js", 2, changed); fresh == nil || bytes.Equal(fresh, gz) {
		t.Fatalf("expected recompression after file change")
	}
	if !isCompressibleStatic("application/javascript; charset=utf-8") || isCompressibleStatic("image/png") {
		t.Fatalf("unexpected compressible classification")
	}
}

func TestHandleWebSPACacheAndHeaders(t *testing.T) {
	webDir := t.TempDir()
	for _, sub := range []string{"assets", "landing"} {
		if err := os.MkdirAll(filepath.Join(webDir, sub), 0o755); err != nil {
			t.Fatal(err)
		}
	}

	indexHTML := []byte("<!doctype html><html><body>TTPlay</body></html>")
	jsPayload := bytes.Repeat([]byte("console.log('ttplay-asset');\n"), 80)
	webpPayload := []byte("RIFF\x00\x00\x00\x00WEBPfake-image-bytes")
	robotsTxt := []byte("User-agent: *\nAllow: /\n")

	if err := os.WriteFile(filepath.Join(webDir, "index.html"), indexHTML, 0o600); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(webDir, "assets", "app.js"), jsPayload, 0o600); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(webDir, "landing", "v3-desktop-home.webp"), webpPayload, 0o600); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(webDir, "robots.txt"), robotsTxt, 0o600); err != nil {
		t.Fatal(err)
	}

	srv := NewServer(nil, nil, nil, nil, nil, nil)
	srv.SetWebDir(webDir)

	// 1. /landing/*.webp returns 24h Cache-Control, ETag, Content-Length, and 304 on If-None-Match
	req := httptest.NewRequest(http.MethodGet, "/landing/v3-desktop-home.webp", nil)
	rec := httptest.NewRecorder()
	srv.Mux.ServeHTTP(rec, req)
	if rec.Code != http.StatusOK {
		t.Fatalf("landing webp status=%d", rec.Code)
	}
	if got := rec.Header().Get("Cache-Control"); !strings.Contains(got, "max-age=86400") {
		t.Fatalf("landing webp Cache-Control=%q", got)
	}
	etag := rec.Header().Get("ETag")
	if etag == "" {
		t.Fatalf("expected non-empty ETag for landing webp")
	}
	if rec.Header().Get("Content-Length") != strconv.Itoa(len(webpPayload)) {
		t.Fatalf("landing webp Content-Length=%q want %d", rec.Header().Get("Content-Length"), len(webpPayload))
	}

	// HEAD request omits body while keeping headers
	headReq := httptest.NewRequest(http.MethodHead, "/landing/v3-desktop-home.webp", nil)
	headRec := httptest.NewRecorder()
	srv.Mux.ServeHTTP(headRec, headReq)
	if headRec.Code != http.StatusOK || headRec.Body.Len() != 0 {
		t.Fatalf("HEAD landing webp status=%d bodyLen=%d", headRec.Code, headRec.Body.Len())
	}
	if headRec.Header().Get("Content-Length") != strconv.Itoa(len(webpPayload)) {
		t.Fatalf("HEAD Content-Length=%q", headRec.Header().Get("Content-Length"))
	}

	// Conditional request returns 304
	condReq := httptest.NewRequest(http.MethodGet, "/landing/v3-desktop-home.webp", nil)
	condReq.Header.Set("If-None-Match", etag)
	condRec := httptest.NewRecorder()
	srv.Mux.ServeHTTP(condRec, condReq)
	if condRec.Code != http.StatusNotModified || condRec.Body.Len() != 0 {
		t.Fatalf("conditional request status=%d bodyLen=%d", condRec.Code, condRec.Body.Len())
	}

	// 2. /assets/* returns immutable cache and gzip Content-Length
	assetReq := httptest.NewRequest(http.MethodGet, "/assets/app.js", nil)
	assetReq.Header.Set("Accept-Encoding", "gzip")
	assetRec := httptest.NewRecorder()
	srv.Mux.ServeHTTP(assetRec, assetReq)
	if assetRec.Code != http.StatusOK {
		t.Fatalf("asset status=%d", assetRec.Code)
	}
	if assetRec.Header().Get("Cache-Control") != "public, max-age=31536000, immutable" {
		t.Fatalf("asset Cache-Control=%q", assetRec.Header().Get("Cache-Control"))
	}
	if assetRec.Header().Get("Content-Encoding") != "gzip" {
		t.Fatalf("expected gzip Content-Encoding")
	}
	if assetRec.Header().Get("Content-Length") != strconv.Itoa(assetRec.Body.Len()) {
		t.Fatalf("gzip Content-Length=%q mismatch body=%d", assetRec.Header().Get("Content-Length"), assetRec.Body.Len())
	}

	// 3. /robots.txt returns max-age=3600
	robotsReq := httptest.NewRequest(http.MethodGet, "/robots.txt", nil)
	robotsRec := httptest.NewRecorder()
	srv.Mux.ServeHTTP(robotsRec, robotsReq)
	if robotsRec.Code != http.StatusOK || robotsRec.Header().Get("Cache-Control") != "public, max-age=3600" {
		t.Fatalf("robots status=%d cc=%q", robotsRec.Code, robotsRec.Header().Get("Cache-Control"))
	}

	// 4. Root & SPA fallback return no-cache
	for _, p := range []string{"/", "/login", "/admin/settings"} {
		spaReq := httptest.NewRequest(http.MethodGet, p, nil)
		spaRec := httptest.NewRecorder()
		srv.Mux.ServeHTTP(spaRec, spaReq)
		if spaRec.Code != http.StatusOK || spaRec.Header().Get("Cache-Control") != "no-cache" {
			t.Fatalf("SPA %s status=%d cc=%q", p, spaRec.Code, spaRec.Header().Get("Cache-Control"))
		}
	}
}
