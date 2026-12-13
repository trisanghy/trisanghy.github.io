//go:build darwin && cgo

package main
import webview "github.com/webview/webview_go"
func requestNativeClose(w webview.WebView){w.Dispatch(func(){w.Terminate()})}
