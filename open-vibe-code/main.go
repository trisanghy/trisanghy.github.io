package main

import (
	"archive/tar"
	"archive/zip"
	"bufio"
	"bytes"
	"compress/gzip"
	"context"
	"crypto/rand"
	"crypto/sha256"
	_ "embed"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net"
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

//go:embed index.html
var page []byte

const version = "0.28.0"
const cloud = "opencode/deepseek-v4.1-flash-free"

var mu sync.Mutex
var dir, token string
var store State
var running bool
var cancel context.CancelFunc
var active *exec.Cmd
var ready bool
var setup string
var agent command
var logs []string
var client = &http.Client{Timeout: 8 * time.Second}

type command struct {
	Exe  string
	Args []string
	Path string
}
type Attachment struct {
	Name string `json:"name"`
	Data string `json:"data"`
}
type Message struct {
 Model string `json:"model,omitempty"`
 ReportedModel string `json:"reportedModel,omitempty"`
 Usage *TokenUsage `json:"usage,omitempty"`
	Files  []string `json:"files,omitempty"`
	Role   string   `json:"role"`
	Text   string   `json:"text"`
	Tools  []string `json:"tools,omitempty"`
	Status string   `json:"status,omitempty"`
 Failure string `json:"failure,omitempty"`
}
type Chat struct {
	ID       string    `json:"id"`
	Title    string    `json:"title"`
	Project  string    `json:"project"`
	Model    string    `json:"model"`
 Mode string `json:"mode"`
 FixedModel bool `json:"fixedModel,omitempty"`
 ManualCheck bool `json:"manualCheck"`
 Paused *PausedRequest `json:"paused,omitempty"`
	Session  string    `json:"session,omitempty"`
	Messages []Message `json:"messages"`
}
type State struct {
	Chats    []Chat `json:"chats"`
	Selected string `json:"selected"`
	Theme string `json:"theme"`
 Projects []string `json:"projects"`
 Snapshots []Snapshot `json:"snapshots"`
 Queue []Queued `json:"queue"`
 Pictures []Picture `json:"pictures"`
 Notice string `json:"notice"`
 GithubSetupDone bool `json:"githubSetupDone"`
 CloudProjects map[string]CloudProject `json:"cloudProjects,omitempty"`
 LinkedRepos map[string]string `json:"linkedRepos,omitempty"`
 ModelStats map[string]ModelStat `json:"modelStats,omitempty"`
 AutoUpdate bool `json:"autoUpdate"`
}
type View struct {
	State
	Ready   bool     `json:"ready"`
	Running bool     `json:"running"`
	Setup   string   `json:"setup"`
	Logs    []string `json:"logs"`
	Version string   `json:"version"`
	Build BuildView `json:"build"`
 Remote RemoteView `json:"remote"`
 Update UpdateView `json:"update"`
 AIProbe ProbeView `json:"aiProbe"`
 Telegram TelegramView `json:"telegram"`
 Initial InitialView `json:"initial"`
 Github GithubView `json:"github"`
 RepoChoices []GithubRepoChoice `json:"repoChoices"`
 RepoListMessage string `json:"repoListMessage"`
}
type Req struct {
	Attachments []Attachment `json:"attachments,omitempty"`
	ID          string       `json:"id"`
	Text        string       `json:"text"`
	Project     string       `json:"project"`
	Model       string       `json:"model"`
	Theme       string       `json:"theme"`
}

func uid() string {
	b := make([]byte, 18)
	if _, e := rand.Read(b); e != nil {
		panic(e)
	}
	return hex.EncodeToString(b)
}
func save() {
	b, e := json.Marshal(store)
	if e == nil {
		p := filepath.Join(dir, "history.json")
		t := p + ".tmp"
		if os.WriteFile(t, b, 0600) == nil {
			_ = os.Rename(t, p)
		}
	}
}
func selected() *Chat {
	for i := range store.Chats {
		if store.Chats[i].ID == store.Selected {
			return &store.Chats[i]
		}
	}
	return nil
}
func newChat() {
	c := Chat{ID: uid(), Title: "Cuộc trò chuyện mới", Model: cloud, Messages: []Message{}}
	if old := selected(); old != nil {
		c.Project = old.Project
		c.Model = old.Model
		c.Mode = old.Mode
 c.FixedModel = old.FixedModel
		c.ManualCheck = old.ManualCheck
	}
	store.Chats = append([]Chat{c}, store.Chats...)
	store.Selected = c.ID
	save()
}
func status(s string) {
	mu.Lock()
	setup = s
	logs = append(logs, s)
	if len(logs) > 50 {
		logs = logs[len(logs)-50:]
	}
	mu.Unlock()
}
func view(w http.ResponseWriter) {
	mu.Lock()
	defer mu.Unlock()
	json.NewEncoder(w).Encode(View{store, ready, running, setup, logs, version, currentBuild(), remoteView(), updateState, probeState, telegramView(), initialState, githubState, repoChoices, repoListMessage})
}
func writeErr(w http.ResponseWriter, e error) {
	w.WriteHeader(400)
	json.NewEncoder(w).Encode(map[string]string{"error": e.Error()})
}
func main() {
	base, e := os.UserConfigDir()
	if e != nil {
		panic(e)
	}
	dir = filepath.Join(base, "OpenVibeCode")
 if smoke:=os.Getenv("OVC_NATIVE_SMOKE");smoke!=""{dir=filepath.Join(filepath.Dir(smoke),"config")}
	if e = os.MkdirAll(dir, 0700); e != nil {
		panic(e)
	}
	if b, e := os.ReadFile(filepath.Join(dir, "history.json")); e == nil {
		_ = json.Unmarshal(b, &store)
	}
	if selected() == nil {
		newChat()
	}
	for i:=range store.Queue{if store.Queue[i].ID==""{store.Queue[i].ID=uid()}}
	for i := range store.Chats {
		for j := range store.Chats[i].Messages {
			if store.Chats[i].Messages[j].Status == "running" {
				store.Chats[i].Messages[j].Status = "interrupted"
			}
		}
	}
	save()
	token = uid() + uid()
	l, e := net.Listen("tcp4", "127.0.0.1:0")
	if e != nil {
		panic(e)
	}
	host := l.Addr().String()
	url := "http://" + host + "/#" + token
	mux := http.NewServeMux()
	mux.HandleFunc("/", func(w http.ResponseWriter, r *http.Request) {
		if r.Host != host {
			http.Error(w, "Forbidden", 403)
			return
		}
		if r.URL.Path != "/" {
			http.NotFound(w, r)
			return
		}
		w.Header().Set("Content-Type", "text/html; charset=utf-8")
		w.Header().Set("Cache-Control", "no-store")
		w.Header().Set("Content-Security-Policy", "default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; img-src data:; connect-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'")
		w.Write(page)
	})
	mux.HandleFunc("/api/", func(w http.ResponseWriter, r *http.Request) {
		if r.Host != host || r.Header.Get("X-Local-Token") != token {
			http.Error(w, "Forbidden", 403)
			return
		}
		w.Header().Set("Content-Type", "application/json; charset=utf-8")
		w.Header().Set("Cache-Control", "no-store")
		action := strings.TrimPrefix(r.URL.Path, "/api/")
		if action == "state" && r.Method == "GET" {
 mu.Lock();updateUI=r.Header.Get("X-OVC-Update-Idle");updateHeartbeat=time.Now();mu.Unlock()
			view(w)
			return
		}
		if action == "models" && r.Method == "GET" {
			json.NewEncoder(w).Encode(models())
			return
		}
		if r.Method != "POST" {
			http.Error(w, "Method", 405)
			return
		}
		var q Req
		if e := json.NewDecoder(http.MaxBytesReader(w, r.Body, 18<<20)).Decode(&q); e != nil {
			writeErr(w, e)
			return
		}
		if action == "externalLink" {
 mu.Lock();link:=telegramView().Link;mu.Unlock()
 if q.Text!="https://t.me/BotFather"&&q.Text!="https://developer.android.com/studio/terms"&&(link==""||q.Text!=link){writeErr(w,errors.New("Liên kết không được hỗ trợ."));return}
 if e:=openExternalLink(q.Text);e!=nil{writeErr(w,e);return};json.NewEncoder(w).Encode(true);return
 }
		if action == "browse" {
			p, e := pickFolder()
			if e != nil {
				writeErr(w, e)
				return
			}
			json.NewEncoder(w).Encode(map[string]string{"path": p})
			return
		}
		mu.Lock()
		defer mu.Unlock()
		if action == "stop" {
			store.Queue=nil;save()
			if cancel != nil {
				cancel()
			}
			if active != nil {
				killTree(active)
			}
			json.NewEncoder(w).Encode(true)
			return
		}
		if action == "quit" {
			stopRemote()
			stopTelegram()
			if localServer!=nil{killTree(localServer)}
			if cancel != nil {
				cancel()
			}
			if active != nil {
				killTree(active)
			}
			save()
			json.NewEncoder(w).Encode(true)
			go func() { time.Sleep(150 * time.Millisecond); os.Exit(0) }()
			return
		}
		if action=="telegramOff"{stopTelegram();json.NewEncoder(w).Encode(true);return}
		if action=="remoteOff"{stopRemote();json.NewEncoder(w).Encode(true);return}
 if action=="autoUpdate"{store.AutoUpdate=q.Text=="on";if !store.AutoUpdate{updateManual=false};save();json.NewEncoder(w).Encode(true);return}
 if action=="findUpdate"{go checkRelease();json.NewEncoder(w).Encode(true);return}
 if action=="installUpdate"{if e:=beginUpdate();e!=nil{writeErr(w,e);return};json.NewEncoder(w).Encode(true);return}
		if running && action != "githubDevice" && action != "theme" && action != "send" && action != "clearQueue" && action != "removeQueued" && action != "picture" {
			writeErr(w, errors.New("Đang xử lý. Dừng tác vụ trước khi thay đổi phiên."))
			return
		}
		if initialState.Status=="running"&&action!="theme"&&action!="retry"{writeErr(w,errors.New("Đang thiết lập máy lần đầu."));return}
		switch action {
		case "githubList":
 if e:=beginRepoList();e!=nil{writeErr(w,e);return}
 case "githubOpenExisting":
 if e:=beginOpenGithub(q.Text);e!=nil{writeErr(w,e);return}
 case "githubLogin":
 if e:=beginGithubLogin();e!=nil{writeErr(w,e);return}
 case "githubSkip":
 store.GithubSetupDone=true;save()
 case "githubCreate":
 if e:=beginCloudProject(q.ID,q.Text);e!=nil{writeErr(w,e);return}
 case "githubSave":
 if e:=beginCloudSave();e!=nil{writeErr(w,e);return}
 case "githubCheck":
 if e:=beginCloudCheck();e!=nil{writeErr(w,e);return}
 case "githubOpen":
 c:=selected();if c==nil{writeErr(w,errors.New("Chưa chọn ứng dụng."));return};p,ok:=store.CloudProjects[c.Project];if !ok||!cloudRepoPattern.MatchString(p.Repo){writeErr(w,errors.New("Chưa có kho mã nguồn."));return};if e:=openExternalLink("https://github.com/"+p.Repo+"/tree/"+cloudBranch);e!=nil{writeErr(w,e);return}
 case "githubDevice":
 if e:=openExternalLink("https://github.com/login/device");e!=nil{writeErr(w,e);return}
 case "newProject", "openProject", "restore", "openFiles", "resumeQueue", "clearQueue", "removeQueued", "exportSource":
			if e:=workspaceAction(action,q);e!=nil{writeErr(w,e);return}
		case "telegramOn":
			if e:=startTelegram(q.Text);e!=nil{writeErr(w,e);return}
		case "telegramApprove":
			if e:=approveTelegram(q.ID);e!=nil{writeErr(w,e);return}
		case "remoteOn":
			if e:=startRemote();e!=nil{writeErr(w,e);return}
		case "resumePaused":
 if e:=resumePaused();e!=nil{writeErr(w,e);return}
 case "discardPaused":
 if c:=selected();c!=nil{c.Paused=nil;save()}
 case "autoCheck":
			if c:=selected();c!=nil{c.ManualCheck=q.Text=="off";save()}
		case "chooseModel":
 if e:=chooseModel(q.Model);e!=nil{writeErr(w,e);return}
 case "mode":
			if e:=changeMode(q.Text);e!=nil{writeErr(w,e);return}
		case "offline":
			if e:=beginOffline();e!=nil{writeErr(w,e);return}
		case "testAI":
			if e:=beginProbe();e!=nil{writeErr(w,e);return}
		case "prepareApple", "prepareIOS", "prepareCpp":
			if e:=beginPlatformSetup(action);e!=nil{writeErr(w,e);return}
		case "prepareAndroid":
			if q.Text!="accept"{writeErr(w,errors.New("Cần xác nhận điều khoản Android."));return};beginAndroidSetup()
		case "prepareRust":
			beginRustSetup()
		case "picture":
  data,e:=pictureData(q.ID);if e!=nil{writeErr(w,e);return};json.NewEncoder(w).Encode(map[string]string{"data":data});return
 case "preview", "exportApp", "capture", "importGitHub", "checkUpdate":
  if e:=extraAction(action,q);e!=nil{writeErr(w,e);return}
 case "new":
			newChat()
		case "select":
			for _, c := range store.Chats {
				if c.ID == q.ID {
					store.Selected = q.ID
				}
			}
			save()
		case "theme":
			store.Theme = q.Theme
			save()
		case "delete":
			kept:=store.Queue[:0];for _,x:=range store.Queue{if x.Chat!=q.ID{kept=append(kept,x)}};store.Queue=kept
			for i, c := range store.Chats {
				if c.ID == q.ID {
					store.Chats = append(store.Chats[:i], store.Chats[i+1:]...)
					break
				}
			}
			if selected() == nil {
				newChat()
			}
			save()
		case "configure":
			c := selected()
			if c == nil {
				writeErr(w, errors.New("Không có phiên"))
				return
			}
			p := strings.TrimSpace(q.Project)
			if p != "" {
				var e error
				p, e = validProject(p)
				if e != nil {
					writeErr(w, e)
					return
				}
			}
			if !validModel(q.Model) {
				writeErr(w, errors.New("Chỉ chọn model miễn phí hoặc local đã phát hiện."))
				return
			}
			if c.Project != p && len(c.Messages) > 0 {
				writeErr(w, errors.New("Tạo cuộc trò chuyện mới để đổi dự án."))
				return
			}
			c.Project = p
			rememberProject(p)
			if c.Model!=q.Model{c.Session="";c.Model=q.Model;c.FixedModel=true;if strings.HasPrefix(q.Model,"opencode/"){c.Mode="auto"}else{c.Mode="offline"}}
			save()
		case "retry":
			if ready {
				break
			}
			if initialState.Status=="running" {
				writeErr(w, errors.New("Đang cài đặt"))
				return
			}
			setup = "Đang chuẩn bị…"
			go bootstrap()
		case "build", "repair":
			if e := beginBuild(action == "repair"); e != nil { writeErr(w,e); return }
		case "send":
			if !ready {
				writeErr(w, errors.New("Trợ lý đang chuẩn bị. Vui lòng thử lại."))
				return
			}
			c := selected()
			if c == nil || c.Project == "" {
				writeErr(w, errors.New("Chọn thư mục dự án trước."))
				return
			}
			if _, e := validProject(c.Project); e != nil {
				writeErr(w, e)
				return
			}
			s := strings.TrimSpace(q.Text)
			if len([]rune(s)) > 20000 {
				writeErr(w, errors.New("Yêu cầu quá dài. Đính kèm log dưới dạng tệp để gửi."))
				return
			}
			if s == "" {
				writeErr(w, errors.New("Nhập yêu cầu."))
				return
			}
			if len(c.Messages) == 0 {
				t := []rune(s)
				if len(t) > 45 {
					t = t[:45]
				}
				c.Title = string(t)
			}
			paths, names, e := saveAttachments(q.Attachments)
			if e != nil {
				writeErr(w, e)
				return
			}
			if running {
 if len(store.Queue)>=10 {writeErr(w,errors.New("Hàng chờ đã đầy (10 yêu cầu)."));return}
 store.Queue=append(store.Queue,Queued{ID:uid(),Chat:c.ID,Project:c.Project,Text:s,Paths:paths,Names:names});save()
 }else{startRequest(c,s,paths,names)}
		default:
			writeErr(w, errors.New("Không hỗ trợ"))
			return
		}
		json.NewEncoder(w).Encode(true)
	})
 smoke:=os.Getenv("OVC_NATIVE_SMOKE")!=""
 setup = "Đang chuẩn bị…"
 if smoke{ready=true;setup="Kiểm thử cửa sổ hệ thống"}else{
  go bootstrap()
  go checkGithub()
  go checkRelease()
  go updateLoop()
  go func(){ctx,cc:=context.WithTimeout(context.Background(),15*time.Second);defer cc();_ = refreshFree(ctx)}()
 }
 srv := &http.Server{Handler:mux,ReadHeaderTimeout:5*time.Second}
 if os.Getenv("OVC_NO_BROWSER")=="1"&&!smoke{fmt.Println(url);_ = srv.Serve(l);return}
 go srv.Serve(l)
 if !smoke{go installDesktopShortcut()}
 if e:=runNativeWindow(url);e!=nil{reportStartupError(e)}
 _=srv.Close()
 mu.Lock()
 stopRemote();stopTelegram()
 if cancel!=nil{cancel()}
 if active!=nil{killTree(active)}
 if localServer!=nil{killTree(localServer)}
 save()
 mu.Unlock()
}

func validProject(p string) (string, error) {
	p, e := filepath.Abs(p)
	if e != nil {
		return "", e
	}
	p, e = filepath.EvalSymlinks(p)
	if e != nil {
		return "", errors.New("Không tìm thấy thư mục.")
	}
	st, e := os.Stat(p)
	if e != nil || !st.IsDir() {
		return "", errors.New("Thư mục không hợp lệ.")
	}
	home, _ := os.UserHomeDir()
	if filepath.Dir(p) == p || strings.EqualFold(filepath.Clean(p), filepath.Clean(home)) {
		return "", errors.New("Chọn thư mục dự án cụ thể, không chọn ổ đĩa hoặc thư mục người dùng.")
	}
	return p, nil
}

var free = []string{cloud, "opencode/mimo-v2.6-flash-free", "opencode/nemotron-3.5-lightning-free", "opencode/big-pickle", "opencode/hy4-flash-free"}

func models() []string {
	ctx,cc:=context.WithTimeout(context.Background(),12*time.Second);defer cc()
 _=refreshFree(ctx)
 out := freeChoices()
	for _, x := range []struct{ URL, Prefix string }{{"http://127.0.0.1:11434/api/tags", "ollama/"}, {"http://127.0.0.1:1234/v1/models", "lmstudio/"}} {
		r, e := client.Get(x.URL)
		if e != nil {
			continue
		}
		var data struct {
			Models []struct {
				Name string `json:"name"`
			} `json:"models"`
			Data []struct {
				ID string `json:"id"`
			} `json:"data"`
		}
		e = json.NewDecoder(io.LimitReader(r.Body, 1<<20)).Decode(&data)
		r.Body.Close()
		if e != nil {
			continue
		}
		for _, m := range data.Models {
			if m.Name != "" {
				out = append(out, x.Prefix+m.Name)
			}
		}
		for _, m := range data.Data {
			if m.ID != "" {
				out = append(out, x.Prefix+m.ID)
			}
		}
	}
	return out
}
func validModel(m string) bool {
	for _, x := range freeChoices() {
		if m == x {
			return true
		}
	}
	return (strings.HasPrefix(m, "ollama/") || strings.HasPrefix(m, "lmstudio/")) && len(m) < 250 && !strings.ContainsAny(m, "\r\n\x00")
}
func openExternalLink(u string)error{
 var c *exec.Cmd
 switch runtime.GOOS{
 case "windows":c=exec.Command("rundll32.exe","url.dll,FileProtocolHandler",u)
 case "darwin":c=exec.Command("open",u)
 default:return errors.New("Không hỗ trợ mở liên kết trên hệ điều hành này.")
 }
 if e:=c.Start();e!=nil{return e};go c.Wait();return nil
}
func pickFolder() (string, error) {
	var c *exec.Cmd
	switch runtime.GOOS {
	case "windows":
		c = exec.Command("powershell.exe", "-NoProfile", "-STA", "-Command", `Add-Type -AssemblyName System.Windows.Forms; $d=New-Object System.Windows.Forms.FolderBrowserDialog; $d.Description='Chon thu muc ma nguon'; if($d.ShowDialog() -eq 'OK'){[Console]::OutputEncoding=[Text.Encoding]::UTF8; [Console]::WriteLine($d.SelectedPath)}`)
	case "darwin":
		c = exec.Command("osascript", "-e", `POSIX path of (choose folder with prompt "Chọn thư mục mã nguồn")`)
	default:
		return "", errors.New("Nhập đường dẫn thư mục.")
	}
	b, e := c.Output()
	if e != nil || strings.TrimSpace(string(b)) == "" {
		return "", errors.New("Chưa chọn thư mục.")
	}
	return strings.TrimSpace(string(b)), nil
}
func (a command) cmd(args ...string) *exec.Cmd {
	c := exec.Command(a.Exe, append(append([]string{}, a.Args...), args...)...)
	c.Env = append(toolEnv(), "PATH="+a.Path+string(os.PathListSeparator)+toolPath(), "NO_COLOR=1")
	return c
}
func bootstrap() {
 mu.Lock()
 if initialState.Status=="running"{mu.Unlock();return}
 ready=false;initialState=InitialView{Status:"running",Stage:1,Message:"Đang kiểm tra máy và chuẩn bị công cụ."}
 mu.Unlock()
 ctx,cc:=context.WithTimeout(context.Background(),20*time.Minute);defer cc()
 a,model,err:=prepareInitial(ctx)
 mu.Lock();defer mu.Unlock()
 if err!=nil{
  ready=false;initialState.Status="error";initialState.Message=err.Error();setup="Lỗi thiết lập: "+err.Error();return
 }
 agent=a
 if c:=selected();c!=nil&&!c.FixedModel&&model!=""&&c.Model!=model{c.Model=model;c.Session="";save()}
 ready=true;initialState.Status="done";initialState.Stage=5;initialState.Message="Đã kiểm tra kết nối AI thật.";setup="Trợ lý đã sẵn sàng"
}
func check(a command) bool {
	ctx, cc := context.WithTimeout(context.Background(), 20*time.Second)
	defer cc()
	c := a.cmd("run", "--help")
	prepare(c)
	var b bytes.Buffer
	c.Stdout = &b
	c.Stderr = &b
	if c.Start() != nil {
		return false
	}
	done := make(chan error, 1)
	go func() { done <- c.Wait() }()
	select {
	case e := <-done:
		return e == nil && strings.Contains(b.String(), "--auto") && strings.Contains(b.String(), "--standalone")
	case <-ctx.Done():
		killTree(c)
		<-done
		return false
	}
}
func installAgent() (command, error) {
	root := filepath.Join(dir, "engine")
	_ = os.MkdirAll(root, 0700)
	nodeRoot := filepath.Join(root, "node")
	node := filepath.Join(nodeRoot, "bin", "node")
	npm := filepath.Join(nodeRoot, "lib", "node_modules", "npm", "bin", "npm-cli.js")
	if runtime.GOOS == "windows" {
		node = filepath.Join(nodeRoot, "node.exe")
		npm = filepath.Join(nodeRoot, "node_modules", "npm", "bin", "npm-cli.js")
	}
	prefix := filepath.Join(root, "cli")
	pkg := filepath.Join(prefix, "node_modules", "@opencode", "cli")
	resolve := func() (command, error) {
		b, e := os.ReadFile(filepath.Join(pkg, "package.json"))
		if e != nil {
			return command{}, e
		}
		var p struct{ Bin json.RawMessage }
		if e = json.Unmarshal(b, &p); e != nil {
			return command{}, e
		}
		var s string
		if json.Unmarshal(p.Bin, &s) != nil {
			var m map[string]string
			_ = json.Unmarshal(p.Bin, &m)
			s = m["opencode"]
		}
		if s == "" {
			return command{}, errors.New("Không tìm thấy OpenCode CLI")
		}
		p0 := filepath.Join(pkg, s)
		if !strings.HasPrefix(filepath.Clean(p0), pkg+string(os.PathSeparator)) {
			return command{}, errors.New("Đường dẫn CLI không hợp lệ")
		}
		b, e = os.ReadFile(p0)
		if e != nil {
			return command{}, e
		}
		if strings.Contains(string(b[:min(len(b), 120)]), "node") || strings.HasSuffix(p0, ".js") || strings.HasSuffix(p0, ".mjs") || strings.HasSuffix(p0, ".cjs") {
			return command{node, []string{p0}, filepath.Dir(node)}, nil
		}
		return command{p0, nil, filepath.Dir(node)}, nil
	}
	if a, e := resolve(); e == nil {
		if check(a) {
			return a, nil
		}
	}
	if p, e := exec.LookPath("opencode"); e == nil {
		a := command{p, nil, filepath.Dir(p)}
		if check(a) {
			return a, nil
		}
	}
	if _, e := os.Stat(node); e != nil {
		status("Đang tải thành phần cần thiết…")
		if e = downloadNode(nodeRoot); e != nil {
			return command{}, e
		}
	}
	status("Đang chuẩn bị trợ lý AI…")
	if e := os.MkdirAll(prefix, 0700); e != nil {
		return command{}, e
	}
	ictx, icancel := context.WithTimeout(context.Background(), 8*time.Minute)
	defer icancel()
	c := exec.CommandContext(ictx, node, npm, "install", "--prefix", prefix, "--no-audit", "--no-fund", "--registry=https://registry.npmjs.org", "@opencode/cli")
	c.Env = append(os.Environ(), "PATH="+filepath.Dir(node)+string(os.PathListSeparator)+os.Getenv("PATH"))
	prepare(c)
	out, e := c.CombinedOutput()
	if e != nil {
		return command{}, fmt.Errorf("npm: %v %s", e, last(string(out), 1200))
	}
	a, e := resolve()
	if e != nil {
		return a, e
	}
	if !check(a) {
		return a, errors.New("CLI đã tải nhưng không chạy được.")
	}
	return a, nil
}
func last(s string, n int) string {
	if len(s) > n {
		return s[len(s)-n:]
	}
	return s
}
func get(u string, limit int64) ([]byte, error) {
	cl := &http.Client{Timeout: time.Minute}
	r, e := cl.Get(u)
	if e != nil {
		return nil, e
	}
	defer r.Body.Close()
	if r.StatusCode != 200 {
		return nil, fmt.Errorf("HTTP %d", r.StatusCode)
	}
	b, e := io.ReadAll(io.LimitReader(r.Body, limit+1))
	if int64(len(b)) > limit {
		return nil, errors.New("Tệp tải quá lớn")
	}
	return b, e
}
func downloadNode(target string) error {
 nodeInstallMu.Lock();defer nodeInstallMu.Unlock()
 node:=filepath.Join(target,"bin","node");if runtime.GOOS=="windows"{node=filepath.Join(target,"node.exe")};if _,e:=os.Stat(node);e==nil{return nil}
	b, e := get("https://nodejs.org/dist/index.json", 8<<20)
	if e != nil {
		return e
	}
	var versions []struct {
		Version string
		LTS     any
	}
	if e = json.Unmarshal(b, &versions); e != nil {
		return e
	}
	v := ""
	for _, x := range versions {
		if _, ok := x.LTS.(string); ok && strings.HasPrefix(x.Version, "v22.") {
			v = x.Version
			break
		}
	}
	if !regexp.MustCompile(`^v22\.[0-9]+\.[0-9]+$`).MatchString(v) {
		return errors.New("Không tìm thấy Node 22 LTS")
	}
	arch := map[string]string{"amd64": "x64", "arm64": "arm64"}[runtime.GOARCH]
	osname := map[string]string{"windows": "win", "darwin": "darwin", "linux": "linux"}[runtime.GOOS]
	name := "node-" + v + "-" + osname + "-" + arch
	ext := ".tar.gz"
	if runtime.GOOS == "windows" {
		ext = ".zip"
	}
	base := "https://nodejs.org/dist/" + v + "/"
	sum, e := get(base+"SHASUMS256.txt", 1<<20)
	if e != nil {
		return e
	}
	want := ""
	for _, line := range strings.Split(string(sum), "\n") {
		f := strings.Fields(line)
		if len(f) == 2 && f[1] == name+ext {
			want = f[0]
		}
	}
	if want == "" {
		return errors.New("Không có checksum chính thức")
	}
	raw, e := get(base+name+ext, 100<<20)
	if e != nil {
		return e
	}
	h := sha256.Sum256(raw)
	if hex.EncodeToString(h[:]) != want {
		return errors.New("Checksum không khớp")
	}
	tmp := target + ".partial"
	_ = os.RemoveAll(tmp)
	if e = os.MkdirAll(tmp, 0700); e != nil {
		return e
	}
	defer os.RemoveAll(tmp)
	extract := func(n string, mode os.FileMode, reader io.Reader) error {
		n = strings.TrimPrefix(n, name+"/")
		if n == "" || n == name {
			return nil
		}
		p := filepath.Join(tmp, filepath.FromSlash(n))
		if !strings.HasPrefix(filepath.Clean(p), tmp+string(os.PathSeparator)) {
			return errors.New("Archive path không hợp lệ")
		}
		if mode.IsDir() {
			return os.MkdirAll(p, 0755)
		}
		if !mode.IsRegular() {
			return nil
		}
		if e := os.MkdirAll(filepath.Dir(p), 0755); e != nil {
			return e
		}
		f, e := os.OpenFile(p, os.O_CREATE|os.O_TRUNC|os.O_WRONLY, mode.Perm()|0600)
		if e != nil {
			return e
		}
		_, e = io.Copy(f, reader)
		f.Close()
		return e
	}
	if ext == ".zip" {
		z, e := zip.NewReader(bytes.NewReader(raw), int64(len(raw)))
		if e != nil {
			return e
		}
		for _, f := range z.File {
			r, e := f.Open()
			if e != nil {
				return e
			}
			e = extract(f.Name, f.Mode(), r)
			r.Close()
			if e != nil {
				return e
			}
		}
	} else {
		g, e := gzip.NewReader(bytes.NewReader(raw))
		if e != nil {
			return e
		}
		defer g.Close()
		t := tar.NewReader(g)
		for {
			h, e := t.Next()
			if e == io.EOF {
				break
			}
			if e != nil {
				return e
			}
			if e = extract(h.Name, h.FileInfo().Mode(), t); e != nil {
				return e
			}
		}
	}
	_ = os.RemoveAll(target)
	return os.Rename(tmp, target)
}
type retryKey struct{}
func run(ctx context.Context, id, project, model, session, text string, files []string, repair bool) {
	update := func(fn func(*Chat, *Message)) {
		mu.Lock()
		defer mu.Unlock()
		for i := range store.Chats {
			c := &store.Chats[i]
			if c.ID == id {
				fn(c, &c.Messages[len(c.Messages)-1])
				return
			}
		}
	}
	update(func(c *Chat,m *Message){m.Model=model})
	toolUsed:=false
 fixed:=false;update(func(c *Chat,m *Message){fixed=c.FixedModel})
 agentStarted,providerQuota,stderrQuota:=false,false,false
	finish := func(s string, e error) {
 quota:=s=="error"&&agentStarted&&ctx.Err()==nil&&(providerQuota||stderrQuota)
		if agentStarted{mu.Lock();for i:=range store.Chats{c:=&store.Chats[i];if c.ID==id&&len(c.Messages)>0{m:=&c.Messages[len(c.Messages)-1];recordModelAttempt(model,s,quota,m.Usage);break}};save();mu.Unlock()}
 if quota&&!fixed&&!toolUsed&&strings.HasPrefix(model,"opencode/") {
			var answer string
			update(func(c *Chat,m *Message){answer=m.Text})
			n,_:=ctx.Value(retryKey{}).(int)
			if n<2&&answer==""{if next:=nextFree(model);next!=""{update(func(c *Chat,m *Message){c.Model=next;c.Session="";m.Status="running";m.Tools=nil;m.Model=next;m.ReportedModel="";m.Usage=nil;m.Failure=""});mu.Lock();active=nil;store.Notice="Trợ lý miễn phí đang bận. Đã tự chuyển sang trợ lý dự phòng.";save();mu.Unlock();run(context.WithValue(ctx,retryKey{},n+1),id,project,next,"",text,files,repair);return}}
		}
		update(func(c *Chat, m *Message) {
			m.Status = s
 if s=="error"{if e!=nil{m.Failure=last(e.Error(),1600)}else if len(m.Tools)>0{m.Failure=last(m.Tools[len(m.Tools)-1],1600)}}
 if quota&&!repair{names:=[]string{};if len(c.Messages)>=2{names=append(names,c.Messages[len(c.Messages)-2].Files...)};c.Paused=&PausedRequest{Text:text,Partial:last(m.Text,8000),Names:names,Paths:append([]string(nil),files...),Model:model,HadTools:toolUsed}}
			if e != nil {
				m.Tools = append(m.Tools, e.Error())
			}
		})
		mu.Lock()
		active = nil
 if quota{store.Notice="AI báo giới hạn sử dụng. Yêu cầu được giữ lại; hãy chọn trợ lý khác hoặc tiếp tục khi sẵn sàng."}
		if repair && s == "done" && ctx.Err() == nil {
			buildView.Status = "running"; buildView.Stage = "Kiểm tra lại kết quả"; buildView.Percent = 35
			save(); mu.Unlock(); executeBuild(ctx, id, project, 35); return
		}
		if repair { buildView.Status = "error"; buildView.Stage = "Chưa sửa được lỗi"; if s == "stopped" { buildView.Status = "stopped"; buildView.Stage = "Đã dừng" } }
		running = false
		if cancel!=nil{cancel()};cancel = nil
		save()
		if s=="done" {
			if c:=selected();!repair&&toolUsed&&c!=nil&&c.ID==id&&!c.ManualCheck&&hasBuildProject(project){if x:=beginBuild(false);x==nil{autoRepair=true;mu.Unlock();return}}
			telegramEvent(id,project,"Trợ lý đã hoàn tất lượt xử lý. Dùng /result để xem phản hồi.")
			startNext()
		}else if s=="stopped"{telegramEvent(id,project,"Đã dừng tác vụ.")}else{telegramEvent(id,project,"Trợ lý chưa hoàn thành yêu cầu. Dùng /status hoặc xem trên máy tính.")}
		mu.Unlock()
	}
	if ctx.Err() != nil {
		finish("stopped", nil)
		return
	}
	if strings.HasPrefix(model,"opencode/"){if e:=refreshFree(ctx);e!=nil{finish("error",fmt.Errorf("Chưa xác minh được danh sách AI miễn phí: %w",e));return};if !validModel(model){finish("error",errors.New("AI đã chọn không còn trong danh sách miễn phí. Chọn trợ lý khác."));return}}
 if e:=ensureTools(ctx,project);e!=nil{finish("error",e);return}
	if e:=autoSnapshot(ctx,project);e!=nil{finish("error",fmt.Errorf("Không sao lưu được: %w",e));return}
	if branch, e := protectBranch(ctx, project); e != nil {
		finish("error", e)
		return
	} else if branch != "" {
		update(func(c *Chat, m *Message) { addTool(m, "Nhánh Git: "+branch) })
	}
	if ctx.Err() != nil {
		finish("stopped", nil)
		return
	}
	prompt := "Bạn là coding agent. Trả lời bằng tiếng Việt. Thực hiện trực tiếp yêu cầu trong dự án đã chọn, không chỉ tư vấn. Đọc AGENTS.md nếu có, kiểm tra git status và nhánh trước khi sửa. Không ghi đè thay đổi có sẵn của người dùng; không sửa main/master/lab (tạo nhánh thử nghiệm nếu đang ở nhánh đó); không force-push, không push, không đọc bí mật, không sửa ngoài dự án. Chỉ commit khi người dùng yêu cầu, không tạo commit rỗng. Tự chạy kiểm thử phù hợp, báo lỗi thực tế, không bịa kết quả. Chỉ đọc và tìm kiếm bên trong thư mục dự án hiện tại, không quét thư mục người dùng hoặc các repo khác. Nếu dự án mới trống, tạo mã nguồn theo yêu cầu ngay, không cần hỏi chọn repo. Không hỏi lại nếu có thể tự quyết định an toàn; nếu không thể thực hiện, báo rõ. Yêu cầu:\n" + text
	var mode string
	update(func(c *Chat,m *Message){mode=c.Mode})
	if mode=="fast"{prompt+="\nƯu tiên sửa ngắn gọn, đúng phạm vi; vẫn phải kiểm tra."}else if mode=="careful"{prompt+="\nRà soát kỹ nguyên nhân, trường hợp biên và kiểm thử hồi quy."}
	args := []string{"run", "--standalone", "--auto", "--format", "json", "--agent", "build", "--model", model}
	if session != "" {
		args = append(args, "--session", session)
	}
	for _, f := range files {
		args = append(args, "--file", f)
	}
	args = append(args, prompt)
	c := agent.cmd(args...)
	c.Dir = project
	prepare(c)
	out, e := c.StdoutPipe()
	if e != nil {
		finish("error", e)
		return
	}
	errOut, e := c.StderrPipe()
	if e != nil {
		finish("error", e)
		return
	}
	mu.Lock()
	if ctx.Err() != nil {
		mu.Unlock()
		finish("stopped", nil)
		return
	}
	e = c.Start()
	if e == nil {
		active = c
	}
	mu.Unlock()
	if e != nil {
		finish("error", e)
		return
	}
	agentStarted=true
 watchDone:=make(chan struct{})
	go func(){select{case <-ctx.Done():killTree(c);case <-watchDone:}}()
	var wg sync.WaitGroup
	wg.Add(1)
	go func() {
		defer wg.Done()
		sc := bufio.NewScanner(errOut)
		sc.Buffer(make([]byte, 4096), 2<<20)
		for sc.Scan() {
			s := sc.Text()
 if quotaError(s){stderrQuota=true}
			update(func(c *Chat, m *Message) { addTool(m, last(s, 1500)) })
		}
	}()
	sc := bufio.NewScanner(out)
	sc.Buffer(make([]byte, 4096), 8<<20)
	for sc.Scan() {
		line := sc.Text()
		var ev struct{Type string `json:"type"`};if json.Unmarshal([]byte(line),&ev)!=nil||ev.Type=="tool_use"||ev.Type=="tool" {toolUsed=true};if ev.Type=="error"&&quotaError(line){providerQuota=true}
		update(func(c *Chat, m *Message) { parseEvent(c, m, line) })
	}
	scanErr := sc.Err()
	if scanErr != nil {
		killTree(c)
	}
	wg.Wait()
	e = c.Wait()
	close(watchDone)
	if ctx.Err() != nil {
		finish("stopped", nil)
	} else if scanErr != nil {
		finish("error", scanErr)
	} else if e != nil {
		finish("error", e)
	} else {
		failed := false
		update(func(c *Chat, m *Message) { failed = m.Status == "error" })
		if failed {
			finish("error", nil)
		} else {
			finish("done", nil)
		}
	}
}
func addTool(m *Message, s string) {
	if s == "" {
		return
	}
	m.Tools = append(m.Tools, s)
	if len(m.Tools) > 100 {
		m.Tools = m.Tools[len(m.Tools)-100:]
	}
}
func parseEvent(c *Chat, m *Message, line string) {
	var ev struct {
		Type      string `json:"type"`
		SessionID string `json:"sessionID"`
 ModelID string `json:"modelID"`
 ProviderID string `json:"providerID"`
		Part      struct {
			SessionID string `json:"sessionID"`
			Type      string `json:"type"`
 ModelID string `json:"modelID"`
 ProviderID string `json:"providerID"`
			Text      string `json:"text"`
			Tool      string `json:"tool"`
			State     struct {
				Status string
				Title  string
				Output string
				Error  string
				Input  map[string]any
			}
		} `json:"part"`
		Error any `json:"error"`
	}
	if json.Unmarshal([]byte(line), &ev) != nil {
		addTool(m, last(line, 2000))
		return
	}
	if ev.SessionID != "" && c.Session == "" {
		c.Session = ev.SessionID
	}
	if ev.Part.SessionID != "" && c.Session == "" {
		c.Session = ev.Part.SessionID
	}
	if ev.Part.ModelID!=""{m.ReportedModel=displayModelID(ev.Part.ProviderID,ev.Part.ModelID)}else if ev.ModelID!=""{m.ReportedModel=displayModelID(ev.ProviderID,ev.ModelID)}
 switch ev.Type {
	case "text":
		if ev.Part.Text != "" {
			if m.Text != "" {
				m.Text += "\n\n"
			}
			m.Text += ev.Part.Text
		}
	case "tool_use", "tool":
		p := ev.Part
		s := p.Tool + " · " + p.State.Status + " " + p.State.Title
		if p.State.Error != "" {
			s += "\n" + p.State.Error
		}
		if p.State.Output != "" {
			s += "\n" + last(p.State.Output, 1800)
		}
		addTool(m, s)
	case "step_start":
		addTool(m, "Bắt đầu bước xử lý")
	case "step_finish":
		accumulateUsage(m,line)
		addTool(m, "Kết thúc bước xử lý")
	case "error":
		m.Status = "error"
		b, _ := json.Marshal(ev.Error)
		addTool(m, "Lỗi OpenCode: "+last(string(b), 1800))
	default:
		if ev.Part.Type == "text" && ev.Part.Text != "" {
			m.Text += ev.Part.Text
		} else {
			addTool(m, last(line, 1800))
		}
	}
}

func saveAttachments(a []Attachment) ([]string, []string, error) {
	if len(a) > 3 {
		return nil, nil, errors.New("Tối đa 3 tệp mỗi lượt")
	}
	var paths, names []string
	total := 0
	allowed := map[string]bool{".png": true, ".jpg": true, ".jpeg": true, ".webp": true, ".txt": true, ".log": true, ".json": true, ".md": true, ".csv": true, ".diff": true, ".patch": true}
	for _, f := range a {
		name := filepath.Base(strings.ReplaceAll(f.Name, "\\", "/"))
		ext := strings.ToLower(filepath.Ext(name))
		if !allowed[ext] {
			return nil, nil, errors.New("Chỉ hỗ trợ ảnh, log và tệp văn bản")
		}
		b, e := base64.StdEncoding.DecodeString(f.Data)
		if e != nil || len(b) > 5<<20 {
			return nil, nil, errors.New("Tệp không hợp lệ hoặc vượt 5 MB")
		}
		total += len(b)
		if total > 12<<20 {
			return nil, nil, errors.New("Tổng tệp vượt 12 MB")
		}
		folder := filepath.Join(dir, "attachments", uid())
		if e = os.MkdirAll(folder, 0700); e != nil {
			return nil, nil, e
		}
		p := filepath.Join(folder, name)
		if e = os.WriteFile(p, b, 0600); e != nil {
			return nil, nil, e
		}
		paths = append(paths, p)
		names = append(names, name)
	}
	return paths, names, nil
}
func protectBranch(ctx context.Context, p string) (string, error) {
	if _, e := gitProgram(); e != nil {
		return "", nil
	}
	git := func(args ...string) (string, error) {
		p0,_:=gitProgram();c := exec.CommandContext(ctx, p0, args...);c.Env=append(os.Environ(),"PATH="+toolPath())
		c.Dir = p
		prepare(c)
		b, e := c.CombinedOutput()
		return strings.TrimSpace(string(b)), e
	}
	if _, e := git("rev-parse", "--show-toplevel"); e != nil {
		return "", nil
	}
	b, e := git("branch", "--show-current")
	if e != nil {
		return "", e
	}
	if b == "" || b == "main" || b == "master" || b == "lab" {
		branch := "vibecode/" + time.Now().Format("20060102-150405") + "-" + uid()[:6]
		if out, e := git("switch", "-c", branch); e != nil {
			return "", fmt.Errorf("Không tạo được nhánh thử nghiệm: %s", out)
		}
		return branch, nil
	}
	return b, nil
}
