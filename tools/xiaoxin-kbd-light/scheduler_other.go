//go:build !windows

package main

import "fmt"

func IsElevated() bool { return false }
func RelaunchAsAdmin() error {
	return fmt.Errorf("chỉ hỗ trợ Windows")
}
func OpenTaskSchedulerMMC() {}
func ListScheduledTasks(includeAllRoot bool) ([]ScheduledTask, error) {
	return nil, fmt.Errorf("chỉ hỗ trợ Windows")
}
func SaveScheduledTask(req TaskEditRequest, existing *ScheduledTask) error {
	return fmt.Errorf("chỉ hỗ trợ Windows")
}
func SetTaskEnabled(taskPath string, enable bool) error {
	return fmt.Errorf("chỉ hỗ trợ Windows")
}
func RunTaskNow(taskPath string) error {
	return fmt.Errorf("chỉ hỗ trợ Windows")
}
func DeleteScheduledTask(taskPath string) error {
	return fmt.Errorf("chỉ hỗ trợ Windows")
}
func EnsureAutoSyncTask(enable bool) error {
	return fmt.Errorf("chỉ hỗ trợ Windows")
}
