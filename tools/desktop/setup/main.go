package main

import (
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strconv"
	"strings"
	"time"

	"github.com/gofrs/flock"
	"github.com/ncruces/zenity"
)

var title = zenity.Title(name)

const tool = "Roadster Maintenance"

func helper(dir string) string {
	filename := tool
	if runtime.GOOS == "darwin" {
		return filepath.Join(dir, "Roadster Setup.app", "Contents", "MacOS", "Setup")
	}
	if runtime.GOOS == "windows" {
		filename += ".exe"
	}
	return filepath.Join(dir, filename)
}
func writeAtomic(path string, b []byte) error {
	f, err := os.CreateTemp(filepath.Dir(path), ".write-*")
	if err != nil {
		return err
	}
	defer os.Remove(f.Name())
	_, err = f.Write(b)
	if e := errors.Join(err, f.Close()); e != nil {
		return e
	}
	return os.Rename(f.Name(), path)
}

func main() {
	silent := len(os.Args) > 1 && os.Args[1] == "--auto"
	if err := run(silent); err != nil && !silent && !errors.Is(err, zenity.ErrCanceled) {
		fmt.Fprintln(os.Stderr, err)
		zenity.Error(err.Error(), title)
	}
}
func run(silent bool) error {
	base, err := os.UserConfigDir()
	if err != nil {
		return err
	}
	dir := filepath.Join(base, "Roadster Racing Maintenance")
	if err = os.MkdirAll(dir, 0700); err != nil {
		return err
	}
	dest, err := destination()
	if err != nil {
		return err
	}
	exe, err := os.Executable()
	if err != nil {
		return err
	}
	exe, err = filepath.EvalSymlinks(exe)
	if err != nil {
		return err
	}
	info, err := os.Stat(exe)
	if err != nil {
		return err
	}
	installed, _ := os.Stat(helper(dir))
	standalone := !os.SameFile(info, installed)
	pid := 0
	if len(os.Args) > 1 {
		if len(os.Args) != 3 || standalone || (!silent && os.Args[1] != "--manage") {
			return errors.New("invalid maintenance request")
		}
		pid, err = strconv.Atoi(os.Args[2])
		if err != nil || pid < 1 {
			return errors.New("invalid game process")
		}
	}
	pref := filepath.Join(dir, "automatic")
	_, err = os.Stat(pref)
	auto := err == nil
	if silent && !auto {
		return nil
	}
	lock := flock.New(filepath.Join(dir, "lock"))
	ok, err := lock.TryLock()
	if err != nil {
		return err
	}
	if !ok {
		return errors.New("Maintenance is already running. If an update is ready, close the game to apply it.")
	}
	defer lock.Unlock()
	removeStages(filepath.Dir(dest))
	record := filepath.Join(dir, "installed.json")
	var old asset
	if b, e := os.ReadFile(record); e == nil {
		if err = json.Unmarshal(b, &old); err != nil {
			return err
		}
	} else if !os.IsNotExist(e) {
		return e
	}
	if _, e := os.Lstat(dest); e == nil && old.Digest == "" {
		return fmt.Errorf("An unmanaged copy exists at %s. Move it aside first.", dest)
	} else if e != nil && !os.IsNotExist(e) {
		return e
	}
	repair := false
	if standalone {
		if err = zenity.Question("Install "+name+" in "+dest+"?\n\nSetup will move itself to Trash after installation.", title, zenity.OKLabel("Install")); err != nil {
			return err
		}
	} else if !silent {
		toggle := "Enable automatic updates"
		if auto {
			toggle = "Disable automatic updates"
		}
		version := strings.TrimPrefix(old.Digest, "sha256:")
		choice, e := zenity.List("Game maintenance • "+old.Updated+" • "+version[:min(10, len(version))], []string{"Check for updates", "Verify and repair", toggle, "Release notes"}, title, zenity.DisallowEmpty())
		if e != nil {
			return e
		}
		switch choice {
		case toggle:
			if auto {
				return os.Remove(pref)
			}
			return writeAtomic(pref, []byte("enabled"))
		case "Release notes":
			url := releases + "tag/desktop"
			if runtime.GOOS == "windows" {
				return exec.Command("rundll32.exe", "url.dll,FileProtocolHandler", url).Start()
			}
			if runtime.GOOS == "darwin" {
				return exec.Command("open", url).Start()
			}
			return exec.Command("xdg-open", url).Start()
		case "Verify and repair":
			repair = true
		case "Check for updates":
		default:
			return nil
		}
	}
	a, err := latest()
	if err != nil {
		return err
	}
	if !standalone && !repair && a.Digest == old.Digest {
		if silent {
			return nil
		}
		return zenity.Info("Your game is up to date.", title)
	}
	if !standalone && !silent {
		if err = zenity.Question(fmt.Sprintf("Download %.0f MB and replace the game files after you quit? Saves and settings are kept.", float64(a.Size)/1e6), title, zenity.OKLabel("Download")); err != nil {
			return err
		}
	}
	var meter zenity.ProgressDialog
	if !silent {
		meter, err = zenity.Progress(title, zenity.MaxValue(100))
		if err != nil {
			return err
		}
		defer meter.Close()
	}
	progress := func(n int, msg string) error {
		if meter == nil {
			return nil
		}
		select {
		case <-meter.Done():
			return zenity.ErrCanceled
		default:
		}
		if e := meter.Text(msg); e != nil {
			return e
		}
		return meter.Value(n)
	}
	path := filepath.Join(dir, "game.partial")
	tag := path + ".digest"
	if b, _ := os.ReadFile(tag); string(b) != a.Digest {
		if e := os.Remove(path); e != nil && !os.IsNotExist(e) {
			return e
		}
		if err = writeAtomic(tag, []byte(a.Digest)); err != nil {
			return err
		}
	}
	if err = download(releases+"download/desktop/"+a.Name, path, a, progress); err != nil {
		return err
	}
	if err = progress(88, "Checking game files"); err != nil {
		return err
	}
	parent := filepath.Dir(dest)
	if err = os.MkdirAll(parent, 0755); err != nil {
		return err
	}
	stage, err := os.MkdirTemp(parent, stagePattern)
	if err != nil {
		return err
	}
	defer os.RemoveAll(stage)
	if err = extract(path, stage); err != nil {
		return err
	}
	if runtime.GOOS != "darwin" {
		if err = os.Chmod(stage, 0755); err != nil {
			return err
		}
	}
	next := stage
	if runtime.GOOS == "darwin" {
		next = filepath.Join(stage, player)
	}
	if standalone {
		if err = copyTool(exe, helper(dir)); err != nil {
			return err
		}
	}
	if pid != 0 {
		if err = progress(95, "Ready. Quit Roadster Racing to finish."); err != nil {
			return err
		}
		if err = waitForGame(pid); err != nil {
			return err
		}
	}
	// It may also be open a second time, or while its downloaded setup runs.
	for {
		open, e := gameOpen(dest)
		if e != nil {
			return e
		}
		if !open {
			break
		}
		if err = progress(95, "Ready. Quit Roadster Racing to finish."); err != nil {
			return err
		}
		time.Sleep(time.Second)
	}
	if err = progress(98, "Installing"); err != nil {
		return err
	}
	data, err := json.Marshal(a)
	if err != nil {
		return err
	}
	err = replace(next, dest, old.Digest != "", func() error {
		if e := shortcut(dest); e != nil {
			return e
		}
		return writeAtomic(record, data)
	})
	if err != nil {
		return err
	}
	os.Remove(path)
	os.Remove(tag)
	if silent {
		return nil
	}
	meter.Close()
	if standalone {
		if err = trashSelf(exe); err != nil {
			zenity.Info("Installed. Please move the downloaded installer to Trash manually.", title)
		}
	}
	if zenity.Question("Roadster Racing is ready.", title, zenity.OKLabel("Play"), zenity.CancelLabel("Close")) == nil {
		return launch(dest)
	}
	return nil
}

const stagePattern = ".roadster-stage-*"

// Unpacked copies stay behind if setup is killed, for example by logging out while it
// waits for the game to close. Call this only while holding the lock.
func removeStages(parent string) {
	stages, _ := filepath.Glob(filepath.Join(parent, stagePattern))
	for _, stage := range stages {
		os.RemoveAll(stage)
	}
}

func copyTool(src, dst string) error {
	if runtime.GOOS == "darwin" {
		bundle := func(path string) string { return filepath.Dir(filepath.Dir(filepath.Dir(path))) }
		app := bundle(dst)
		temp, err := os.MkdirTemp(filepath.Dir(app), "helper-*")
		if err != nil {
			return err
		}
		defer os.RemoveAll(temp)
		next := filepath.Join(temp, "Setup.app")
		if err = exec.Command("/usr/bin/ditto", bundle(src), next).Run(); err != nil {
			return err
		}
		return replace(next, app, true, func() error { return nil })
	}
	in, err := os.Open(src)
	if err != nil {
		return err
	}
	defer in.Close()
	f, err := os.CreateTemp(filepath.Dir(dst), "helper-*")
	if err != nil {
		return err
	}
	defer os.Remove(f.Name())
	_, err = io.Copy(f, in)
	if e := errors.Join(err, f.Chmod(0700), f.Close()); e != nil {
		return e
	}
	return os.Rename(f.Name(), dst)
}

// Keep the previous installation until both the swap and registration succeed.
func replace(next, dest string, managed bool, register func() error) error {
	backup := ""
	if s, err := os.Lstat(dest); err == nil {
		if !managed || !s.IsDir() {
			return errors.New("refusing to overwrite unmanaged files")
		}
		dir, e := os.MkdirTemp(filepath.Dir(dest), ".roadster-backup-*")
		if e != nil {
			return e
		}
		defer os.Remove(dir)
		backup = filepath.Join(dir, "previous")
		if e = os.Rename(dest, backup); e != nil {
			return e
		}
	} else if !os.IsNotExist(err) {
		return err
	}
	err := os.Rename(next, dest)
	if err == nil {
		err = register()
		if err == nil {
			if backup != "" {
				os.RemoveAll(backup)
			}
			return nil
		}
		err = errors.Join(err, os.Rename(dest, next))
	}
	if backup != "" {
		err = errors.Join(err, os.Rename(backup, dest))
	}
	return err
}
