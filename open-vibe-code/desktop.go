package main

import (
 "io"
 "os"
 "os/exec"
 "path/filepath"
 "runtime"
 "strings"
)

func installDesktopShortcut(){
 exe,e:=os.Executable();if e!=nil{return}
 home,e:=os.UserHomeDir();if e!=nil{return}
 switch runtime.GOOS{
 case "windows":
  // Keep the launcher in the per-user application folder; no admin required.
  target:=filepath.Join(dir,"OpenVibeCode.exe")
  if !strings.EqualFold(filepath.Clean(exe),filepath.Clean(target)){
   if e=copyLauncher(exe,target);e!=nil{target=exe}
  }
  c:=exec.Command("powershell.exe","-NoProfile","-NonInteractive","-Command",
   "$w=New-Object -ComObject WScript.Shell; $p=Join-Path ($w.SpecialFolders.Item('Desktop')) 'Open Vibe Code.lnk'; $s=$w.CreateShortcut($p); $s.TargetPath=$env:OVC_SHORTCUT_TARGET; $s.WorkingDirectory=[IO.Path]::GetDirectoryName($s.TargetPath); $s.IconLocation=$s.TargetPath+',0'; $s.Save()")
  c.Env=append(os.Environ(),"OVC_SHORTCUT_TARGET="+target);prepare(c);if e=c.Run();e!=nil{status("Không tạo được biểu tượng ngoài màn hình nền.")}
 case "darwin":
  app:=filepath.Dir(filepath.Dir(filepath.Dir(exe)))
  if !strings.HasSuffix(app,".app"){return}
  apps:=filepath.Join(home,"Applications")
  if e=os.MkdirAll(apps,0755);e!=nil{return}
  target:=filepath.Join(apps,"Open Vibe Code.app")
  if filepath.Clean(app)!=filepath.Clean(target){
   if _,e=os.Stat(target);os.IsNotExist(e){c:=exec.Command("ditto",app,target);if e=c.Run();e!=nil{target=app}}else{target=app}
  }
  dest:=filepath.Join(home,"Desktop","Open Vibe Code.app")
  if _,e=os.Lstat(dest);os.IsNotExist(e){if e=os.Symlink(target,dest);e!=nil{status("Không tạo được biểu tượng ngoài màn hình nền.")}}
 }
}
func copyLauncher(src,dst string)error{
 f,e:=os.Open(src);if e!=nil{return e};defer f.Close()
 t,e:=os.CreateTemp(filepath.Dir(dst),"ovc-launcher-");if e!=nil{return e}
 name:=t.Name();defer os.Remove(name)
 _,e=io.Copy(t,f);ce:=t.Close();if e!=nil{return e};if ce!=nil{return ce}
 return os.Rename(name,dst)
}
