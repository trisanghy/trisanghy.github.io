package main
import(
 "context"
 "crypto/sha256"
 "encoding/hex"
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
var rustMu sync.Mutex
func rustRoot()string{return filepath.Join(dir,"engine","rust")}
func cargoProgram()string{
 n:="cargo";if runtime.GOOS=="windows"{n+=".exe"}
 p:=filepath.Join(rustRoot(),"cargo","bin",n);if s,e:=os.Stat(p);e==nil&&s.Mode().IsRegular(){return p}
 if p,e:=exec.LookPath(n);e==nil{return p}
 if home,e:=os.UserHomeDir();e==nil{p:=filepath.Join(home,".cargo","bin",n);if s,e:=os.Stat(p);e==nil&&s.Mode().IsRegular(){return p}}
 return n
}
func toolEnv()[]string{
 e:=os.Environ()
 if strings.HasPrefix(cargoProgram(),rustRoot()+string(os.PathSeparator)){e=append(e,"CARGO_HOME="+filepath.Join(rustRoot(),"cargo"),"RUSTUP_HOME="+filepath.Join(rustRoot(),"rustup"))}
 return appleEnv(androidEnv(e))
}
func rustHost(platform,arch string)(string,error){
 switch platform{
 case "windows":if arch=="amd64"{return "x86_64-pc-windows-msvc",nil};if arch=="arm64"{return "aarch64-pc-windows-msvc",nil}
 case "darwin":if arch=="amd64"{return "x86_64-apple-darwin",nil};if arch=="arm64"{return "aarch64-apple-darwin",nil}
 }
 return "",errors.New("Chưa hỗ trợ tự cài Rust trên cấu hình này.")
}
func rustPrerequisites(ctx context.Context)error{
 if runtime.GOOS=="darwin"{if exec.CommandContext(ctx,"xcode-select","-p").Run()!=nil{return errors.New("Mac cần bộ công cụ Apple trước. Mở Cài đặt công cụ để chuẩn bị Xcode.")}}
 if runtime.GOOS=="windows"{
  if _,e:=exec.LookPath("cl.exe");e==nil{return nil}
  p:=filepath.Join(os.Getenv("ProgramFiles(x86)"),"Microsoft Visual Studio","Installer","vswhere.exe")
  if _,e:=os.Stat(p);e==nil{c:=exec.CommandContext(ctx,p,"-latest","-products","*","-requires","Microsoft.VisualStudio.Component.VC.Tools.x86.x64","-property","installationPath");prepare(c);if b,e:=c.Output();e==nil&&strings.TrimSpace(string(b))!=""{return nil}}
  return errors.New("Windows cần bộ công cụ C++ của Microsoft. Mở Cài đặt công cụ để chuẩn bị.")
 }
 return nil
}
func ensureRust(ctx context.Context)error{
 rustMu.Lock();defer rustMu.Unlock()
 p:=cargoProgram()
 if filepath.IsAbs(p){c:=exec.CommandContext(ctx,p,"--version");c.Env=toolEnv();prepare(c);if c.Run()==nil{return nil}}
 host,e:=rustHost(runtime.GOOS,runtime.GOARCH);if e!=nil{return e}
 if e=rustPrerequisites(ctx);e!=nil{return e}
 name:="rustup-init";if runtime.GOOS=="windows"{name+=".exe"}
 u:="https://static.rust-lang.org/rustup/dist/"+host+"/"+name
 toolNotice("Đang chuẩn bị công cụ tạo ứng dụng Rust…")
 get:=func(url string,limit int64)([]byte,error){
  q,e:=http.NewRequestWithContext(ctx,"GET",url,nil);if e!=nil{return nil,e}
  r,e:=(&http.Client{Timeout:3*time.Minute}).Do(q);if e!=nil{return nil,e};defer r.Body.Close()
  if r.StatusCode!=200{return nil,fmt.Errorf("HTTP %d",r.StatusCode)}
  b,e:=io.ReadAll(io.LimitReader(r.Body,limit+1));if int64(len(b))>limit{return nil,errors.New("Tệp quá lớn.")};return b,e
 }
 sum,e:=get(u+".sha256",4096);if e!=nil{return e};fields:=strings.Fields(string(sum));if len(fields)==0||!regexp.MustCompile("^[a-fA-F0-9]{64}$").MatchString(fields[0]){return errors.New("Không đọc được mã xác thực Rust.")}
 raw,e:=get(u,40<<20);if e!=nil{return e};h:=sha256.Sum256(raw);if !strings.EqualFold(fields[0],hex.EncodeToString(h[:])){return errors.New("Bộ cài Rust không khớp mã xác thực.")}
 root:=rustRoot();if e=os.MkdirAll(root,0700);e!=nil{return e};tmp,e:=os.MkdirTemp(root,"setup-");if e!=nil{return e};defer os.RemoveAll(tmp)
 installer:=filepath.Join(tmp,name);if e=os.WriteFile(installer,raw,0700);e!=nil{return e}
 c:=exec.Command(installer,"-y","--no-modify-path","--profile","minimal","--default-toolchain","stable")
 c.Env=append(os.Environ(),"CARGO_HOME="+filepath.Join(root,"cargo"),"RUSTUP_HOME="+filepath.Join(root,"rustup"),"RUSTUP_INIT_SKIP_PATH_CHECK=yes")
 prepare(c);if e=runExtra(ctx,c);e!=nil{return fmt.Errorf("Không cài được Rust: %w",e)}
 c=exec.CommandContext(ctx,cargoProgram(),"--version");c.Env=toolEnv();prepare(c);if e=c.Run();e!=nil{return e}
 toolNotice("Bộ công cụ Rust đã sẵn sàng.");return nil
}
func beginRustSetup(){
 ctx,cc:=context.WithTimeout(context.Background(),45*time.Minute);cancel=cc;running=true
 go func(){e:=ensureRust(ctx);mu.Lock();cc();running=false;cancel=nil;if e!=nil{store.Notice=e.Error()}else{store.Notice="Rust đã sẵn sàng."};save();mu.Unlock()}()
}
