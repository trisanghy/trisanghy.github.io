//go:build windows

package main

import (
	"bytes"
	"encoding/csv"
	"fmt"
	"os"
	"os/exec"
	"os/user"
	"path/filepath"
	"sort"
	"strings"
	"sync"
	"syscall"
	"unsafe"
)

var (
	advapi32DLL              = syscall.NewLazyDLL("advapi32.dll")
	shell32DLL               = syscall.NewLazyDLL("shell32.dll")
	procOpenProcessToken     = advapi32DLL.NewProc("OpenProcessToken")
	procGetTokenInformation  = advapi32DLL.NewProc("GetTokenInformation")
	procGetCurrentProcess    = kernel32DLL.NewProc("GetCurrentProcess")
	procShellExecuteW        = shell32DLL.NewProc("ShellExecuteW")
)

// IsElevated returns true when the current process runs with Administrator privileges.
func IsElevated() bool {
	var token syscall.Handle
	curProc, _, _ := procGetCurrentProcess.Call()
	r, _, _ := procOpenProcessToken.Call(curProc, 0x0008, uintptr(unsafe.Pointer(&token)))
	if r == 0 {
		return false
	}
	defer procCloseHandle.Call(uintptr(token))

	var elevation uint32
	var retLen uint32
	// TokenElevation = 20
	r, _, _ = procGetTokenInformation.Call(
		uintptr(token),
		20,
		uintptr(unsafe.Pointer(&elevation)),
		4,
		uintptr(unsafe.Pointer(&retLen)),
	)
	return r != 0 && elevation != 0
}

// RelaunchAsAdmin restarts the current executable elevated via UAC.
func RelaunchAsAdmin() error {
	exe, err := os.Executable()
	if err != nil {
		return err
	}
	verb, _ := syscall.UTF16PtrFromString("runas")
	file, _ := syscall.UTF16PtrFromString(exe)
	params, _ := syscall.UTF16PtrFromString("--no-elevate")
	r, _, _ := procShellExecuteW.Call(
		0,
		uintptr(unsafe.Pointer(verb)),
		uintptr(unsafe.Pointer(file)),
		uintptr(unsafe.Pointer(params)),
		0,
		1,
	)
	if r <= 32 {
		return fmt.Errorf("không thể khởi chạy với quyền Quản trị viên (mã %d)", r)
	}
	return nil
}

func isAccessDeniedError(msg string) bool {
	low := strings.ToLower(msg)
	return strings.Contains(low, "access is denied") ||
		strings.Contains(low, "từ chối truy cập") ||
		strings.Contains(low, "quyền quản trị") ||
		strings.Contains(low, "elevation")
}

// OpenTaskSchedulerMMC launches Windows Task Scheduler (taskschd.msc).
func OpenTaskSchedulerMMC() {
	verb, _ := syscall.UTF16PtrFromString("open")
	file, _ := syscall.UTF16PtrFromString("taskschd.msc")
	procShellExecuteW.Call(0, uintptr(unsafe.Pointer(verb)), uintptr(unsafe.Pointer(file)), 0, 0, 1)
}

func currentUserID() string {
	if u, err := user.Current(); err == nil && u.Username != "" {
		return u.Username
	}
	dom := os.Getenv("USERDOMAIN")
	usr := os.Getenv("USERNAME")
	if dom != "" && usr != "" {
		return dom + `\` + usr
	}
	return usr
}

func runSchtasks(args ...string) ([]byte, error) {
	cmd := exec.Command("schtasks.exe", args...)
	cmd.SysProcAttr = &syscall.SysProcAttr{HideWindow: true}
	var stdout, stderr bytes.Buffer
	cmd.Stdout = &stdout
	cmd.Stderr = &stderr
	err := cmd.Run()
	if err != nil {
		errMsg := strings.TrimSpace(DecodeTaskXMLText(stderr.Bytes()))
		if errMsg == "" {
			errMsg = strings.TrimSpace(DecodeTaskXMLText(stdout.Bytes()))
		}
		if errMsg != "" {
			return stdout.Bytes(), fmt.Errorf("%s", errMsg)
		}
		return stdout.Bytes(), err
	}
	return stdout.Bytes(), nil
}

type csvTaskMeta struct {
	Path    string
	NextRun string
	Status  string
}

// ListScheduledTasks queries Windows Task Scheduler directly.
// When includeAllRoot is false, returns only keyboard-backlight related tasks (including legacy & AutoSync).
// When includeAllRoot is true, returns all root-level non-Microsoft scheduled tasks so users can edit any existing task.
func ListScheduledTasks(includeAllRoot bool) ([]ScheduledTask, error) {
	out, err := runSchtasks("/Query", "/FO", "CSV", "/NH")
	if err != nil {
		return nil, fmt.Errorf("không thể đọc danh sách Task Scheduler: %w", err)
	}
	text := DecodeTaskXMLText(out)
	r := csv.NewReader(strings.NewReader(text))
	r.FieldsPerRecord = -1
	rows, err := r.ReadAll()
	if err != nil {
		return nil, fmt.Errorf("lỗi đọc dữ liệu Task Scheduler: %w", err)
	}

	seen := map[string]bool{}
	var metas []csvTaskMeta
	for _, row := range rows {
		if len(row) < 3 {
			continue
		}
		path := strings.TrimSpace(row[0])
		if path == "" || !strings.HasPrefix(path, `\`) {
			continue
		}
		// Skip system folders under \Microsoft\ unless specifically named KbdLight
		lowPath := strings.ToLower(path)
		if strings.HasPrefix(lowPath, `\microsoft\`) {
			continue
		}
		// Skip nested vendor subfolders unless they look like keyboard backlight tasks
		trimmed := strings.TrimPrefix(path, `\`)
		if strings.Contains(trimmed, `\`) {
			if !strings.Contains(lowPath, "kbdlight") && !strings.Contains(lowPath, "backlight") && !strings.Contains(lowPath, "xiaoxin") {
				continue
			}
		}
		if seen[lowPath] {
			continue
		}
		seen[lowPath] = true
		metas = append(metas, csvTaskMeta{
			Path:    path,
			NextRun: strings.TrimSpace(row[1]),
			Status:  strings.TrimSpace(row[2]),
		})
	}

	// Fetch XML for root-level candidate tasks concurrently (bounded semaphore).
	var (
		wg    sync.WaitGroup
		mu    sync.Mutex
		sem   = make(chan struct{}, 6)
		tasks = make([]ScheduledTask, 0, len(metas))
	)
	for _, meta := range metas {
		wg.Add(1)
		sem <- struct{}{}
		go func(m csvTaskMeta) {
			defer wg.Done()
			defer func() { <-sem }()

			xmlBytes, xErr := runSchtasks("/Query", "/TN", m.Path, "/XML", "ONE")
			var task ScheduledTask
			if xErr == nil && len(xmlBytes) > 0 {
				raw := DecodeTaskXMLText(xmlBytes)
				parsed, pErr := ParseTaskXML(m.Path, raw)
				if pErr == nil {
					task = parsed
				} else {
					task = ScheduledTask{
						Path:    m.Path,
						Name:    strings.TrimPrefix(m.Path, `\`),
						Enabled: !strings.EqualFold(m.Status, "Disabled"),
						Level:   LevelUnknown,
					}
					task.Level = InferLevelFromTask(task)
					task.Source = ClassifyTaskSource(task)
					if tr, ok := InferFallbackTriggerFromName(task.Name); ok {
						task.Triggers = []TriggerSpec{tr}
					}
				}
			} else {
				task = ScheduledTask{
					Path:    m.Path,
					Name:    strings.TrimPrefix(m.Path, `\`),
					Enabled: !strings.EqualFold(m.Status, "Disabled"),
					Level:   LevelUnknown,
				}
				task.Level = InferLevelFromTask(task)
				task.Source = ClassifyTaskSource(task)
				if tr, ok := InferFallbackTriggerFromName(task.Name); ok {
					task.Triggers = []TriggerSpec{tr}
				}
			}
			task.NextRun = m.NextRun
			task.State = m.Status
			if strings.EqualFold(m.Status, "Disabled") {
				task.Enabled = false
			}

			if includeAllRoot || IsKbdLightTask(task) {
				mu.Lock()
				tasks = append(tasks, task)
				mu.Unlock()
			}
		}(meta)
	}
	wg.Wait()

	sort.SliceStable(tasks, func(i, j int) bool {
		// Keep AutoSync separated (usually shown in dedicated card), sort schedules by earliest time then name.
		if tasks[i].Source != tasks[j].Source {
			if tasks[i].Source == SourceAutoSync {
				return false
			}
			if tasks[j].Source == SourceAutoSync {
				return true
			}
		}
		ti := earliestMinutes(tasks[i])
		tj := earliestMinutes(tasks[j])
		if ti != tj {
			return ti < tj
		}
		return strings.ToLower(tasks[i].Name) < strings.ToLower(tasks[j].Name)
	})
	return tasks, nil
}

func earliestMinutes(t ScheduledTask) int {
	cals := t.CalendarTriggers()
	if len(cals) == 0 {
		return 24*60 + 1
	}
	best := 24*60 + 1
	for _, c := range cals {
		m := c.Hour*60 + c.Minute
		if m < best {
			best = m
		}
	}
	return best
}

// SaveScheduledTask creates or updates a Task Scheduler task cleanly via UTF-16LE XML.
func SaveScheduledTask(req TaskEditRequest, existing *ScheduledTask) error {
	newName := SanitizeTaskName(req.NewName)
	if newName == "" {
		return fmt.Errorf("tên Task không được để trống")
	}
	if req.ExePath == "" {
		if exe, err := os.Executable(); err == nil {
			req.ExePath = exe
		}
	}
	if req.UserID == "" {
		req.UserID = currentUserID()
	}

	var xmlStr string
	var err error
	if !req.IsNew && existing != nil && existing.RawXML != "" {
		xmlStr, err = PatchExistingTaskXML(existing.RawXML, req)
	} else {
		xmlStr, err = BuildScheduleTaskXML(req)
	}
	if err != nil {
		return err
	}

	targetPath := newName
	if !strings.HasPrefix(targetPath, `\`) {
		targetPath = `\` + targetPath
	}

	if err := importTaskXML(targetPath, xmlStr); err != nil {
		return err
	}

	// If the user renamed an existing task, remove the old task name only after the new one succeeded.
	if !req.IsNew && req.OriginalPath != "" && !strings.EqualFold(req.OriginalPath, targetPath) {
		_, _ = runSchtasks("/Delete", "/TN", req.OriginalPath, "/F")
	}
	return nil
}

func importTaskXML(taskPath, xmlStr string) error {
	tmpFile, err := os.CreateTemp("", "xiaoxin-kbd-task-*.xml")
	if err != nil {
		return fmt.Errorf("không tạo được file XML tạm: %w", err)
	}
	tmpPath := tmpFile.Name()
	defer os.Remove(tmpPath)

	data := EncodeUTF16LEWithBOM(xmlStr)
	if _, err := tmpFile.Write(data); err != nil {
		tmpFile.Close()
		return err
	}
	if err := tmpFile.Close(); err != nil {
		return err
	}

	if _, err := runSchtasks("/Create", "/TN", taskPath, "/XML", tmpPath, "/F"); err != nil {
		return fmt.Errorf("Task Scheduler từ chối lưu '%s': %w", strings.TrimPrefix(taskPath, `\`), err)
	}
	return nil
}

// SetTaskEnabled toggles a Task Scheduler task between Enabled and Disabled.
func SetTaskEnabled(taskPath string, enable bool) error {
	flag := "/DISABLE"
	if enable {
		flag = "/ENABLE"
	}
	if _, err := runSchtasks("/Change", "/TN", taskPath, flag); err != nil {
		return fmt.Errorf("không thể đổi trạng thái '%s': %w", strings.TrimPrefix(taskPath, `\`), err)
	}
	return nil
}

// RunTaskNow triggers a Task Scheduler task immediately.
func RunTaskNow(taskPath string) error {
	if _, err := runSchtasks("/Run", "/TN", taskPath); err != nil {
		return fmt.Errorf("không thể chạy thử '%s': %w", strings.TrimPrefix(taskPath, `\`), err)
	}
	return nil
}

// DeleteScheduledTask deletes a task from Windows Task Scheduler.
func DeleteScheduledTask(taskPath string) error {
	if _, err := runSchtasks("/Delete", "/TN", taskPath, "/F"); err != nil {
		return fmt.Errorf("không thể xóa '%s': %w", strings.TrimPrefix(taskPath, `\`), err)
	}
	return nil
}

// EnsureAutoSyncTask creates or updates KbdLight_AutoSync to run this executable with --sync on Logon, Unlock, and Wake.
func EnsureAutoSyncTask(enable bool) error {
	exe, err := os.Executable()
	if err != nil {
		return fmt.Errorf("không xác định được đường dẫn file exe: %w", err)
	}
	exe, _ = filepath.Abs(exe)
	xmlStr := BuildAutoSyncTaskXML(exe, currentUserID(), enable, IsElevated())
	return importTaskXML(`\`+AutoSyncTask, xmlStr)
}
