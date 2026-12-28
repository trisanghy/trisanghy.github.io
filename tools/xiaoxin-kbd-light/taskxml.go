package main

import (
	"bytes"
	"encoding/binary"
	"encoding/xml"
	"fmt"
	"io"
	"regexp"
	"sort"
	"strconv"
	"strings"
	"time"
	"unicode/utf16"
)

// DecodeTaskXMLText decodes UTF-16LE/UTF-16BE (with BOM) or UTF-8 task XML returned by schtasks.exe.
func DecodeTaskXMLText(data []byte) string {
	if len(data) >= 2 && data[0] == 0xFF && data[1] == 0xFE {
		u16 := make([]uint16, (len(data)-2)/2)
		for i := range u16 {
			u16[i] = binary.LittleEndian.Uint16(data[2+i*2:])
		}
		return string(utf16.Decode(u16))
	}
	if len(data) >= 2 && data[0] == 0xFE && data[1] == 0xFF {
		u16 := make([]uint16, (len(data)-2)/2)
		for i := range u16 {
			u16[i] = binary.BigEndian.Uint16(data[2+i*2:])
		}
		return string(utf16.Decode(u16))
	}
	if len(data) >= 3 && data[0] == 0xEF && data[1] == 0xBB && data[2] == 0xBF {
		return string(data[3:])
	}
	return string(data)
}

// EncodeUTF16LEWithBOM encodes XML as UTF-16LE with BOM, the native format for Windows Task Scheduler XML.
func EncodeUTF16LEWithBOM(s string) []byte {
	s = strings.ReplaceAll(s, "\r\n", "\n")
	s = strings.ReplaceAll(s, "\n", "\r\n")
	u16 := utf16.Encode([]rune(s))
	buf := make([]byte, 2+len(u16)*2)
	buf[0] = 0xFF
	buf[1] = 0xFE
	for i, v := range u16 {
		binary.LittleEndian.PutUint16(buf[2+i*2:], v)
	}
	return buf
}

// XML structs for parsing Windows Task Scheduler 1.2/1.3/1.4 exports.
type xmlTask struct {
	RegistrationInfo xmlRegInfo    `xml:"RegistrationInfo"`
	Triggers         xmlTriggers   `xml:"Triggers"`
	Principals       xmlPrincipals `xml:"Principals"`
	Settings         xmlSettings   `xml:"Settings"`
	Actions          xmlActions    `xml:"Actions"`
}

type xmlRegInfo struct {
	Author      string `xml:"Author"`
	Description string `xml:"Description"`
	URI         string `xml:"URI"`
}

type xmlPrincipals struct {
	Principal []xmlPrincipal `xml:"Principal"`
}

type xmlPrincipal struct {
	ID        string `xml:"id,attr"`
	UserId    string `xml:"UserId"`
	LogonType string `xml:"LogonType"`
	RunLevel  string `xml:"RunLevel"`
}

type xmlSettings struct {
	Enabled string `xml:"Enabled"`
}

type xmlActions struct {
	Exec []xmlExec `xml:"Exec"`
}

type xmlExec struct {
	Command          string `xml:"Command"`
	Arguments        string `xml:"Arguments"`
	WorkingDirectory string `xml:"WorkingDirectory"`
}

type xmlTriggers struct {
	CalendarTriggers      []xmlCalendarTrigger      `xml:"CalendarTrigger"`
	TimeTriggers          []xmlTimeTrigger          `xml:"TimeTrigger"`
	LogonTriggers         []xmlSimpleTrigger        `xml:"LogonTrigger"`
	BootTriggers          []xmlSimpleTrigger        `xml:"BootTrigger"`
	SessionStateTriggers  []xmlSessionStateTrigger  `xml:"SessionStateChangeTrigger"`
	EventTriggers         []xmlEventTrigger         `xml:"EventTrigger"`
}

type xmlCalendarTrigger struct {
	StartBoundary  string             `xml:"StartBoundary"`
	Enabled        string             `xml:"Enabled"`
	ScheduleByDay  *xmlScheduleByDay  `xml:"ScheduleByDay"`
	ScheduleByWeek *xmlScheduleByWeek `xml:"ScheduleByWeek"`
}

type xmlTimeTrigger struct {
	StartBoundary string `xml:"StartBoundary"`
	Enabled       string `xml:"Enabled"`
}

type xmlSimpleTrigger struct {
	Enabled string `xml:"Enabled"`
	Delay   string `xml:"Delay"`
}

type xmlSessionStateTrigger struct {
	Enabled     string `xml:"Enabled"`
	StateChange string `xml:"StateChange"`
	Delay       string `xml:"Delay"`
}

type xmlEventTrigger struct {
	Enabled      string `xml:"Enabled"`
	Subscription string `xml:"Subscription"`
	Delay        string `xml:"Delay"`
}

type xmlScheduleByDay struct {
	DaysInterval int `xml:"DaysInterval"`
}

type xmlScheduleByWeek struct {
	WeeksInterval int           `xml:"WeeksInterval"`
	DaysOfWeek    xmlDaysOfWeek `xml:"DaysOfWeek"`
}

type xmlDaysOfWeek struct {
	Monday    *struct{} `xml:"Monday"`
	Tuesday   *struct{} `xml:"Tuesday"`
	Wednesday *struct{} `xml:"Wednesday"`
	Thursday  *struct{} `xml:"Thursday"`
	Friday    *struct{} `xml:"Friday"`
	Saturday  *struct{} `xml:"Saturday"`
	Sunday    *struct{} `xml:"Sunday"`
}

func normalizeXMLDeclaration(s string) string {
	// Go's encoding/xml rejects encoding="UTF-16" once decoded to UTF-8 string.
	re := regexp.MustCompile(`(?i)<\?xml[^>]*\?>`)
	return re.ReplaceAllString(s, `<?xml version="1.0" encoding="UTF-8"?>`)
}

// ParseTaskXML parses Windows Task Scheduler XML into a ScheduledTask.
func ParseTaskXML(taskPath, rawXML string) (ScheduledTask, error) {
	cleaned := strings.TrimSpace(rawXML)
	t := ScheduledTask{
		Path:     taskPath,
		Name:     strings.TrimPrefix(taskPath, `\`),
		Enabled:  true,
		Level:    LevelUnknown,
		RawXML:   cleaned,
		RunLevel: "LeastPrivilege",
	}
	if cleaned == "" {
		return t, fmt.Errorf("empty task XML")
	}

	norm := normalizeXMLDeclaration(cleaned)
	dec := xml.NewDecoder(strings.NewReader(norm))
	dec.CharsetReader = func(charset string, input io.Reader) (io.Reader, error) {
		return input, nil
	}

	var xt xmlTask
	if err := dec.Decode(&xt); err != nil {
		return t, fmt.Errorf("parse task XML (%s): %w", taskPath, err)
	}

	if xt.RegistrationInfo.URI != "" && t.Path == "" {
		t.Path = xt.RegistrationInfo.URI
		t.Name = strings.TrimPrefix(t.Path, `\`)
	}
	t.Description = strings.TrimSpace(xt.RegistrationInfo.Description)
	if strings.EqualFold(strings.TrimSpace(xt.Settings.Enabled), "false") {
		t.Enabled = false
	}
	if len(xt.Principals.Principal) > 0 && xt.Principals.Principal[0].RunLevel != "" {
		t.RunLevel = strings.TrimSpace(xt.Principals.Principal[0].RunLevel)
	}
	if len(xt.Actions.Exec) > 0 {
		t.Command = strings.TrimSpace(xt.Actions.Exec[0].Command)
		t.Arguments = strings.TrimSpace(xt.Actions.Exec[0].Arguments)
	}

	idx := 0
	for _, ct := range xt.Triggers.CalendarTriggers {
		h, m, ok := parseStartBoundaryHM(ct.StartBoundary)
		if !ok {
			continue
		}
		enabled := !strings.EqualFold(strings.TrimSpace(ct.Enabled), "false")
		kind := "daily"
		mask := DaysAll
		if ct.ScheduleByWeek != nil {
			kind = "weekly"
			mask = parseDaysOfWeek(ct.ScheduleByWeek.DaysOfWeek)
			if mask == 0 {
				mask = DaysAll
			}
		}
		t.Triggers = append(t.Triggers, TriggerSpec{
			Index:            idx,
			Kind:             kind,
			Hour:             h,
			Minute:           m,
			DaysMask:         mask,
			Enabled:          enabled,
			RawStartBoundary: ct.StartBoundary,
			Summary:          fmt.Sprintf("%02d:%02d (%s)", h, m, FormatDaysMaskVI(mask)),
		})
		idx++
	}
	for _, tt := range xt.Triggers.TimeTriggers {
		h, m, ok := parseStartBoundaryHM(tt.StartBoundary)
		if !ok {
			continue
		}
		enabled := !strings.EqualFold(strings.TrimSpace(tt.Enabled), "false")
		t.Triggers = append(t.Triggers, TriggerSpec{
			Index:            idx,
			Kind:             "daily",
			Hour:             h,
			Minute:           m,
			DaysMask:         DaysAll,
			Enabled:          enabled,
			RawStartBoundary: tt.StartBoundary,
			Summary:          fmt.Sprintf("%02d:%02d", h, m),
		})
		idx++
	}
	for _, lt := range xt.Triggers.LogonTriggers {
		t.Triggers = append(t.Triggers, TriggerSpec{
			Index:   idx,
			Kind:    "logon",
			Enabled: !strings.EqualFold(strings.TrimSpace(lt.Enabled), "false"),
			Summary: "Khi đăng nhập",
		})
		idx++
	}
	for _, st := range xt.Triggers.SessionStateTriggers {
		sum := "Mở khóa màn hình"
		if st.StateChange != "" && !strings.EqualFold(st.StateChange, "SessionUnlock") {
			sum = st.StateChange
		}
		t.Triggers = append(t.Triggers, TriggerSpec{
			Index:   idx,
			Kind:    "unlock",
			Enabled: !strings.EqualFold(strings.TrimSpace(st.Enabled), "false"),
			Summary: sum,
		})
		idx++
	}
	for _, et := range xt.Triggers.EventTriggers {
		sum := "Sự kiện hệ thống"
		if strings.Contains(et.Subscription, "Power-Troubleshooter") || strings.Contains(et.Subscription, "EventID=1") || strings.Contains(et.Subscription, "EventID=507") {
			sum = "Khi thức dậy từ Sleep"
		}
		t.Triggers = append(t.Triggers, TriggerSpec{
			Index:   idx,
			Kind:    "event",
			Enabled: !strings.EqualFold(strings.TrimSpace(et.Enabled), "false"),
			Summary: sum,
		})
		idx++
	}
	for _, bt := range xt.Triggers.BootTriggers {
		t.Triggers = append(t.Triggers, TriggerSpec{
			Index:   idx,
			Kind:    "boot",
			Enabled: !strings.EqualFold(strings.TrimSpace(bt.Enabled), "false"),
			Summary: "Khi khởi động máy",
		})
		idx++
	}

	t.Level = InferLevelFromTask(t)
	t.Source = ClassifyTaskSource(t)
	return t, nil
}

func parseStartBoundaryHM(sb string) (int, int, bool) {
	sb = strings.TrimSpace(sb)
	if sb == "" {
		return 0, 0, false
	}
	if i := strings.IndexByte(sb, 'T'); i >= 0 && len(sb) >= i+6 {
		part := sb[i+1:]
		h, err1 := strconv.Atoi(part[0:2])
		m, err2 := strconv.Atoi(part[3:5])
		if err1 == nil && err2 == nil && h >= 0 && h <= 23 && m >= 0 && m <= 59 {
			return h, m, true
		}
	}
	return 0, 0, false
}

func parseDaysOfWeek(d xmlDaysOfWeek) uint8 {
	var m uint8
	if d.Monday != nil {
		m |= DayMon
	}
	if d.Tuesday != nil {
		m |= DayTue
	}
	if d.Wednesday != nil {
		m |= DayWed
	}
	if d.Thursday != nil {
		m |= DayThu
	}
	if d.Friday != nil {
		m |= DayFri
	}
	if d.Saturday != nil {
		m |= DaySat
	}
	if d.Sunday != nil {
		m |= DaySun
	}
	return m
}

var (
	reArgSet   = regexp.MustCompile(`(?i)(?:--set|-set|-level|--level|/set)\s+["']?([a-z0-9_x]+)["']?`)
	reHexCode  = regexp.MustCompile(`(?i)\b0x0*([0-3])00[123]3\b`)
	reNameTail = regexp.MustCompile(`(?i)[_\-\s](off|low|high|auto|tat|thap|cao)\b`)
	reNameTime = regexp.MustCompile(`(?:^|[_\-\s])([01]\d|2[0-3]):?([0-5]\d)(?:$|[_\-\s])`)
)

// InferFallbackTriggerFromName parses a HH:mm fallback trigger from names like KbdLight_1800_Low
// when Task Scheduler XML cannot be read without Administrator privileges.
func InferFallbackTriggerFromName(name string) (TriggerSpec, bool) {
	m := reNameTime.FindStringSubmatch(name)
	if len(m) != 3 {
		return TriggerSpec{}, false
	}
	h, err1 := strconv.Atoi(m[1])
	min, err2 := strconv.Atoi(m[2])
	if err1 != nil || err2 != nil {
		return TriggerSpec{}, false
	}
	return TriggerSpec{
		Index:    0,
		Kind:     "daily",
		Hour:     h,
		Minute:   min,
		DaysMask: DaysAll,
		Enabled:  true,
		Summary:  fmt.Sprintf("%02d:%02d (ước lượng từ tên Task)", h, min),
	}, true
}

// InferLevelFromTask attempts to determine the backlight level from arguments, task name, or command.
func InferLevelFromTask(t ScheduledTask) Level {
	if m := reArgSet.FindStringSubmatch(t.Arguments); len(m) == 2 {
		if lv, ok := ParseLevel(m[1]); ok {
			return lv
		}
	}
	if m := reHexCode.FindStringSubmatch(t.Arguments + " " + t.Command); len(m) == 2 {
		if lv, ok := ParseLevel(m[1]); ok {
			return lv
		}
	}
	if m := reNameTail.FindStringSubmatch(t.Name); len(m) == 2 {
		if lv, ok := ParseLevel(m[1]); ok {
			return lv
		}
	}
	// Check standalone trailing token in arguments (e.g. `set_kbd.ps1 Low` or `kbd.exe 1`)
	fields := strings.Fields(t.Arguments)
	for i := len(fields) - 1; i >= 0; i-- {
		tok := strings.Trim(fields[i], `"'`)
		if lv, ok := ParseLevel(tok); ok {
			return lv
		}
	}
	return LevelUnknown
}

// ClassifyTaskSource distinguishes tasks managed by this app, legacy keyboard tasks, AutoSync, and unrelated tasks.
func ClassifyTaskSource(t ScheduledTask) TaskSource {
	nameLow := strings.ToLower(t.Name)
	cmdLow := strings.ToLower(t.Command)
	argLow := strings.ToLower(t.Arguments)
	descLow := strings.ToLower(t.Description)

	if nameLow == strings.ToLower(AutoSyncTask) || strings.Contains(argLow, "--sync") {
		return SourceAutoSync
	}
	if strings.Contains(cmdLow, "xiaoxinkbdlight") || strings.Contains(descLow, "xiaoxin keyboard light") {
		return SourceApp
	}
	if strings.HasPrefix(nameLow, "kbdlight_") ||
		strings.HasPrefix(nameLow, "autokbdlight") ||
		strings.HasPrefix(nameLow, "xiaoxinkbd") ||
		strings.Contains(nameLow, "kbdlight") ||
		strings.Contains(nameLow, "backlight") ||
		strings.Contains(cmdLow, "kbdlight") ||
		strings.Contains(argLow, "kbdlight") ||
		strings.Contains(argLow, "energydrv") ||
		strings.Contains(argLow, "0x83102144") ||
		strings.Contains(descLow, "đèn bàn phím") ||
		strings.Contains(descLow, "keyboard backlight") {
		return SourceLegacy
	}
	return SourceOther
}

func IsKbdLightTask(t ScheduledTask) bool {
	return t.Source == SourceApp || t.Source == SourceLegacy || t.Source == SourceAutoSync
}

func xmlEscape(s string) string {
	var b bytes.Buffer
	_ = xml.EscapeText(&b, []byte(s))
	return b.String()
}

func buildCalendarTriggerXML(tr TriggerSpec) string {
	enabledStr := "true"
	if !tr.Enabled {
		enabledStr = "false"
	}
	startBoundary := fmt.Sprintf("2026-01-01T%02d:%02d:00", tr.Hour, tr.Minute)
	if tr.DaysMask == 0 || tr.DaysMask == DaysAll {
		return fmt.Sprintf(`    <CalendarTrigger>
      <StartBoundary>%s</StartBoundary>
      <Enabled>%s</Enabled>
      <ScheduleByDay>
        <DaysInterval>1</DaysInterval>
      </ScheduleByDay>
    </CalendarTrigger>`, startBoundary, enabledStr)
	}
	var days strings.Builder
	names := [7]string{"Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"}
	for i, name := range names {
		if tr.DaysMask&(1<<uint(i)) != 0 {
			days.WriteString("          <")
			days.WriteString(name)
			days.WriteString(" />\n")
		}
	}
	return fmt.Sprintf(`    <CalendarTrigger>
      <StartBoundary>%s</StartBoundary>
      <Enabled>%s</Enabled>
      <ScheduleByWeek>
        <DaysOfWeek>
%s        </DaysOfWeek>
        <WeeksInterval>1</WeeksInterval>
      </ScheduleByWeek>
    </CalendarTrigger>`, startBoundary, enabledStr, days.String())
}

// BuildScheduleTaskXML generates a clean Windows Task Scheduler XML for a keyboard backlight schedule.
func BuildScheduleTaskXML(req TaskEditRequest) (string, error) {
	if len(req.Triggers) == 0 {
		return "", fmt.Errorf("cần ít nhất một khung giờ kích hoạt")
	}
	cmd := strings.TrimSpace(req.CustomCommand)
	args := strings.TrimSpace(req.CustomArguments)
	if req.UseAppAction {
		if strings.TrimSpace(req.ExePath) == "" {
			return "", fmt.Errorf("không xác định được đường dẫn ứng dụng")
		}
		cmd = req.ExePath
		args = fmt.Sprintf("--set %s", req.Level.Key())
	}
	if cmd == "" {
		return "", fmt.Errorf("lệnh thực thi không được để trống")
	}

	var triggersBuf strings.Builder
	for _, tr := range req.Triggers {
		triggersBuf.WriteString(buildCalendarTriggerXML(tr))
		triggersBuf.WriteString("\n")
	}

	enabledStr := "true"
	if !req.Enabled {
		enabledStr = "false"
	}
	runLevel := "LeastPrivilege"
	if req.HighestPrivileges {
		runLevel = "HighestAvailable"
	}
	desc := strings.TrimSpace(req.Description)
	if desc == "" {
		desc = fmt.Sprintf("Xiaoxin Keyboard Light — Đặt đèn bàn phím mức %s", req.Level.LongLabelVI())
	}

	userBlock := ""
	if strings.TrimSpace(req.UserID) != "" {
		userBlock = fmt.Sprintf("\n      <UserId>%s</UserId>", xmlEscape(req.UserID))
	}

	argsBlock := ""
	if args != "" {
		argsBlock = fmt.Sprintf("\n      <Arguments>%s</Arguments>", xmlEscape(args))
	}

	out := fmt.Sprintf(`<?xml version="1.0" encoding="UTF-16"?>
<Task version="1.3" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
  <RegistrationInfo>
    <Author>Xiaoxin Keyboard Light</Author>
    <Description>%s</Description>
  </RegistrationInfo>
  <Triggers>
%s  </Triggers>
  <Principals>
    <Principal id="Author">%s
      <LogonType>InteractiveToken</LogonType>
      <RunLevel>%s</RunLevel>
    </Principal>
  </Principals>
  <Settings>
    <MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy>
    <DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>
    <StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>
    <AllowHardTerminate>true</AllowHardTerminate>
    <StartWhenAvailable>true</StartWhenAvailable>
    <RunOnlyIfNetworkAvailable>false</RunOnlyIfNetworkAvailable>
    <IdleSettings>
      <StopOnIdleEnd>false</StopOnIdleEnd>
      <RestartOnIdle>false</RestartOnIdle>
    </IdleSettings>
    <AllowStartOnDemand>true</AllowStartOnDemand>
    <Enabled>%s</Enabled>
    <Hidden>false</Hidden>
    <RunOnlyIfIdle>false</RunOnlyIfIdle>
    <WakeToRun>false</WakeToRun>
    <ExecutionTimeLimit>PT1M</ExecutionTimeLimit>
    <Priority>7</Priority>
  </Settings>
  <Actions Context="Author">
    <Exec>
      <Command>%s</Command>%s
    </Exec>
  </Actions>
</Task>
`, xmlEscape(desc), triggersBuf.String(), userBlock, runLevel, enabledStr, xmlEscape(cmd), argsBlock)
	return out, nil
}

// BuildAutoSyncTaskXML builds the KbdLight_AutoSync task XML triggered on Logon, Unlock, S3 Wake, and Modern Standby Wake.
func BuildAutoSyncTaskXML(exePath, userID string, enabled, highestPrivileges bool) string {
	enabledStr := "true"
	if !enabled {
		enabledStr = "false"
	}
	runLevel := "LeastPrivilege"
	if highestPrivileges {
		runLevel = "HighestAvailable"
	}
	userBlock := ""
	if strings.TrimSpace(userID) != "" {
		userBlock = fmt.Sprintf("\n      <UserId>%s</UserId>", xmlEscape(userID))
	}

	wakeS3 := xmlEscape(`<QueryList><Query Id="0" Path="System"><Select Path="System">*[System[Provider[@Name='Microsoft-Windows-Power-Troubleshooter'] and EventID=1]]</Select></Query></QueryList>`)
	wakeModern := xmlEscape(`<QueryList><Query Id="0" Path="System"><Select Path="System">*[System[Provider[@Name='Microsoft-Windows-Kernel-Power'] and EventID=507]]</Select></Query></QueryList>`)

	return fmt.Sprintf(`<?xml version="1.0" encoding="UTF-16"?>
<Task version="1.3" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
  <RegistrationInfo>
    <Author>Xiaoxin Keyboard Light</Author>
    <Description>Xiaoxin Keyboard Light — Tự động đồng bộ mức đèn bàn phím khi đăng nhập, mở khóa màn hình hoặc đánh thức máy.</Description>
  </RegistrationInfo>
  <Triggers>
    <LogonTrigger>
      <Enabled>true</Enabled>
      <Delay>PT3S</Delay>
    </LogonTrigger>
    <SessionStateChangeTrigger>
      <Enabled>true</Enabled>
      <Delay>PT1S</Delay>
      <StateChange>SessionUnlock</StateChange>
    </SessionStateChangeTrigger>
    <EventTrigger>
      <Enabled>true</Enabled>
      <Delay>PT2S</Delay>
      <Subscription>%s</Subscription>
    </EventTrigger>
    <EventTrigger>
      <Enabled>true</Enabled>
      <Delay>PT2S</Delay>
      <Subscription>%s</Subscription>
    </EventTrigger>
  </Triggers>
  <Principals>
    <Principal id="Author">%s
      <LogonType>InteractiveToken</LogonType>
      <RunLevel>%s</RunLevel>
    </Principal>
  </Principals>
  <Settings>
    <MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy>
    <DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>
    <StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>
    <AllowHardTerminate>true</AllowHardTerminate>
    <StartWhenAvailable>true</StartWhenAvailable>
    <RunOnlyIfNetworkAvailable>false</RunOnlyIfNetworkAvailable>
    <IdleSettings>
      <StopOnIdleEnd>false</StopOnIdleEnd>
      <RestartOnIdle>false</RestartOnIdle>
    </IdleSettings>
    <AllowStartOnDemand>true</AllowStartOnDemand>
    <Enabled>%s</Enabled>
    <Hidden>false</Hidden>
    <RunOnlyIfIdle>false</RunOnlyIfIdle>
    <WakeToRun>false</WakeToRun>
    <ExecutionTimeLimit>PT1M</ExecutionTimeLimit>
    <Priority>7</Priority>
  </Settings>
  <Actions Context="Author">
    <Exec>
      <Command>%s</Command>
      <Arguments>--sync</Arguments>
    </Exec>
  </Actions>
</Task>
`, wakeS3, wakeModern, userBlock, runLevel, enabledStr, xmlEscape(exePath))
}

var (
	reTriggersBlock = regexp.MustCompile(`(?is)<Triggers>.*?</Triggers>`)
	reCalTrigger    = regexp.MustCompile(`(?is)<CalendarTrigger\b[^>]*>.*?</CalendarTrigger>`)
	reTimeTrigger   = regexp.MustCompile(`(?is)<TimeTrigger\b[^>]*>.*?</TimeTrigger>`)
	reSettingsBlock = regexp.MustCompile(`(?is)<Settings>.*?</Settings>`)
	reEnabledTag    = regexp.MustCompile(`(?is)<Enabled>[^<]*</Enabled>`)
	reActionsBlock  = regexp.MustCompile(`(?is)<Actions\b[^>]*>.*?</Actions>`)
	reURITag        = regexp.MustCompile(`(?is)\s*<URI>.*?</URI>`)
	reBatteryDis    = regexp.MustCompile(`(?is)<DisallowStartIfOnBatteries>true</DisallowStartIfOnBatteries>`)
	reBatteryStop   = regexp.MustCompile(`(?is)<StopIfGoingOnBatteries>true</StopIfGoingOnBatteries>`)
)

// PatchExistingTaskXML surgically updates triggers, enabled state, and optionally actions in an existing task's XML,
// preserving unrelated principals, non-calendar triggers (logon/event/etc.), and custom settings.
func PatchExistingTaskXML(rawXML string, req TaskEditRequest) (string, error) {
	if strings.TrimSpace(rawXML) == "" {
		return BuildScheduleTaskXML(req)
	}
	out := rawXML
	// Remove <URI> so renaming works cleanly with schtasks /Create /TN <newName> /XML.
	out = reURITag.ReplaceAllString(out, "")

	// Ensure battery execution isn't blocked on laptops.
	out = reBatteryDis.ReplaceAllString(out, "<DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>")
	out = reBatteryStop.ReplaceAllString(out, "<StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>")

	// 1. Update calendar/time triggers while preserving non-calendar triggers (e.g. logon/unlock/event).
	if len(req.Triggers) > 0 {
		var newCal strings.Builder
		for _, tr := range req.Triggers {
			newCal.WriteString("\n")
			newCal.WriteString(buildCalendarTriggerXML(tr))
		}
		if reTriggersBlock.MatchString(out) {
			out = reTriggersBlock.ReplaceAllStringFunc(out, func(block string) string {
				inner := block[len("<Triggers>") : len(block)-len("</Triggers>")]
				inner = reCalTrigger.ReplaceAllString(inner, "")
				inner = reTimeTrigger.ReplaceAllString(inner, "")
				inner = strings.TrimSpace(inner)
				if inner != "" {
					return "<Triggers>" + newCal.String() + "\n    " + inner + "\n  </Triggers>"
				}
				return "<Triggers>" + newCal.String() + "\n  </Triggers>"
			})
		}
	}

	// 2. Update <Settings><Enabled>...</Enabled>.
	enabledVal := "false"
	if req.Enabled {
		enabledVal = "true"
	}
	if reSettingsBlock.MatchString(out) {
		out = reSettingsBlock.ReplaceAllStringFunc(out, func(block string) string {
			if reEnabledTag.MatchString(block) {
				return reEnabledTag.ReplaceAllString(block, "<Enabled>"+enabledVal+"</Enabled>")
			}
			return strings.Replace(block, "</Settings>", "  <Enabled>"+enabledVal+"</Enabled>\n  </Settings>", 1)
		})
	}

	// 3. Update <Actions> if switching to XiaoxinKbdLight.exe OR if custom command/args were modified.
	cmd := strings.TrimSpace(req.CustomCommand)
	args := strings.TrimSpace(req.CustomArguments)
	if req.UseAppAction && strings.TrimSpace(req.ExePath) != "" {
		cmd = req.ExePath
		args = fmt.Sprintf("--set %s", req.Level.Key())
	}
	if cmd != "" && reActionsBlock.MatchString(out) {
		argsBlock := ""
		if args != "" {
			argsBlock = fmt.Sprintf("\n      <Arguments>%s</Arguments>", xmlEscape(args))
		}
		newActions := fmt.Sprintf(`<Actions Context="Author">
    <Exec>
      <Command>%s</Command>%s
    </Exec>
  </Actions>`, xmlEscape(cmd), argsBlock)
		out = reActionsBlock.ReplaceAllString(out, newActions)
	}

	return out, nil
}

// ResolveActiveLevelAt finds which enabled scheduled keyboard-backlight rule should currently be active at `now`.
// It searches backward up to 7 days to cleanly handle midnight wrap-around and weekly day masks.
func ResolveActiveLevelAt(tasks []ScheduledTask, now time.Time) (Level, string, bool) {
	type candidate struct {
		firedAt  time.Time
		level    Level
		taskName string
	}
	var candidates []candidate

	for _, task := range tasks {
		if !task.Enabled || task.Source == SourceAutoSync || !task.Level.Valid() {
			continue
		}
		for _, tr := range task.CalendarTriggers() {
			if !tr.Enabled {
				continue
			}
			mask := tr.DaysMask
			if mask == 0 {
				mask = DaysAll
			}
			// Look back 0..7 days to find the most recent firing of this trigger <= now.
			for back := 0; back <= 7; back++ {
				day := now.AddDate(0, 0, -back)
				if mask&WeekdayToMask(day.Weekday()) == 0 {
					continue
				}
				fired := time.Date(day.Year(), day.Month(), day.Day(), tr.Hour, tr.Minute, 0, 0, now.Location())
				if !fired.After(now) {
					candidates = append(candidates, candidate{
						firedAt:  fired,
						level:    task.Level,
						taskName: fmt.Sprintf("%s (%02d:%02d)", task.Name, tr.Hour, tr.Minute),
					})
					break
				}
			}
		}
	}

	if len(candidates) == 0 {
		return LevelUnknown, "", false
	}
	sort.SliceStable(candidates, func(i, j int) bool {
		if candidates[i].firedAt.Equal(candidates[j].firedAt) {
			return candidates[i].taskName > candidates[j].taskName
		}
		return candidates[i].firedAt.After(candidates[j].firedAt)
	})
	best := candidates[0]
	return best.level, best.taskName, true
}
