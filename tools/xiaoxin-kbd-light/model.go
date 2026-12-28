package main

import (
	"fmt"
	"strings"
	"time"
)

const (
	AppName        = "Xiaoxin Keyboard Light"
	AppDisplayName = "Đèn Bàn Phím Xiaoxin"
	AppVersion     = "1.0.1"
	AutoSyncTask   = "KbdLight_AutoSync"
)

// Level represents Lenovo keyboard backlight brightness modes.
type Level int

const (
	LevelUnknown Level = -1
	LevelOff     Level = 0
	LevelLow     Level = 1
	LevelHigh    Level = 2
	LevelAuto    Level = 3
)

func (l Level) Valid() bool {
	return l >= LevelOff && l <= LevelAuto
}

func (l Level) Key() string {
	switch l {
	case LevelOff:
		return "off"
	case LevelLow:
		return "low"
	case LevelHigh:
		return "high"
	case LevelAuto:
		return "auto"
	default:
		return "unknown"
	}
}

func (l Level) TaskToken() string {
	switch l {
	case LevelOff:
		return "Off"
	case LevelLow:
		return "Low"
	case LevelHigh:
		return "High"
	case LevelAuto:
		return "Auto"
	default:
		return "Custom"
	}
}

func (l Level) LabelVI() string {
	switch l {
	case LevelOff:
		return "Tắt"
	case LevelLow:
		return "Thấp"
	case LevelHigh:
		return "Cao"
	case LevelAuto:
		return "Tự động"
	default:
		return "Tùy chỉnh"
	}
}

func (l Level) LongLabelVI() string {
	switch l {
	case LevelOff:
		return "Tắt (Off)"
	case LevelLow:
		return "Thấp (Low)"
	case LevelHigh:
		return "Cao (High)"
	case LevelAuto:
		return "Tự động (Auto)"
	default:
		return "Tùy chỉnh"
	}
}

func ParseLevel(raw string) (Level, bool) {
	s := strings.ToLower(strings.TrimSpace(raw))
	s = strings.Trim(s, `"'`)
	switch s {
	case "0", "off", "tat", "tắt", "0x00033", "0x33", "0x00023", "0x23", "0x00013", "0x13":
		return LevelOff, true
	case "1", "low", "thap", "thấp", "dim", "0x10033", "0x00010033", "0x10023", "0x00010023", "0x10013":
		return LevelLow, true
	case "2", "high", "cao", "bright", "max", "0x20033", "0x00020033", "0x20023", "0x00020023":
		return LevelHigh, true
	case "3", "auto", "tudong", "tự động", "0x30033", "0x00030033":
		return LevelAuto, true
	default:
		return LevelUnknown, false
	}
}

// Weekday bitmask constants (Mon=bit0 .. Sun=bit6).
const (
	DayMon uint8 = 1 << iota
	DayTue
	DayWed
	DayThu
	DayFri
	DaySat
	DaySun
	DaysAll uint8 = DayMon | DayTue | DayWed | DayThu | DayFri | DaySat | DaySun
)

var dayShortVI = [7]string{"T2", "T3", "T4", "T5", "T6", "T7", "CN"}

func WeekdayToMask(wd time.Weekday) uint8 {
	switch wd {
	case time.Monday:
		return DayMon
	case time.Tuesday:
		return DayTue
	case time.Wednesday:
		return DayWed
	case time.Thursday:
		return DayThu
	case time.Friday:
		return DayFri
	case time.Saturday:
		return DaySat
	case time.Sunday:
		return DaySun
	default:
		return 0
	}
}

func FormatDaysMaskVI(mask uint8) string {
	if mask == 0 || mask == DaysAll {
		return "Hằng ngày"
	}
	if mask == (DayMon | DayTue | DayWed | DayThu | DayFri) {
		return "Thứ 2 – Thứ 6"
	}
	if mask == (DaySat | DaySun) {
		return "Cuối tuần (T7, CN)"
	}
	var parts []string
	for i := 0; i < 7; i++ {
		if mask&(1<<uint(i)) != 0 {
			parts = append(parts, dayShortVI[i])
		}
	}
	return strings.Join(parts, ", ")
}

// TriggerSpec describes a trigger extracted from a Windows Scheduled Task.
type TriggerSpec struct {
	Index            int
	Kind             string // "daily", "weekly", "logon", "unlock", "event", "boot", "other"
	Hour             int
	Minute           int
	DaysMask         uint8 // DaysAll for daily
	Enabled          bool
	RawStartBoundary string
	Summary          string
}

func (t TriggerSpec) IsCalendar() bool {
	return t.Kind == "daily" || t.Kind == "weekly"
}

func (t TriggerSpec) TimeString() string {
	return fmt.Sprintf("%02d:%02d", t.Hour, t.Minute)
}

// TaskSource classifies where a Task Scheduler task came from.
type TaskSource string

const (
	SourceApp      TaskSource = "app"
	SourceLegacy   TaskSource = "legacy"
	SourceAutoSync TaskSource = "autosync"
	SourceOther    TaskSource = "other"
)

func (s TaskSource) LabelVI() string {
	switch s {
	case SourceApp:
		return "Lịch ứng dụng"
	case SourceLegacy:
		return "Lịch cũ"
	case SourceAutoSync:
		return "Tự đồng bộ"
	default:
		return "Task có sẵn"
	}
}

// ScheduledTask represents a Windows Task Scheduler task managed or inspected by this app.
type ScheduledTask struct {
	Name        string
	Path        string // e.g. \KbdLight_1800_Low
	Enabled     bool
	State       string // Ready, Running, Disabled, Queued
	Source      TaskSource
	Level       Level
	Triggers    []TriggerSpec
	Command     string
	Arguments   string
	Description string
	LastRun     string
	NextRun     string
	RunLevel    string // LeastPrivilege or HighestAvailable
	RawXML      string
}

func (t ScheduledTask) CalendarTriggers() []TriggerSpec {
	var out []TriggerSpec
	for _, tr := range t.Triggers {
		if tr.IsCalendar() {
			out = append(out, tr)
		}
	}
	return out
}

func (t ScheduledTask) PrimaryTimeLabel() string {
	cals := t.CalendarTriggers()
	if len(cals) == 0 {
		for _, tr := range t.Triggers {
			switch tr.Kind {
			case "logon":
				return "Đăng nhập"
			case "unlock":
				return "Mở khóa"
			case "boot":
				return "Khởi động"
			case "event":
				return "Sự kiện"
			}
		}
		return "--:--"
	}
	if len(cals) == 1 {
		return cals[0].TimeString()
	}
	if len(cals) == 2 {
		return cals[0].TimeString() + " · " + cals[1].TimeString()
	}
	return fmt.Sprintf("%s +%d", cals[0].TimeString(), len(cals)-1)
}

func (t ScheduledTask) RepeatLabelVI() string {
	cals := t.CalendarTriggers()
	if len(cals) == 0 {
		if len(t.Triggers) > 0 && t.Triggers[0].Summary != "" {
			return t.Triggers[0].Summary
		}
		return "Theo sự kiện"
	}
	if len(cals) > 1 {
		var times []string
		for _, c := range cals {
			times = append(times, c.TimeString())
		}
		return fmt.Sprintf("%d khung giờ (%s)", len(cals), strings.Join(times, ", "))
	}
	return FormatDaysMaskVI(cals[0].DaysMask)
}

// TaskEditRequest carries user edits from the UI editor into Task Scheduler XML.
type TaskEditRequest struct {
	IsNew             bool
	OriginalPath      string
	NewName           string
	Level             Level
	Enabled           bool
	Triggers          []TriggerSpec // calendar triggers to write
	UseAppAction      bool          // true => execute this exe with --set <level>; false => preserve/edit existing Command+Arguments
	CustomCommand     string
	CustomArguments   string
	Description       string
	HighestPrivileges bool
	ExePath           string
	UserID            string
}

// DriverStatus holds live status from \\.\EnergyDrv (or \\.\IBMPmDrv fallback).
type DriverStatus struct {
	DriverName    string // "EnergyDrv", "IBMPmDrv", ""
	Available     bool
	AccessDenied  bool
	Unsupported   bool
	CurrentLevel  Level
	MaxLevel      int // 1, 2, or 3
	AutoSupported bool
	RawCap        uint32
	RawStatus     uint32
	Message       string
}

func SuggestTaskName(hour, minute int, level Level) string {
	return fmt.Sprintf("KbdLight_%02d%02d_%s", hour, minute, level.TaskToken())
}

func SanitizeTaskName(name string) string {
	name = strings.TrimSpace(name)
	name = strings.TrimLeft(name, `\`)
	replacer := strings.NewReplacer(
		"/", "_",
		":", "_",
		"*", "_",
		"?", "_",
		"\"", "",
		"<", "_",
		">", "_",
		"|", "_",
	)
	return strings.TrimSpace(replacer.Replace(name))
}
