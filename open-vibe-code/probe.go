package main
import(
 "context"
 "errors"
 "fmt"
 "os"
 "os/exec"
 "path/filepath"
 "runtime"
 "strings"
 "time"
)
type ProbeView struct{
 Status string `json:"status"`
 Model string `json:"model"`
 Message string `json:"message"`
 Seconds float64 `json:"seconds"`
 Machine string `json:"machine"`
}
var probeState ProbeView
func probeResponse(raw,nonce string)bool{
 c:=Chat{};m:=Message{}
 for _,line:=range strings.Split(raw,"\n"){parseEvent(&c,&m,line)}
 return m.Status!="error"&&strings.TrimSpace(strings.TrimSpace(m.Text))==nonce
}
func probeMessage(raw string)string{
 x:=strings.ToLower(raw)
 switch {
 case quotaError(x):return "Trợ lý đang bị giới hạn lượt hoặc quá tải."
 case strings.Contains(x,"401")||strings.Contains(x,"403")||strings.Contains(x,"unauthorized")||strings.Contains(x,"authentication"):return "Nhà cung cấp chưa cho phép truy cập hoặc cần đăng nhập."
 case strings.Contains(x,"not found")||strings.Contains(x,"unknown model"):return "Không tìm thấy trợ lý đã chọn."
 case strings.Contains(x,"connection refused")||strings.Contains(x,"econnrefused"):return "Không kết nối được bộ AI."
 default:return "Chưa nhận được phản hồi hợp lệ từ trợ lý."
 }
}
func runProbe(ctx context.Context,a command,model string)(ProbeView,error){
 v:=ProbeView{Status:"error",Model:model,Machine:runtime.GOOS+"/"+runtime.GOARCH}
 start:=time.Now();defer func(){}()
 if !validModel(model){return v,errors.New("Trợ lý không hợp lệ.")}
 root:=filepath.Join(dir,"probe");if e:=os.MkdirAll(root,0700);e!=nil{return v,e}
 p,e:=os.MkdirTemp(root,"check-");if e!=nil{return v,e};defer os.RemoveAll(p)
 nonce:="OVC_OK_"+uid()[:12]
 // A temporary empty workspace, no project contents, no user prompt, no --auto.
 c:=a.cmd("run","--standalone","--archived","--format","json","--agent","plan","--model",model,"Reply with exactly "+nonce+" and nothing else. Do not use any tools.")
 c.Dir=p;c.Stdin=strings.NewReader("");prepare(c)
 var stdout,stderr tailWriter;c.Stdout=&stdout;c.Stderr=&stderr
 mu.Lock();if ctx.Err()!=nil{mu.Unlock();return v,ctx.Err()};e=c.Start();if e==nil{active=c};mu.Unlock()
 if e!=nil{return v,e}
 done:=make(chan error,1);go func(){done<-c.Wait()}()
 select{case e=<-done:case <-ctx.Done():killTree(c);<-done;e=ctx.Err()}
 mu.Lock();if active==c{active=nil};mu.Unlock()
 v.Seconds=time.Since(start).Seconds()
 if ctx.Err()!=nil{v.Message="Kiểm tra đã dừng hoặc hết thời gian.";return v,ctx.Err()}
 if e!=nil||!probeResponse(string(stdout.data),nonce){v.Message=probeMessage(string(stdout.data)+" "+string(stderr.data));return v,errors.New(v.Message)}
 v.Status="done";v.Message="Đã nhận phản hồi thật qua trợ lý đã chọn.";return v,nil
}
func beginProbe()error{
 if !ready{return errors.New("Trợ lý chưa sẵn sàng.")}
 c:=selected();if c==nil{return errors.New("Chưa chọn trợ lý.")}
 a,model:=agent,c.Model
 ctx,cc:=context.WithTimeout(context.Background(),3*time.Minute);cancel=cc;running=true
 probeState=ProbeView{Status:"running",Model:model,Machine:runtime.GOOS+"/"+runtime.GOARCH,Message:"Đang gửi một yêu cầu kiểm tra nhỏ, không dùng mã nguồn của bạn."}
 go func(){v,e:=runProbe(ctx,a,model);mu.Lock();cc();running=false;cancel=nil;if e!=nil&&v.Message==""{v.Message=fmt.Sprintf("Không kiểm tra được trợ lý: %s",probeMessage(e.Error()))};probeState=v;recordModelProbe(v);save();mu.Unlock()}()
 return nil
}
var _ *exec.Cmd
