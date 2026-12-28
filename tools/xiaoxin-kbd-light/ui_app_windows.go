//go:build windows

package main

import (
	"fmt"
	"os"
	"runtime"
	"strconv"
	"strings"
	"sync"
	"syscall"
	"time"
	"unsafe"
)

const (
	wmRefreshDone = 0x8001
	wmActionDone  = 0x8002
	wmHardwarePol = 0x8003
	timerPollID   = 9001

	mbOK          = 0x00000000
	mbYesNo       = 0x00000004
	mbIconError   = 0x00000010
	mbIconQuest   = 0x00000020
	mbIconWarning = 0x00000030
	idYes         = 6
)

type editorState struct {
	open           bool
	isNew          bool
	original       *ScheduledTask
	nameEdited     bool
	level          Level
	enabled        bool
	useAppAction   bool
	triggers       []TriggerSpec
	activeSlot     int
	suppressChange bool
}

func (e *editorState) currentTrigger() *TriggerSpec {
	if len(e.triggers) == 0 {
		e.triggers = []TriggerSpec{{Kind: "daily", Hour: 18, Minute: 0, DaysMask: DaysAll, Enabled: true}}
		e.activeSlot = 0
	}
	if e.activeSlot < 0 || e.activeSlot >= len(e.triggers) {
		e.activeSlot = 0
	}
	return &e.triggers[e.activeSlot]
}

func (e *editorState) currentDaysMask() uint8 {
	tr := e.currentTrigger()
	if tr.DaysMask == 0 {
		return DaysAll
	}
	return tr.DaysMask
}

type asyncResult struct {
	tasks   []ScheduledTask
	hw      DriverStatus
	status  string
	errMsg  string
	reFetch bool
}

type appUI struct {
	hwnd      H
	instance  H
	iconBig   H
	iconSmall H
	pal       themePalette
	fonts     fontSet
	bgBrush   H
	cardBr    H
	inputBr   H

	ctrls   map[int]H
	hoverID int

	elevated     bool
	busy         bool
	showAllRoot  bool
	statusText   string
	hw           DriverStatus
	allTasks     []ScheduledTask
	displayTasks []ScheduledTask
	autoSyncTask *ScheduledTask
	selectedPath string

	editor editorState

	// Dynamic layout rects for custom painting in WM_PAINT
	clientW, clientH int32
	rcQuickCard      winRect
	rcListCard       winRect
	rcSyncCard       winRect
	rcEditorCard     winRect
	rcEdLabels       map[string]winRect
	rcEdHint         winRect
	rcEdPreview      winRect

	mu      sync.Mutex
	pending *asyncResult
}

var globalApp *appUI

func loadEmbeddedIcon(inst H, size int32) H {
	// IMAGE_ICON = 1, LR_DEFAULTCOLOR = 0
	ic := winCall(user32, "LoadImageW", inst, 1, 1, H(size), H(size), 0)
	if ic == 0 {
		ic = winCall(user32, "LoadIconW", inst, 1)
	}
	if ic == 0 {
		ic = winCall(user32, "LoadIconW", 0, 32512)
	}
	return ic
}

func runGUI() int {
	runtime.LockOSThread()
	initProcessDPI()
	ensureGdip()
	defer shutdownGdip()

	app := &appUI{
		ctrls:      map[int]H{},
		rcEdLabels: map[string]winRect{},
		pal:        makePalette(detectWindowsDarkMode()),
		elevated:   IsElevated(),
		statusText: "Đang tải trạng thái đèn bàn phím và Task Scheduler...",
	}
	globalApp = app

	app.instance = winCall(kernel32DLL, "GetModuleHandleW", 0)
	clsName := wStr("XiaoxinKbdLightWndClass")
	cursor := winCall(user32, "LoadCursorW", 0, 32512) // IDC_ARROW
	app.iconBig = loadEmbeddedIcon(app.instance, sc(48))
	app.iconSmall = loadEmbeddedIcon(app.instance, sc(16))

	wc := winWndClassEx{
		Size:      uint32(unsafe.Sizeof(winWndClassEx{})),
		Style:     0x0003, // CS_HREDRAW | CS_VREDRAW
		WndProc:   syscall.NewCallback(wndProc),
		Instance:  app.instance,
		Icon:      app.iconBig,
		IconSm:    app.iconSmall,
		Cursor:    cursor,
		ClassName: clsName,
	}
	winCall(user32, "RegisterClassExW", ptrOf(&wc))

	title := AppDisplayName + " — Lenovo Xiaoxin 14 Pro"
	// WS_OVERLAPPEDWINDOW | WS_CLIPCHILDREN
	style := uintptr(0x00CF0000 | 0x02000000)
	app.hwnd = winCall(user32, "CreateWindowExW",
		0,
		clsName,
		wStr(title),
		style,
		H(0x80000000), H(0x80000000), // CW_USEDEFAULT
		H(sc(900)), H(sc(720)),
		0, 0, app.instance, 0,
	)
	if app.hwnd == 0 {
		return 1
	}

	syncWindowDPI(app.hwnd)
	// WM_SETICON = 0x0080 (ICON_SMALL = 0, ICON_BIG = 1)
	winCall(user32, "SendMessageW", app.hwnd, 0x0080, 1, app.iconBig)
	winCall(user32, "SendMessageW", app.hwnd, 0x0080, 0, app.iconSmall)
	app.rebuildResources()
	app.createControls()
	app.centerAndFitWindow()
	styleWindowDWM(app.hwnd, app.pal)
	app.layout()
	app.syncVisibility()

	winCall(user32, "ShowWindow", app.hwnd, 5) // SW_SHOW
	winCall(user32, "UpdateWindow", app.hwnd)

	// Poll hardware state gently every 4 seconds (e.g. if user presses Fn+Space)
	winCall(user32, "SetTimer", app.hwnd, timerPollID, 4000, 0)

	// Kick off initial refresh asynchronously
	app.refreshAllAsync("Sẵn sàng.")

	var msg winMsg
	for {
		r := winCall(user32, "GetMessageW", ptrOf(&msg), 0, 0, 0)
		if int32(r) <= 0 {
			break
		}
		if msg.Message == 0x0100 { // WM_KEYDOWN
			if app.handleKeyDown(msg.W) {
				continue
			}
		}
		if winCall(user32, "IsDialogMessageW", app.hwnd, ptrOf(&msg)) == 0 {
			winCall(user32, "TranslateMessage", ptrOf(&msg))
			winCall(user32, "DispatchMessageW", ptrOf(&msg))
		}
	}

	app.destroyResources()
	return 0
}

func (a *appUI) rebuildResources() {
	a.destroyResources()
	a.fonts = buildFonts()
	a.bgBrush = winCall(gdi32, "CreateSolidBrush", a.pal.Bg)
	a.cardBr = winCall(gdi32, "CreateSolidBrush", a.pal.Card)
	a.inputBr = winCall(gdi32, "CreateSolidBrush", a.pal.InputBg)

	for id, h := range a.ctrls {
		if h == 0 {
			continue
		}
		f := a.fonts.Body
		if id == idEdHourBox || id == idEdMinBox {
			f = a.fonts.TimeBig
		}
		winCall(user32, "SendMessageW", h, 0x0030, f, 1) // WM_SETFONT
	}
	if a.ctrls[idListTasks] != 0 {
		winCall(user32, "SendMessageW", a.ctrls[idListTasks], 0x01A0, 0, H(sc(62))) // LB_SETITEMHEIGHT
	}
}

func (a *appUI) destroyResources() {
	a.fonts.destroy()
	for _, b := range []*H{&a.bgBrush, &a.cardBr, &a.inputBr} {
		if *b != 0 {
			winCall(gdi32, "DeleteObject", *b)
			*b = 0
		}
	}
}

func (a *appUI) centerAndFitWindow() {
	var mi winMonitorInfo
	mi.Size = uint32(unsafe.Sizeof(mi))
	mon := winCall(user32, "MonitorFromWindow", a.hwnd, 2)
	if winCall(user32, "GetMonitorInfoW", mon, ptrOf(&mi)) == 0 {
		return
	}
	workW := mi.Work.Right - mi.Work.Left
	workH := mi.Work.Bottom - mi.Work.Top
	w := sc(900)
	h := sc(720)
	if w > workW-sc(32) {
		w = workW - sc(32)
	}
	if h > workH-sc(32) {
		h = workH - sc(32)
	}
	x := mi.Work.Left + (workW-w)/2
	y := mi.Work.Top + (workH-h)/2
	winCall(user32, "SetWindowPos", a.hwnd, 0, H(x), H(y), H(w), H(h), 0x0014)
}

func (a *appUI) mkBtn(id int, label string) {
	// WS_CHILD | WS_TABSTOP | BS_OWNERDRAW
	h := winCall(user32, "CreateWindowExW",
		0, wStr("BUTTON"), wStr(label),
		0x40000000|0x00010000|0x0000000B,
		0, 0, 10, 10,
		a.hwnd, H(id), a.instance, 0,
	)
	a.ctrls[id] = h
	winCall(user32, "SendMessageW", h, 0x0030, a.fonts.Body, 1)
}

func (a *appUI) mkEdit(id int, text string, centered bool) {
	// WS_CHILD | WS_TABSTOP | WS_BORDER | ES_AUTOHSCROLL
	style := uintptr(0x40000000 | 0x00010000 | 0x00800000 | 0x0080)
	if centered {
		style |= 0x0001 // ES_CENTER
	}
	h := winCall(user32, "CreateWindowExW",
		0, wStr("EDIT"), wStr(text),
		style,
		0, 0, 10, 10,
		a.hwnd, H(id), a.instance, 0,
	)
	a.ctrls[id] = h
	f := a.fonts.Body
	if centered {
		f = a.fonts.TimeBig
	}
	winCall(user32, "SendMessageW", h, 0x0030, f, 1)
	// EM_SETMARGINS = 0xD3 (EC_LEFTMARGIN|EC_RIGHTMARGIN = 3)
	winCall(user32, "SendMessageW", h, 0x00D3, 3, H((sc(8)<<16)|sc(8)))
}

func (a *appUI) createControls() {
	// Header buttons
	themeLabel := "Sáng"
	if !a.pal.Dark {
		themeLabel = "Tối"
	}
	a.mkBtn(idBtnTheme, "Giao diện: "+themeLabel)
	if a.elevated {
		a.mkBtn(idBtnAdmin, "● Quyền Admin")
	} else {
		a.mkBtn(idBtnAdmin, "Bật quyền Admin")
	}

	// Quick level buttons
	a.mkBtn(idBtnQuickOff, "Tắt (Off)")
	a.mkBtn(idBtnQuickLow, "Thấp (Low)")
	a.mkBtn(idBtnQuickHigh, "Cao (High)")
	a.mkBtn(idBtnQuickAuto, "Tự động (Auto)")

	// Schedule list toolbar
	a.mkBtn(idBtnFilterAll, "Chỉ lịch đèn")
	a.mkBtn(idBtnRefresh, "Làm mới")
	a.mkBtn(idBtnOpenMMC, "Task Scheduler")
	a.mkBtn(idBtnAddTask, "+ Thêm lịch")

	// Owner-drawn ListBox
	// WS_CHILD | WS_VSCROLL | WS_TABSTOP | LBS_NOTIFY | LBS_OWNERDRAWFIXED | LBS_NOINTEGRALHEIGHT
	lb := winCall(user32, "CreateWindowExW",
		0, wStr("LISTBOX"), wStr(""),
		0x40000000|0x00200000|0x00010000|0x0001|0x0010|0x0100,
		0, 0, 10, 10,
		a.hwnd, H(idListTasks), a.instance, 0,
	)
	a.ctrls[idListTasks] = lb
	winCall(user32, "SendMessageW", lb, 0x0030, a.fonts.Body, 1)
	winCall(user32, "SendMessageW", lb, 0x01A0, 0, H(sc(62)))

	// Task action toolbar
	a.mkBtn(idBtnEditTask, "Sửa lịch")
	a.mkBtn(idBtnToggleTask, "Bật / Tắt")
	a.mkBtn(idBtnRunTask, "Chạy thử")
	a.mkBtn(idBtnDeleteTask, "Xóa")

	// AutoSync controls
	a.mkBtn(idBtnSyncNow, "Đồng bộ ngay")
	a.mkBtn(idBtnToggleSync, "Bật AutoSync")

	// Editor controls
	a.mkBtn(idEdBtnBack, "← Quay lại")
	a.mkBtn(idEdPreset1, "06:00 Tắt")
	a.mkBtn(idEdPreset2, "18:00 Thấp")
	a.mkBtn(idEdPreset3, "21:00 Cao")
	a.mkBtn(idEdPreset4, "23:00 Tắt")

	for i := 0; i < 6; i++ {
		a.mkBtn(idEdSlotBase+i, fmt.Sprintf("Khung %d", i+1))
	}
	a.mkBtn(idEdSlotAdd, "+ Thêm khung")
	a.mkBtn(idEdSlotRemove, "Xóa khung")

	a.mkBtn(idEdHourDec, "−")
	a.mkEdit(idEdHourBox, "18", true)
	a.mkBtn(idEdHourInc, "+")
	a.mkBtn(idEdMinDec, "−")
	a.mkEdit(idEdMinBox, "00", true)
	a.mkBtn(idEdMinInc, "+")

	a.mkBtn(idEdLvlOff, "Tắt")
	a.mkBtn(idEdLvlLow, "Thấp")
	a.mkBtn(idEdLvlHigh, "Cao")
	a.mkBtn(idEdLvlAuto, "Tự động")

	a.mkBtn(idEdDayAll, "Hằng ngày")
	for i := 0; i < 7; i++ {
		a.mkBtn(idEdDayBase+i, dayShortVI[i])
	}

	a.mkEdit(idEdNameBox, "", false)
	a.mkBtn(idEdActionApp, "Dùng XiaoxinKbdLight (nhanh)")
	a.mkBtn(idEdActionCustom, "Giữ / sửa lệnh gốc")
	a.mkEdit(idEdCmdBox, "", false)
	a.mkEdit(idEdArgsBox, "", false)
	a.mkBtn(idEdToggleEnabled, "Kích hoạt lịch ngay sau khi lưu vào Task Scheduler")

	a.mkBtn(idEdBtnCancel, "Hủy")
	a.mkBtn(idEdBtnSave, "Lưu vào Task Scheduler")
}

func (a *appUI) layout() {
	var rc winRect
	winCall(user32, "GetClientRect", a.hwnd, ptrOf(&rc))
	w := rc.Right - rc.Left
	h := rc.Bottom - rc.Top
	if w <= 0 || h <= 0 {
		return
	}
	a.clientW, a.clientH = w, h

	padX := sc(20)
	padTop := sc(14)
	gap := sc(12)
	contentW := w - padX*2

	// Header buttons (right aligned)
	hdrH := sc(46)
	adminW := sc(122)
	themeW := sc(116)
	btnH := sc(32)
	hdrBtnY := padTop + sc(6)
	a.moveCtrl(idBtnAdmin, w-padX-adminW, hdrBtnY, adminW, btnH)
	a.moveCtrl(idBtnTheme, w-padX-adminW-sc(8)-themeW, hdrBtnY, themeW, btnH)

	statusBarH := sc(24)
	bodyTop := padTop + hdrH + sc(8)
	bodyBottom := h - statusBarH - sc(10)

	if !a.editor.open {
		// ---- MAIN DASHBOARD LAYOUT ----
		quickH := sc(118)
		syncH := sc(80)
		a.rcQuickCard = winRect{padX, bodyTop, w - padX, bodyTop + quickH}
		a.rcSyncCard = winRect{padX, bodyBottom - syncH, w - padX, bodyBottom}
		a.rcListCard = winRect{padX, a.rcQuickCard.Bottom + gap, w - padX, a.rcSyncCard.Top - gap}

		// Quick level 4 tiles inside Card 1
		innerX := a.rcQuickCard.Left + sc(16)
		innerW := (a.rcQuickCard.Right - a.rcQuickCard.Left) - sc(32)
		tileGap := sc(10)
		tileW := (innerW - tileGap*3) / 4
		tileY := a.rcQuickCard.Top + sc(42)
		tileH := sc(46)
		for i := 0; i < 4; i++ {
			a.moveCtrl(idBtnQuickOff+i, innerX+int32(i)*(tileW+tileGap), tileY, tileW, tileH)
		}

		// Schedule card toolbar (right aligned)
		tbY := a.rcListCard.Top + sc(12)
		tbH := sc(32)
		addW := sc(106)
		mmcW := sc(112)
		refW := sc(80)
		fltW := sc(104)
		xRight := a.rcListCard.Right - sc(14)
		a.moveCtrl(idBtnAddTask, xRight-addW, tbY, addW, tbH)
		xRight -= addW + sc(8)
		a.moveCtrl(idBtnOpenMMC, xRight-mmcW, tbY, mmcW, tbH)
		xRight -= mmcW + sc(8)
		a.moveCtrl(idBtnRefresh, xRight-refW, tbY, refW, tbH)
		xRight -= refW + sc(8)
		a.moveCtrl(idBtnFilterAll, xRight-fltW, tbY, fltW, tbH)

		// Action bar at bottom of Card 2
		actH := sc(34)
		actY := a.rcListCard.Bottom - sc(12) - actH
		ax := a.rcListCard.Left + sc(14)
		a.moveCtrl(idBtnEditTask, ax, actY, sc(102), actH)
		ax += sc(110)
		a.moveCtrl(idBtnToggleTask, ax, actY, sc(98), actH)
		ax += sc(106)
		a.moveCtrl(idBtnRunTask, ax, actY, sc(94), actH)
		ax += sc(102)
		a.moveCtrl(idBtnDeleteTask, ax, actY, sc(76), actH)

		// ListBox fills middle of Card 2
		listTop := a.rcListCard.Top + sc(54)
		listBot := actY - sc(10)
		if listBot < listTop+sc(64) {
			listBot = listTop + sc(64)
		}
		a.moveCtrl(idListTasks, a.rcListCard.Left+sc(10), listTop, (a.rcListCard.Right-a.rcListCard.Left)-sc(20), listBot-listTop)

		// AutoSync buttons (right side of Card 3)
		syncBtnH := sc(34)
		syncBtnY := a.rcSyncCard.Top + (syncH-syncBtnH)/2
		togSyncW := sc(122)
		nowSyncW := sc(114)
		sx := a.rcSyncCard.Right - sc(16)
		a.moveCtrl(idBtnToggleSync, sx-togSyncW, syncBtnY, togSyncW, syncBtnH)
		a.moveCtrl(idBtnSyncNow, sx-togSyncW-sc(8)-nowSyncW, syncBtnY, nowSyncW, syncBtnH)
	} else {
		// ---- IN-WINDOW EDITOR LAYOUT ----
		a.rcEditorCard = winRect{padX, bodyTop, w - padX, bodyBottom}
		a.rcEdLabels = map[string]winRect{}
		a.rcEdHint = winRect{}
		a.rcEdPreview = winRect{}

		inL := a.rcEditorCard.Left + sc(20)
		inR := a.rcEditorCard.Right - sc(20)
		inW := inR - inL

		// Row 0: Back button + Title + Quick Presets
		y := a.rcEditorCard.Top + sc(14)
		a.moveCtrl(idEdBtnBack, inL, y, sc(96), sc(32))

		presetW := sc(84)
		px := inR
		for i := 3; i >= 0; i-- {
			px -= presetW
			a.moveCtrl(idEdPreset1+i, px, y+sc(1), presetW, sc(30))
			px -= sc(6)
		}

		y += sc(48)

		// Optional Slot Selector Row (for multi-trigger tasks or adding extra slots)
		slotRowH := sc(32)
		lblW := sc(165)
		ctrlX := inL + lblW + sc(10)
		ctrlW := inR - ctrlX
		a.rcEdLabels["slots"] = winRect{inL, y, inL + lblW, y + slotRowH}
		sx := ctrlX
		visibleSlots := len(a.editor.triggers)
		if visibleSlots > 6 {
			visibleSlots = 6
		}
		addW := sc(88)
		remW := sc(72)
		reserved := int32(0)
		if visibleSlots < 6 {
			reserved += addW + sc(6)
		}
		if visibleSlots > 1 {
			reserved += remW + sc(6)
		}
		availSlotW := ctrlW - reserved
		slotW := sc(86)
		if visibleSlots > 0 {
			maxPer := (availSlotW - int32(visibleSlots-1)*sc(5)) / int32(visibleSlots)
			if maxPer < slotW {
				slotW = maxPer
			}
			if slotW < sc(54) {
				slotW = sc(54)
			}
		}
		for i := 0; i < 6; i++ {
			if i < visibleSlots {
				a.moveCtrl(idEdSlotBase+i, sx, y, slotW, slotRowH)
				sx += slotW + sc(5)
			}
		}
		if visibleSlots < 6 {
			a.moveCtrl(idEdSlotAdd, sx, y, addW, slotRowH)
			sx += addW + sc(6)
		}
		if visibleSlots > 1 {
			a.moveCtrl(idEdSlotRemove, sx, y, remW, slotRowH)
		}
		y += slotRowH + sc(14)

		// Row 1: Time (HH : mm)
		rowH := sc(38)
		a.rcEdLabels["time"] = winRect{inL, y, inL + lblW, y + rowH}
		tx := ctrlX
		stepW := sc(36)
		boxW := sc(56)
		a.moveCtrl(idEdHourDec, tx, y, stepW, rowH)
		tx += stepW + sc(4)
		a.moveCtrl(idEdHourBox, tx, y, boxW, rowH)
		tx += boxW + sc(4)
		a.moveCtrl(idEdHourInc, tx, y, stepW, rowH)
		tx += stepW + sc(12)
		a.rcEdLabels["colon"] = winRect{tx - sc(6), y, tx + sc(14), y + rowH}
		tx += sc(14)
		a.moveCtrl(idEdMinDec, tx, y, stepW, rowH)
		tx += stepW + sc(4)
		a.moveCtrl(idEdMinBox, tx, y, boxW, rowH)
		tx += boxW + sc(4)
		a.moveCtrl(idEdMinInc, tx, y, stepW, rowH)
		y += rowH + sc(14)

		// Row 2: Brightness Level (4 tiles)
		lvlH := sc(38)
		a.rcEdLabels["level"] = winRect{inL, y, inL + lblW, y + lvlH}
		lGap := sc(8)
		lW := (ctrlW - lGap*3) / 4
		for i := 0; i < 4; i++ {
			a.moveCtrl(idEdLvlOff+i, ctrlX+int32(i)*(lW+lGap), y, lW, lvlH)
		}
		y += lvlH + sc(14)

		// Row 3: Days of week
		dayH := sc(34)
		a.rcEdLabels["days"] = winRect{inL, y, inL + lblW, y + dayH}
		allW := sc(94)
		a.moveCtrl(idEdDayAll, ctrlX, y, allW, dayH)
		dx := ctrlX + allW + sc(8)
		daysAvailW := inR - dx
		dGap := sc(5)
		dW := (daysAvailW - dGap*6) / 7
		if dW > sc(48) {
			dW = sc(48)
		}
		for i := 0; i < 7; i++ {
			a.moveCtrl(idEdDayBase+i, dx+int32(i)*(dW+dGap), y, dW, dayH)
		}
		y += dayH + sc(14)

		// Row 4: Task Name
		nameH := sc(34)
		a.rcEdLabels["name"] = winRect{inL, y, inL + lblW, y + nameH}
		a.moveCtrl(idEdNameBox, ctrlX, y, ctrlW, nameH)
		y += nameH + sc(14)

		// Row 5: Execution action mode (App vs Original/Custom Command)
		actModeH := sc(34)
		a.rcEdLabels["action"] = winRect{inL, y, inL + lblW, y + actModeH}
		halfW := (ctrlW - sc(8)) / 2
		a.moveCtrl(idEdActionApp, ctrlX, y, halfW+sc(36), actModeH)
		a.moveCtrl(idEdActionCustom, ctrlX+halfW+sc(44), y, halfW-sc(36), actModeH)
		y += actModeH + sc(10)

		if a.editor.useAppAction {
			a.rcEdPreview = winRect{ctrlX, y, inR, y + sc(30)}
			y += sc(40)
		} else {
			cmdH := sc(32)
			a.rcEdLabels["cmd"] = winRect{inL, y, inL + lblW, y + cmdH}
			a.moveCtrl(idEdCmdBox, ctrlX, y, ctrlW, cmdH)
			y += cmdH + sc(8)
			a.rcEdLabels["args"] = winRect{inL, y, inL + lblW, y + cmdH}
			a.moveCtrl(idEdArgsBox, ctrlX, y, ctrlW, cmdH)
			y += cmdH + sc(12)
		}

		// Row 6: Enable toggle switch
		togH := sc(40)
		a.moveCtrl(idEdToggleEnabled, inL, y, inW, togH)
		y += togH + sc(10)

		// Legacy notice (if editing legacy/multi-trigger task)
		footerH := sc(38)
		footerY := a.rcEditorCard.Bottom - sc(16) - footerH
		if y+sc(28) <= footerY-sc(6) {
			a.rcEdHint = winRect{inL, y, inR, footerY - sc(8)}
		}

		// Footer Save / Cancel buttons
		saveW := sc(198)
		cancelW := sc(104)
		a.moveCtrl(idEdBtnSave, inR-saveW, footerY, saveW, footerH)
		a.moveCtrl(idEdBtnCancel, inR-saveW-sc(10)-cancelW, footerY, cancelW, footerH)
	}

	_ = contentW
}

func (a *appUI) syncVisibility() {
	dash := !a.editor.open
	ed := a.editor.open

	a.setVisible(idBtnTheme, true)
	a.setVisible(idBtnAdmin, true)

	for _, id := range []int{
		idBtnQuickOff, idBtnQuickLow, idBtnQuickHigh, idBtnQuickAuto,
		idBtnFilterAll, idBtnRefresh, idBtnOpenMMC, idBtnAddTask,
		idBtnEditTask, idBtnToggleTask, idBtnRunTask, idBtnDeleteTask,
		idBtnSyncNow, idBtnToggleSync,
	} {
		a.setVisible(id, dash)
	}
	// Hide ListBox when empty so clean empty-state text shows nicely
	a.setVisible(idListTasks, dash && len(a.displayTasks) > 0)

	for _, id := range []int{
		idEdBtnBack, idEdPreset1, idEdPreset2, idEdPreset3, idEdPreset4,
		idEdHourDec, idEdHourBox, idEdHourInc, idEdMinDec, idEdMinBox, idEdMinInc,
		idEdLvlOff, idEdLvlLow, idEdLvlHigh, idEdLvlAuto,
		idEdDayAll, idEdNameBox, idEdActionApp, idEdActionCustom,
		idEdToggleEnabled, idEdBtnCancel, idEdBtnSave,
	} {
		a.setVisible(id, ed)
	}
	for i := 0; i < 7; i++ {
		a.setVisible(idEdDayBase+i, ed)
	}

	visibleSlots := len(a.editor.triggers)
	if visibleSlots > 6 {
		visibleSlots = 6
	}
	for i := 0; i < 6; i++ {
		a.setVisible(idEdSlotBase+i, ed && i < visibleSlots)
	}
	a.setVisible(idEdSlotAdd, ed && visibleSlots < 6)
	a.setVisible(idEdSlotRemove, ed && visibleSlots > 1)
	a.setVisible(idEdCmdBox, ed && !a.editor.useAppAction)
	a.setVisible(idEdArgsBox, ed && !a.editor.useAppAction)

	a.updateActionButtonStates()
}

func (a *appUI) updateActionButtonStates() {
	hasSel := a.selectedTask() != nil
	a.setEnabled(idBtnEditTask, hasSel && !a.busy)
	a.setEnabled(idBtnToggleTask, hasSel && !a.busy)
	a.setEnabled(idBtnRunTask, hasSel && !a.busy)
	a.setEnabled(idBtnDeleteTask, hasSel && !a.busy)
	a.setEnabled(idBtnAddTask, !a.busy)
	a.setEnabled(idBtnRefresh, !a.busy)
	a.setEnabled(idBtnSyncNow, !a.busy)
	a.setEnabled(idBtnToggleSync, !a.busy)

	if sel := a.selectedTask(); sel != nil {
		if sel.Enabled {
			a.setWindowText(idBtnToggleTask, "Tạm tắt")
		} else {
			a.setWindowText(idBtnToggleTask, "Bật lại")
		}
	} else {
		a.setWindowText(idBtnToggleTask, "Bật / Tắt")
	}

	// Quick buttons state
	autoOK := !a.hw.Available || a.hw.AutoSupported
	a.setEnabled(idBtnQuickAuto, autoOK)
	a.setEnabled(idEdLvlAuto, autoOK)
	if a.autoSyncTask != nil && a.autoSyncTask.Enabled {
		a.setWindowText(idBtnToggleSync, "Tắt AutoSync")
	} else {
		a.setWindowText(idBtnToggleSync, "Bật AutoSync")
	}
	if a.showAllRoot {
		a.setWindowText(idBtnFilterAll, "Tất cả Task")
	} else {
		a.setWindowText(idBtnFilterAll, "Chỉ lịch đèn")
	}
}

func (a *appUI) selectedTask() *ScheduledTask {
	if len(a.displayTasks) == 0 || a.ctrls[idListTasks] == 0 {
		return nil
	}
	idx := int(int32(winCall(user32, "SendMessageW", a.ctrls[idListTasks], 0x0188, 0, 0))) // LB_GETCURSEL
	if idx < 0 || idx >= len(a.displayTasks) {
		return nil
	}
	return &a.displayTasks[idx]
}

func (a *appUI) populateTaskList() {
	lb := a.ctrls[idListTasks]
	if lb == 0 {
		return
	}
	// Remember currently selected task path
	if cur := a.selectedTask(); cur != nil {
		a.selectedPath = cur.Path
	}

	a.displayTasks = a.displayTasks[:0]
	a.autoSyncTask = nil
	for i := range a.allTasks {
		t := a.allTasks[i]
		if t.Source == SourceAutoSync {
			cp := t
			a.autoSyncTask = &cp
			if !a.showAllRoot {
				continue
			}
		}
		a.displayTasks = append(a.displayTasks, t)
	}

	winCall(user32, "SendMessageW", lb, 0x0184, 0, 0) // LB_RESETCONTENT
	restoreIdx := 0
	for i, t := range a.displayTasks {
		winCall(user32, "SendMessageW", lb, 0x0180, 0, wStr(t.Name)) // LB_ADDSTRING
		if a.selectedPath != "" && strings.EqualFold(t.Path, a.selectedPath) {
			restoreIdx = i
		}
	}
	if len(a.displayTasks) > 0 {
		winCall(user32, "SendMessageW", lb, 0x0186, H(restoreIdx), 0) // LB_SETCURSEL
	}
	a.syncVisibility()
	a.redraw()
}

func (a *appUI) redraw() {
	if a.hwnd != 0 {
		winCall(user32, "InvalidateRect", a.hwnd, 0, 0)
		for _, h := range a.ctrls {
			if h != 0 {
				winCall(user32, "InvalidateRect", h, 0, 0)
			}
		}
	}
}

func (a *appUI) paint(dc H) {
	w, h := a.clientW, a.clientH
	if w <= 0 || h <= 0 {
		return
	}
	memDC := winCall(gdi32, "CreateCompatibleDC", dc)
	bmp := winCall(gdi32, "CreateCompatibleBitmap", dc, H(w), H(h))
	oldBmp := winCall(gdi32, "SelectObject", memDC, bmp)

	pal := a.pal
	fillRectSolid(memDC, winRect{0, 0, w, h}, pal.Bg)

	padX := sc(20)
	padTop := sc(14)

	// ---- Top Header Icon & Text ----
	textStartX := padX
	if a.iconBig != 0 {
		icSize := sc(40)
		// DI_NORMAL = 0x0003
		winCall(user32, "DrawIconEx", memDC, H(padX), H(padTop+sc(2)), a.iconBig, H(icSize), H(icSize), 0, 0, 0x0003)
		textStartX = padX + icSize + sc(12)
	}
	titleR := winRect{textStartX, padTop, w - sc(275), padTop + sc(26)}
	subR := winRect{textStartX, padTop + sc(25), w - sc(275), padTop + sc(44)}
	drawTextRect(memDC, titleR, AppDisplayName, pal.Text, a.fonts.Title, 0x20|0x8000)
	drawTextRect(memDC, subR, "Lenovo Xiaoxin 14 Pro  •  EnergyDrv IOCTL  •  Windows Task Scheduler", pal.Muted, a.fonts.Small, 0x20|0x8000)

	if !a.editor.open {
		a.paintDashboardCards(memDC)
	} else {
		a.paintEditorCard(memDC)
	}

	// ---- Bottom Status Bar ----
	sbY := h - sc(26)
	sbLeft := winRect{padX, sbY, w - sc(220), h - sc(4)}
	sbRight := winRect{w - sc(215), sbY, w - padX, h - sc(4)}
	drawTextRect(memDC, sbLeft, a.statusText, pal.Muted, a.fonts.Small, 0x04|0x20|0x8000)
	drawTextRect(memDC, sbRight, fmt.Sprintf("v%s  •  0 MB RAM nền", AppVersion), pal.Muted, a.fonts.Small, 0x02|0x04|0x20|0x8000)

	winCall(gdi32, "BitBlt", dc, 0, 0, H(w), H(h), memDC, 0, 0, 0x00CC0020)
	winCall(gdi32, "SelectObject", memDC, oldBmp)
	winCall(gdi32, "DeleteObject", bmp)
	winCall(gdi32, "DeleteDC", memDC)
}

func (a *appUI) paintDashboardCards(dc H) {
	pal := a.pal

	// ---- Card 1: Quick Control ----
	drawRoundRect(dc, a.rcQuickCard, pal.Card, pal.Border, 14, 1)
	c1Title := winRect{a.rcQuickCard.Left + sc(16), a.rcQuickCard.Top + sc(12), a.rcQuickCard.Right - sc(230), a.rcQuickCard.Top + sc(34)}
	drawTextRect(dc, c1Title, "Điều khiển nhanh đèn bàn phím", pal.Text, a.fonts.Section, 0x04|0x20|0x8000)

	// Live level status pill on top-right of Card 1
	pillR := winRect{a.rcQuickCard.Right - sc(216), a.rcQuickCard.Top + sc(11), a.rcQuickCard.Right - sc(16), a.rcQuickCard.Top + sc(35)}
	if a.hw.Available {
		accent, soft, inkSoft := levelColors(pal, a.hw.CurrentLevel)
		drawPill(dc, pillR, "● Hiện tại: "+a.hw.CurrentLevel.LongLabelVI(), soft, blendColor(accent, soft, 0.5), inkSoft, a.fonts.SmallB)
	} else {
		warnInk := pal.Warning
		if pal.Dark {
			warnInk = rgb(252, 211, 77)
		}
		drawPill(dc, pillR, "⚠ Chưa kết nối EnergyDrv", pal.WarningSoft, blendColor(pal.Warning, pal.WarningSoft, 0.5), warnInk, a.fonts.SmallB)
	}

	// Bottom info line inside Card 1
	hwLine := a.hw.Message
	if lv, matched, ok := ResolveActiveLevelAt(a.allTasks, time.Now()); ok {
		if hwLine != "" {
			hwLine += "   •   "
		}
		hwLine += fmt.Sprintf("Lịch hiện tại: %s (%s)", lv.LabelVI(), matched)
	}
	c1Foot := winRect{a.rcQuickCard.Left + sc(16), a.rcQuickCard.Bottom - sc(24), a.rcQuickCard.Right - sc(16), a.rcQuickCard.Bottom - sc(6)}
	drawTextRect(dc, c1Foot, hwLine, pal.Muted, a.fonts.Small, 0x04|0x20|0x8000)

	// ---- Card 2: Schedule List ----
	drawRoundRect(dc, a.rcListCard, pal.Card, pal.Border, 14, 1)
	c2Title := winRect{a.rcListCard.Left + sc(16), a.rcListCard.Top + sc(14), a.rcListCard.Left + sc(260), a.rcListCard.Top + sc(40)}
	titleText := fmt.Sprintf("Lịch hẹn giờ (%d)", len(a.displayTasks))
	drawTextRect(dc, c2Title, titleText, pal.Text, a.fonts.Section, 0x04|0x20|0x8000)

	// Empty state message when no tasks shown
	if len(a.displayTasks) == 0 {
		emptyR := winRect{a.rcListCard.Left + sc(30), a.rcListCard.Top + sc(86), a.rcListCard.Right - sc(30), a.rcListCard.Bottom - sc(66)}
		msg := "Chưa tìm thấy lịch đèn bàn phím nào trong Task Scheduler.\nBấm \"+ Thêm lịch\" để tạo mới, hoặc bấm \"Chỉ lịch đèn\" → \"Tất cả Task\" để xem và sửa các Task sẵn có."
		if a.busy {
			msg = "Đang đọc danh sách Task từ Windows Task Scheduler..."
		}
		drawTextRect(dc, emptyR, msg, pal.Muted, a.fonts.Body, 0x01|0x10) // DT_CENTER | DT_WORDBREAK
	}

	// Subtle hint on right of bottom action bar
	hintR := winRect{a.rcListCard.Left + sc(410), a.rcListCard.Bottom - sc(44), a.rcListCard.Right - sc(16), a.rcListCard.Bottom - sc(12)}
	if hintR.Right > hintR.Left+sc(80) {
		drawTextRect(dc, hintR, "Nhấp đúp vào lịch để sửa nhanh  •  F5 làm mới", pal.Muted, a.fonts.Small, 0x02|0x04|0x20|0x8000)
	}

	// ---- Card 3: AutoSync ----
	drawRoundRect(dc, a.rcSyncCard, pal.Card, pal.Border, 14, 1)
	sTitleR := winRect{a.rcSyncCard.Left + sc(16), a.rcSyncCard.Top + sc(14), a.rcSyncCard.Left + sc(268), a.rcSyncCard.Top + sc(38)}
	drawTextRect(dc, sTitleR, "Tự đồng bộ ("+AutoSyncTask+")", pal.Text, a.fonts.Section, 0x04|0x20|0x8000)

	badgeR := winRect{a.rcSyncCard.Left + sc(274), a.rcSyncCard.Top + sc(14), a.rcSyncCard.Left + sc(378), a.rcSyncCard.Top + sc(38)}
	if a.autoSyncTask != nil && a.autoSyncTask.Enabled {
		ink := pal.Success
		if pal.Dark {
			ink = rgb(110, 231, 183)
		}
		drawPill(dc, badgeR, "● Đang bật", pal.SuccessSoft, blendColor(pal.Success, pal.SuccessSoft, 0.5), ink, a.fonts.SmallB)
	} else if a.autoSyncTask != nil {
		drawPill(dc, badgeR, "○ Đang tắt", pal.SlateSoft, pal.Border, pal.Muted, a.fonts.SmallB)
	} else {
		ink := pal.Warning
		if pal.Dark {
			ink = rgb(252, 211, 77)
		}
		drawPill(dc, badgeR, "Chưa tạo", pal.WarningSoft, blendColor(pal.Warning, pal.WarningSoft, 0.5), ink, a.fonts.SmallB)
	}

	sSubR := winRect{a.rcSyncCard.Left + sc(16), a.rcSyncCard.Top + sc(42), a.rcSyncCard.Right - sc(268), a.rcSyncCard.Bottom - sc(10)}
	drawTextRect(dc, sSubR, "Tự áp dụng đúng mức đèn theo khung giờ khi đăng nhập, mở khóa hoặc thức dậy từ Sleep.", pal.Muted, a.fonts.Small, 0x04|0x20|0x8000)
}

func (a *appUI) paintEditorCard(dc H) {
	pal := a.pal
	drawRoundRect(dc, a.rcEditorCard, pal.Card, pal.Border, 14, 1)

	// Header title next to Back button
	title := "Thêm lịch đèn bàn phím mới"
	if !a.editor.isNew && a.editor.original != nil {
		title = "Chỉnh sửa Task: " + a.editor.original.Name
	}
	titleR := winRect{a.rcEditorCard.Left + sc(128), a.rcEditorCard.Top + sc(14), a.rcEditorCard.Right - sc(385), a.rcEditorCard.Top + sc(46)}
	drawTextRect(dc, titleR, title, pal.Text, a.fonts.Section, 0x04|0x20|0x8000)

	// Subtle divider under editor header
	divR := winRect{a.rcEditorCard.Left + sc(20), a.rcEditorCard.Top + sc(54), a.rcEditorCard.Right - sc(20), a.rcEditorCard.Top + sc(55)}
	fillRectSolid(dc, divR, pal.Border)

	drawLbl := func(key, txt string) {
		if r, ok := a.rcEdLabels[key]; ok {
			drawTextRect(dc, r, txt, pal.Muted, a.fonts.BodyBold, 0x04|0x20|0x8000)
		}
	}
	drawLbl("slots", "Khung giờ kích hoạt:")
	drawLbl("time", "Giờ áp dụng (HH:mm):")
	drawLbl("level", "Mức đèn bàn phím:")
	drawLbl("days", "Ngày lặp lại:")
	drawLbl("name", "Tên Task (Scheduler):")
	drawLbl("action", "Cách thực thi:")
	drawLbl("cmd", "Lệnh (Command):")
	drawLbl("args", "Tham số (Arguments):")

	if r, ok := a.rcEdLabels["colon"]; ok {
		drawTextRect(dc, r, ":", pal.Text, a.fonts.TimeBig, 0x01|0x04|0x20)
	}

	// Command preview banner when using XiaoxinKbdLight.exe
	if a.editor.useAppAction && a.rcEdPreview.Bottom > a.rcEdPreview.Top {
		drawRoundRect(dc, a.rcEdPreview, pal.InputBg, pal.Border, 8, 1)
		preview := fmt.Sprintf("Lệnh chạy:  XiaoxinKbdLight.exe --set %s", a.editor.level.Key())
		pR := winRect{a.rcEdPreview.Left + sc(12), a.rcEdPreview.Top, a.rcEdPreview.Right - sc(12), a.rcEdPreview.Bottom}
		drawTextRect(dc, pR, preview, pal.Muted, a.fonts.Small, 0x04|0x20|0x8000)
	}

	// Helpful contextual note for existing/legacy tasks
	if a.rcEdHint.Bottom > a.rcEdHint.Top+sc(20) {
		var note string
		if !a.editor.isNew && a.editor.original != nil {
			if len(a.editor.triggers) > 1 {
				note = fmt.Sprintf("Lưu ý: Task '%s' có %d khung giờ. Chọn từng nút Khung ở trên để sửa giờ/ngày tương ứng; toàn bộ cấu hình khác của Task vẫn được giữ nguyên khi lưu.", a.editor.original.Name, len(a.editor.triggers))
			} else if a.editor.original.Source == SourceLegacy {
				note = "Gợi ý: Đây là lịch cũ từ script/app trước. Chọn 'Dùng XiaoxinKbdLight.exe' để chạy mượt không chớp cửa sổ, hoặc chọn 'Giữ / sửa lệnh gốc' nếu muốn giữ nguyên script cũ."
			} else {
				note = "Mọi thay đổi sẽ được ghi trực tiếp vào Windows Task Scheduler (kể cả khi đang dùng pin laptop)."
			}
		} else {
			note = "Mẹo: Bạn có thể bấm nhanh các nút giờ mẫu ở góc trên phải (06:00 Tắt, 18:00 Thấp, 21:00 Cao...) hoặc thêm nhiều khung giờ cho cùng một Task."
		}
		drawRoundRect(dc, a.rcEdHint, pal.CardAlt, pal.Border, 10, 1)
		nR := winRect{a.rcEdHint.Left + sc(14), a.rcEdHint.Top + sc(8), a.rcEdHint.Right - sc(14), a.rcEdHint.Bottom - sc(8)}
		drawTextRect(dc, nR, note, pal.Muted, a.fonts.Small, 0x10) // DT_WORDBREAK
	}
}

// ---- Async worker bridge ----
func (a *appUI) finishAsync(res asyncResult) {
	a.mu.Lock()
	a.pending = &res
	a.mu.Unlock()
	winCall(user32, "PostMessageW", a.hwnd, wmActionDone, 0, 0)
}

func (a *appUI) refreshAllAsync(doneMsg string) {
	if a.busy {
		return
	}
	a.busy = true
	a.statusText = "Đang đồng bộ danh sách từ Windows Task Scheduler..."
	a.updateActionButtonStates()
	a.redraw()

	showAll := a.showAllRoot
	go func() {
		hw := ProbeHardware()
		tasks, err := ListScheduledTasks(showAll)
		res := asyncResult{hw: hw, tasks: tasks, status: doneMsg}
		if err != nil {
			res.errMsg = err.Error()
		}
		a.mu.Lock()
		a.pending = &res
		a.mu.Unlock()
		winCall(user32, "PostMessageW", a.hwnd, wmRefreshDone, 0, 0)
	}()
}

func (a *appUI) pollHardwareAsync() {
	if a.busy {
		return
	}
	go func() {
		hw := ProbeHardware()
		a.mu.Lock()
		a.hw = hw
		a.mu.Unlock()
		winCall(user32, "PostMessageW", a.hwnd, wmHardwarePol, 0, 0)
	}()
}

// ---- Editor Operations ----
func (a *appUI) openNewEditor() {
	a.editor = editorState{
		open:         true,
		isNew:        true,
		level:        LevelLow,
		enabled:      true,
		useAppAction: true,
		triggers: []TriggerSpec{
			{Kind: "daily", Hour: 18, Minute: 0, DaysMask: DaysAll, Enabled: true},
		},
		activeSlot: 0,
	}
	a.editor.suppressChange = true
	a.setWindowText(idEdNameBox, SuggestTaskName(18, 0, LevelLow))
	a.setWindowText(idEdCmdBox, "")
	a.setWindowText(idEdArgsBox, "")
	a.editor.suppressChange = false
	a.loadEditorFields()
	a.layout()
	a.syncVisibility()
	a.redraw()
}

func (a *appUI) openEditEditor(task ScheduledTask) {
	cp := task
	cals := cp.CalendarTriggers()
	if len(cals) == 0 {
		cals = []TriggerSpec{{Kind: "daily", Hour: 18, Minute: 0, DaysMask: DaysAll, Enabled: true}}
	}
	lv := cp.Level
	if !lv.Valid() {
		lv = LevelLow
	}
	useApp := cp.Source == SourceApp
	a.editor = editorState{
		open:         true,
		isNew:        false,
		original:     &cp,
		nameEdited:   true,
		level:        lv,
		enabled:      cp.Enabled,
		useAppAction: useApp,
		triggers:     cals,
		activeSlot:   0,
	}
	a.editor.suppressChange = true
	a.setWindowText(idEdNameBox, cp.Name)
	a.setWindowText(idEdCmdBox, cp.Command)
	a.setWindowText(idEdArgsBox, cp.Arguments)
	a.editor.suppressChange = false
	a.loadEditorFields()
	a.layout()
	a.syncVisibility()
	a.redraw()
}

func (a *appUI) loadEditorFields() {
	a.editor.suppressChange = true
	defer func() { a.editor.suppressChange = false }()

	tr := a.editor.currentTrigger()
	a.setWindowText(idEdHourBox, fmt.Sprintf("%02d", tr.Hour))
	a.setWindowText(idEdMinBox, fmt.Sprintf("%02d", tr.Minute))

	for i := 0; i < 6; i++ {
		if i < len(a.editor.triggers) {
			a.setWindowText(idEdSlotBase+i, fmt.Sprintf("#%d  %s", i+1, a.editor.triggers[i].TimeString()))
		}
	}

	if a.editor.isNew && !a.editor.nameEdited {
		a.setWindowText(idEdNameBox, SuggestTaskName(tr.Hour, tr.Minute, a.editor.level))
	} else if !a.editor.isNew && a.editor.original != nil {
		if a.getWindowText(idEdNameBox) == "" || !a.editor.nameEdited {
			a.setWindowText(idEdNameBox, a.editor.original.Name)
		}
	}

	if a.editor.original != nil && a.getWindowText(idEdCmdBox) == "" {
		a.setWindowText(idEdCmdBox, a.editor.original.Command)
		a.setWindowText(idEdArgsBox, a.editor.original.Arguments)
	}
}

func (a *appUI) syncTimeBoxesToActiveSlot() {
	tr := a.editor.currentTrigger()
	if h, err := strconv.Atoi(strings.TrimSpace(a.getWindowText(idEdHourBox))); err == nil && h >= 0 && h <= 23 {
		tr.Hour = h
	}
	if m, err := strconv.Atoi(strings.TrimSpace(a.getWindowText(idEdMinBox))); err == nil && m >= 0 && m <= 59 {
		tr.Minute = m
	}
	if a.editor.activeSlot < 6 {
		a.setWindowText(idEdSlotBase+a.editor.activeSlot, fmt.Sprintf("#%d  %s", a.editor.activeSlot+1, tr.TimeString()))
	}
	if a.editor.isNew && !a.editor.nameEdited {
		a.editor.suppressChange = true
		a.setWindowText(idEdNameBox, SuggestTaskName(tr.Hour, tr.Minute, a.editor.level))
		a.editor.suppressChange = false
	}
}

func (a *appUI) adjustTime(dh, dm int) {
	a.syncTimeBoxesToActiveSlot()
	tr := a.editor.currentTrigger()
	tr.Hour = (tr.Hour + dh + 24) % 24
	tr.Minute = (tr.Minute + dm + 60) % 60
	a.loadEditorFields()
	a.redraw()
}

func (a *appUI) applyPreset(hour, min int, lv Level) {
	tr := a.editor.currentTrigger()
	tr.Hour = hour
	tr.Minute = min
	a.editor.level = lv
	if a.editor.isNew {
		a.editor.nameEdited = false
	}
	a.loadEditorFields()
	a.redraw()
}

func (a *appUI) saveEditor() {
	a.syncTimeBoxesToActiveSlot()
	name := SanitizeTaskName(a.getWindowText(idEdNameBox))
	if name == "" {
		a.showMsgBox("Thiếu thông tin", "Vui lòng nhập Tên Task (ví dụ: KbdLight_1800_Low).", mbOK|mbIconWarning)
		return
	}

	// Validate hour/min boxes explicitly
	h, err1 := strconv.Atoi(strings.TrimSpace(a.getWindowText(idEdHourBox)))
	m, err2 := strconv.Atoi(strings.TrimSpace(a.getWindowText(idEdMinBox)))
	if err1 != nil || err2 != nil || h < 0 || h > 23 || m < 0 || m > 59 {
		a.showMsgBox("Giờ không hợp lệ", "Vui lòng nhập Giờ từ 00–23 và Phút từ 00–59.", mbOK|mbIconWarning)
		return
	}
	tr := a.editor.currentTrigger()
	tr.Hour, tr.Minute = h, m

	exe, _ := os.Executable()
	req := TaskEditRequest{
		IsNew:             a.editor.isNew,
		NewName:           name,
		Level:             a.editor.level,
		Enabled:           a.editor.enabled,
		Triggers:          append([]TriggerSpec(nil), a.editor.triggers...),
		UseAppAction:      a.editor.useAppAction,
		CustomCommand:     strings.TrimSpace(a.getWindowText(idEdCmdBox)),
		CustomArguments:   strings.TrimSpace(a.getWindowText(idEdArgsBox)),
		HighestPrivileges: a.elevated,
		ExePath:           exe,
	}
	if a.editor.original != nil {
		req.OriginalPath = a.editor.original.Path
	}

	if !req.UseAppAction && req.CustomCommand == "" {
		a.showMsgBox("Thiếu lệnh thực thi", "Vui lòng nhập Lệnh (Command) hoặc chuyển sang chế độ Dùng XiaoxinKbdLight.exe.", mbOK|mbIconWarning)
		return
	}

	a.busy = true
	a.statusText = fmt.Sprintf("Đang lưu '%s' vào Windows Task Scheduler...", name)
	a.updateActionButtonStates()
	a.redraw()

	orig := a.editor.original
	go func() {
		err := SaveScheduledTask(req, orig)
		if err != nil {
			a.finishAsync(asyncResult{errMsg: err.Error()})
			return
		}
		a.finishAsync(asyncResult{
			status:  fmt.Sprintf("Đã lưu lịch '%s' vào Task Scheduler.", name),
			reFetch: true,
		})
	}()
	a.selectedPath = `\` + name
	a.editor.open = false
	a.layout()
	a.syncVisibility()
	a.redraw()
}

func (a *appUI) showMsgBox(title, body string, flags uint32) int {
	return int(winCall(user32, "MessageBoxW", a.hwnd, wStr(body), wStr(title), H(flags)))
}

// ---- Command Dispatcher ----
func (a *appUI) handleCommand(id int, notify uint16) {
	// ListBox events
	if id == idListTasks {
		switch notify {
		case 1: // LBN_SELCHANGE
			a.updateActionButtonStates()
		case 2: // LBN_DBLCLK
			if sel := a.selectedTask(); sel != nil && !a.busy {
				a.openEditEditor(*sel)
			}
		}
		return
	}

	// Edit box change events (EN_CHANGE = 0x0300)
	if notify == 0x0300 {
		if a.editor.suppressChange {
			return
		}
		switch id {
		case idEdNameBox:
			a.editor.nameEdited = true
		case idEdHourBox, idEdMinBox:
			a.syncTimeBoxesToActiveSlot()
		}
		return
	}

	if notify != 0 { // BN_CLICKED = 0
		return
	}

	switch {
	case id == idBtnTheme:
		a.pal = makePalette(!a.pal.Dark)
		if a.pal.Dark {
			a.setWindowText(idBtnTheme, "Giao diện: Sáng")
		} else {
			a.setWindowText(idBtnTheme, "Giao diện: Tối")
		}
		styleWindowDWM(a.hwnd, a.pal)
		a.rebuildResources()
		a.redraw()

	case id == idBtnAdmin:
		if a.elevated {
			a.statusText = "Ứng dụng đang chạy với quyền Quản trị viên (Admin)."
			a.redraw()
			return
		}
		if err := RelaunchAsAdmin(); err != nil {
			a.showMsgBox("Không thể nâng quyền", err.Error(), mbOK|mbIconError)
		} else {
			winCall(user32, "DestroyWindow", a.hwnd)
		}

	case id >= idBtnQuickOff && id <= idBtnQuickAuto:
		lv := Level(id - idBtnQuickOff)
		a.statusText = "Đang đặt đèn bàn phím mức " + lv.LongLabelVI() + "..."
		a.redraw()
		go func() {
			if err := SetBacklightLevel(lv); err != nil {
				a.finishAsync(asyncResult{errMsg: err.Error()})
				return
			}
			hw := ProbeHardware()
			a.finishAsync(asyncResult{
				hw:     hw,
				status: "Đã đặt đèn bàn phím: " + lv.LongLabelVI(),
			})
		}()

	case id == idBtnFilterAll:
		a.showAllRoot = !a.showAllRoot
		a.refreshAllAsync("Đã cập nhật danh sách Task.")

	case id == idBtnRefresh:
		a.refreshAllAsync("Đã làm mới danh sách từ Task Scheduler.")

	case id == idBtnOpenMMC:
		OpenTaskSchedulerMMC()

	case id == idBtnAddTask:
		a.openNewEditor()

	case id == idBtnEditTask:
		if sel := a.selectedTask(); sel != nil {
			a.openEditEditor(*sel)
		}

	case id == idBtnToggleTask:
		sel := a.selectedTask()
		if sel == nil {
			return
		}
		targetEnable := !sel.Enabled
		path := sel.Path
		name := sel.Name
		a.busy = true
		a.updateActionButtonStates()
		go func() {
			if err := SetTaskEnabled(path, targetEnable); err != nil {
				a.finishAsync(asyncResult{errMsg: err.Error()})
				return
			}
			verb := "Đã tạm tắt"
			if targetEnable {
				verb = "Đã bật lại"
			}
			a.finishAsync(asyncResult{status: fmt.Sprintf("%s lịch '%s'.", verb, name), reFetch: true})
		}()

	case id == idBtnRunTask:
		sel := a.selectedTask()
		if sel == nil {
			return
		}
		path := sel.Path
		name := sel.Name
		a.busy = true
		a.updateActionButtonStates()
		go func() {
			if err := RunTaskNow(path); err != nil {
				a.finishAsync(asyncResult{errMsg: err.Error()})
				return
			}
			time.Sleep(400 * time.Millisecond)
			hw := ProbeHardware()
			a.finishAsync(asyncResult{hw: hw, status: fmt.Sprintf("Đã chạy thử Task '%s'.", name)})
		}()

	case id == idBtnDeleteTask:
		sel := a.selectedTask()
		if sel == nil {
			return
		}
		if a.showMsgBox("Xác nhận xóa Task", fmt.Sprintf("Bạn có chắc muốn xóa lịch '%s' khỏi Windows Task Scheduler không?", sel.Name), mbYesNo|mbIconQuest) != idYes {
			return
		}
		path := sel.Path
		name := sel.Name
		a.busy = true
		a.updateActionButtonStates()
		go func() {
			if err := DeleteScheduledTask(path); err != nil {
				a.finishAsync(asyncResult{errMsg: err.Error()})
				return
			}
			a.finishAsync(asyncResult{status: fmt.Sprintf("Đã xóa lịch '%s' khỏi Task Scheduler.", name), reFetch: true})
		}()

	case id == idBtnSyncNow:
		a.busy = true
		a.updateActionButtonStates()
		tasksCopy := append([]ScheduledTask(nil), a.allTasks...)
		go func() {
			lv, matched, ok := ResolveActiveLevelAt(tasksCopy, time.Now())
			if !ok {
				a.finishAsync(asyncResult{status: "Chưa có lịch hẹn giờ nào đang bật để đồng bộ."})
				return
			}
			if err := SetBacklightLevel(lv); err != nil {
				a.finishAsync(asyncResult{errMsg: err.Error()})
				return
			}
			hw := ProbeHardware()
			a.finishAsync(asyncResult{hw: hw, status: fmt.Sprintf("Đã đồng bộ mức %s theo lịch %s.", lv.LongLabelVI(), matched)})
		}()

	case id == idBtnToggleSync:
		enable := a.autoSyncTask == nil || !a.autoSyncTask.Enabled
		a.busy = true
		a.updateActionButtonStates()
		go func() {
			if err := EnsureAutoSyncTask(enable); err != nil {
				a.finishAsync(asyncResult{errMsg: err.Error()})
				return
			}
			msg := "Đã bật tự đồng bộ (KbdLight_AutoSync)."
			if !enable {
				msg = "Đã tắt tự đồng bộ (KbdLight_AutoSync)."
			}
			a.finishAsync(asyncResult{status: msg, reFetch: true})
		}()

	// ---- Editor Commands ----
	case id == idEdBtnBack || id == idEdBtnCancel:
		a.editor.open = false
		a.layout()
		a.syncVisibility()
		a.redraw()

	case id == idEdBtnSave:
		a.saveEditor()

	case id == idEdPreset1:
		a.applyPreset(6, 0, LevelOff)
	case id == idEdPreset2:
		a.applyPreset(18, 0, LevelLow)
	case id == idEdPreset3:
		a.applyPreset(21, 0, LevelHigh)
	case id == idEdPreset4:
		a.applyPreset(23, 0, LevelOff)

	case id >= idEdSlotBase && id < idEdSlotBase+6:
		a.syncTimeBoxesToActiveSlot()
		slot := id - idEdSlotBase
		if slot < len(a.editor.triggers) {
			a.editor.activeSlot = slot
			a.loadEditorFields()
			a.redraw()
		}

	case id == idEdSlotAdd:
		a.syncTimeBoxesToActiveSlot()
		if len(a.editor.triggers) < 6 {
			prev := a.editor.currentTrigger()
			a.editor.triggers = append(a.editor.triggers, TriggerSpec{
				Kind:     "daily",
				Hour:     (prev.Hour + 4) % 24,
				Minute:   0,
				DaysMask: prev.DaysMask,
				Enabled:  true,
			})
			a.editor.activeSlot = len(a.editor.triggers) - 1
			a.loadEditorFields()
			a.layout()
			a.syncVisibility()
			a.redraw()
		}

	case id == idEdSlotRemove:
		if len(a.editor.triggers) > 1 {
			idx := a.editor.activeSlot
			a.editor.triggers = append(a.editor.triggers[:idx], a.editor.triggers[idx+1:]...)
			if a.editor.activeSlot >= len(a.editor.triggers) {
				a.editor.activeSlot = len(a.editor.triggers) - 1
			}
			a.loadEditorFields()
			a.layout()
			a.syncVisibility()
			a.redraw()
		}

	case id == idEdHourDec:
		a.adjustTime(-1, 0)
	case id == idEdHourInc:
		a.adjustTime(1, 0)
	case id == idEdMinDec:
		a.adjustTime(0, -5)
	case id == idEdMinInc:
		a.adjustTime(0, 5)

	case id >= idEdLvlOff && id <= idEdLvlAuto:
		a.editor.level = Level(id - idEdLvlOff)
		a.syncTimeBoxesToActiveSlot()
		a.redraw()

	case id == idEdDayAll:
		tr := a.editor.currentTrigger()
		tr.DaysMask = DaysAll
		tr.Kind = "daily"
		a.redraw()

	case id >= idEdDayBase && id <= idEdDayBase+6:
		tr := a.editor.currentTrigger()
		bit := uint8(1 << uint(id-idEdDayBase))
		mask := tr.DaysMask
		if mask == 0 {
			mask = DaysAll
		}
		if mask == DaysAll {
			// Switching from "Every day" to toggling one day off
			mask = DaysAll &^ bit
		} else {
			mask ^= bit
		}
		if mask == 0 {
			mask = bit // Keep at least 1 day selected
		}
		tr.DaysMask = mask
		if mask == DaysAll {
			tr.Kind = "daily"
		} else {
			tr.Kind = "weekly"
		}
		a.redraw()

	case id == idEdActionApp:
		a.editor.useAppAction = true
		a.layout()
		a.syncVisibility()
		a.redraw()

	case id == idEdActionCustom:
		a.editor.useAppAction = false
		if a.getWindowText(idEdCmdBox) == "" && a.editor.original != nil {
			a.setWindowText(idEdCmdBox, a.editor.original.Command)
			a.setWindowText(idEdArgsBox, a.editor.original.Arguments)
		}
		a.layout()
		a.syncVisibility()
		a.redraw()

	case id == idEdToggleEnabled:
		a.editor.enabled = !a.editor.enabled
		winCall(user32, "InvalidateRect", a.ctrls[idEdToggleEnabled], 0, 0)
	}
}

func (a *appUI) handleKeyDown(vk H) bool {
	switch vk {
	case 0x74: // VK_F5
		if !a.editor.open {
			a.refreshAllAsync("Đã làm mới danh sách từ Task Scheduler.")
			return true
		}
	case 0x1B: // VK_ESCAPE
		if a.editor.open {
			a.editor.open = false
			a.layout()
			a.syncVisibility()
			a.redraw()
			return true
		}
	}
	return false
}

func wndProc(hwnd H, msg uint32, wParam, lParam H) H {
	a := globalApp
	if a == nil {
		return winCall(user32, "DefWindowProcW", hwnd, H(msg), wParam, lParam)
	}

	switch msg {
	case 0x0014: // WM_ERASEBKGND
		return 1

	case 0x000F: // WM_PAINT
		var ps winPaintStruct
		dc := winCall(user32, "BeginPaint", hwnd, ptrOf(&ps))
		a.paint(dc)
		winCall(user32, "EndPaint", hwnd, ptrOf(&ps))
		return 0

	case 0x0005: // WM_SIZE
		a.layout()
		a.redraw()
		return 0

	case 0x0024: // WM_GETMINMAXINFO
		mmi := lparamPtr[winMinMaxInfo](lParam)
		mmi.MinTrackSize = winPoint{X: sc(740), Y: sc(600)}
		return 0

	case 0x02E0: // WM_DPICHANGED
		newDPI := int32(wParam & 0xFFFF)
		if newDPI >= 96 && newDPI <= 480 {
			uiDPI = newDPI
			a.rebuildResources()
			r := lparamPtr[winRect](lParam)
			winCall(user32, "SetWindowPos", hwnd, 0, H(r.Left), H(r.Top), H(r.Right-r.Left), H(r.Bottom-r.Top), 0x0014)
			a.layout()
			a.redraw()
		}
		return 0

	case 0x002C: // WM_MEASUREITEM
		mi := lparamPtr[winMeasureItem](lParam)
		if mi.CtlID == idListTasks {
			mi.ItemHeight = uint32(sc(62))
			return 1
		}

	case 0x002B: // WM_DRAWITEM
		di := lparamPtr[winDrawItem](lParam)
		a.drawOwnerItem(di)
		return 1

	case 0x0133: // WM_CTLCOLOREDIT
		winCall(gdi32, "SetTextColor", wParam, a.pal.Text)
		winCall(gdi32, "SetBkColor", wParam, a.pal.InputBg)
		return a.inputBr

	case 0x0134: // WM_CTLCOLORLISTBOX
		winCall(gdi32, "SetTextColor", wParam, a.pal.Text)
		winCall(gdi32, "SetBkColor", wParam, a.pal.Card)
		return a.cardBr

	case 0x0020: // WM_SETCURSOR — lightweight hover tracking + hand cursor for buttons
		target := wParam
		newHover := 0
		for id, ch := range a.ctrls {
			if ch == target && id != idListTasks && id != idEdHourBox && id != idEdMinBox && id != idEdNameBox && id != idEdCmdBox && id != idEdArgsBox {
				newHover = id
				break
			}
		}
		if newHover != a.hoverID {
			old := a.hoverID
			a.hoverID = newHover
			if old != 0 && a.ctrls[old] != 0 {
				winCall(user32, "InvalidateRect", a.ctrls[old], 0, 0)
			}
			if newHover != 0 && a.ctrls[newHover] != 0 {
				winCall(user32, "InvalidateRect", a.ctrls[newHover], 0, 0)
			}
		}
		if newHover != 0 {
			// IDC_HAND = 32649
			hand := winCall(user32, "LoadCursorW", 0, 32649)
			winCall(user32, "SetCursor", hand)
			return 1
		}

	case 0x0111: // WM_COMMAND
		id := int(wParam & 0xFFFF)
		notify := uint16((wParam >> 16) & 0xFFFF)
		a.handleCommand(id, notify)
		return 0

	case 0x0113: // WM_TIMER
		if wParam == timerPollID && !a.editor.open {
			a.pollHardwareAsync()
		}
		return 0

	case wmRefreshDone:
		a.mu.Lock()
		res := a.pending
		a.pending = nil
		a.mu.Unlock()
		a.busy = false
		if res != nil {
			a.hw = res.hw
			if res.errMsg != "" {
				a.statusText = "Lỗi: " + res.errMsg
			} else {
				a.allTasks = res.tasks
				a.statusText = res.status
			}
		}
		a.populateTaskList()
		return 0

	case wmActionDone:
		a.mu.Lock()
		res := a.pending
		a.pending = nil
		a.mu.Unlock()
		a.busy = false
		if res != nil {
			if res.hw.DriverName != "" {
				a.hw = res.hw
			}
			if res.errMsg != "" {
				a.statusText = "Lỗi: " + res.errMsg
				a.updateActionButtonStates()
				a.redraw()
				if !a.elevated && isAccessDeniedError(res.errMsg) {
					if a.showMsgBox(
						"Cần quyền Quản trị viên (Admin)",
						"Task này yêu cầu quyền Quản trị viên để thay đổi trong Windows Task Scheduler.\n\nBạn có muốn tự động mở lại ứng dụng với quyền Admin ngay không?",
						mbYesNo|mbIconQuest,
					) == idYes {
						if err := RelaunchAsAdmin(); err == nil {
							winCall(user32, "DestroyWindow", a.hwnd)
							return 0
						}
					}
					return 0
				}
				a.showMsgBox("Thao tác thất bại", res.errMsg, mbOK|mbIconError)
				return 0
			}
			if res.status != "" {
				a.statusText = res.status
			}
			if res.reFetch {
				a.refreshAllAsync(res.status)
				return 0
			}
		}
		a.updateActionButtonStates()
		a.redraw()
		return 0

	case wmHardwarePol:
		a.updateActionButtonStates()
		a.redraw()
		return 0

	case 0x0002: // WM_DESTROY
		winCall(user32, "KillTimer", hwnd, timerPollID)
		winCall(user32, "PostQuitMessage", 0)
		return 0
	}

	return winCall(user32, "DefWindowProcW", hwnd, H(msg), wParam, lParam)
}
