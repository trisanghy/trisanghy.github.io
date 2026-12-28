//go:build windows

package main

import (
	"math"
	"os/exec"
	"strings"
	"syscall"
	"unsafe"
)

type H = uintptr

var (
	user32   = syscall.NewLazyDLL("user32.dll")
	gdi32    = syscall.NewLazyDLL("gdi32.dll")
	dwmapi   = syscall.NewLazyDLL("dwmapi.dll")
	gdiplus  = syscall.NewLazyDLL("gdiplus.dll")
	comctl32 = syscall.NewLazyDLL("comctl32.dll")
)

func winCall(dll *syscall.LazyDLL, name string, args ...uintptr) uintptr {
	r, _, _ := dll.NewProc(name).Call(args...)
	return r
}

func wStr(s string) uintptr {
	p, _ := syscall.UTF16PtrFromString(s)
	return uintptr(unsafe.Pointer(p))
}

func ptrOf[T any](p *T) uintptr {
	return uintptr(unsafe.Pointer(p))
}

func lparamPtr[T any](p uintptr) *T {
	return (*T)(*(*unsafe.Pointer)(unsafe.Pointer(&p)))
}

type winRect struct {
	Left, Top, Right, Bottom int32
}

type winPoint struct {
	X, Y int32
}

type winMsg struct {
	Wnd     H
	Message uint32
	W, L    H
	Time    uint32
	Pt      winPoint
	Private uint32
}

type winPaintStruct struct {
	DC        H
	Erase     int32
	PaintRect winRect
	Restore   int32
	IncUpdate int32
	Reserved  [32]byte
}

type winWndClassEx struct {
	Size       uint32
	Style      uint32
	WndProc    H
	ClsExtra   int32
	WndExtra   int32
	Instance   H
	Icon       H
	Cursor     H
	Background H
	MenuName   H
	ClassName  H
	IconSm     H
}

type winDrawItem struct {
	CtlType    uint32
	CtlID      uint32
	ItemID     uint32
	ItemAction uint32
	ItemState  uint32
	HwndItem   H
	HDC        H
	RcItem     winRect
	ItemData   H
}

type winMeasureItem struct {
	CtlType    uint32
	CtlID      uint32
	ItemID     uint32
	ItemWidth  uint32
	ItemHeight uint32
	ItemData   H
}

type winMonitorInfo struct {
	Size    uint32
	Monitor winRect
	Work    winRect
	Flags   uint32
}

type winMinMaxInfo struct {
	Reserved     winPoint
	MaxSize      winPoint
	MaxPosition  winPoint
	MinTrackSize winPoint
	MaxTrackSize winPoint
}

type winTrackMouseEvent struct {
	Size      uint32
	Flags     uint32
	HwndTrack H
	HoverTime uint32
}

// Color helpers (Win32 COLORREF is 0x00BBGGRR)
func rgb(r, g, b uint8) H {
	return H(r) | H(g)<<8 | H(b)<<16
}

func argb(c H) H {
	return 0xFF000000 | ((c & 0xFF) << 16) | (c & 0x00FF00) | ((c >> 16) & 0xFF)
}

func blendColor(a, b H, f float64) H {
	if f < 0 {
		f = 0
	}
	if f > 1 {
		f = 1
	}
	r := uint8(float64(a&0xFF)*(1-f) + float64(b&0xFF)*f)
	g := uint8(float64((a>>8)&0xFF)*(1-f) + float64((b>>8)&0xFF)*f)
	bl := uint8(float64((a>>16)&0xFF)*(1-f) + float64((b>>16)&0xFF)*f)
	return rgb(r, g, bl)
}

type themePalette struct {
	Dark         bool
	Bg           H
	Card         H
	CardAlt      H
	InputBg      H
	Border       H
	BorderStrong H
	Text         H
	Muted        H
	Primary      H
	PrimaryHover H
	PrimarySoft  H
	Success      H
	SuccessSoft  H
	Warning      H
	WarningSoft  H
	Danger       H
	DangerSoft   H
	Purple       H
	PurpleSoft   H
	Slate        H
	SlateSoft    H
	RowHover     H
	RowSelected  H
}

func makePalette(dark bool) themePalette {
	if dark {
		return themePalette{
			Dark:         true,
			Bg:           rgb(15, 23, 42),   // #0F172A
			Card:         rgb(30, 41, 59),   // #1E293B
			CardAlt:      rgb(38, 51, 73),   // #263349
			InputBg:      rgb(19, 28, 49),   // #131C31
			Border:       rgb(51, 65, 85),   // #334155
			BorderStrong: rgb(71, 85, 105),  // #475569
			Text:         rgb(248, 250, 252),// #F8FAFC
			Muted:        rgb(148, 163, 184),// #94A3B8
			Primary:      rgb(59, 130, 246), // #3B82F6
			PrimaryHover: rgb(96, 165, 250), // #60A5FA
			PrimarySoft:  rgb(30, 58, 108),  // deep blue tint
			Success:      rgb(16, 185, 129), // #10B981
			SuccessSoft:  rgb(16, 66, 56),   // deep emerald tint
			Warning:      rgb(245, 158, 11), // #F59E0B
			WarningSoft:  rgb(82, 54, 18),   // deep amber tint
			Danger:       rgb(239, 68, 68),  // #EF4444
			DangerSoft:   rgb(86, 31, 41),   // deep red tint
			Purple:       rgb(139, 92, 246), // #8B5CF6
			PurpleSoft:   rgb(56, 39, 102),  // deep violet tint
			Slate:        rgb(100, 116, 139),// #64748B
			SlateSoft:    rgb(51, 65, 85),   // #334155
			RowHover:     rgb(39, 52, 74),
			RowSelected:  rgb(34, 57, 94),
		}
	}
	return themePalette{
		Dark:         false,
		Bg:           rgb(241, 245, 249), // #F1F5F9
		Card:         rgb(255, 255, 255), // #FFFFFF
		CardAlt:      rgb(248, 250, 252), // #F8FAFC
		InputBg:      rgb(255, 255, 255), // #FFFFFF
		Border:       rgb(203, 213, 225), // #CBD5E1
		BorderStrong: rgb(148, 163, 184), // #94A3B8
		Text:         rgb(15, 23, 42),    // #0F172A
		Muted:        rgb(100, 116, 139), // #64748B
		Primary:      rgb(37, 99, 235),   // #2563EB
		PrimaryHover: rgb(59, 130, 246),  // #3B82F6
		PrimarySoft:  rgb(219, 234, 254), // #DBEAFE
		Success:      rgb(5, 150, 105),   // #059669
		SuccessSoft:  rgb(209, 250, 229), // #D1FAE5
		Warning:      rgb(217, 119, 6),   // #D97706
		WarningSoft:  rgb(254, 243, 199), // #FEF3C7
		Danger:       rgb(220, 38, 38),   // #DC2626
		DangerSoft:   rgb(254, 226, 226), // #FEE2E2
		Purple:       rgb(124, 58, 237),  // #7C3AED
		PurpleSoft:   rgb(237, 233, 254), // #EDE9FE
		Slate:        rgb(71, 85, 105),   // #475569
		SlateSoft:    rgb(226, 232, 240), // #E2E8F0
		RowHover:     rgb(241, 245, 249),
		RowSelected:  rgb(224, 238, 255),
	}
}

func detectWindowsDarkMode() bool {
	cmd := exec.Command("reg", "query", `HKCU\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize`, "/v", "AppsUseLightTheme")
	cmd.SysProcAttr = &syscall.SysProcAttr{HideWindow: true}
	out, err := cmd.Output()
	if err != nil {
		return true
	}
	fields := strings.Fields(string(out))
	if len(fields) > 0 && fields[len(fields)-1] == "0x1" {
		return false
	}
	return true
}

// DPI scaling
var uiDPI int32 = 96

func initProcessDPI() {
	// DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2 = -4
	p := user32.NewProc("SetProcessDpiAwarenessContext")
	if p.Find() == nil {
		p.Call(^uintptr(3))
	}
	q := user32.NewProc("GetDpiForSystem")
	if q.Find() == nil {
		if d, _, _ := q.Call(); d >= 96 && d <= 480 {
			uiDPI = int32(d)
		}
	}
}

func syncWindowDPI(hwnd H) {
	q := user32.NewProc("GetDpiForWindow")
	if q.Find() == nil {
		if d, _, _ := q.Call(hwnd); d >= 96 && d <= 480 {
			uiDPI = int32(d)
		}
	}
}

func sc(n int32) int32 {
	return (n*uiDPI + 48) / 96
}

func styleWindowDWM(hwnd H, pal themePalette) {
	dark := uint32(0)
	if pal.Dark {
		dark = 1
	}
	// DWMWA_USE_IMMERSIVE_DARK_MODE = 20
	winCall(dwmapi, "DwmSetWindowAttribute", hwnd, 20, ptrOf(&dark), 4)
	// DWMWA_WINDOW_CORNER_PREFERENCE = 33 (DWMWCP_ROUND = 2)
	corner := uint32(2)
	winCall(dwmapi, "DwmSetWindowAttribute", hwnd, 33, ptrOf(&corner), 4)
	// DWMWA_CAPTION_COLOR = 35
	capCol := uint32(pal.Bg)
	winCall(dwmapi, "DwmSetWindowAttribute", hwnd, 35, ptrOf(&capCol), 4)
	// DWMWA_TEXT_COLOR = 36
	txtCol := uint32(pal.Text)
	winCall(dwmapi, "DwmSetWindowAttribute", hwnd, 36, ptrOf(&txtCol), 4)
}

// Fonts
type fontSet struct {
	Title    H
	Section  H
	Body     H
	BodyBold H
	Small    H
	SmallB   H
	TimeBig  H
}

func createFont(px int32, weight int32) H {
	// CLEARTYPE_QUALITY = 5, DEFAULT_CHARSET = 1
	return winCall(gdi32, "CreateFontW",
		H(uint32(-sc(px))), 0, 0, 0,
		H(weight), 0, 0, 0,
		1, 0, 0, 5, 0,
		wStr("Segoe UI"),
	)
}

func buildFonts() fontSet {
	return fontSet{
		Title:    createFont(20, 700),
		Section:  createFont(15, 600),
		Body:     createFont(14, 400),
		BodyBold: createFont(14, 600),
		Small:    createFont(12, 400),
		SmallB:   createFont(12, 600),
		TimeBig:  createFont(17, 700),
	}
}

func (fs *fontSet) destroy() {
	for _, f := range []H{fs.Title, fs.Section, fs.Body, fs.BodyBold, fs.Small, fs.SmallB, fs.TimeBig} {
		if f != 0 {
			winCall(gdi32, "DeleteObject", f)
		}
	}
	*fs = fontSet{}
}

// GDI+ anti-aliased rounded rectangle rendering
type gdipStartupInput struct {
	Version uint32
	Cb      H
	NoTh    int32
	NoCod   int32
}

var gdipToken H

func ensureGdip() bool {
	if gdipToken != 0 {
		return true
	}
	in := gdipStartupInput{Version: 1}
	r := winCall(gdiplus, "GdiplusStartup", ptrOf(&gdipToken), ptrOf(&in), 0)
	return r == 0 && gdipToken != 0
}

func shutdownGdip() {
	if gdipToken != 0 {
		winCall(gdiplus, "GdiplusShutdown", gdipToken)
		gdipToken = 0
	}
}

func fp32(v float32) H {
	return H(math.Float32bits(v))
}

func fillRectSolid(dc H, r winRect, col H) {
	br := winCall(gdi32, "CreateSolidBrush", col)
	winCall(user32, "FillRect", dc, ptrOf(&r), br)
	winCall(gdi32, "DeleteObject", br)
}

func drawRoundRect(dc H, r winRect, fillCol, borderCol H, radiusPx int32, borderWidth float32) {
	if r.Right <= r.Left || r.Bottom <= r.Top {
		return
	}
	if ensureGdip() {
		var gr H
		if winCall(gdiplus, "GdipCreateFromHDC", dc, ptrOf(&gr)) == 0 && gr != 0 {
			defer winCall(gdiplus, "GdipDeleteGraphics", gr)
			// SmoothingModeAntiAlias = 4, PixelOffsetModeHalf = 4
			winCall(gdiplus, "GdipSetSmoothingMode", gr, 4)
			winCall(gdiplus, "GdipSetPixelOffsetMode", gr, 4)

			var path H
			if winCall(gdiplus, "GdipCreatePath", 0, ptrOf(&path)) == 0 && path != 0 {
				defer winCall(gdiplus, "GdipDeletePath", path)
				x := float32(r.Left) + 0.5
				y := float32(r.Top) + 0.5
				w := float32(r.Right-r.Left) - 1
				h := float32(r.Bottom-r.Top) - 1
				d := float32(sc(radiusPx) * 2)
				if d > w {
					d = w
				}
				if d > h {
					d = h
				}
				if d < 1 {
					winCall(gdiplus, "GdipAddPathRectangle", path, fp32(x), fp32(y), fp32(w), fp32(h))
				} else {
					winCall(gdiplus, "GdipAddPathArc", path, fp32(x), fp32(y), fp32(d), fp32(d), fp32(180), fp32(90))
					winCall(gdiplus, "GdipAddPathArc", path, fp32(x+w-d), fp32(y), fp32(d), fp32(d), fp32(270), fp32(90))
					winCall(gdiplus, "GdipAddPathArc", path, fp32(x+w-d), fp32(y+h-d), fp32(d), fp32(d), fp32(0), fp32(90))
					winCall(gdiplus, "GdipAddPathArc", path, fp32(x), fp32(y+h-d), fp32(d), fp32(d), fp32(90), fp32(90))
					winCall(gdiplus, "GdipClosePathFigure", path)
				}

				var br H
				if winCall(gdiplus, "GdipCreateSolidFill", argb(fillCol), ptrOf(&br)) == 0 && br != 0 {
					winCall(gdiplus, "GdipFillPath", gr, br, path)
					winCall(gdiplus, "GdipDeleteBrush", br)
				}
				if borderWidth > 0 && borderCol != fillCol {
					var pen H
					bw := borderWidth * float32(uiDPI) / 96.0
					if bw < 1 {
						bw = 1
					}
					if winCall(gdiplus, "GdipCreatePen1", argb(borderCol), fp32(bw), 2, ptrOf(&pen)) == 0 && pen != 0 {
						winCall(gdiplus, "GdipDrawPath", gr, pen, path)
						winCall(gdiplus, "GdipDeletePen", pen)
					}
				}
				return
			}
		}
	}

	// GDI fallback
	br := winCall(gdi32, "CreateSolidBrush", fillCol)
	pen := winCall(gdi32, "CreatePen", 0, 1, borderCol)
	ob := winCall(gdi32, "SelectObject", dc, br)
	op := winCall(gdi32, "SelectObject", dc, pen)
	rad := sc(radiusPx) * 2
	winCall(gdi32, "RoundRect", dc, H(r.Left), H(r.Top), H(r.Right), H(r.Bottom), H(rad), H(rad))
	winCall(gdi32, "SelectObject", dc, ob)
	winCall(gdi32, "SelectObject", dc, op)
	winCall(gdi32, "DeleteObject", br)
	winCall(gdi32, "DeleteObject", pen)
}

func drawTextRect(dc H, r winRect, text string, col, font H, flags H) {
	if text == "" || r.Right <= r.Left || r.Bottom <= r.Top {
		return
	}
	old := winCall(gdi32, "SelectObject", dc, font)
	winCall(gdi32, "SetBkMode", dc, 1) // TRANSPARENT
	winCall(gdi32, "SetTextColor", dc, col)
	// DT_NOPREFIX = 0x800
	winCall(user32, "DrawTextW", dc, wStr(text), ^uintptr(0), ptrOf(&r), flags|0x800)
	winCall(gdi32, "SelectObject", dc, old)
}

func drawPill(dc H, r winRect, text string, bgCol, borderCol, textCol, font H) {
	rad := (r.Bottom - r.Top) / 2
	// Convert physical radius back to logical approx for drawRoundRect
	logRad := (rad*96 + uiDPI/2) / uiDPI
	if logRad < 6 {
		logRad = 6
	}
	drawRoundRect(dc, r, bgCol, borderCol, logRad, 1)
	// DT_CENTER | DT_VCENTER | DT_SINGLELINE | DT_END_ELLIPSIS
	drawTextRect(dc, r, text, textCol, font, 0x01|0x04|0x20|0x8000)
}

func levelColors(pal themePalette, lv Level) (accent, soft, textOnSoft H) {
	switch lv {
	case LevelOff:
		if pal.Dark {
			return pal.Slate, pal.SlateSoft, rgb(226, 232, 240)
		}
		return pal.Slate, pal.SlateSoft, rgb(51, 65, 85)
	case LevelLow:
		if pal.Dark {
			return pal.Primary, pal.PrimarySoft, rgb(147, 197, 253)
		}
		return pal.Primary, pal.PrimarySoft, rgb(29, 78, 216)
	case LevelHigh:
		if pal.Dark {
			return pal.Warning, pal.WarningSoft, rgb(252, 211, 77)
		}
		return pal.Warning, pal.WarningSoft, rgb(180, 83, 9)
	case LevelAuto:
		if pal.Dark {
			return pal.Purple, pal.PurpleSoft, rgb(196, 181, 253)
		}
		return pal.Purple, pal.PurpleSoft, rgb(109, 40, 217)
	default:
		return pal.Slate, pal.SlateSoft, pal.Muted
	}
}
