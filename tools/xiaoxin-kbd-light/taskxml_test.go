package main

import (
	"strings"
	"testing"
	"time"
)

func TestParseLevel(t *testing.T) {
	cases := []struct {
		in   string
		want Level
		ok   bool
	}{
		{"off", LevelOff, true},
		{"0", LevelOff, true},
		{"Tắt", LevelOff, true},
		{"0x00033", LevelOff, true},
		{"low", LevelLow, true},
		{"1", LevelLow, true},
		{"Thấp", LevelLow, true},
		{"0x10033", LevelLow, true},
		{"high", LevelHigh, true},
		{"2", LevelHigh, true},
		{"Cao", LevelHigh, true},
		{"0x20033", LevelHigh, true},
		{"auto", LevelAuto, true},
		{"3", LevelAuto, true},
		{"Tự động", LevelAuto, true},
		{"0x30033", LevelAuto, true},
		{"invalid", LevelUnknown, false},
	}
	for _, tc := range cases {
		got, ok := ParseLevel(tc.in)
		if ok != tc.ok || got != tc.want {
			t.Errorf("ParseLevel(%q) = (%v, %v), want (%v, %v)", tc.in, got, ok, tc.want, tc.ok)
		}
	}
}

func TestBuildAndRoundTripScheduleXML(t *testing.T) {
	req := TaskEditRequest{
		IsNew:        true,
		NewName:      "KbdLight_1800_Low",
		Level:        LevelLow,
		Enabled:      true,
		UseAppAction: true,
		ExePath:      `C:\Tools\XiaoxinKbdLight.exe`,
		UserID:       `DESKTOP\User`,
		Triggers: []TriggerSpec{
			{Kind: "weekly", Hour: 18, Minute: 30, DaysMask: DayMon | DayWed | DayFri, Enabled: true},
		},
	}

	xmlStr, err := BuildScheduleTaskXML(req)
	if err != nil {
		t.Fatalf("BuildScheduleTaskXML failed: %v", err)
	}

	// Round-trip through UTF-16LE BOM encoding/decoding like schtasks.exe
	utf16Bytes := EncodeUTF16LEWithBOM(xmlStr)
	decoded := DecodeTaskXMLText(utf16Bytes)

	parsed, err := ParseTaskXML(`\KbdLight_1800_Low`, decoded)
	if err != nil {
		t.Fatalf("ParseTaskXML failed: %v", err)
	}
	if parsed.Name != "KbdLight_1800_Low" {
		t.Errorf("Name = %q, want KbdLight_1800_Low", parsed.Name)
	}
	if !parsed.Enabled {
		t.Errorf("Enabled = false, want true")
	}
	if parsed.Level != LevelLow {
		t.Errorf("Level = %v, want LevelLow", parsed.Level)
	}
	if parsed.Source != SourceApp {
		t.Errorf("Source = %v, want SourceApp", parsed.Source)
	}
	if len(parsed.Triggers) != 1 {
		t.Fatalf("len(Triggers) = %d, want 1", len(parsed.Triggers))
	}
	tr := parsed.Triggers[0]
	if tr.Hour != 18 || tr.Minute != 30 {
		t.Errorf("trigger time = %02d:%02d, want 18:30", tr.Hour, tr.Minute)
	}
	wantMask := DayMon | DayWed | DayFri
	if tr.DaysMask != wantMask {
		t.Errorf("DaysMask = %b, want %b", tr.DaysMask, wantMask)
	}
}

func TestLegacyMultiTriggerParseAndSurgicalPatch(t *testing.T) {
	legacyXML := `<?xml version="1.0" encoding="UTF-16"?>
<Task version="1.2" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
  <RegistrationInfo>
    <Author>LenovoUser</Author>
    <Description>Lịch cũ đèn bàn phím</Description>
    <URI>\AutoKbdLight</URI>
  </RegistrationInfo>
  <Triggers>
    <CalendarTrigger>
      <StartBoundary>2025-05-01T18:00:00</StartBoundary>
      <Enabled>true</Enabled>
      <ScheduleByDay>
        <DaysInterval>1</DaysInterval>
      </ScheduleByDay>
    </CalendarTrigger>
    <CalendarTrigger>
      <StartBoundary>2025-05-01T06:00:00</StartBoundary>
      <Enabled>true</Enabled>
      <ScheduleByDay>
        <DaysInterval>1</DaysInterval>
      </ScheduleByDay>
    </CalendarTrigger>
    <LogonTrigger>
      <Enabled>true</Enabled>
    </LogonTrigger>
  </Triggers>
  <Principals>
    <Principal id="Author">
      <UserId>S-1-5-21-123456</UserId>
      <LogonType>InteractiveToken</LogonType>
      <RunLevel>HighestAvailable</RunLevel>
    </Principal>
  </Principals>
  <Settings>
    <DisallowStartIfOnBatteries>true</DisallowStartIfOnBatteries>
    <StopIfGoingOnBatteries>true</StopIfGoingOnBatteries>
    <Enabled>true</Enabled>
  </Settings>
  <Actions Context="Author">
    <Exec>
      <Command>powershell.exe</Command>
      <Arguments>-WindowStyle Hidden -File C:\Scripts\AutoKbdLight.ps1 -Level Low</Arguments>
    </Exec>
  </Actions>
</Task>`

	parsed, err := ParseTaskXML(`\AutoKbdLight`, legacyXML)
	if err != nil {
		t.Fatalf("ParseTaskXML legacy failed: %v", err)
	}
	if parsed.Source != SourceLegacy {
		t.Errorf("Source = %v, want SourceLegacy", parsed.Source)
	}
	if parsed.Level != LevelLow {
		t.Errorf("Level = %v, want LevelLow", parsed.Level)
	}
	if len(parsed.CalendarTriggers()) != 2 {
		t.Fatalf("CalendarTriggers = %d, want 2", len(parsed.CalendarTriggers()))
	}

	// Patch: edit second trigger to 06:30, keep original command, disable task
	patched, err := PatchExistingTaskXML(legacyXML, TaskEditRequest{
		IsNew:           false,
		OriginalPath:    `\AutoKbdLight`,
		NewName:         "AutoKbdLight",
		Level:           LevelLow,
		Enabled:         false,
		UseAppAction:    false,
		CustomCommand:   parsed.Command,
		CustomArguments: parsed.Arguments,
		Triggers: []TriggerSpec{
			{Kind: "daily", Hour: 18, Minute: 15, DaysMask: DaysAll, Enabled: true},
			{Kind: "daily", Hour: 6, Minute: 30, DaysMask: DaysAll, Enabled: true},
		},
	})
	if err != nil {
		t.Fatalf("PatchExistingTaskXML failed: %v", err)
	}
	if strings.Contains(patched, "<URI>") {
		t.Errorf("patched XML should strip <URI> so renaming works cleanly")
	}
	if !strings.Contains(patched, "<LogonTrigger>") {
		t.Errorf("patched XML must preserve non-calendar triggers like <LogonTrigger>")
	}
	if !strings.Contains(patched, "<UserId>S-1-5-21-123456</UserId>") {
		t.Errorf("patched XML must preserve existing Principal UserId")
	}
	if !strings.Contains(patched, "<DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>") {
		t.Errorf("patched XML should allow running on laptop battery")
	}

	reParsed, err := ParseTaskXML(`\AutoKbdLight`, patched)
	if err != nil {
		t.Fatalf("re-parse patched XML failed: %v", err)
	}
	if reParsed.Enabled {
		t.Errorf("reParsed.Enabled = true, want false")
	}
	cals := reParsed.CalendarTriggers()
	if len(cals) != 2 || cals[0].TimeString() != "18:15" || cals[1].TimeString() != "06:30" {
		t.Errorf("unexpected patched calendar triggers: %+v", cals)
	}
	if reParsed.Command != "powershell.exe" {
		t.Errorf("Command = %q, want powershell.exe", reParsed.Command)
	}
}

func TestBuildAutoSyncXML(t *testing.T) {
	xmlStr := BuildAutoSyncTaskXML(`C:\Tools\XiaoxinKbdLight.exe`, `PC\User`, true, false)
	parsed, err := ParseTaskXML(`\`+AutoSyncTask, xmlStr)
	if err != nil {
		t.Fatalf("ParseTaskXML AutoSync failed: %v", err)
	}
	if parsed.Source != SourceAutoSync {
		t.Errorf("Source = %v, want SourceAutoSync", parsed.Source)
	}
	if parsed.Arguments != "--sync" {
		t.Errorf("Arguments = %q, want --sync", parsed.Arguments)
	}
	// Expect Logon + SessionUnlock + 2 Wake EventTriggers (S3 EventID=1 & Modern Standby EventID=507)
	if len(parsed.Triggers) != 4 {
		t.Errorf("len(Triggers) = %d, want 4", len(parsed.Triggers))
	}
}

func TestResolveActiveLevelAtMidnightWrapAndWeekdays(t *testing.T) {
	loc := time.FixedZone("ICT", 7*3600)
	tasks := []ScheduledTask{
		{
			Name:    "KbdLight_0600_Off",
			Enabled: true,
			Source:  SourceApp,
			Level:   LevelOff,
			Triggers: []TriggerSpec{
				{Kind: "daily", Hour: 6, Minute: 0, DaysMask: DaysAll, Enabled: true},
			},
		},
		{
			Name:    "KbdLight_1800_Low",
			Enabled: true,
			Source:  SourceApp,
			Level:   LevelLow,
			Triggers: []TriggerSpec{
				{Kind: "daily", Hour: 18, Minute: 0, DaysMask: DaysAll, Enabled: true},
			},
		},
		{
			Name:    "KbdLight_2100_High_Weekday",
			Enabled: true,
			Source:  SourceApp,
			Level:   LevelHigh,
			Triggers: []TriggerSpec{
				{Kind: "weekly", Hour: 21, Minute: 0, DaysMask: DayMon | DayTue | DayWed | DayThu | DayFri, Enabled: true},
			},
		},
		{
			Name:    "KbdLight_Disabled",
			Enabled: false,
			Source:  SourceApp,
			Level:   LevelAuto,
			Triggers: []TriggerSpec{
				{Kind: "daily", Hour: 19, Minute: 0, DaysMask: DaysAll, Enabled: true},
			},
		},
	}

	// Monday 02:30 -> yesterday was Sunday; Sunday's latest trigger was 18:00 Low (21:00 High is Mon-Fri only)
	monEarly := time.Date(2026, 12, 28, 2, 30, 0, 0, loc) // 2026-12-28 is Monday
	lv, _, ok := ResolveActiveLevelAt(tasks, monEarly)
	if !ok || lv != LevelLow {
		t.Errorf("Monday 02:30 -> got (%v, %v), want (LevelLow, true)", lv, ok)
	}

	// Monday 09:00 -> 06:00 Off
	monMorning := time.Date(2026, 12, 28, 9, 0, 0, 0, loc)
	lv, _, ok = ResolveActiveLevelAt(tasks, monMorning)
	if !ok || lv != LevelOff {
		t.Errorf("Monday 09:00 -> got (%v, %v), want (LevelOff, true)", lv, ok)
	}

	// Monday 19:30 -> 18:00 Low (disabled 19:00 Auto ignored)
	monEvening := time.Date(2026, 12, 28, 19, 30, 0, 0, loc)
	lv, _, ok = ResolveActiveLevelAt(tasks, monEvening)
	if !ok || lv != LevelLow {
		t.Errorf("Monday 19:30 -> got (%v, %v), want (LevelLow, true)", lv, ok)
	}

	// Monday 22:00 -> 21:00 High
	monNight := time.Date(2026, 12, 28, 22, 0, 0, 0, loc)
	lv, _, ok = ResolveActiveLevelAt(tasks, monNight)
	if !ok || lv != LevelHigh {
		t.Errorf("Monday 22:00 -> got (%v, %v), want (LevelHigh, true)", lv, ok)
	}

	// Tuesday 01:00 -> yesterday Monday 21:00 High wraps across midnight
	tueEarly := time.Date(2026, 12, 29, 1, 0, 0, 0, loc)
	lv, _, ok = ResolveActiveLevelAt(tasks, tueEarly)
	if !ok || lv != LevelHigh {
		t.Errorf("Tuesday 01:00 -> got (%v, %v), want (LevelHigh, true)", lv, ok)
	}
}

func TestInferFallbackTriggerFromName(t *testing.T) {
	tr, ok := InferFallbackTriggerFromName("KbdLight_1800_Low")
	if !ok || tr.TimeString() != "18:00" {
		t.Errorf("KbdLight_1800_Low -> got (%v, %v), want 18:00", tr.TimeString(), ok)
	}
	tr, ok = InferFallbackTriggerFromName("KbdLight_0600_Off")
	if !ok || tr.TimeString() != "06:00" {
		t.Errorf("KbdLight_0600_Off -> got (%v, %v), want 06:00", tr.TimeString(), ok)
	}
	if _, ok := InferFallbackTriggerFromName("AutoKbdLight"); ok {
		t.Errorf("AutoKbdLight should not match a numeric HHMM fallback")
	}
}
