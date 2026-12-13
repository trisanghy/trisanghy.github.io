package main

import (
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
 "strings"
 "sync"
 "time"
)

var nodeInstallMu sync.Mutex
var goInstallMu sync.Mutex
func localGo()string{
 n:="go";if runtime.GOOS=="windows"{n+=".exe"}
 return filepath.Join(dir,"engine","go","bin",n)
}
func goProgram()string{
 p:=localGo();if s,e:=os.Stat(p);e==nil&&s.Mode().IsRegular(){return p}
 return "go"
}
func toolPath()string{
 node:=filepath.Join(dir,"engine","node");if runtime.GOOS!="windows"{node=filepath.Join(node,"bin")}
 parts:=[]string{filepath.Dir(localGo()),node};if runtime.GOOS=="windows"{parts=append(parts,filepath.Join(dir,"engine","git","cmd"))};if p:=cargoProgram();filepath.IsAbs(p){parts=append(parts,filepath.Dir(p))};if p:=javaBin();p!=""{parts=append(parts,p)};parts=append(parts,os.Getenv("PATH"));return strings.Join(parts,string(os.PathListSeparator))
}
func toolNotice(msg string){
 mu.Lock();store.Notice=msg;save();mu.Unlock()
}
func ensureTools(ctx context.Context,root string)error{
 if ctx.Err()!=nil{return ctx.Err()}
 if hasFile(root,"Package.swift")||hasXcodeProject(root){if e:=ensureApple(ctx,hasXcodeProject(root));e!=nil{return e}}
 if androidRoot(root)!=""{if e:=ensureAndroid(ctx,root);e!=nil{return e}}
 if hasFile(root,"Cargo.toml"){if e:=ensureRust(ctx);e!=nil{return e}}
 if hasFile(root,"go.mod"){if e:=ensureGo(ctx);e!=nil{return e}}
 if hasFile(root,"package.json"){
  nodeRoot:=filepath.Join(dir,"engine","node")
  if runtime.GOOS=="windows"{if _,e:=exec.LookPath("npm.cmd");e==nil{return nil}}else{if _,e:=exec.LookPath("npm");e==nil{return nil}}
  toolNotice("Đang chuẩn bị thành phần chạy ứng dụng web…")
  if e:=downloadNode(nodeRoot);e!=nil{return fmt.Errorf("Chưa tải được thành phần web: %w",e)}
  if ctx.Err()!=nil{return ctx.Err()}
  toolNotice("Thành phần chạy ứng dụng web đã sẵn sàng.")
 }
 return nil
}
type goAsset struct{Filename,OS,Arch,Kind,SHA256 string;Size int64}
type goRelease struct{Version string;Stable bool;Files []goAsset}
func chooseGoArchive(releases []goRelease,platform,arch string)(goAsset,error){
 ext:=".tar.gz";if platform=="windows"{ext=".zip"}
 for _,r:=range releases{
  if !r.Stable||!regexp.MustCompile(`^go1\.[0-9]+\.[0-9]+$`).MatchString(r.Version){continue}
  for _,a:=range r.Files{
   if a.OS==platform&&a.Arch==arch&&a.Kind=="archive"&&a.Filename==r.Version+"."+platform+"-"+arch+ext&&a.Size>0&&a.Size<=200<<20&&regexp.MustCompile("^[a-fA-F0-9]{64}$").MatchString(a.SHA256){return a,nil}
  }
 }
 return goAsset{},errors.New("Không tìm thấy bộ công cụ chính thức phù hợp.")
}
func ensureGo(ctx context.Context)error{
 goInstallMu.Lock();defer goInstallMu.Unlock()
 if ctx.Err()!=nil{return ctx.Err()}
 if goProgram()!="go"{return nil}
 if _,e:=exec.LookPath("go");e==nil{return nil}
 toolNotice("Đang chuẩn bị bộ công cụ tạo ứng dụng…")
 req,e:=http.NewRequestWithContext(ctx,"GET","https://go.dev/dl/?mode=json",nil);if e!=nil{return e}
 r,e:=(&http.Client{Timeout:30*time.Second}).Do(req);if e!=nil{return e}
 var releases []goRelease
 e=json.NewDecoder(io.LimitReader(r.Body,8<<20)).Decode(&releases);r.Body.Close()
 if e!=nil||r.StatusCode!=200{return errors.New("Chưa đọc được danh sách bộ công cụ chính thức.")}
 a,e:=chooseGoArchive(releases,runtime.GOOS,runtime.GOARCH);if e!=nil{return e}
 engine:=filepath.Join(dir,"engine");if e=os.MkdirAll(engine,0700);e!=nil{return e}
 f,e:=os.CreateTemp(engine,"go-download-");if e!=nil{return e};archive:=f.Name();defer os.Remove(archive)
 req,e=http.NewRequestWithContext(ctx,"GET","https://go.dev/dl/"+a.Filename,nil);if e!=nil{f.Close();return e}
 r,e=(&http.Client{}).Do(req);if e!=nil{f.Close();return e};defer r.Body.Close()
 if r.StatusCode!=200{f.Close();return errors.New("Chưa tải được bộ công cụ.")}
 hash:=sha256.New();w:=io.MultiWriter(f,hash);buf:=make([]byte,256<<10);var n int64;prev:=-1
 for{nr,er:=r.Body.Read(buf);if nr>0{n+=int64(nr);if n>a.Size{f.Close();return errors.New("Dung lượng tệp không khớp.")};if _,e=w.Write(buf[:nr]);e!=nil{f.Close();return e};p:=int(100*n/a.Size);if p/10!=prev{prev=p/10;toolNotice(fmt.Sprintf("Đang tải bộ công cụ: %d%%",p))}};if er==io.EOF{break};if er!=nil{f.Close();return er}}
 if e=f.Close();e!=nil{return e}
 if n!=a.Size||!strings.EqualFold(hex.EncodeToString(hash.Sum(nil)),a.SHA256){return errors.New("Tệp tải không khớp mã xác thực.")}
 toolNotice("Đang giải nén bộ công cụ đã xác thực…")
 tmp,e:=os.MkdirTemp(engine,"go-extract-");if e!=nil{return e};defer os.RemoveAll(tmp)
 if e=extractOllama(ctx,archive,tmp,strings.HasSuffix(a.Filename,".zip"));e!=nil{return e}
 source:=filepath.Join(tmp,"go");name:="go";if runtime.GOOS=="windows"{name+=".exe"}
 if s,e:=os.Stat(filepath.Join(source,"bin",name));e!=nil||!s.Mode().IsRegular(){return errors.New("Bộ công cụ thiếu chương trình chạy.")}
 target:=filepath.Join(engine,"go");if _,e=os.Stat(target);e==nil{return errors.New("Bộ công cụ cũ chưa hợp lệ.")}
 if e=os.Rename(source,target);e!=nil{return e}
 toolNotice("Bộ công cụ tạo ứng dụng đã sẵn sàng.");return nil
}
