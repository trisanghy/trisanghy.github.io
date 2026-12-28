//go:build !windows

package main

import (
	"fmt"
	"os"
)

func main() {
	if handled, code := RunCLI(os.Args[1:]); handled {
		os.Exit(code)
	}
	fmt.Println("Xiaoxin Keyboard Light chỉ chạy giao diện trên Windows (Lenovo Xiaoxin 14 Pro).")
}
