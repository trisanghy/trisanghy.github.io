package main
import(
 "bytes"
 "context"
 "crypto/subtle"
 "encoding/json"
 "errors"
 "fmt"
 "io"
 "net/http"
 "regexp"
 "strconv"
 "strings"
 "time"
)
type TelegramView struct {
 Status string `json:"status"`
 Bot string `json:"bot"`
 Link string `json:"link"`
 Pending string `json:"pending"`
 PendingID string `json:"pendingId"`
 Message string `json:"message"`
}
type telegramSession struct {
 ctx context.Context
 close context.CancelFunc
 token,code,chat,project,bot string
 status,message string
 expires time.Time
 started int64
 owner,pending int64
 pendingName string
 events chan string
}
var telegram *telegramSession
var telegramToken=regexp.MustCompile(`^[0-9]{5,20}:[A-Za-z0-9_-]{20,150}$`)
var telegramName=regexp.MustCompile(`^[A-Za-z0-9_]{5,32}$`)
// No token in State, View, logs or files. Each enable requires fresh local approval.
func telegramView()TelegramView{
 t:=telegram;if t==nil{return TelegramView{}}
 v:=TelegramView{Status:t.status,Bot:t.bot,Message:t.message}
 if t.owner==0&&time.Now().Before(t.expires)&&t.bot!=""{v.Link="https://t.me/"+t.bot+"?start="+t.code}
 if t.pending!=0&&t.owner==0&&time.Now().Before(t.expires){v.Pending=t.pendingName;v.PendingID=strconv.FormatInt(t.pending,10)}
 return v
}
func stopTelegram(){if telegram!=nil{telegram.close();telegram=nil}}
func startTelegram(raw string)error{
 c:=selected();if c==nil||c.Project==""{return errors.New("Chọn ứng dụng trước khi kết nối Telegram.")}
 token:=strings.TrimSpace(raw);if !telegramToken.MatchString(token){return errors.New("Mã bot chưa đúng. Hãy lấy mã từ BotFather.")}
 if telegram!=nil{return errors.New("Ngắt kết nối bot hiện tại trước.")}
 ctx,cc:=context.WithCancel(context.Background())
 t:=&telegramSession{ctx:ctx,close:cc,token:token,code:uid(),chat:c.ID,project:c.Project,status:"connecting",message:"Đang kiểm tra bot…",expires:time.Now().Add(5*time.Minute),started:time.Now().Unix(),events:make(chan string,16)}
 telegram=t;go t.poll();return nil
}
func approveTelegram(id string)error{
 t:=telegram
 if t==nil||t.owner!=0||t.pending==0||time.Now().After(t.expires)||id!=strconv.FormatInt(t.pending,10){return errors.New("Yêu cầu ghép nối không còn hiệu lực.")}
 c:=selected();if c==nil||c.ID!=t.chat||c.Project!=t.project{return errors.New("Ứng dụng đã thay đổi. Hãy ghép nối lại.")}
 t.owner=t.pending;t.pending=0;t.status="paired";t.message="Đã kết nối Telegram. Chỉ tài khoản được duyệt có quyền điều khiển.";t.code=""
 go t.send(t.owner,"Đã kết nối Open Vibe Code. Gửi yêu cầu bằng tiếng Việt hoặc /help để xem các lệnh.");go t.notify();return nil
}
type tgMessage struct{
 Date int64
 Text string
 From struct{ID int64;IsBot bool `json:"is_bot"`;Username string;FirstName string `json:"first_name"`}
 Chat struct{ID int64;Type string}
}
type tgUpdate struct{ID int64 `json:"update_id"`;Message *tgMessage}
var tgHTTP=&http.Client{Timeout:35*time.Second,CheckRedirect:func(r *http.Request,via []*http.Request)error{return http.ErrUseLastResponse}}
func (t *telegramSession) call(method string,body any,out any)error{
 b,e:=json.Marshal(body);if e!=nil{return errors.New("Không tạo được yêu cầu Telegram.")}
 q,e:=http.NewRequestWithContext(t.ctx,"POST","https://api.telegram.org/bot"+t.token+"/"+method,bytes.NewReader(b));if e!=nil{return errors.New("Yêu cầu Telegram không hợp lệ.")}
 q.Header.Set("Content-Type","application/json")
 r,e:=tgHTTP.Do(q);if e!=nil{return errors.New("Không kết nối được Telegram.")};defer r.Body.Close()
 var res struct{OK bool;Result json.RawMessage}
 if r.StatusCode!=200||json.NewDecoder(io.LimitReader(r.Body,4<<20)).Decode(&res)!=nil||!res.OK{return fmt.Errorf("Telegram chưa chấp nhận yêu cầu (%d).",r.StatusCode)}
 if out!=nil&&json.Unmarshal(res.Result,out)!=nil{return errors.New("Phản hồi Telegram không hợp lệ.")}
 return nil
}
func (t *telegramSession) set(status,msg string){mu.Lock();defer mu.Unlock();if telegram==t{t.status=status;t.message=msg}}
func (t *telegramSession) send(id int64,msg string){
 if id==0||t.ctx.Err()!=nil{return}
 r:=[]rune(msg);if len(r)>3500{msg=string(r[:3500])+"…"}
 _=t.call("sendMessage",map[string]any{"chat_id":id,"text":msg,"link_preview_options":map[string]bool{"is_disabled":true}},nil)
}
func (t *telegramSession) poll(){
 var me struct{Username string;IsBot bool `json:"is_bot"`}
 if e:=t.call("getMe",map[string]any{},&me);e!=nil||!me.IsBot||!telegramName.MatchString(me.Username){t.set("error","Không xác minh được bot. Kiểm tra mã BotFather.");return}
 var hook struct{URL string}
 if e:=t.call("getWebhookInfo",map[string]any{},&hook);e!=nil||hook.URL!=""{t.set("error","Bot đang có webhook hoặc chưa kiểm tra được. Dùng bot riêng chưa kết nối dịch vụ khác.");return}
 mu.Lock();if telegram!=t{mu.Unlock();return};t.bot=me.Username;t.status="pairing";t.message="Mở liên kết Telegram và bấm Start. Sau đó xác nhận tài khoản trên máy tính.";mu.Unlock()
 var offset int64
 for t.ctx.Err()==nil{
  mu.Lock();expired:=t.owner==0&&time.Now().After(t.expires);mu.Unlock()
  if expired{t.set("error","Mã ghép nối đã hết hạn. Ngắt kết nối rồi bật lại.");return}
  var updates []tgUpdate
  if e:=t.call("getUpdates",map[string]any{"offset":offset,"timeout":20,"allowed_updates":[]string{"message"},"limit":20},&updates);e!=nil{
   t.set("waiting","Telegram mất kết nối. Đang thử lại…")
   select{case <-t.ctx.Done():return;case <-time.After(5*time.Second):};continue
  }
  mu.Lock();if telegram==t&&t.status=="waiting"{if t.owner!=0{t.status="paired";t.message="Đã kết nối lại Telegram."}else{t.status="pairing";t.message="Mở liên kết để ghép nối."}};mu.Unlock()
  for _,u:=range updates{
   if u.ID<offset{continue};offset=u.ID+1
   if u.Message==nil||u.Message.Date<t.started{continue}
   if reply:=t.handle(u.Message);reply!=""{t.send(u.Message.Chat.ID,reply)}
  }
 }
}
// Caller holds mu. Only the approved project receives terminal task notifications.
func telegramEvent(id,project,msg string){
 t:=telegram;if t==nil||t.owner==0||t.chat!=id||t.project!=project||t.ctx.Err()!=nil{return}
 c:=selected();if c==nil||c.ID!=id||c.Project!=project{return}
 select{case t.events<-msg:default:}
}
func(t *telegramSession)notify(){
 for{select{case <-t.ctx.Done():return;case m:=<-t.events:
  mu.Lock();c:=selected();ok:=telegram==t&&c!=nil&&c.ID==t.chat&&c.Project==t.project;id:=t.owner;mu.Unlock()
  if ok{t.send(id,m)}
 }}
}
func telegramLastResult(c *Chat)string{
 for i:=len(c.Messages)-1;i>=0;i--{m:=c.Messages[i];if m.Role!="assistant"{continue};if m.Status=="running"{return "Trợ lý đang xử lý yêu cầu mới nhất."};if strings.TrimSpace(m.Text)==""{return "Chưa có phản hồi văn bản. Xem /status để biết trạng thái."};return "Phản hồi gần nhất ("+m.Status+"):\n"+m.Text}
 return "Chưa có phản hồi."
}
func privateTelegram(m *tgMessage)bool{return m.Chat.Type=="private"&&m.Chat.ID>0&&m.From.ID==m.Chat.ID&&!m.From.IsBot}
func (t *telegramSession) handle(m *tgMessage)string{
 if !privateTelegram(m){return ""}
 s:=strings.TrimSpace(m.Text);if s==""||len([]rune(s))>4000{return ""}
 mu.Lock();defer mu.Unlock()
 if telegram!=t||t.ctx.Err()!=nil{return ""}
 if t.owner==0{
  if t.pending==0&&time.Now().Before(t.expires)&&subtle.ConstantTimeCompare([]byte(s),[]byte("/start "+t.code))==1{
   t.pending=m.From.ID;t.pendingName=m.From.FirstName;if m.From.Username!=""{t.pendingName+=" (@"+m.From.Username+")"};t.status="approval";t.message="Xác nhận tài khoản Telegram trên máy tính.";return "Hãy xác nhận tài khoản này trên máy tính."
  }
  return ""
 }
 if m.From.ID!=t.owner{return ""}
 if m.Date>0&&time.Now().Unix()-m.Date>300{return "Yêu cầu đã quá 5 phút, vui lòng gửi lại."}
 c:=selected();if c==nil||c.ID!=t.chat||c.Project!=t.project{return "Ứng dụng trên máy tính đã thay đổi. Hãy kết nối lại trên máy tính."}
 switch s{
 case "/start","/help":return "Gửi nội dung muốn sửa bằng tiếng Việt.\n/status — trạng thái\n/build — chạy thử\n/repair — sửa và chạy lại\n/stop — dừng tác vụ\n/result — xem phản hồi gần nhất\n/queue — số yêu cầu đang chờ"
 case "/result":return telegramLastResult(c)
 case "/queue":return fmt.Sprintf("Có %d yêu cầu trong hàng chờ.",len(store.Queue))
 case "/status":
  b:=currentBuild();status:="Sẵn sàng";if !ready{status="Đang chuẩn bị AI"};if running{status="Đang làm việc"}
  return fmt.Sprintf("%s\n%s · %d yêu cầu chờ\n%s %d%%",c.Title,status,len(store.Queue),b.Stage,b.Percent)
 case "/build","/repair":
  if running{return "Máy đang thực hiện tác vụ khác."}
  if e:=beginBuild(s=="/repair");e!=nil{return e.Error()};return "Đã bắt đầu. Dùng /status để xem tiến độ."
 case "/stop":
  store.Queue=nil;save();if cancel!=nil{cancel()};if active!=nil{killTree(active)};return "Đã yêu cầu dừng và xóa hàng chờ."
 }
 if strings.HasPrefix(s,"/"){return "Lệnh chưa hỗ trợ. Dùng /help."}
 if !ready{return "Trợ lý chưa sẵn sàng."}
 if _,e:=validProject(c.Project);e!=nil{return "Thư mục ứng dụng không còn hợp lệ."}
 if running{if len(store.Queue)>=10{return "Hàng chờ đã đầy."};store.Queue=append(store.Queue,Queued{ID:uid(),Chat:c.ID,Project:c.Project,Text:s});save();return "Đã đưa yêu cầu vào hàng chờ."}
 startRequest(c,s,nil,nil);return "Đã nhận yêu cầu. Dùng /status để theo dõi."
}
