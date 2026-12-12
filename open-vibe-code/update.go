package main
import(
 "context"
 "crypto/sha256"
 "encoding/hex"
 "encoding/json"
 "errors"
 "fmt"
 "io"
 "net/http"
 "os"
 "os/exec"
 "path/filepath"
 "regexp"
 "runtime"
 "strconv"
 "strings"
 "time"
)
const updateRepo="trisanghy/trisanghy.github.io"
type UpdateView struct{Version string `json:"version"`; Status string `json:"status"`; Percent int `json:"percent"`; Message string `json:"message"`}
type releaseAsset struct{Name,Digest string;Size int64;URL string `json:"browser_download_url"`}
type ovcRelease struct{Tag string `json:"tag_name"`;Draft bool;Assets []releaseAsset}
var updateState UpdateView
var updateAsset releaseAsset
var versionPattern=regexp.MustCompile(`^[0-9]{1,4}\.[0-9]{1,4}\.[0-9]{1,4}$`)
func newer(a,b string)bool{
 if !versionPattern.MatchString(a)||!versionPattern.MatchString(b){return false}
 x,y:=strings.Split(a,"."),strings.Split(b,".")
 for i:=range x{m,_:=strconv.Atoi(x[i]);n,_:=strconv.Atoi(y[i]);if m!=n{return m>n}}
 return false
}
func selectRelease(rs []ovcRelease,osname string)(string,releaseAsset){
 name:="OpenVibeCode-Windows-x64.zip";if osname=="darwin"{name="OpenVibeCode-macOS-Universal.zip"}else if osname!="windows"{return "",releaseAsset{}}
 best:="";var asset releaseAsset
 for _,r:=range rs{
  v:=strings.TrimPrefix(r.Tag,"ovc-v");if r.Draft||r.Tag!="ovc-v"+v||!newer(v,version)||best!=""&&!newer(v,best){continue}
  for _,a:=range r.Assets{
   if a.Name==name&&a.URL=="https://github.com/"+updateRepo+"/releases/download/"+r.Tag+"/"+name&&a.Size>0&&a.Size<=100<<20&&regexp.MustCompile("^sha256:[a-fA-F0-9]{64}$").MatchString(a.Digest){best=v;asset=a;break}
  }
 }
 return best,asset
}
func checkRelease(){
 mu.Lock();if updateState.Status=="downloading"||updateState.Status=="checking"{mu.Unlock();return};updateState=UpdateView{Status:"checking",Message:"Đang tìm bản mới…"};mu.Unlock()
 req,e:=http.NewRequest("GET","https://api.github.com/repos/"+updateRepo+"/releases?per_page=30",nil)
 var releases []ovcRelease
 if e==nil{var r *http.Response;r,e=(&http.Client{Timeout:15*time.Second}).Do(req);if e==nil{if r.StatusCode!=200{e=fmt.Errorf("HTTP %d",r.StatusCode)}else{e=json.NewDecoder(io.LimitReader(r.Body,4<<20)).Decode(&releases)};r.Body.Close()}}
 mu.Lock();defer mu.Unlock()
 if e!=nil{updateState=UpdateView{Status:"error",Message:"Chưa kiểm tra được bản mới. Thử lại sau."};return}
 v,a:=selectRelease(releases,runtime.GOOS);updateAsset=a
 if v==""{updateState=UpdateView{Status:"current",Message:"Chưa có bản cập nhật phù hợp."}}else{updateState=UpdateView{Version:v,Status:"available",Message:"Có phiên bản mới. Bấm cập nhật để tự tải và mở bản mới."}}
}
// Caller holds mu; do not update during another task.
func beginUpdate()error{
 if updateState.Status!="available"||!newer(updateState.Version,version){return errors.New("Chưa có bản cập nhật sẵn sàng.")}
 v,a:=updateState.Version,updateAsset
 ctx,cc:=context.WithTimeout(context.Background(),10*time.Minute);cancel=cc;running=true;updateState.Status="downloading";updateState.Percent=0;updateState.Message="Đang tải bản mới…"
 go func(){
  target,e:=downloadUpdate(ctx,v,a)
  mu.Lock()
  if e!=nil{cc();running=false;cancel=nil;updateState.Status="available";updateState.Message="Chưa cập nhật được: "+e.Error();mu.Unlock();return}
  // The old process saves its state before starting the new executable.
  save();stopRemote();stopTelegram();if localServer!=nil{killTree(localServer)}
  var c *exec.Cmd
  if runtime.GOOS=="darwin"{c=exec.Command("open","-n",target)}else{c=exec.Command(target);c.Dir=filepath.Dir(target)}
  e=c.Start();if e!=nil{cc();running=false;cancel=nil;updateState.Status="available";updateState.Message="Chưa mở được bản mới.";mu.Unlock();return}
  go c.Wait();cc();updateState.Status="done";updateState.Percent=100;updateState.Message="Đã mở bản mới.";mu.Unlock()
  time.Sleep(700*time.Millisecond);os.Exit(0)
 }()
 return nil
}
func downloadUpdate(ctx context.Context,v string,a releaseAsset)(string,error){
 root:=filepath.Join(dir,"updates");if e:=os.MkdirAll(root,0700);e!=nil{return "",e}
 f,e:=os.CreateTemp(root,"package-");if e!=nil{return "",e};archive:=f.Name();defer os.Remove(archive)
 req,e:=http.NewRequestWithContext(ctx,"GET",a.URL,nil);if e!=nil{f.Close();return "",e}
 r,e:=(&http.Client{}).Do(req);if e!=nil{f.Close();return "",e};defer r.Body.Close()
 if r.StatusCode!=200{f.Close();return "",errors.New("Không tải được bộ cài.")}
 hash:=sha256.New();w:=io.MultiWriter(f,hash);buf:=make([]byte,128<<10);var n int64
 for{nr,er:=r.Body.Read(buf);if nr>0{n+=int64(nr);if n>a.Size{f.Close();return "",errors.New("Kích thước không khớp.")};if _,e=w.Write(buf[:nr]);e!=nil{f.Close();return "",e};mu.Lock();updateState.Percent=int(90*n/a.Size);mu.Unlock()};if er==io.EOF{break};if er!=nil{f.Close();return "",er}}
 if e=f.Close();e!=nil{return "",e};if n!=a.Size||!strings.EqualFold("sha256:"+hex.EncodeToString(hash.Sum(nil)),a.Digest){return "",errors.New("Tệp không khớp mã xác thực GitHub.")}
 mu.Lock();updateState.Percent=92;updateState.Message="Đang chuẩn bị bản mới đã xác thực…";mu.Unlock()
 tmp,e:=os.MkdirTemp(root,"stage-");if e!=nil{return "",e};defer os.RemoveAll(tmp)
 if e=extractOllama(ctx,archive,tmp,true);e!=nil{return "",e}
 name:="OpenVibeCode.exe";binary:=name
 if runtime.GOOS=="darwin"{name="Open Vibe Code.app";binary=filepath.Join(name,"Contents","MacOS","OpenVibeCode")}
 if i,e:=os.Stat(filepath.Join(tmp,binary));e!=nil||!i.Mode().IsRegular()||i.Size()==0{return "",errors.New("Bộ cài thiếu chương trình chạy.")}
 // macOS preserves the signed bundle files; check its ad-hoc signature before opening.
 if runtime.GOOS=="darwin"{cmd:=exec.CommandContext(ctx,"codesign","--verify","--strict",filepath.Join(tmp,name));if e=cmd.Run();e!=nil{return "",errors.New("Chữ ký bundle không hợp lệ.")}}
 target:=filepath.Join(root,v+"-"+uid()[:8]);if e=os.Rename(tmp,target);e!=nil{return "",e}
 return filepath.Join(target,name),nil
}
