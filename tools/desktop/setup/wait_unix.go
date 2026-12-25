//go:build !windows

package main

import (
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strings"
	"syscall"
	"time"
)

func waitForGame(pid int) error {
	for {
		err := syscall.Kill(pid, 0)
		if err == syscall.ESRCH {
			return nil
		}
		if err != nil {
			return err
		}
		time.Sleep(time.Second)
	}
}

// Whether any program inside the installed game is running.
func gameOpen(dest string) (bool, error) {
	var programs []string
	if runtime.GOOS == "darwin" {
		out, err := exec.Command("/bin/ps", "-axo", "comm=").Output()
		if err != nil {
			return false, err
		}
		programs = strings.Split(string(out), "\n")
	} else {
		links, err := filepath.Glob("/proc/[0-9]*/exe")
		if err != nil {
			return false, err
		}
		for _, link := range links {
			// Other users' programs can't be read, and some end meanwhile.
			if program, err := os.Readlink(link); err == nil {
				programs = append(programs, program)
			}
		}
	}
	folders := []string{dest}
	if resolved, err := filepath.EvalSymlinks(dest); err == nil {
		folders = append(folders, resolved)
	}
	for _, program := range programs {
		for _, folder := range folders {
			if strings.HasPrefix(program, folder+string(filepath.Separator)) {
				return true, nil
			}
		}
	}
	return false, nil
}
