package main
import(
 "context"
 "crypto/subtle"
 _ "embed"
 "encoding/json"
 "errors"
 "net"
 "net/http"
 "os"
 "os/exec"
 "path/filepath"
 "strings"
 "time"
)
//go:embed remote.html
var remotePage []byte
type RemoteView struct{Enabled bool `json:"enabled"`; Link string `json:"link"`}
var remoteSrv *http.Server
var remoteSecret,remoteHost,remoteChat,remoteProject string
// All remote state is guarded by mu, and bound to the selected project at pairing.
func remoteView()RemoteView{if remoteSrv==nil{return RemoteView{}};return RemoteView{true,"http://"+remoteHost+"/#"+remoteSecret}}
func stopRemote(){if remoteSrv!=nil{_ = remoteSrv.Close()};remoteSrv=nil;remoteSecret="";remoteHost="";remoteChat="";remoteProject=""}
func tailscaleIP() (string,error){
 exe,e:=exec.LookPath("tailscale")
 if e!=nil{for _,p:=range []string{"/Applications/Tailscale.app/Contents/MacOS/Tailscale",filepath.Join(os.Getenv("ProgramFiles"),"Tailscale","tailscale.exe")}{if i,x:=os.Stat(p);x==nil&&i.Mode().IsRegular(){exe=p;break}}}
 if exe==""{return "",errors.New("Cần mở Tailscale và đăng nhập cùng tài khoản trên máy tính và điện thoại.")}
 ctx,cc:=context.WithTimeout(context.Background(),5*time.Second);defer cc()
 cmd:=exec.CommandContext(ctx,exe,"status","--json");prepare(cmd);b,e:=cmd.Output();if e!=nil{return "",errors.New("Chưa kết nối Tailscale.")}
 var s struct{BackendState string;TailscaleIPs []string}
 if json.Unmarshal(b,&s)!=nil||s.BackendState!="Running"{return "",errors.New("Tailscale chưa kết nối.")}
 for _,p:=range s.TailscaleIPs{if isTailIP(p){return p,nil}}
 return "",errors.New("Không tìm thấy địa chỉ mạng riêng của máy.")
}
func isTailIP(s string)bool{p:=net.ParseIP(s);_,n,_:=net.ParseCIDR("100.64.0.0/10");return p!=nil&&p.To4()!=nil&&n.Contains(p)}
func startRemote()error{
 c:=selected();if c==nil||c.Project==""{return errors.New("Chọn ứng dụng muốn điều khiển trước.")}
 if remoteSrv!=nil{stopRemote()}
 ip,e:=tailscaleIP();if e!=nil{return e}
 l,e:=net.Listen("tcp4",net.JoinHostPort(ip,"0"));if e!=nil{return errors.New("Không mở được kết nối mạng riêng.")}
 remoteSecret=uid()+uid();remoteHost=l.Addr().String();remoteChat=c.ID;remoteProject=c.Project
 secret,host:=remoteSecret,remoteHost
 srv:=&http.Server{ReadHeaderTimeout:5*time.Second,ReadTimeout:15*time.Second,WriteTimeout:15*time.Second,IdleTimeout:30*time.Second,MaxHeaderBytes:8192}
 srv.Handler=http.HandlerFunc(func(w http.ResponseWriter,r *http.Request){
  peer,_,e:=net.SplitHostPort(r.RemoteAddr)
  if e!=nil||!isTailIP(peer)||r.Host!=host{http.Error(w,"Forbidden",403);return}
  w.Header().Set("Cache-Control","no-store");w.Header().Set("X-Content-Type-Options","nosniff");w.Header().Set("Referrer-Policy","no-referrer");w.Header().Set("Content-Security-Policy","default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; connect-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'")
  if r.URL.Path=="/"&&r.Method=="GET"{w.Header().Set("Content-Type","text/html; charset=utf-8");w.Write(remotePage);return}
  if !strings.HasPrefix(r.URL.Path,"/api/")||subtle.ConstantTimeCompare([]byte(r.Header.Get("X-Remote-Key")),[]byte(secret))!=1{http.Error(w,"Forbidden",403);return}
  var q Req
  if r.Method=="POST"{if e=json.NewDecoder(http.MaxBytesReader(w,r.Body,100<<10)).Decode(&q);e!=nil{http.Error(w,"Bad request",400);return}}
  mu.Lock();defer mu.Unlock()
  if remoteSrv!=srv||remoteSecret!=secret{http.Error(w,"Forbidden",403);return}
  c:=selected();if c==nil||c.ID!=remoteChat||c.Project!=remoteProject{writeErr(w,errors.New("Dự án trên máy tính đã thay đổi. Hãy ghép nối lại."));return}
  w.Header().Set("Content-Type","application/json; charset=utf-8")
  if r.URL.Path=="/api/state"&&r.Method=="GET"{
   // Do not send local paths, attachments, logs, other projects or engine details.
   m:=[]map[string]string{};start:=max(0,len(c.Messages)-40);for _,x:=range c.Messages[start:]{m=append(m,map[string]string{"role":x.Role,"text":last(x.Text,12000),"status":x.Status})}
   json.NewEncoder(w).Encode(map[string]any{"title":c.Title,"running":running,"ready":ready,"messages":m,"build":currentBuild(),"queue":len(store.Queue)});return
  }
  if r.Method!="POST"{http.Error(w,"Method",405);return}
  switch r.URL.Path{
  case "/api/send":
   s:=strings.TrimSpace(q.Text);if s==""||len([]rune(s))>20000||!ready{writeErr(w,errors.New("Yêu cầu chưa hợp lệ hoặc trợ lý chưa sẵn sàng."));return}
   if _,e:=validProject(c.Project);e!=nil{writeErr(w,e);return}
   if running{if len(store.Queue)>=10{writeErr(w,errors.New("Hàng chờ đã đầy."));return};store.Queue=append(store.Queue,Queued{ID:uid(),Chat:c.ID,Project:c.Project,Text:s});save()}else{startRequest(c,s,nil,nil)}
  case "/api/build","/api/repair":
   if running{writeErr(w,errors.New("Đang thực hiện tác vụ khác."));return}
   if e:=beginBuild(r.URL.Path=="/api/repair");e!=nil{writeErr(w,e);return}
  case "/api/stop":
   store.Queue=nil;save();if cancel!=nil{cancel()};if active!=nil{killTree(active)}
  default:http.Error(w,"Not found",404);return
  }
  json.NewEncoder(w).Encode(true)
 })
 remoteSrv=srv
 go func(){_ = srv.Serve(l)}()
 return nil
}
