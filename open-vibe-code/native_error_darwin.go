//go:build darwin && cgo

package main
import "os/exec"
func nativeErrorDialog(s string){_ = exec.Command("osascript","-e","on run argv\n display alert \"Open Vibe Code\" message (item 1 of argv) as critical\nend run",s).Run()}
