package main

import (
	"os/exec"
	"strconv"
	"syscall"
)

func prepare(c *exec.Cmd) {
	c.SysProcAttr = &syscall.SysProcAttr{HideWindow: true, CreationFlags: 0x08000000}
}
func killTree(c *exec.Cmd) {
	if c.Process != nil {
		p := exec.Command("taskkill.exe", "/PID", strconv.Itoa(c.Process.Pid), "/T", "/F")
		prepare(p)
		_ = p.Run()
		_ = c.Process.Kill()
	}
}
