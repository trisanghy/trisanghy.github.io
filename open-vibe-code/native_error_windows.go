//go:build windows && cgo

package main
import("syscall";"unsafe")
func nativeErrorDialog(s string){
 text,_:=syscall.UTF16PtrFromString(s+"\nXem startup-error.log trong thư mục dữ liệu ứng dụng.")
 title,_:=syscall.UTF16PtrFromString("Open Vibe Code")
 syscall.NewLazyDLL("user32.dll").NewProc("MessageBoxW").Call(0,uintptr(unsafe.Pointer(text)),uintptr(unsafe.Pointer(title)),0x10)
}
