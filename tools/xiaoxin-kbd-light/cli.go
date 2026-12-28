package main

import (
	"fmt"
	"os"
	"strconv"
	"strings"
	"time"
)

// RunCLI handles headless command-line invocations (used by Windows Task Scheduler tasks and terminal users).
// Returns (handled, exitCode). When handled is false, the caller should launch the GUI.
func RunCLI(args []string) (bool, int) {
	if len(args) == 0 {
		return false, 0
	}

	recheckMs := 1800
	cmd := ""
	levelArg := ""

	for i := 0; i < len(args); i++ {
		a := strings.TrimSpace(args[i])
		low := strings.ToLower(a)
		switch low {
		case "-h", "--help", "/?", "/help":
			printCLIUsage()
			return true, 0
		case "--version", "-v":
			fmt.Printf("%s v%s\n", AppName, AppVersion)
			return true, 0
		case "--status", "/status":
			cmd = "status"
		case "--list", "/list":
			cmd = "list"
		case "--sync", "/sync":
			cmd = "sync"
		case "--set", "-set", "/set", "--level", "-level":
			cmd = "set"
			if i+1 < len(args) {
				i++
				levelArg = args[i]
			}
		case "--recheck-ms":
			if i+1 < len(args) {
				i++
				if n, err := strconv.Atoi(args[i]); err == nil && n >= 0 && n <= 15000 {
					recheckMs = n
				}
			}
		default:
			if strings.HasPrefix(low, "--set=") {
				cmd = "set"
				levelArg = a[len("--set="):]
			} else if strings.HasPrefix(low, "--level=") {
				cmd = "set"
				levelArg = a[len("--level="):]
			} else if cmd == "" {
				// Allow bare level argument like `XiaoxinKbdLight.exe low`
				if _, ok := ParseLevel(a); ok {
					cmd = "set"
					levelArg = a
				}
			}
		}
	}

	if cmd == "" {
		return false, 0
	}

	switch cmd {
	case "status":
		st := ProbeHardware()
		if !st.Available {
			fmt.Fprintf(os.Stderr, "Driver: %s | Error: %s\n", st.DriverName, st.Message)
			return true, 1
		}
		fmt.Printf("Driver: %s | Level: %s (%d) | Max: %d | Auto: %v\n",
			st.DriverName, st.CurrentLevel.LongLabelVI(), st.CurrentLevel, st.MaxLevel, st.AutoSupported)
		return true, 0

	case "set":
		lv, ok := ParseLevel(levelArg)
		if !ok {
			fmt.Fprintf(os.Stderr, "Mức đèn không hợp lệ: %q (chọn off, low, high, auto)\n", levelArg)
			return true, 2
		}
		if err := SetBacklightLevel(lv); err != nil {
			fmt.Fprintf(os.Stderr, "Lỗi đặt đèn bàn phím: %v\n", err)
			return true, 1
		}
		return true, 0

	case "sync":
		tasks, err := ListScheduledTasks(false)
		if err != nil {
			fmt.Fprintf(os.Stderr, "Lỗi đọc lịch Task Scheduler: %v\n", err)
			return true, 1
		}
		lv, matched, ok := ResolveActiveLevelAt(tasks, time.Now())
		if !ok {
			return true, 0
		}
		if err := SetBacklightLevel(lv); err != nil {
			fmt.Fprintf(os.Stderr, "Lỗi đồng bộ mức %s (%s): %v\n", lv.Key(), matched, err)
			return true, 1
		}
		// Lenovo Xiaoxin firmware occasionally resets keyboard backlight 1-2s after wake/logon.
		// Perform one lightweight verification pass, then exit with zero lingering RAM footprint.
		if recheckMs > 0 {
			time.Sleep(time.Duration(recheckMs) * time.Millisecond)
			st := ProbeHardware()
			if st.Available && st.CurrentLevel != lv {
				_ = SetBacklightLevel(lv)
			}
		}
		return true, 0

	case "list":
		tasks, err := ListScheduledTasks(false)
		if err != nil {
			fmt.Fprintf(os.Stderr, "Lỗi đọc Task Scheduler: %v\n", err)
			return true, 1
		}
		for _, t := range tasks {
			state := "Bật"
			if !t.Enabled {
				state = "Tắt"
			}
			fmt.Printf("%-28s | %-14s | %-10s | %-12s | %s\n",
				t.Name, t.PrimaryTimeLabel(), t.Level.LabelVI(), t.Source.LabelVI(), state)
		}
		return true, 0
	}

	return false, 0
}

func printCLIUsage() {
	fmt.Printf(`%s v%s — Điều khiển & lên lịch đèn bàn phím Lenovo Xiaoxin 14 Pro

Cách dùng:
  XiaoxinKbdLight.exe                  Mở giao diện quản lý
  XiaoxinKbdLight.exe --set <level>    Đặt mức đèn ngay (off | low | high | auto | 0..3)
  XiaoxinKbdLight.exe --sync           Đồng bộ mức đèn theo lịch Task Scheduler hiện tại
  XiaoxinKbdLight.exe --status         Kiểm tra driver EnergyDrv và mức đèn hiện tại
  XiaoxinKbdLight.exe --list           Liệt kê các lịch đèn bàn phím trong Task Scheduler
`, AppDisplayName, AppVersion)
}
