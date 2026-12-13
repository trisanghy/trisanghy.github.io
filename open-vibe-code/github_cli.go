package main

import(
 "bufio"
 "context"
 "crypto/sha256"
 "encoding/hex"
 "encoding/json"
 "errors"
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
type ghPackage struct{ name,sha string; size int64 }
var ghPackages=map[string]ghPackage{
 "windows/amd64":{"gh_2.107.0_windows_amd64.zip","c3614688f33174151507c695fecdcf6cb66455106a6c6bcd765d6b1ef71c2135",15381716},
 "darwin/amd64":{"gh_2.107.0_macOS_amd64.zip","fdaeb8bc75e2af94ef5beb57723c9d7521e546070479dffa370f98de95f006be",15907589},
 "darwin/arm64":{"gh_2.107.0_macOS_arm64.zip","91e143fc21df77ec3130b7e68711f71075dd6aae330296f25fc8819a2f574fbe",14294049},
}
func ghPath()string{n:="gh";if runtime.GOOS=="windows"{n+=".exe"};return filepath.Join(dir,"engine","github",n)}
func ghConfig()string{return filepath.Join(dir,"github-auth")}
func ghEnv()[]string{
 out:=[]string{}
 for _,s:=range os.Environ(){k:=strings.ToUpper(strings.SplitN(s,"=",2)[0]);switch k{case "GH_TOKEN","GITHUB_TOKEN","GH_ENTERPRISE_TOKEN","GITHUB_ENTERPRISE_TOKEN","GH_CONFIG_DIR","GH_HOST","GH_PROMPT_DISABLED","GH_DEBUG","DEBUG","PATH","GH_BROWSER","BROWSER":continue};out=append(out,s)}
 return append(out,"GH_CONFIG_DIR="+ghConfig(),"GH_HOST=github.com","GH_NO_UPDATE_NOTIFIER=1","GH_NO_EXTENSION_UPDATE_NOTIFIER=1","NO_COLOR=1","PATH="+toolPath())
}
func ghCmd(ctx context.Context,args ...string)*exec.Cmd{c:=exec.CommandContext(ctx,ghPath(),args...);c.Env=ghEnv();c.Dir=ghConfig();prepare(c);return c}
func ensureGH(ctx context.Context)error{
 if f,e:=os.Stat(ghPath());e==nil&&f.Mode().IsRegular(){return nil}
 a,ok:=ghPackages[runtime.GOOS+"/"+runtime.GOARCH];if !ok{return errors.New("Chưa hỗ trợ GitHub trên cấu hình này.")}
 root:=filepath.Join(dir,"engine");if e:=os.MkdirAll(root,0700);e!=nil{return e}
 tmp,e:=os.MkdirTemp(root,"gh-stage-");if e!=nil{return e};defer os.RemoveAll(tmp)
 q,e:=http.NewRequestWithContext(ctx,"GET","https://github.com/cli/cli/releases/download/v2.107.0/"+a.name,nil);if e!=nil{return e}
 r,e:=(&http.Client{Timeout:3*time.Minute}).Do(q);if e!=nil{return e};defer r.Body.Close()
 if r.StatusCode!=200{return errors.New("Không tải được công cụ GitHub chính thức.")}
 z:=filepath.Join(tmp,"gh.zip");f,e:=os.Create(z);if e!=nil{return e}
 h:=sha256.New();n,e:=io.Copy(io.MultiWriter(f,h),io.LimitReader(r.Body,a.size+1));ce:=f.Close();if e!=nil{return e};if ce!=nil{return ce};if n!=a.size||hex.EncodeToString(h.Sum(nil))!=a.sha{return errors.New("Bộ công cụ GitHub không khớp SHA256.")}
 dst:=filepath.Join(tmp,"unpack");if e=os.Mkdir(dst,0700);e!=nil{return e};if e=extractOllama(ctx,z,dst,true);e!=nil{return e}
 var found string
 e=filepath.WalkDir(dst,func(p string,d os.DirEntry,e error)error{if e!=nil{return e};if !d.IsDir()&&d.Type().IsRegular()&&d.Name()==filepath.Base(ghPath()){if found!=""{return errors.New("Nhiều chương trình GitHub trong bộ cài.")};found=p};return nil})
 if e!=nil{return e};if found==""{return errors.New("Bộ cài thiếu chương trình GitHub.")}
 if e=os.MkdirAll(filepath.Dir(ghPath()),0700);e!=nil{return e}
 if e=os.Chmod(found,0700);e!=nil{return e};return os.Rename(found,ghPath())
}
type GithubView struct{Status string `json:"status"`; Account string `json:"account,omitempty"`; Code string `json:"code,omitempty"`; Message string `json:"message"`}
var githubState GithubView
var ghLoginMu sync.Mutex
var deviceCode=regexp.MustCompile("[A-Z0-9]{4}-[A-Z0-9]{4}")
func githubPlaintext()bool{b,e:=os.ReadFile(filepath.Join(ghConfig(),"hosts.yml"));return e==nil&&regexp.MustCompile("(?m)^\\s*(oauth_token|refresh_token):").Match(b)}
func ghAPI(ctx context.Context,method,path string,body any,out any)error{
 args:=[]string{"api","--hostname","github.com","--method",method,path}
 if body!=nil{args=append(args,"--input","-")}
 c:=ghCmd(ctx,args...);c.Env=append(c.Env,"GH_PROMPT_DISABLED=1");if body!=nil{b,e:=json.Marshal(body);if e!=nil{return e};c.Stdin=strings.NewReader(string(b))}
 var stderr tailWriter;c.Stderr=&stderr
 b,e:=c.Output();if e!=nil{return errors.New("GitHub chưa thực hiện được yêu cầu. Kiểm tra kết nối và quyền truy cập.")}
 if out!=nil{return json.Unmarshal(b,out)};return nil
}
func ghAccount(ctx context.Context)(string,error){
 if githubPlaintext(){return "",errors.New("Máy không lưu được đăng nhập GitHub bằng kho bảo mật hệ thống.")}
 var v struct{Login string}
 if e:=ghAPI(ctx,"GET","user",nil,&v);e!=nil{return "",e}
 if !regexp.MustCompile("^[A-Za-z0-9-]{1,39}$").MatchString(v.Login){return "",errors.New("Tài khoản GitHub không hợp lệ.")};return v.Login,nil
}
func githubSet(v GithubView){mu.Lock();githubState=v;mu.Unlock()}
func checkGithub(){
 ghLoginMu.Lock();defer ghLoginMu.Unlock()
 if _,e:=os.Stat(ghPath());e!=nil{return}
 ctx,cc:=context.WithTimeout(context.Background(),20*time.Second);defer cc()
 if name,e:=ghAccount(ctx);e==nil{githubSet(GithubView{Status:"done",Account:name,Message:"Đã kết nối GitHub."})}
}
func beginGithubLogin()error{
 if githubState.Status=="running"{return errors.New("Đang kết nối GitHub.")}
 githubState=GithubView{Status:"running",Message:"Đang chuẩn bị công cụ đăng nhập GitHub."}
 running=true;ctx,cc:=context.WithTimeout(context.Background(),12*time.Minute);cancel=cc
 go func(){
  ghLoginMu.Lock();defer ghLoginMu.Unlock();defer cc()
  name,e:=githubLogin(ctx)
  mu.Lock();defer mu.Unlock();running=false;cancel=nil
  if e!=nil{githubState=GithubView{Status:"error",Message:e.Error()};return}
  githubState=GithubView{Status:"done",Account:name,Message:"Đã kết nối. Có thể tạo kho riêng và chạy kiểm tra trên GitHub."};store.GithubSetupDone=true;save()
 }()
 return nil
}
func githubLogin(ctx context.Context)(string,error){
 if e:=os.MkdirAll(ghConfig(),0700);e!=nil{return "",e}
 if e:=ensureGH(ctx);e!=nil{return "",e}
 if githubPlaintext(){return "",errors.New("GitHub CLI đã lưu thông tin dạng văn bản. Hãy xóa đăng nhập đó trong ứng dụng GitHub trước khi thử lại.")}
 if n,e:=ghAccount(ctx);e==nil{return n,nil}
 githubSet(GithubView{Status:"running",Message:"Đăng nhập GitHub trong trình duyệt và xác nhận quyền kho mã nguồn, chạy kiểm tra."})
 c:=ghCmd(ctx,"auth","login","--hostname","github.com","--web","--git-protocol","https","--scopes","repo,workflow")
 // Only publish the short device code, never CLI output or credentials.
 pipe,e:=c.StderrPipe();if e!=nil{return "",e};c.Stdout=io.Discard
 if e=c.Start();e!=nil{return "",e}
 sc:=bufio.NewScanner(pipe);for sc.Scan(){if code:=deviceCode.FindString(sc.Text());code!=""{githubSet(GithubView{Status:"running",Code:code,Message:"Nhập mã này ở trang GitHub và bấm xác nhận quyền truy cập."})}}
 e=c.Wait();if e!=nil{return "",errors.New("Chưa đăng nhập được GitHub. Thử lại và hoàn tất xác nhận trong trình duyệt.")}
 if githubPlaintext(){return "",errors.New("Kho bảo mật hệ thống chưa hoạt động; ứng dụng không sử dụng đăng nhập lưu dạng văn bản.")}
 return ghAccount(ctx)
}
