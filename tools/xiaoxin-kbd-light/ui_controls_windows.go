//go:build windows

package main

import (
	"fmt"
	"syscall"
	"unsafe"
)

// Control IDs
const (
	// Header
	idBtnTheme = 101
	idBtnAdmin = 102

	// Quick level buttons (Off, Low, High, Auto)
	idBtnQuickOff  = 110
	idBtnQuickLow  = 111
	idBtnQuickHigh = 112
	idBtnQuickAuto = 113

	// Schedule list toolbar
	idBtnFilterAll = 120
	idBtnRefresh   = 121
	idBtnOpenMMC   = 122
	idBtnAddTask   = 123

	// Listbox
	idListTasks = 130

	// Task action buttons
	idBtnEditTask   = 140
	idBtnToggleTask = 141
	idBtnRunTask    = 142
	idBtnDeleteTask = 143

	// AutoSync controls
	idBtnSyncNow    = 150
	idBtnToggleSync = 151

	// Editor controls
	idEdBtnBack    = 200
	idEdPreset1    = 201 // 06:00 Off
	idEdPreset2    = 202 // 18:00 Low
	idEdPreset3    = 203 // 21:00 High
	idEdPreset4    = 204 // 23:00 Off

	// Trigger slots (up to 6 visible slots + add/remove)
	idEdSlotBase   = 210 // 210..215
	idEdSlotAdd    = 218
	idEdSlotRemove = 219

	// Time steppers & edits
	idEdHourDec = 220
	idEdHourBox = 221
	idEdHourInc = 222
	idEdMinDec  = 223
	idEdMinBox  = 224
	idEdMinInc  = 225

	// Editor level buttons
	idEdLvlOff  = 230
	idEdLvlLow  = 231
	idEdLvlHigh = 232
	idEdLvlAuto = 233

	// Editor repeat & weekday buttons
	idEdDayAll  = 240
	idEdDayBase = 241 // 241..247 = Mon..Sun

	// Task name & action mode
	idEdNameBox       = 250
	idEdActionApp     = 251
	idEdActionCustom  = 252
	idEdCmdBox        = 253
	idEdArgsBox       = 254
	idEdToggleEnabled = 255

	// Editor footer
	idEdBtnCancel = 260
	idEdBtnSave   = 261
)

type btnStyle int

const (
	btnNeutral btnStyle = iota
	btnPrimary
	btnSuccess
	btnDanger
	btnSoftPrimary
	btnLevelTile
	btnToggleSwitch
	btnDayPill
	btnSlotTab
	btnPresetChip
)

type btnVisual struct {
	Style      btnStyle
	ParentBg   H // background behind button corners
	Active     bool
	Disabled   bool
	Hovered    bool
	Pressed    bool
	Level      Level
	Subtitle   string
}

func (a *appUI) getWindowText(id int) string {
	h := a.ctrls[id]
	if h == 0 {
		return ""
	}
	n := winCall(user32, "GetWindowTextLengthW", h)
	buf := make([]uint16, n+1)
	winCall(user32, "GetWindowTextW", h, uintptr(unsafe.Pointer(&buf[0])), n+1)
	return syscall.UTF16ToString(buf)
}

func (a *appUI) setWindowText(id int, s string) {
	h := a.ctrls[id]
	if h == 0 {
		return
	}
	if a.getWindowText(id) != s {
		winCall(user32, "SetWindowTextW", h, wStr(s))
	}
}

func (a *appUI) setVisible(id int, vis bool) {
	h := a.ctrls[id]
	if h == 0 {
		return
	}
	cmd := uintptr(0) // SW_HIDE
	if vis {
		cmd = 5 // SW_SHOW
	}
	winCall(user32, "ShowWindow", h, cmd)
}

func (a *appUI) setEnabled(id int, en bool) {
	h := a.ctrls[id]
	if h == 0 {
		return
	}
	v := uintptr(0)
	if en {
		v = 1
	}
	winCall(user32, "EnableWindow", h, v)
	winCall(user32, "InvalidateRect", h, 0, 0)
}

func (a *appUI) moveCtrl(id int, x, y, w, h int32) {
	hw := a.ctrls[id]
	if hw == 0 {
		return
	}
	winCall(user32, "MoveWindow", hw, H(x), H(y), H(w), H(h), 1)
}

func (a *appUI) buttonVisualFor(id int, state uint32) btnVisual {
	pal := a.pal
	v := btnVisual{
		Style:    btnNeutral,
		ParentBg: pal.Card,
		Disabled: (state & 0x0004) != 0, // ODS_DISABLED
		Pressed:  (state & 0x0001) != 0, // ODS_SELECTED
		Hovered:  a.hoverID == id,
	}

	switch {
	case id == idBtnTheme || id == idBtnAdmin:
		v.ParentBg = pal.Bg
		if id == idBtnAdmin && !a.elevated {
			v.Style = btnSoftPrimary
		}
	case id >= idBtnQuickOff && id <= idBtnQuickAuto:
		lv := Level(id - idBtnQuickOff)
		v.Style = btnLevelTile
		v.Level = lv
		v.Active = a.hw.Available && a.hw.CurrentLevel == lv
		switch lv {
		case LevelOff:
			v.Subtitle = "Mức 0"
		case LevelLow:
			v.Subtitle = "Mức 1"
		case LevelHigh:
			v.Subtitle = "Mức 2"
		case LevelAuto:
			if a.hw.Available && !a.hw.AutoSupported {
				v.Subtitle = "Không hỗ trợ"
			} else {
				v.Subtitle = "Mức 3"
			}
		}
	case id == idBtnAddTask || id == idEdBtnSave:
		v.Style = btnPrimary
	case id == idBtnEditTask:
		v.Style = btnSoftPrimary
	case id == idBtnDeleteTask || id == idEdSlotRemove:
		v.Style = btnDanger
	case id == idBtnToggleSync:
		if a.autoSyncTask != nil && a.autoSyncTask.Enabled {
			v.Style = btnSuccess
		} else {
			v.Style = btnPrimary
		}
	case id == idBtnFilterAll:
		if a.showAllRoot {
			v.Style = btnSoftPrimary
			v.Active = true
		}
	case id == idEdBtnBack:
		v.ParentBg = pal.Card
	case id >= idEdPreset1 && id <= idEdPreset4:
		v.Style = btnPresetChip
	case id >= idEdSlotBase && id < idEdSlotBase+6:
		v.Style = btnSlotTab
		v.Active = a.editor.activeSlot == (id - idEdSlotBase)
	case id == idEdSlotAdd:
		v.Style = btnSoftPrimary
	case id >= idEdLvlOff && id <= idEdLvlAuto:
		lv := Level(id - idEdLvlOff)
		v.Style = btnLevelTile
		v.Level = lv
		v.Active = a.editor.level == lv
	case id == idEdDayAll:
		v.Style = btnDayPill
		v.Active = a.editor.currentDaysMask() == DaysAll
	case id >= idEdDayBase && id <= idEdDayBase+6:
		bit := uint8(1 << uint(id-idEdDayBase))
		v.Style = btnDayPill
		v.Active = (a.editor.currentDaysMask() & bit) != 0
	case id == idEdActionApp:
		v.Style = btnSlotTab
		v.Active = a.editor.useAppAction
	case id == idEdActionCustom:
		v.Style = btnSlotTab
		v.Active = !a.editor.useAppAction
	case id == idEdToggleEnabled:
		v.Style = btnToggleSwitch
		v.Active = a.editor.enabled
	}
	return v
}

func (a *appUI) drawOwnerItem(d *winDrawItem) {
	// Double-buffer every owner-drawn item for flicker-free GDI+ crispness
	w := d.RcItem.Right - d.RcItem.Left
	h := d.RcItem.Bottom - d.RcItem.Top
	if w <= 0 || h <= 0 {
		return
	}
	memDC := winCall(gdi32, "CreateCompatibleDC", d.HDC)
	bmp := winCall(gdi32, "CreateCompatibleBitmap", d.HDC, H(w), H(h))
	oldBmp := winCall(gdi32, "SelectObject", memDC, bmp)

	local := *d
	local.HDC = memDC
	local.RcItem = winRect{0, 0, w, h}

	if d.CtlType == 2 && int(d.CtlID) == idListTasks {
		a.drawTaskListRow(&local)
	} else if d.CtlType == 4 {
		a.drawModernButton(&local)
	}

	winCall(gdi32, "BitBlt", d.HDC, H(d.RcItem.Left), H(d.RcItem.Top), H(w), H(h), memDC, 0, 0, 0x00CC0020) // SRCCOPY
	winCall(gdi32, "SelectObject", memDC, oldBmp)
	winCall(gdi32, "DeleteObject", bmp)
	winCall(gdi32, "DeleteDC", memDC)
}

func (a *appUI) drawModernButton(d *winDrawItem) {
	id := int(d.CtlID)
	r := d.RcItem
	dc := d.HDC
	pal := a.pal
	v := a.buttonVisualFor(id, d.ItemState)
	text := a.getWindowText(id)

	fillRectSolid(dc, r, v.ParentBg)

	if v.Style == btnToggleSwitch {
		a.drawToggleSwitch(dc, r, text, v)
		return
	}

	if v.Style == btnLevelTile {
		a.drawLevelTile(dc, r, text, v)
		return
	}

	var bgCol, borderCol, inkCol H
	radius := int32(8)

	switch v.Style {
	case btnPrimary:
		bgCol = pal.Primary
		borderCol = pal.Primary
		inkCol = rgb(255, 255, 255)
		if v.Hovered {
			bgCol = pal.PrimaryHover
			borderCol = pal.PrimaryHover
		}
		if v.Pressed {
			bgCol = blendColor(pal.Primary, rgb(0, 0, 0), 0.15)
		}
	case btnSuccess:
		bgCol = pal.Success
		borderCol = pal.Success
		inkCol = rgb(255, 255, 255)
		if v.Hovered {
			bgCol = blendColor(pal.Success, rgb(255, 255, 255), 0.12)
		}
	case btnSoftPrimary:
		bgCol = pal.PrimarySoft
		borderCol = blendColor(pal.Primary, pal.Border, 0.45)
		if pal.Dark {
			inkCol = rgb(147, 197, 253)
		} else {
			inkCol = pal.Primary
		}
		if v.Hovered {
			bgCol = blendColor(pal.PrimarySoft, pal.Primary, 0.2)
		}
	case btnDanger:
		bgCol = pal.DangerSoft
		borderCol = blendColor(pal.Danger, pal.Border, 0.45)
		if pal.Dark {
			inkCol = rgb(252, 165, 165)
		} else {
			inkCol = pal.Danger
		}
		if v.Hovered {
			bgCol = pal.Danger
			borderCol = pal.Danger
			inkCol = rgb(255, 255, 255)
		}
	case btnDayPill, btnSlotTab:
		radius = 8
		if v.Active {
			bgCol = pal.Primary
			borderCol = pal.Primary
			inkCol = rgb(255, 255, 255)
		} else {
			bgCol = pal.CardAlt
			borderCol = pal.Border
			inkCol = pal.Text
			if v.Hovered {
				bgCol = pal.RowHover
				borderCol = pal.BorderStrong
			}
		}
	case btnPresetChip:
		radius = 7
		bgCol = pal.CardAlt
		borderCol = pal.Border
		inkCol = pal.Muted
		if v.Hovered {
			bgCol = pal.PrimarySoft
			borderCol = pal.Primary
			inkCol = pal.Text
		}
	default: // btnNeutral
		bgCol = pal.CardAlt
		borderCol = pal.Border
		inkCol = pal.Text
		if v.Hovered {
			bgCol = pal.RowHover
			borderCol = pal.BorderStrong
		}
		if v.Pressed {
			bgCol = blendColor(pal.CardAlt, pal.Primary, 0.14)
		}
	}

	if v.Disabled {
		bgCol = pal.CardAlt
		borderCol = pal.Border
		inkCol = pal.Muted
		if pal.Dark {
			inkCol = rgb(90, 102, 122)
		}
	}

	drawRoundRect(dc, r, bgCol, borderCol, radius, 1)
	font := a.fonts.BodyBold
	if v.Style == btnPresetChip || v.Style == btnDayPill || id == idBtnTheme || id == idBtnAdmin || id == idBtnFilterAll || id == idBtnOpenMMC {
		font = a.fonts.SmallB
	}
	pad := winRect{r.Left + sc(6), r.Top, r.Right - sc(6), r.Bottom}
	drawTextRect(dc, pad, text, inkCol, font, 0x01|0x04|0x20|0x8000)
}

func (a *appUI) drawLevelTile(dc H, r winRect, text string, v btnVisual) {
	pal := a.pal
	accent, soft, inkSoft := levelColors(pal, v.Level)

	bgCol := pal.CardAlt
	borderCol := pal.Border
	titleCol := pal.Text
	subCol := pal.Muted
	bw := float32(1)

	if v.Disabled {
		bgCol = pal.CardAlt
		borderCol = pal.Border
		titleCol = pal.Muted
		subCol = pal.Muted
	} else if v.Active {
		bgCol = soft
		borderCol = accent
		titleCol = inkSoft
		subCol = inkSoft
		bw = 2
	} else if v.Hovered {
		bgCol = pal.RowHover
		borderCol = accent
	}

	drawRoundRect(dc, r, bgCol, borderCol, 10, bw)

	// Accent dot indicator on top-right when active
	if v.Active && !v.Disabled {
		dotSize := sc(8)
		dot := winRect{r.Right - sc(14), r.Top + sc(8), r.Right - sc(14) + dotSize, r.Top + sc(8) + dotSize}
		drawRoundRect(dc, dot, accent, accent, 4, 0)
	}

	if v.Subtitle != "" && (r.Bottom-r.Top) >= sc(40) {
		topR := winRect{r.Left + sc(6), r.Top + sc(5), r.Right - sc(6), r.Top + sc(26)}
		botR := winRect{r.Left + sc(6), r.Top + sc(25), r.Right - sc(6), r.Bottom - sc(4)}
		drawTextRect(dc, topR, text, titleCol, a.fonts.BodyBold, 0x01|0x04|0x20|0x8000)
		drawTextRect(dc, botR, v.Subtitle, subCol, a.fonts.Small, 0x01|0x04|0x20|0x8000)
	} else {
		pad := winRect{r.Left + sc(6), r.Top, r.Right - sc(6), r.Bottom}
		drawTextRect(dc, pad, text, titleCol, a.fonts.BodyBold, 0x01|0x04|0x20|0x8000)
	}
}

func (a *appUI) drawToggleSwitch(dc H, r winRect, text string, v btnVisual) {
	pal := a.pal
	bgCol := pal.CardAlt
	borderCol := pal.Border
	if v.Hovered {
		bgCol = pal.RowHover
		borderCol = pal.BorderStrong
	}
	drawRoundRect(dc, r, bgCol, borderCol, 10, 1)

	labelR := winRect{r.Left + sc(14), r.Top, r.Right - sc(74), r.Bottom}
	drawTextRect(dc, labelR, text, pal.Text, a.fonts.Body, 0x04|0x20|0x8000)

	// Pill switch on the right
	swW := sc(46)
	swH := sc(24)
	midY := (r.Top + r.Bottom) / 2
	swR := winRect{r.Right - sc(14) - swW, midY - swH/2, r.Right - sc(14), midY + swH/2}
	trackCol := pal.BorderStrong
	if v.Active {
		trackCol = pal.Success
	}
	drawRoundRect(dc, swR, trackCol, trackCol, 12, 0)

	knobSize := swH - sc(6)
	knobX := swR.Left + sc(3)
	if v.Active {
		knobX = swR.Right - sc(3) - knobSize
	}
	knobR := winRect{knobX, midY - knobSize/2, knobX + knobSize, midY + knobSize/2}
	drawRoundRect(dc, knobR, rgb(255, 255, 255), rgb(255, 255, 255), 9, 0)
}

func (a *appUI) drawTaskListRow(d *winDrawItem) {
	dc := d.HDC
	r := d.RcItem
	pal := a.pal

	fillRectSolid(dc, r, pal.Card)
	if d.ItemID == 0xFFFFFFFF || int(d.ItemID) >= len(a.displayTasks) {
		return
	}

	task := a.displayTasks[int(d.ItemID)]
	selected := (d.ItemState & 0x0001) != 0

	cardR := winRect{r.Left + sc(4), r.Top + sc(3), r.Right - sc(4), r.Bottom - sc(3)}
	rowBg := pal.CardAlt
	rowBorder := pal.Border
	bw := float32(1)
	if selected {
		rowBg = pal.RowSelected
		rowBorder = pal.Primary
		bw = 1.5
	}
	drawRoundRect(dc, cardR, rowBg, rowBorder, 10, bw)

	// Left accent strip when selected
	if selected {
		strip := winRect{cardR.Left + sc(3), cardR.Top + sc(10), cardR.Left + sc(7), cardR.Bottom - sc(10)}
		drawRoundRect(dc, strip, pal.Primary, pal.Primary, 2, 0)
	}

	// 1. Time pill
	timeX := cardR.Left + sc(14)
	timeW := sc(112)
	timeR := winRect{timeX, cardR.Top + sc(10), timeX + timeW, cardR.Bottom - sc(10)}
	timeBg := pal.InputBg
	timeInk := pal.Text
	if !task.Enabled {
		timeInk = pal.Muted
	}
	drawRoundRect(dc, timeR, timeBg, pal.Border, 8, 1)
	timeFont := a.fonts.TimeBig
	timeLabel := task.PrimaryTimeLabel()
	if len(timeLabel) > 6 {
		timeFont = a.fonts.SmallB
	}
	drawTextRect(dc, timeR, timeLabel, timeInk, timeFont, 0x01|0x04|0x20|0x8000)

	// 2. Level colored badge
	lvlX := timeR.Right + sc(10)
	lvlW := sc(84)
	midY := (cardR.Top + cardR.Bottom) / 2
	lvlR := winRect{lvlX, midY - sc(14), lvlX + lvlW, midY + sc(14)}
	accent, soft, inkSoft := levelColors(pal, task.Level)
	drawPill(dc, lvlR, task.Level.LabelVI(), soft, blendColor(accent, soft, 0.5), inkSoft, a.fonts.SmallB)

	// 3. Right status pill
	statusW := sc(86)
	statusR := winRect{cardR.Right - sc(12) - statusW, midY - sc(13), cardR.Right - sc(12), midY + sc(13)}
	if task.Enabled {
		statusInk := pal.Success
		if pal.Dark {
			statusInk = rgb(110, 231, 183)
		}
		drawPill(dc, statusR, "● Đang bật", pal.SuccessSoft, blendColor(pal.Success, pal.SuccessSoft, 0.5), statusInk, a.fonts.SmallB)
	} else {
		drawPill(dc, statusR, "○ Đang tắt", pal.SlateSoft, pal.Border, pal.Muted, a.fonts.SmallB)
	}

	// 4. Center text block (Task Name + Repeat/Source subtitle)
	textL := lvlR.Right + sc(14)
	textR := statusR.Left - sc(10)
	if textR > textL+sc(40) {
		nameR := winRect{textL, cardR.Top + sc(8), textR, midY + sc(2)}
		subR := winRect{textL, midY + sc(1), textR, cardR.Bottom - sc(7)}

		nameCol := pal.Text
		if !task.Enabled {
			nameCol = pal.Muted
		}
		drawTextRect(dc, nameR, task.Name, nameCol, a.fonts.BodyBold, 0x04|0x20|0x8000)

		sub := fmt.Sprintf("%s  •  %s", task.RepeatLabelVI(), task.Source.LabelVI())
		drawTextRect(dc, subR, sub, pal.Muted, a.fonts.Small, 0x04|0x20|0x8000)
	}
}
