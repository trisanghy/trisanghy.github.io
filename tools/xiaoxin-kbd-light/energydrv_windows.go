//go:build windows

package main

import (
	"encoding/binary"
	"fmt"
	"os"
	"strings"
	"syscall"
	"unsafe"
)

const (
	energyDrvPath = `\\.\EnergyDrv`
	ibmPmDrvPath  = `\\.\IBMPmDrv`

	ioctlEnergyKblControl = 0x83102144
	ioctlIBMPmGet         = 0x00222680
	ioctlIBMPmSet         = 0x00222684

	genericRead        = 0x80000000
	genericWrite       = 0x40000000
	fileShareRead      = 0x00000001
	fileShareWrite     = 0x00000002
	openExisting       = 3
	fileAttributeNorm  = 0x80
	errorAccessDenied  = 5
	errorFileNotFound  = 2
	errorPathNotFound  = 3
)

var (
	kernel32DLL         = syscall.NewLazyDLL("kernel32.dll")
	procCreateFileW     = kernel32DLL.NewProc("CreateFileW")
	procDeviceIoControl = kernel32DLL.NewProc("DeviceIoControl")
	procCloseHandle     = kernel32DLL.NewProc("CloseHandle")
)

func openDeviceHandle(path string) (syscall.Handle, uint32) {
	p, _ := syscall.UTF16PtrFromString(path)
	// Try GENERIC_READ first (works without elevation on EnergyDrv/IBMPmDrv),
	// then fall back to GENERIC_READ|GENERIC_WRITE if needed.
	modes := []uint32{genericRead, genericRead | genericWrite}
	var lastErr uint32
	for _, access := range modes {
		r, _, err := procCreateFileW.Call(
			uintptr(unsafe.Pointer(p)),
			uintptr(access),
			uintptr(fileShareRead|fileShareWrite),
			0,
			uintptr(openExisting),
			uintptr(fileAttributeNorm),
			0,
		)
		h := syscall.Handle(r)
		if h != syscall.InvalidHandle && h != 0 {
			return h, 0
		}
		if errno, ok := err.(syscall.Errno); ok {
			lastErr = uint32(errno)
		}
		if lastErr == errorFileNotFound || lastErr == errorPathNotFound {
			break
		}
	}
	return syscall.InvalidHandle, lastErr
}

func deviceIoctlU32(h syscall.Handle, code uint32, inVal uint32) (uint32, bool, uint32) {
	var inBuf [4]byte
	var outBuf [4]byte
	binary.LittleEndian.PutUint32(inBuf[:], inVal)
	var bytesReturned uint32
	r, _, err := procDeviceIoControl.Call(
		uintptr(h),
		uintptr(code),
		uintptr(unsafe.Pointer(&inBuf[0])),
		4,
		uintptr(unsafe.Pointer(&outBuf[0])),
		4,
		uintptr(unsafe.Pointer(&bytesReturned)),
		0,
	)
	if r == 0 {
		var codeErr uint32
		if errno, ok := err.(syscall.Errno); ok {
			codeErr = uint32(errno)
		}
		return 0, false, codeErr
	}
	return binary.LittleEndian.Uint32(outBuf[:]), true, 0
}

// Fake-file backend for safe automated testing when XIAOXIN_KBD_FAKE_FILE is set.
func fakeFilePath() string {
	return strings.TrimSpace(os.Getenv("XIAOXIN_KBD_FAKE_FILE"))
}

func fakeProbe() DriverStatus {
	fp := fakeFilePath()
	b, err := os.ReadFile(fp)
	lv := LevelOff
	if err == nil {
		if parsed, ok := ParseLevel(strings.TrimSpace(string(b))); ok {
			lv = parsed
		}
	}
	return DriverStatus{
		DriverName:    "EnergyDrv (Fake)",
		Available:     true,
		CurrentLevel:  lv,
		MaxLevel:      3,
		AutoSupported: true,
		Message:       "Chế độ mô phỏng EnergyDrv đang bật",
	}
}

func fakeSet(lv Level) error {
	return os.WriteFile(fakeFilePath(), []byte(lv.Key()), 0600)
}

func queryEnergyDrv(h syscall.Handle) DriverStatus {
	st := DriverStatus{
		DriverName:   "EnergyDrv",
		CurrentLevel: LevelUnknown,
		MaxLevel:     2,
	}

	capVal, capOk, _ := deviceIoctlU32(h, ioctlEnergyKblControl, 0x01)
	st.RawCap = capVal

	levels := 3
	if capOk && (capVal&1) != 0 {
		top := int(capVal >> 1)
		if top == 0 {
			st.Unsupported = true
			st.Message = "Driver EnergyDrv báo thiết bị không có đèn bàn phím"
			return st
		}
		if top >= 1 && top <= 3 {
			levels = top
		}
	}

	// Query current level: try (levels<<4)|0x02 first, fallback to 0x32 / 0x22.
	queryCmds := []uint32{uint32((levels << 4) | 0x02)}
	if queryCmds[0] != 0x32 {
		queryCmds = append(queryCmds, 0x32)
	}
	if queryCmds[0] != 0x22 {
		queryCmds = append(queryCmds, 0x22)
	}

	var curVal uint32
	var curOk bool
	for _, qc := range queryCmds {
		v, ok, _ := deviceIoctlU32(h, ioctlEnergyKblControl, qc)
		if ok && (v&1) != 0 {
			curVal = v
			curOk = true
			break
		}
	}
	st.RawStatus = curVal
	if !curOk {
		st.Unsupported = true
		st.Message = "EnergyDrv không phản hồi trạng thái đèn bàn phím"
		return st
	}

	lv := int((curVal >> 1) & 0x7FFF)
	if lv > 3 {
		st.Unsupported = true
		st.Message = fmt.Sprintf("Phản hồi EnergyDrv không hợp lệ (0x%08X)", curVal)
		return st
	}

	autoSupported := levels == 3 && (curVal&0x10000) != 0
	if !autoSupported && levels == 3 {
		// Older 2-level models or models without Auto bit 0x10000
		if lv < 3 {
			levels = 2
		} else {
			autoSupported = true
		}
	}
	if lv > levels {
		levels = lv
	}

	st.Available = true
	st.CurrentLevel = Level(lv)
	st.MaxLevel = levels
	st.AutoSupported = autoSupported
	if autoSupported {
		st.Message = "EnergyDrv sẵn sàng • Hỗ trợ Tắt / Thấp / Cao / Tự động"
	} else {
		st.Message = fmt.Sprintf("EnergyDrv sẵn sàng • Hỗ trợ %d mức sáng", levels)
	}
	return st
}

func setEnergyDrv(h syscall.Handle, level Level) error {
	st := queryEnergyDrv(h)
	if !st.Available {
		return fmt.Errorf("%s", st.Message)
	}
	if int(level) < 0 || int(level) > st.MaxLevel {
		return fmt.Errorf("bàn phím này không hỗ trợ mức %s", level.LongLabelVI())
	}
	if level == LevelAuto && !st.AutoSupported {
		return fmt.Errorf("máy này không hỗ trợ chế độ Tự động (Auto)")
	}

	// Standard Lenovo Xiaoxin/IdeaPad/ThinkBook command: (level<<16) | 0x33 (or (levels<<4)|0x03).
	primaryNibble := uint32(0x33)
	if st.MaxLevel == 1 || st.MaxLevel == 2 {
		// Try 0x33 first (confirmed by Glim & KeyboardBacklightForLenovo), fallback to (maxLevel<<4)|0x03.
		primaryNibble = 0x33
	}
	cmd1 := (uint32(level) << 16) | primaryNibble
	_, ok, errCode := deviceIoctlU32(h, ioctlEnergyKblControl, cmd1)
	if ok {
		return nil
	}
	altNibble := uint32((st.MaxLevel << 4) | 0x03)
	if altNibble != primaryNibble {
		cmd2 := (uint32(level) << 16) | altNibble
		if _, ok2, _ := deviceIoctlU32(h, ioctlEnergyKblControl, cmd2); ok2 {
			return nil
		}
	}
	return fmt.Errorf("EnergyDrv từ chối lệnh đặt mức %s (mã lỗi Win32 %d)", level.LongLabelVI(), errCode)
}

func queryIBMPmDrv(h syscall.Handle) DriverStatus {
	st := DriverStatus{
		DriverName:   "IBMPmDrv",
		CurrentLevel: LevelUnknown,
		MaxLevel:     2,
	}
	val, ok, _ := deviceIoctlU32(h, ioctlIBMPmGet, 0)
	st.RawStatus = val
	if !ok || (val&0x80000000) != 0 || (val&0x50000) != 0x50000 {
		st.Unsupported = true
		st.Message = "IBMPmDrv không hỗ trợ đèn bàn phím"
		return st
	}
	top := int((val >> 8) & 0xF)
	lv := int(val & 0xF)
	if top < 1 {
		st.Unsupported = true
		return st
	}
	if top > 2 {
		top = 2
	}
	st.Available = true
	st.CurrentLevel = Level(lv)
	st.MaxLevel = top
	st.AutoSupported = false
	st.Message = "IBMPmDrv (ThinkPad) sẵn sàng"
	return st
}

func setIBMPmDrv(h syscall.Handle, level Level) error {
	val, ok, errCode := deviceIoctlU32(h, ioctlIBMPmGet, 0)
	if !ok || (val&0x80000000) != 0 || (val&0x50000) != 0x50000 {
		return fmt.Errorf("IBMPmDrv không hỗ trợ (mã lỗi %d)", errCode)
	}
	top := int((val >> 8) & 0xF)
	if top > 2 {
		top = 2
	}
	if int(level) < 0 || int(level) > top {
		return fmt.Errorf("máy này không hỗ trợ mức %s", level.LongLabelVI())
	}
	inVal := ((val >> 13) & 0x100) | (val & 0xF0) | uint32(level)
	outVal, ok, errCode := deviceIoctlU32(h, ioctlIBMPmSet, inVal)
	if !ok || (outVal&0x80000000) != 0 {
		return fmt.Errorf("IBMPmDrv không áp dụng được mức %s (mã lỗi %d)", level.LongLabelVI(), errCode)
	}
	return nil
}

// ProbeHardware checks \\.\EnergyDrv (primary for Lenovo Xiaoxin 14 Pro) and falls back to \\.\IBMPmDrv.
func ProbeHardware() DriverStatus {
	if fakeFilePath() != "" {
		return fakeProbe()
	}

	h, errCode := openDeviceHandle(energyDrvPath)
	if h != syscall.InvalidHandle {
		defer procCloseHandle.Call(uintptr(h))
		st := queryEnergyDrv(h)
		if st.Available {
			return st
		}
		// Keep trying IBMPmDrv if EnergyDrv answered unsupported
		if h2, _ := openDeviceHandle(ibmPmDrvPath); h2 != syscall.InvalidHandle {
			defer procCloseHandle.Call(uintptr(h2))
			if st2 := queryIBMPmDrv(h2); st2.Available {
				return st2
			}
		}
		return st
	}

	if errCode == errorAccessDenied {
		return DriverStatus{
			DriverName:   "EnergyDrv",
			AccessDenied: true,
			CurrentLevel: LevelUnknown,
			Message:      "Không có quyền truy cập \\\\.\\EnergyDrv — hãy chạy với quyền Quản trị viên (Admin)",
		}
	}

	// Try ThinkPad IBMPmDrv fallback
	if h2, err2 := openDeviceHandle(ibmPmDrvPath); h2 != syscall.InvalidHandle {
		defer procCloseHandle.Call(uintptr(h2))
		return queryIBMPmDrv(h2)
	} else if err2 == errorAccessDenied {
		return DriverStatus{
			DriverName:   "IBMPmDrv",
			AccessDenied: true,
			CurrentLevel: LevelUnknown,
			Message:      "Không có quyền truy cập \\\\.\\IBMPmDrv — hãy chạy với quyền Quản trị viên (Admin)",
		}
	}

	return DriverStatus{
		CurrentLevel: LevelUnknown,
		Message:      "Chưa tìm thấy driver \\\\.\\EnergyDrv (Lenovo ACPI Virtual Power Controller)",
	}
}

// SetBacklightLevel writes the requested keyboard backlight level via EnergyDrv (or IBMPmDrv fallback).
func SetBacklightLevel(level Level) error {
	if !level.Valid() {
		return fmt.Errorf("mức đèn không hợp lệ: %d", level)
	}
	if fakeFilePath() != "" {
		return fakeSet(level)
	}

	h, errCode := openDeviceHandle(energyDrvPath)
	if h != syscall.InvalidHandle {
		defer procCloseHandle.Call(uintptr(h))
		return setEnergyDrv(h, level)
	}
	if errCode == errorAccessDenied {
		return fmt.Errorf("không có quyền truy cập \\\\.\\EnergyDrv (hãy chạy với quyền Admin)")
	}

	if h2, err2 := openDeviceHandle(ibmPmDrvPath); h2 != syscall.InvalidHandle {
		defer procCloseHandle.Call(uintptr(h2))
		return setIBMPmDrv(h2, level)
	} else if err2 == errorAccessDenied {
		return fmt.Errorf("không có quyền truy cập \\\\.\\IBMPmDrv (hãy chạy với quyền Admin)")
	}

	return fmt.Errorf("không tìm thấy driver \\\\.\\EnergyDrv (mã lỗi Win32 %d)", errCode)
}
