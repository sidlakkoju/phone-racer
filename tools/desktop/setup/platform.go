package main

import (
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strconv"
	"strings"
)

func checkMac(app string) error {
	req := "anchor apple generic and identifier \"com.sidlakkoju.roadsterracing\" and certificate leaf[subject.OU] = \"P3X24UJSH2\""
	if err := exec.Command("/usr/bin/codesign", "--verify", "--deep", "--strict", "-R="+req, app).Run(); err != nil {
		return errors.New("Mac signature verification failed")
	}
	if err := exec.Command("/usr/sbin/spctl", "--assess", "--type", "execute", app).Run(); err != nil {
		return errors.New("Gatekeeper did not approve this game")
	}
	return nil
}

func destination() (string, error) {
	switch runtime.GOOS {
	case "darwin":
		return "/Applications/" + player, nil
	case "windows":
		base := os.Getenv("LOCALAPPDATA")
		if !filepath.IsAbs(base) {
			return "", errors.New("missing local app directory")
		}
		return filepath.Join(base, "Programs", name), nil
	default:
		home, err := os.UserHomeDir()
		return filepath.Join(home, ".local/share/roadster-racing"), err
	}
}

func powershell(script string, vars ...string) *exec.Cmd {
	bin := filepath.Join(os.Getenv("SystemRoot"), "System32", "WindowsPowerShell", "v1.0", "powershell.exe")
	cmd := exec.Command(bin, "-NoProfile", "-NonInteractive", "-Command", "$ErrorActionPreference='Stop'; "+script)
	cmd.Env = append(os.Environ(), vars...)
	return cmd
}
func shortcut(dest string) error {
	exe := filepath.Join(dest, player)
	switch runtime.GOOS {
	case "darwin":
		return nil
	case "windows":
		return powershell(`$s=(New-Object -ComObject WScript.Shell).CreateShortcut([IO.Path]::Combine([Environment]::GetFolderPath('Programs'),'Roadster Racing.lnk')); $s.TargetPath=$env:RR_GAME; $s.WorkingDirectory=[IO.Path]::GetDirectoryName($env:RR_GAME); $s.Save()`, "RR_GAME="+exe).Run()
	default:
		base := os.Getenv("XDG_DATA_HOME")
		if !filepath.IsAbs(base) {
			base = filepath.Dir(dest)
		}
		dir := filepath.Join(base, "applications")
		if err := os.MkdirAll(dir, 0755); err != nil {
			return err
		}
		if strings.ContainsAny(exe, "\n\r") {
			return errors.New("invalid application path")
		}
		quoted := strings.NewReplacer("\\", "\\\\\\\\", "%", "%%", "$", "\\\\$", "\"", "\\\\\"", "\x60", "\\\\\x60").Replace(exe)
		entry := fmt.Sprintf("[Desktop Entry]\nType=Application\nName=Roadster Racing\nExec=\"%s\"\nCategories=Game;SportsGame;\nTerminal=false\n", quoted)
		return os.WriteFile(filepath.Join(dir, "roadster-racing.desktop"), []byte(entry), 0644)
	}
}

func launch(dest string) error {
	if runtime.GOOS == "darwin" {
		return exec.Command("/usr/bin/open", dest).Run()
	}
	cmd := exec.Command(filepath.Join(dest, player))
	cmd.Dir = dest
	return cmd.Start()
}

// Only the currently running, standalone installer may be trashed.
func trashSelf(exe string) error {
	switch runtime.GOOS {
	case "darwin":
		app := filepath.Dir(filepath.Dir(filepath.Dir(exe)))
		if !strings.HasSuffix(app, ".app") || strings.Contains(app, "/AppTranslocation/") {
			return errors.New("installer is mounted read-only")
		}
		return exec.Command("/usr/bin/osascript", "-e", `on run argv
tell application "Finder" to delete (POSIX file (item 1 of argv) as alias)
end run`, app).Run()
	case "windows":
		return powershell(`Wait-Process -Id $env:RR_PID -ErrorAction SilentlyContinue; Add-Type -AssemblyName Microsoft.VisualBasic; [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile($env:RR_SETUP,'OnlyErrorDialogs','SendToRecycleBin')`, "RR_PID="+strconv.Itoa(os.Getpid()), "RR_SETUP="+exe).Start()
	default:
		return exec.Command("gio", "trash", "--", exe).Run()
	}
}
