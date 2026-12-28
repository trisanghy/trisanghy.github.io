//go:build windows

package main

import "os"

func main() {
	if handled, code := RunCLI(os.Args[1:]); handled {
		os.Exit(code)
	}
	os.Exit(runGUI())
}
