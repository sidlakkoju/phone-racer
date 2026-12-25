package main

import (
	"archive/zip"
	"crypto/sha256"
	"errors"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func TestDownload(t *testing.T) {
	data := "a complete game"
	a := asset{Size: int64(len(data)), Digest: fmt.Sprintf("sha256:%x", sha256.Sum256([]byte(data)))}
	path := filepath.Join(t.TempDir(), "partial")
	if err := os.WriteFile(path, []byte(data[:3]), 0600); err != nil {
		t.Fatal(err)
	}
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Header.Get("Range") != "bytes=3-" {
			t.Errorf("missing resume range")
		}
		http.ServeContent(w, r, "game", time.Time{}, strings.NewReader(data))
	}))
	defer server.Close()
	if err := download(server.URL, path, a, func(int, string) error { return nil }); err != nil {
		t.Fatal(err)
	}
	a.Digest = "sha256:" + strings.Repeat("0", 64)
	if verify(path, a) == nil {
		t.Fatal("accepted wrong hash")
	}
}

func TestArchiveBoundaries(t *testing.T) {
	for _, name := range []string{"../escape", "/absolute", "a/../../escape", "link"} {
		root := t.TempDir()
		f, err := os.Create(filepath.Join(root, "payload"))
		if err != nil {
			t.Fatal(err)
		}
		z := zip.NewWriter(f)
		h := &zip.FileHeader{Name: name}
		if name == "link" {
			h.SetMode(os.ModeSymlink | 0777)
		}
		if _, err = z.CreateHeader(h); err != nil {
			t.Fatal(err)
		}
		if err = z.Close(); err != nil {
			t.Fatal(err)
		}
		f.Close()
		if err = extract(f.Name(), root); err == nil || !strings.Contains(err.Error(), map[bool]string{true: "link", false: "invalid archive"}[name == "link"]) {
			t.Errorf("%s: %v", name, err)
		}
	}
}

func TestInstallAndRollback(t *testing.T) {
	base := t.TempDir()
	dest := filepath.Join(base, "game")
	stage := func(version string) string {
		dir, err := os.MkdirTemp(base, "stage")
		if err != nil {
			t.Fatal(err)
		}
		if err = os.WriteFile(filepath.Join(dir, "version"), []byte(version), 0600); err != nil {
			t.Fatal(err)
		}
		return dir
	}
	check := func(version string) {
		got, err := os.ReadFile(filepath.Join(dest, "version"))
		if err != nil || string(got) != version {
			t.Fatalf("%s: %v", got, err)
		}
	}
	ok := func() error { return nil }
	if err := replace(stage("1"), dest, false, ok); err != nil {
		t.Fatal(err)
	}
	check("1")
	if replace(stage("2"), dest, false, ok) == nil {
		t.Fatal("overwrote unmanaged install")
	}
	if replace(stage("2"), dest, true, func() error { return errors.New("registration failed") }) == nil {
		t.Fatal("failed install reported success")
	}
	check("1")
	if err := replace(stage("2"), dest, true, ok); err != nil {
		t.Fatal(err)
	}
	check("2")
}
