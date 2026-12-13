//go:build windows && cgo

package main
import("syscall";webview "github.com/webview/webview_go")
func requestNativeClose(w webview.WebView){
 // WM_CLOSE follows the real Windows close-button path, rather than
 // terminating the message loop while the top-level window still exists.
 w.Dispatch(func(){hwnd:=w.Window();if hwnd!=nil{syscall.NewLazyDLL("user32.dll").NewProc("PostMessageW").Call(uintptr(hwnd),0x0010,0,0)}})
}
