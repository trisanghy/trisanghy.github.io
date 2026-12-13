package main

import (
 "context"
 "encoding/base64"
 "encoding/json"
 "errors"
 "fmt"
 "io"
 "net/http"
 "net/url"
 "os"
 "os/exec"
 "path/filepath"
 "regexp"
 "runtime"
 "strings"
 "time"
)

type Picture struct {
 ID string `json:"id"`
 Project string `json:"project"`
 When string `json:"when"`
}
func quotaError(s string)bool{
 s=strings.ToLower(s)
 return strings.Contains(s,"429")||strings.Contains(s,"rate limit")||strings.Contains(s,"quota exceeded")||strings.Contains(s,"free usage limit")
}
func nextFree(m string)string{
 choices:=freeChoices();for i,x:=range choices{if x==m&&i+1<len(choices){return choices[i+1]}}
 return ""
}
func pictureData(id string)(string,error){
 c:=selected();if c==nil{return "",errors.New("Chưa chọn ứng dụng.")}
 for _,p:=range store.Pictures{
  if p.ID==id&&p.Project==c.Project&&regexp.MustCompile("^[a-f0-9]{36}$").MatchString(id){
   f,e:=os.Open(filepath.Join(dir,"pictures",id+".jpg"));if e!=nil{return "",e};defer f.Close()
   b,e:=io.ReadAll(io.LimitReader(f,8<<20+1));if e!=nil||len(b)>8<<20{return "",errors.New("Ảnh quá lớn hoặc không đọc được.")}
   return "data:image/jpeg;base64,"+base64.StdEncoding.EncodeToString(b),nil
  }
 }
 return "",errors.New("Không tìm thấy ảnh.")
}
// Caller holds mu. All lengthy operations run one at a time.
func extraAction(action string,q Req)error{
 c:=selected()
 if action=="checkUpdate"{
  go func(){
   // No automatic executable replacement without a signed release.
   req,e:=http.NewRequest("GET","https://raw.githubusercontent.com/trisanghy/trisanghy.github.io/experiment/open-vibe-code/open-vibe-code/main.go",nil)
   if e!=nil{return};r,e:=client.Do(req);msg:="Không kiểm tra được bản mới."
   if e==nil{defer r.Body.Close();b,e:=io.ReadAll(io.LimitReader(r.Body,1<<20));if e==nil&&r.StatusCode==200{
    m:=regexp.MustCompile(`const version = "([0-9]+\.[0-9]+\.[0-9]+)"`).FindStringSubmatch(string(b));if len(m)==2{if m[1]==version{msg="Bạn đang dùng phiên bản hiện tại."}else{msg="Phiên bản trên GitHub: "+m[1]+". Mở trang tải để cập nhật."}}
   }}
   mu.Lock();store.Notice=msg;save();mu.Unlock()
  }();return nil
 }
 if action=="importGitHub"{
  u,e:=url.Parse(strings.TrimSpace(q.Text));if e!=nil||u.Scheme!="https"||u.Host!="github.com"||u.User!=nil||u.RawQuery!=""||u.Fragment!=""||!regexp.MustCompile(`^/[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+/?$`).MatchString(u.Path){return errors.New("Dán đường dẫn HTTPS tới kho GitHub, ví dụ https://github.com/ten/ung-dung.")}
  if _,e=exec.LookPath("git");e!=nil{return errors.New("Máy chưa có thành phần tải dự án GitHub.")}
  folder:=filepath.Join(dir,"projects");if e=os.MkdirAll(folder,0700);e!=nil{return e}
  p:=filepath.Join(folder,"github-"+uid()[:12])
  ctx,cc:=context.WithTimeout(context.Background(),15*time.Minute);cancel=cc;running=true;store.Notice="Đang tải ứng dụng từ GitHub…";save()
  go func(){
   cmd:=exec.Command("git","-c","core.hooksPath="+os.DevNull,"clone","--depth","1","--",u.String(),p)
   cmd.Env=append(os.Environ(),"GIT_TERMINAL_PROMPT=0");prepare(cmd);e:=runExtra(ctx,cmd)
   mu.Lock();defer mu.Unlock();cc();running=false;cancel=nil
   if e!=nil{os.RemoveAll(p);store.Notice="Không tải được dự án GitHub. Kiểm tra đường dẫn hoặc quyền truy cập."}else{newChat();n:=selected();n.Project=p;n.Title=filepath.Base(strings.TrimSuffix(u.Path,".git"));rememberProject(p);store.Notice="Đã tải ứng dụng."};save()
  }();return nil
 }
 if c==nil||c.Project==""{return errors.New("Chọn ứng dụng trước.")}
 root,e:=validProject(c.Project);if e!=nil{return e}
 switch action{
 case "preview","exportApp":
  if action=="exportApp"&&androidRoot(root)!=""{return beginAPKExport(root)}
  if action=="exportApp"&&!hasFile(root,"go.mod"){return exportExistingWeb(root)}
  if action=="preview"{
   for _,p:=range []string{"dist/index.html","build/index.html","index.html"}{
    f:=filepath.Join(root,filepath.FromSlash(p));if info,e:=os.Lstat(f);e==nil&&info.Mode().IsRegular(){return openNative(f)}
   }
  }
  if !hasFile(root,"go.mod"){return errors.New("Chưa nhận diện được bản chạy. Hiện hỗ trợ trang HTML và ứng dụng Go có tệp chạy chính.")}
  out:=filepath.Join(dir,"exports",uid()[:12]);if e=os.MkdirAll(out,0700);e!=nil{return e}
  name:="UngDung";if runtime.GOOS=="windows"{name+=".exe"};target:=filepath.Join(out,name)
  ctx,cc:=context.WithTimeout(context.Background(),20*time.Minute);running=true;cancel=cc;store.Notice="Đang tạo bản chạy…";save()
  go func(){
   // Ensure it is a main package; go build of a library is not a runnable export.
   e:=ensureTools(ctx,root)
   check:=exec.CommandContext(ctx,goProgram(),"list","-f","{{.Name}}",".");check.Dir=root;prepare(check)
   check.Env=append(os.Environ(),"PATH="+toolPath());var b []byte;if e==nil{b,e=check.Output()}
   if e==nil&&strings.TrimSpace(string(b))!="main"{e=errors.New("Dự án không có chương trình chính.")}
   if e==nil{cmd:=exec.Command(goProgram(),"build","-o",target,".");cmd.Dir=root;cmd.Env=append(os.Environ(),"PATH="+toolPath());prepare(cmd);e=runExtra(ctx,cmd)}
   if e==nil{if s,x:=os.Stat(target);x!=nil||!s.Mode().IsRegular()||s.Size()==0{e=errors.New("Không tìm thấy tệp chạy.")}}
   if e==nil&&action=="exportApp"&&runtime.GOOS=="darwin"{e=packageMacApp(ctx,out,target)}
   mu.Lock();running=false;cancel=nil;cc();if e!=nil{store.Notice="Chưa tạo được bản chạy. Hãy dùng Chạy thử để kiểm tra lỗi."}else{store.Notice="Đã tạo bản chạy cho máy này."};save();mu.Unlock()
   if e==nil{if action=="preview"{cmd:=exec.Command(target);cmd.Dir=root;if cmd.Start()==nil{go cmd.Wait()}}else{_ = openNative(out)}}
  }();return nil
 case "capture":
  folder:=filepath.Join(dir,"pictures");if e=os.MkdirAll(folder,0700);e!=nil{return e};id:=uid();path:=filepath.Join(folder,id+".jpg")
  ctx,cc:=context.WithTimeout(context.Background(),30*time.Second);cancel=cc;running=true;store.Notice="Chụp toàn màn hình sau 3 giây. Hãy chuyển sang ứng dụng cần chụp.";save()
  go func(){
   var e error
   select{case <-ctx.Done():e=ctx.Err();case <-time.After(3*time.Second):}
   if e==nil{var cmd *exec.Cmd
    switch runtime.GOOS{
    case "darwin":cmd=exec.Command("screencapture","-x","-t","jpg",path)
    case "windows":
     cmd=exec.Command("powershell.exe","-NoProfile","-NonInteractive","-Command",`Add-Type -AssemblyName System.Windows.Forms; Add-Type -AssemblyName System.Drawing; $r=[System.Windows.Forms.SystemInformation]::VirtualScreen; $b=New-Object System.Drawing.Bitmap($r.Width,$r.Height); $g=[System.Drawing.Graphics]::FromImage($b); $g.CopyFromScreen($r.Left,$r.Top,0,0,$b.Size); $b.Save($env:OVC_CAPTURE_PATH,[System.Drawing.Imaging.ImageFormat]::Jpeg); $g.Dispose(); $b.Dispose()`)
     cmd.Env=append(os.Environ(),"OVC_CAPTURE_PATH="+path)
    default:e=errors.New("Chưa hỗ trợ chụp màn hình trên hệ điều hành này.")
    }
    if cmd!=nil{prepare(cmd);e=runExtra(ctx,cmd)}
   }
   if e==nil{if s,x:=os.Stat(path);x!=nil||s.Size()==0||s.Size()>8<<20{e=errors.New("Không đọc được ảnh chụp hoặc ảnh quá lớn.")}}
   mu.Lock();defer mu.Unlock();cc();running=false;cancel=nil
   if e!=nil{os.Remove(path);store.Notice="Không chụp được ảnh. Hãy kiểm tra quyền ghi màn hình."}else{
    store.Pictures=append([]Picture{{ID:id,Project:root,When:time.Now().Format("02/01/2006 15:04:05")}},store.Pictures...)
    if len(store.Pictures)>20{for _,p:=range store.Pictures[20:]{if regexp.MustCompile("^[a-f0-9]{36}$").MatchString(p.ID){os.Remove(filepath.Join(folder,p.ID+".jpg"))}};store.Pictures=store.Pictures[:20]}
    store.Notice="Đã lưu ảnh trên máy. Mở Ảnh trước / sau để xem."
   };save()
  }();return nil
 }
 return errors.New("Thao tác chưa được hỗ trợ.")
}
func runExtra(ctx context.Context,c *exec.Cmd)error{
 var out tailWriter;c.Stdout=&out;c.Stderr=&out
 mu.Lock();if ctx.Err()!=nil{mu.Unlock();return ctx.Err()};e:=c.Start();if e==nil{active=c};mu.Unlock()
 if e!=nil{return e}
 done:=make(chan error,1);go func(){done<-c.Wait()}()
 select{case e=<-done:case <-ctx.Done():killTree(c);<-done;e=ctx.Err()}
 mu.Lock();active=nil;mu.Unlock()
 if e!=nil{return fmt.Errorf("%w",e)};return nil
}
// Used by tests to ensure the state encodes safely.
var _ = json.Valid
