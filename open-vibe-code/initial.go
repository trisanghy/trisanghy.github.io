package main
import("context";"errors";"fmt";"os";"os/exec";"path/filepath";"runtime";"strings";"time")
type InitialView struct{
 Status string `json:"status"`
 Stage int `json:"stage"`
 Message string `json:"message"`
 Warning string `json:"warning,omitempty"`
}
var initialState InitialView
func initialStep(n int,msg string){mu.Lock();initialState.Stage=n;initialState.Message=msg;setup=msg;mu.Unlock()}
func initialWarn(msg string){mu.Lock();if initialState.Warning!=""{initialState.Warning+="; "};initialState.Warning+=msg;mu.Unlock()}
func initialModels(selected string,choices []string)[]string{
 out:=[]string{};seen:=map[string]bool{}
 for _,v:=range choices{if v==selected{out=append(out,v);seen[v]=true;break}}
 for _,v:=range choices{if !seen[v]{out=append(out,v);seen[v]=true}}
 return out
}
func prepareInitial(ctx context.Context)(command,string,error){
 var empty command
 initialStep(1,"Kiểm tra và tải Node.js / OpenCode")
 a,e:=installAgent();if e!=nil{return empty,"",fmt.Errorf("Không chuẩn bị được trợ lý: %w",e)}
 // New empty projects need tools before the agent creates the first manifest.
 initialStep(2,"Kiểm tra bộ công cụ tạo ứng dụng Go và Git")
 if e=ensureGo(ctx);e!=nil{initialWarn("Go: "+e.Error())}
 if e=ensureGit(ctx);e!=nil{initialWarn("Git: "+e.Error())}
 mu.Lock();model:=cloud;if c:=selected();c!=nil&&c.Model!=""{model=c.Model};mu.Unlock()
 choices:=[]string{model}
 if strings.HasPrefix(model,"opencode/"){
  initialStep(3,"Kiểm tra danh sách trợ lý miễn phí")
  if e=refreshFree(ctx);e!=nil{return a,"",fmt.Errorf("Không xác minh được AI miễn phí: %w",e)}
  choices=initialModels(model,freeChoices())
 }else{
  initialStep(3,"Kiểm tra trợ lý trên máy")
  if strings.HasPrefix(model,"ollama/"){resumeOfflineServer()}
 }
 initialStep(4,"Gửi yêu cầu kiểm tra kết nối AI thật")
 var failures []string
 for _,m:=range choices{
  if ctx.Err()!=nil{return a,"",ctx.Err()}
  // Bounded time and attempts. No user project or history is sent.
  pc,cc:=context.WithTimeout(ctx,75*time.Second);v,err:=runProbe(pc,a,m);cc()
  mu.Lock();probeState=v;recordModelProbe(v);save();mu.Unlock()
  if err==nil{return a,m,nil}
  failures=append(failures,m+": "+v.Message+" "+err.Error())
  if len(failures)>=3{break}
 }
 return a,"",errors.New("Chưa kết nối được AI. "+strings.Join(failures,"; "))
}
func gitProgram()(string,error){
 p:=filepath.Join(dir,"engine","git","cmd","git.exe")
 if runtime.GOOS=="windows"{if i,e:=os.Stat(p);e==nil&&i.Mode().IsRegular(){return p,nil}}
 if runtime.GOOS=="darwin"{if exec.Command("xcode-select","-p").Run()!=nil{return "",errors.New("Mac cần Command Line Tools của Apple để dùng Git.")}}
 return exec.LookPath("git")
}
func ensureGit(ctx context.Context)error{
 if p,e:=gitProgram();e==nil{c:=exec.CommandContext(ctx,p,"--version");prepare(c);return c.Run()}
 if runtime.GOOS!="windows"||runtime.GOARCH!="amd64"{return errors.New("Cần bộ Git phù hợp hệ điều hành.")}
 return installMinGit(ctx)
}
