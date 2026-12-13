//go:build (windows || darwin) && cgo

package main

import (
 "errors"
 "fmt"
 "os"
 "path/filepath"
 "time"
 webview "github.com/webview/webview_go"
)

// webview_go locks the initial OS thread; call from main, never a goroutine.
func runNativeWindow(url string)error{
 w:=webview.New(false)
 if w==nil||w.Window()==nil{return errors.New("Không mở được WebView hệ thống. Windows cần Microsoft Edge WebView2 Runtime; macOS cần WebKit hoạt động.")}
 defer w.Destroy()
 w.SetTitle("Open Vibe Code · "+version)
 w.SetSize(850,560,webview.HintMin)
 w.SetSize(1280,850,webview.HintNone)
 // No privileged native JavaScript bridge in normal mode.
 // Explicitly selected external links are handled by the authenticated local API.
 if marker:=os.Getenv("OVC_NATIVE_SMOKE");marker!=""{
  called:=false
  if e:=w.Bind("ovcNativeSmokeReady",func(v string)error{
   if v!=version{return fmt.Errorf("unexpected rendered version %q",v)}
   if called{return nil};called=true
   if e:=os.WriteFile(marker,[]byte("WEBVIEW_UI_READY "+version),0600);e!=nil{return e}
   // Return the callback response before requesting event loop termination.
   go func(){time.Sleep(350*time.Millisecond);requestNativeClose(w)}()
   return nil
  });e!=nil{return e}
  w.Init("window.addEventListener('DOMContentLoaded',()=>{let n=0;const t=setInterval(()=>{const v=document.getElementById('ver');if(v&&v.textContent&&document.querySelector('.welcome')&&document.getElementById('currentModel')?.textContent){clearInterval(t);window.ovcNativeSmokeReady(v.textContent)}else if(++n>120)clearInterval(t)},250)})")
 }
 w.Navigate(url)
 w.Run()
 return nil
}
func reportStartupError(e error){
 _=os.MkdirAll(dir,0700)
 _=os.WriteFile(filepath.Join(dir,"startup-error.log"),[]byte(e.Error()+"\n"),0600)
 if os.Getenv("OVC_NATIVE_SMOKE")==""{nativeErrorDialog(e.Error())}
}
