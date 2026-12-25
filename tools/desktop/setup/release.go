package main

import (
	"archive/zip"
	"crypto/sha256"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strings"
	"time"
)

const repo = "sidlakkoju/roadster-racing"
const releases = "https://github.com/" + repo + "/releases/"
const metadata = "https://api.github.com/repos/" + repo + "/releases/tags/desktop"
const name = "Roadster Racing"

var platform = map[string]string{"linux": "Linux-x86_64", "windows": "Windows-x86_64", "darwin": "macOS"}[runtime.GOOS]
var player = name + map[string]string{"linux": ".x86_64", "windows": ".exe", "darwin": ".app"}[runtime.GOOS]
var client = &http.Client{Timeout: 30 * time.Minute, CheckRedirect: func(r *http.Request, via []*http.Request) error {
	if r.URL.Scheme != "https" || len(via) > 6 {
		return errors.New("unsafe download redirect")
	}
	return nil
}}

type asset struct {
	Name, Digest string
	Size         int64
	Updated      string `json:"updated_at"`
}

func latest() (asset, error) {
	r, err := client.Get(metadata)
	if err != nil {
		return asset{}, err
	}
	defer r.Body.Close()
	if r.StatusCode != 200 {
		return asset{}, fmt.Errorf("release check: %s", r.Status)
	}
	var release struct{ Assets []asset }
	if err = json.NewDecoder(io.LimitReader(r.Body, 2<<20)).Decode(&release); err != nil {
		return asset{}, err
	}
	for _, a := range release.Assets {
		if a.Name == "Roadster-Racing-"+platform+".zip" && a.Size > 0 && a.Size < 4<<30 && strings.HasPrefix(a.Digest, "sha256:") && len(a.Digest) == 71 {
			return a, nil
		}
	}
	return asset{}, errors.New("no verified download for this platform")
}
func verify(path string, a asset) error {
	f, err := os.Open(path)
	if err != nil {
		return err
	}
	defer f.Close()
	h := sha256.New()
	n, err := io.Copy(h, f)
	if err != nil {
		return err
	}
	if n != a.Size || fmt.Sprintf("sha256:%x", h.Sum(nil)) != a.Digest {
		return errors.New("download verification failed")
	}
	return nil
}

type report func(int, string) error

// Keep an interrupted transfer only for the same release digest.
func download(url, path string, a asset, progress report) error {
	var offset int64
	if stat, err := os.Stat(path); err == nil {
		offset = stat.Size()
		if offset == a.Size && verify(path, a) == nil {
			return nil
		}
		if offset >= a.Size {
			offset = 0
		}
	}
	req, err := http.NewRequest("GET", url, nil)
	if err != nil {
		return err
	}
	if offset > 0 {
		req.Header.Set("Range", fmt.Sprintf("bytes=%d-", offset))
	}
	res, err := client.Do(req)
	if err != nil {
		return err
	}
	defer res.Body.Close()
	switch res.StatusCode {
	case 200:
		offset = 0
	case 206:
		if res.Header.Get("Content-Range") != fmt.Sprintf("bytes %d-%d/%d", offset, a.Size-1, a.Size) {
			return errors.New("invalid resume range")
		}
	default:
		return errors.New(res.Status)
	}
	f, err := os.OpenFile(path, os.O_CREATE|os.O_WRONLY, 0600)
	if err != nil {
		return err
	}
	defer f.Close()
	if err = f.Truncate(offset); err != nil {
		return err
	}
	if _, err = f.Seek(offset, 0); err != nil {
		return err
	}
	for offset < a.Size {
		n, e := io.CopyN(f, res.Body, min(2<<20, a.Size-offset))
		offset += n
		if e != nil {
			return e
		}
		if err = progress(int(offset*85/a.Size), "Downloading "+name); err != nil {
			return err
		}
	}
	if err = f.Close(); err != nil {
		return err
	}
	if err = verify(path, a); err != nil {
		os.Remove(path)
	}
	return err
}

func extract(path, dir string) error {
	z, err := zip.OpenReader(path)
	if err != nil {
		return err
	}
	defer z.Close()
	root, err := os.OpenRoot(dir)
	if err != nil {
		return err
	}
	defer root.Close()
	var remaining uint64 = 8 << 30
	for _, entry := range z.File {
		local, e := filepath.Localize(strings.TrimSuffix(entry.Name, "/"))
		if e != nil || !filepath.IsLocal(local) || entry.UncompressedSize64 > remaining {
			return errors.New("invalid archive entry")
		}
		remaining -= entry.UncompressedSize64
		if entry.FileInfo().IsDir() {
			continue
		}
		if !entry.Mode().IsRegular() {
			return errors.New("unsupported link in archive")
		}
		if runtime.GOOS == "darwin" {
			continue
		}
		if err = root.MkdirAll(filepath.Dir(local), 0755); err != nil {
			return err
		}
		if err = unpack(root, entry, local); err != nil {
			return err
		}
	}
	if runtime.GOOS == "darwin" {
		// Restore the notarization ticket and other Apple metadata.
		if err = exec.Command("/usr/bin/ditto", "-x", "-k", path, dir).Run(); err != nil {
			return err
		}
		return checkMac(filepath.Join(dir, player))
	}
	if err = root.Chmod(player, 0755); err != nil {
		return err
	}
	for _, file := range []string{player, name + ".pck", map[string]string{"windows": "racer_godot.dll", "linux": "libracer_godot.so"}[runtime.GOOS]} {
		if s, e := root.Stat(file); e != nil || !s.Mode().IsRegular() || s.Size() == 0 {
			return fmt.Errorf("missing %s", file)
		}
	}
	return nil
}
func unpack(root *os.Root, entry *zip.File, local string) error {
	src, err := entry.Open()
	if err != nil {
		return err
	}
	defer src.Close()
	f, err := root.OpenFile(local, os.O_CREATE|os.O_EXCL|os.O_WRONLY, 0644|entry.Mode().Perm()&0111)
	if err != nil {
		return err
	}
	_, err = io.Copy(f, src)
	return errors.Join(err, f.Close())
}
