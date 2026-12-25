package main

import "golang.org/x/sys/windows"

func waitForGame(pid int) error {
	h, err := windows.OpenProcess(windows.SYNCHRONIZE, false, uint32(pid))
	if err == windows.ERROR_INVALID_PARAMETER {
		return nil
	}
	if err != nil {
		return err
	}
	defer windows.CloseHandle(h)
	_, err = windows.WaitForSingleObject(h, windows.INFINITE)
	return err
}

// Windows itself refuses to move the folder of a running game.
func gameOpen(string) (bool, error) {
	return false, nil
}
