package main

import (
 "io"
 "os"
 "os/exec"
 "path/filepath"
 "runtime"
 "strings"
 "openvibecode/internal/brand"
)
func launcherNotice(s string){mu.Lock();store.Notice=s;save();mu.Unlock()}
func installDesktopShortcut(){
 exe,e:=os.Executable();if e!=nil{return}
 if real,x:=filepath.EvalSymlinks(exe);x==nil{exe=real}
 home,e:=os.UserHomeDir();if e!=nil{return}
 // A versioned copy avoids overwriting a running executable and stale shortcuts.
 root:=filepath.Join(dir,"launchers",version)
 if e=os.MkdirAll(root,0700);e!=nil{launcherNotice("Không tạo được biểu tượng màn hình nền.");return}
 switch runtime.GOOS{
 case "windows":
  target:=filepath.Join(root,"OpenVibeCode.exe")
  if !strings.EqualFold(filepath.Clean(exe),filepath.Clean(target)){
   if _,e=os.Stat(target);os.IsNotExist(e){if e=copyLauncher(exe,target);e!=nil{target=exe}}
  }
  icon:=filepath.Join(root,"OpenVibeCode.ico")
  if b,x:=brand.ICO();x==nil{if x=os.WriteFile(icon,b,0600);x!=nil{icon=target}}else{icon=target}
  c:=exec.Command("powershell.exe","-NoProfile","-NonInteractive","-Command",
   "$w=New-Object -ComObject WScript.Shell; $p=Join-Path ($w.SpecialFolders.Item('Desktop')) 'Open Vibe Code.lnk'; $s=$w.CreateShortcut($p); $s.TargetPath=$env:OVC_SHORTCUT_TARGET; $s.WorkingDirectory=[IO.Path]::GetDirectoryName($s.TargetPath); $s.IconLocation=$env:OVC_SHORTCUT_ICON+',0'; $s.Save()")
  c.Env=append(os.Environ(),"OVC_SHORTCUT_TARGET="+target,"OVC_SHORTCUT_ICON="+icon);prepare(c)
  if e=c.Run();e!=nil{launcherNotice("Không tạo được biểu tượng ngoài màn hình nền.")}
 case "darwin":
  app:=filepath.Dir(filepath.Dir(filepath.Dir(exe)))
  if !strings.HasSuffix(app,".app"){return}
  target:=filepath.Join(root,"Open Vibe Code.app")
  if filepath.Clean(app)!=filepath.Clean(target){
   if _,e=os.Stat(filepath.Join(target,"Contents","MacOS","OpenVibeCode"));os.IsNotExist(e){
    staging,e:=os.MkdirTemp(root,"app-copy-");if e!=nil{launcherNotice("Không sao chép được ứng dụng.");return};defer os.RemoveAll(staging)
    copied:=filepath.Join(staging,"Open Vibe Code.app")
    c:=exec.Command("ditto",app,copied);if e=c.Run();e!=nil{launcherNotice("Không sao chép được ứng dụng.");return}
    if e=os.Rename(copied,target);e!=nil{launcherNotice("Không cập nhật được biểu tượng.");return}
   }
  }
  dest:=filepath.Join(home,"Desktop","Open Vibe Code.app")
  // Never overwrite an actual file or an unrelated user-created link.
  if i,e:=os.Lstat(dest);e==nil{
   if i.Mode()&os.ModeSymlink==0{launcherNotice("Màn hình nền đã có một ứng dụng cùng tên.");return}
   prior,e:=os.Readlink(dest);if e!=nil{return}
   rel,e:=filepath.Rel(filepath.Join(dir,"launchers"),prior)
   owned:=e==nil&&filepath.IsLocal(rel)
   legacy:=prior==filepath.Join(home,"Applications","Open Vibe Code.app")||filepath.Base(prior)=="Open Vibe Code.app"
   if !owned&&!legacy{launcherNotice("Đã có biểu tượng khác cùng tên.");return}
   tmp:=filepath.Join(home,"Desktop",".ovc-link-"+uid()[:10]);if e=os.Symlink(target,tmp);e==nil{defer os.Remove(tmp);e=os.Rename(tmp,dest)};if e!=nil{launcherNotice("Không cập nhật được biểu tượng.");return}
  }else if os.IsNotExist(e){if e=os.Symlink(target,dest);e!=nil{launcherNotice("Không tạo được biểu tượng ngoài màn hình nền.")}}
 }
}
func copyLauncher(src,dst string)error{
 f,e:=os.Open(src);if e!=nil{return e};defer f.Close()
 t,e:=os.CreateTemp(filepath.Dir(dst),"ovc-launcher-");if e!=nil{return e}
 name:=t.Name();defer os.Remove(name)
 _,e=io.Copy(t,f);ce:=t.Close();if e!=nil{return e};if ce!=nil{return ce}
 return os.Rename(name,dst)
}
