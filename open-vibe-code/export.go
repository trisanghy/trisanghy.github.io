package main
import(
 "context"
 "errors"
 "os"
 "os/exec"
 "path/filepath"
 "time"
)
func packageMacApp(ctx context.Context,out,binary string)error{
 app:=filepath.Join(out,"UngDung.app","Contents")
 if e:=os.MkdirAll(filepath.Join(app,"MacOS"),0700);e!=nil{return e}
 if e:=os.Rename(binary,filepath.Join(app,"MacOS","UngDung"));e!=nil{return e}
 plist:=`<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd"><plist version="1.0"><dict><key>CFBundleName</key><string>UngDung</string><key>CFBundleExecutable</key><string>UngDung</string><key>CFBundleIdentifier</key><string>local.openvibecode.export</string><key>CFBundlePackageType</key><string>APPL</string><key>CFBundleShortVersionString</key><string>1.0</string></dict></plist>`
 if e:=os.WriteFile(filepath.Join(app,"Info.plist"),[]byte(plist),0600);e!=nil{return e}
 cmd:=exec.Command("codesign","--force","--sign","-",filepath.Dir(app));prepare(cmd);if e:=runExtra(ctx,cmd);e!=nil{return e}
 // Place the disk image outside the directory being packaged.
 dst:=out+".dmg";cmd=exec.Command("hdiutil","create","-fs","HFS+","-format","UDZO","-volname","UngDung","-srcfolder",filepath.Dir(app),dst);prepare(cmd)
 if e:=runExtra(ctx,cmd);e!=nil{return e}
 if e:=os.Rename(dst,filepath.Join(out,"UngDung.dmg"));e!=nil{return e};return nil
}
// Caller holds mu. Export only existing static output, not a source tree masquerading as a build.
func exportExistingWeb(root string)error{
 var src string
 for _,n:=range []string{"dist","build"}{p:=filepath.Join(root,n);if hasFile(p,"index.html"){if i,e:=os.Lstat(p);e==nil&&i.IsDir()&&i.Mode()&os.ModeSymlink==0{src=p;break}}}
 if src==""{return errors.New("Chưa có bản web đã tạo. Chọn Chạy thử trước; hiện chưa hỗ trợ xuất bộ cài loại dự án này.")}
 out:=filepath.Join(dir,"exports",uid()[:12]);if e:=os.MkdirAll(out,0700);e!=nil{return e}
 ctx,cc:=context.WithTimeout(context.Background(),5*time.Minute);running=true;cancel=cc;store.Notice="Đang đóng gói bản web…";save()
 go func(){e:=exportZIP(ctx,src,filepath.Join(out,"UngDung-web.zip"));mu.Lock();cc();running=false;cancel=nil;if e!=nil{store.Notice="Chưa đóng gói được bản web."}else{store.Notice="Đã xuất bản web dạng ZIP."};save();mu.Unlock();if e==nil{_ = openNative(out)}}()
 return nil
}
