//go:build windows

package main

import (
	"os"
	"strings"
)

func hasFlag(args []string, target string) bool {
	for _, a := range args {
		if strings.EqualFold(strings.TrimSpace(a), target) {
			return true
		}
	}
	return false
}

func main() {
	args := os.Args[1:]
	if handled, code := RunCLI(args); handled {
		os.Exit(code)
	}
	// GUI manages Windows Task Scheduler (including existing Admin-owned tasks like KbdLight_* / AutoKbdLight).
	// Automatically request elevation once on startup; if user declines UAC, continue gracefully in standard mode.
	if !IsElevated() && !hasFlag(args, "--no-elevate") {
		if err := RelaunchAsAdmin(); err == nil {
			os.Exit(0)
		}
	}
	os.Exit(runGUI())
}
