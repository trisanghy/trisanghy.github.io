//go:build (!windows && !darwin) || !cgo

package main
import("errors";"fmt";"os")
func runNativeWindow(string)error{return errors.New("Bản này chưa được build với WebView hệ thống.")}
func reportStartupError(e error){fmt.Fprintln(os.Stderr,e)}
