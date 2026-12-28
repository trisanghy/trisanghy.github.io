//go:build !windows

package main

import "fmt"

func ProbeHardware() DriverStatus {
	return DriverStatus{
		DriverName:   "UnsupportedOS",
		CurrentLevel: LevelUnknown,
		Message:      "Chỉ hỗ trợ Windows (\\\\.\\EnergyDrv)",
	}
}

func SetBacklightLevel(level Level) error {
	return fmt.Errorf("chỉ hỗ trợ Windows")
}
