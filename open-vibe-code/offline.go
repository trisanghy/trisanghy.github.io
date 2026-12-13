package main

import (
 "archive/tar"
 "archive/zip"
 "bytes"
 "compress/gzip"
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

var localServer *exec.Cmd

func localModelForRAM(n uint64)string{
 if n>=16<<30{return "qwen3:8b"}
 return "qwen3:4b"
}
func physicalRAM()uint64{
 ctx,cc:=context.WithTimeout(context.Background(),5*time.Second);defer cc()
 var c *exec.Cmd
 switch runtime.GOOS{
 case "darwin":c=exec.CommandContext(ctx,"sysctl","-n","hw.memsize")
 case "windows":c=exec.CommandContext(ctx,"powershell.exe","-NoProfile","-NonInteractive","-Command","[Console]::Write((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory)")
 default:return 0
 }
 prepare(c);b,e:=c.Output();if e!=nil{return 0};n,_:=strconv.ParseUint(strings.TrimSpace(string(b)),10,64);return n
}
func offlineStatus(s string){mu.Lock();store.Notice=s;save();mu.Unlock()}
func changeMode(mode string)error{
 c:=selected();if c==nil{return errors.New("Chưa có cuộc trò chuyện.")}
 switch mode{
 case "auto","fast","careful":
  choices:=freeChoices();if len(choices)==0{return errors.New("Chưa có AI miễn phí được xác minh.")};old:=c.Model;c.FixedModel=false;c.Mode=mode;c.Model=choices[0];if mode=="fast"&&len(choices)>1{c.Model=choices[1]};if old!=c.Model{c.Session=""};save();return nil
 case "offline":
  if strings.HasPrefix(c.Model,"ollama/")||strings.HasPrefix(c.Model,"lmstudio/"){c.Mode=mode;save();return nil}
  return beginOffline()
 }
 return errors.New("Chế độ không hợp lệ.")
}
func beginOffline()error{
 if runtime.GOOS!="windows"&&runtime.GOOS!="darwin"{return errors.New("Cài AI trên máy hiện hỗ trợ Windows và macOS.")}
 c:=selected();if c==nil{return errors.New("Chưa có cuộc trò chuyện.")}
 id:=c.ID
 ctx,cc:=context.WithTimeout(context.Background(),60*time.Minute);cancel=cc;running=true;store.Notice="Đang chuẩn bị AI trên máy. Có thể cần tải vài GB lần đầu.";save()
 go func(){
  model,e:=prepareOffline(ctx)
  mu.Lock();defer mu.Unlock();cc();running=false;cancel=nil
  if e!=nil{store.Notice="Chưa chuẩn bị được AI trên máy: "+e.Error()}else{
   for i:=range store.Chats{if store.Chats[i].ID==id{store.Chats[i].Model="ollama/"+model;store.Chats[i].Mode="offline";store.Chats[i].FixedModel=true;store.Chats[i].Session=""}}
   store.Notice="AI trên máy đã sẵn sàng. Không tự chuyển sang trợ lý trực tuyến."
  };save()
 }();return nil
}
func ollamaPath()string{
 name:="ollama";if runtime.GOOS=="windows"{name+=".exe"}
 return filepath.Join(dir,"engine","ollama",name)
}
func ollamaAvailable(ctx context.Context)bool{
 q,e:=http.NewRequestWithContext(ctx,"GET","http://127.0.0.1:11434/api/tags",nil);if e!=nil{return false}
 r,e:=(&http.Client{Timeout:2*time.Second}).Do(q);if e!=nil{return false};defer r.Body.Close()
 var v struct{Models json.RawMessage};return r.StatusCode==200&&json.NewDecoder(io.LimitReader(r.Body,1<<20)).Decode(&v)==nil&&v.Models!=nil
}
func startLocalServer(ctx context.Context,path string,ram uint64)error{
 if ollamaAvailable(ctx){return nil}
 c:=exec.Command(path,"serve")
 contextLen:="4096";if ram>=16<<30{contextLen="8192"}
 c.Env=append(os.Environ(),"OLLAMA_HOST=127.0.0.1:11434","OLLAMA_NUM_PARALLEL=1","OLLAMA_MAX_LOADED_MODELS=1","OLLAMA_CONTEXT_LENGTH="+contextLen,"OLLAMA_KEEP_ALIVE=1m","OLLAMA_NO_CLOUD=1")
 prepare(c);c.Stdout=io.Discard;c.Stderr=io.Discard
 mu.Lock()
 if localServer!=nil{mu.Unlock();return waitLocal(ctx)}
 if e:=c.Start();e!=nil{mu.Unlock();return e};localServer=c;mu.Unlock()
 go func(){_ = c.Wait();mu.Lock();if localServer==c{localServer=nil};mu.Unlock()}()
 return waitLocal(ctx)
}
func waitLocal(ctx context.Context)error{
 for i:=0;i<60;i++{if ctx.Err()!=nil{return ctx.Err()};if ollamaAvailable(ctx){return nil};select{case <-ctx.Done():return ctx.Err();case <-time.After(time.Second):}}
 return errors.New("Trợ lý trên máy không khởi động được.")
}
func resumeOfflineServer(){
 mu.Lock();c:=selected();use:=c!=nil&&strings.HasPrefix(c.Model,"ollama/");mu.Unlock()
 if !use{return};p:=ollamaPath();if _,e:=os.Stat(p);e!=nil{return}
 ctx,cc:=context.WithTimeout(context.Background(),2*time.Minute);defer cc()
 if e:=startLocalServer(ctx,p,physicalRAM());e!=nil{offlineStatus("Không mở được trợ lý trên máy. Chọn Không cần Internet để thử lại.")}
}
func prepareOffline(ctx context.Context)(string,error){
 ram:=physicalRAM();if ram>0&&ram<6<<30{return "",errors.New("Máy có quá ít RAM để chạy AI an toàn.")}
 model:=localModelForRAM(ram)
 if !ollamaAvailable(ctx){
  p:=ollamaPath()
  if _,e:=os.Stat(p);e!=nil{if other,x:=exec.LookPath("ollama");x==nil{p=other}else{if e=downloadOllama(ctx);e!=nil{return "",e}}}
  if e:=startLocalServer(ctx,p,ram);e!=nil{return "",e}
 }
 offlineStatus("Đang tải AI "+model+" (lần đầu cần Internet)…")
 body,_:=json.Marshal(map[string]any{"model":model,"stream":true})
 q,e:=http.NewRequestWithContext(ctx,"POST","http://127.0.0.1:11434/api/pull",bytes.NewReader(body));if e!=nil{return "",e}
 q.Header.Set("Content-Type","application/json")
 r,e:=(&http.Client{}).Do(q);if e!=nil{return "",e};defer r.Body.Close()
 if r.StatusCode!=200{return "",fmt.Errorf("Không tải được AI (%d)",r.StatusCode)}
 dec:=json.NewDecoder(r.Body);prev:=-1;success:=false
 for {var x struct{Status,Error string;Total,Completed int64};e=dec.Decode(&x);if e==io.EOF{break};if e!=nil{return "",e};if x.Error!=""{return "",errors.New(x.Error)};if x.Status=="success"{success=true}
  if x.Total>0{p:=int(100*x.Completed/x.Total);if p!=prev&&p>=0&&p<=100{prev=p;offlineStatus(fmt.Sprintf("Đang tải thành phần AI: %d%% (từng tệp)",p))}}
 }
 if !success{return "",errors.New("Chưa tải xong AI.")}
 return model,nil
}
// Downloads official release archives only, with the SHA-256 published by GitHub.
// No shell scripts or administrator commands are executed during installation.
func downloadOllama(ctx context.Context)error{
 assetName:="ollama-darwin.tgz";if runtime.GOOS=="windows"{assetName="ollama-windows-amd64.zip";if runtime.GOARCH!="amd64"{return errors.New("Chưa hỗ trợ Windows ARM.")}}
 offlineStatus("Đang tìm bộ AI chính thức…")
 req,e:=http.NewRequestWithContext(ctx,"GET","https://api.github.com/repos/ollama/ollama/releases/latest",nil);if e!=nil{return e}
 r,e:=(&http.Client{Timeout:30*time.Second}).Do(req);if e!=nil{return e}
 var rel struct{Assets []struct{Name,Digest string;Size int64;URL string `json:"browser_download_url"`}}
 e=json.NewDecoder(io.LimitReader(r.Body,4<<20)).Decode(&rel);r.Body.Close();if e!=nil||r.StatusCode!=200{return errors.New("Không đọc được bản phát hành chính thức.")}
 var link,digest string;var size int64
 for _,a:=range rel.Assets{if a.Name==assetName{link=a.URL;digest=strings.TrimPrefix(a.Digest,"sha256:");size=a.Size;break}}
 if !strings.HasPrefix(link,"https://github.com/ollama/ollama/releases/download/")||!regexp.MustCompile("^[a-fA-F0-9]{64}$").MatchString(digest)||size<=0||size>2<<30{return errors.New("Không tìm thấy bộ AI có mã xác thực phù hợp.")}
 root:=filepath.Join(dir,"engine");if e=os.MkdirAll(root,0700);e!=nil{return e}
 f,e:=os.CreateTemp(root,"ollama-download-");if e!=nil{return e};download:=f.Name();defer os.Remove(download)
 req,e=http.NewRequestWithContext(ctx,"GET",link,nil);if e!=nil{f.Close();return e}
 r,e=(&http.Client{}).Do(req);if e!=nil{f.Close();return e};defer r.Body.Close()
 if r.StatusCode!=200{f.Close();return errors.New("Máy chủ không gửi bộ AI.")}
 hash:=sha256.New();w:=io.MultiWriter(f,hash);buf:=make([]byte,256<<10);var n int64;prev:=-1
 for{nr,er:=r.Body.Read(buf);if nr>0{n+=int64(nr);if n>size{f.Close();return errors.New("Tệp tải vượt dung lượng công bố.")};if _,e=w.Write(buf[:nr]);e!=nil{f.Close();return e};p:=int(100*n/size);if p/5!=prev{prev=p/5;offlineStatus(fmt.Sprintf("Đang tải bộ AI: %d%%",p))}};if er==io.EOF{break};if er!=nil{f.Close();return er}}
 if e=f.Close();e!=nil{return e};if n!=size||!strings.EqualFold(hex.EncodeToString(hash.Sum(nil)),digest){return errors.New("Tệp tải không khớp mã xác thực.")}
 offlineStatus("Đang giải nén bộ AI đã xác thực…")
 tmp,e:=os.MkdirTemp(root,"ollama-extract-");if e!=nil{return e};defer os.RemoveAll(tmp)
 if e=extractOllama(ctx,download,tmp,strings.HasSuffix(assetName,".zip"));e!=nil{return e}
 exe:="ollama";if runtime.GOOS=="windows"{exe+=".exe"}
 if s,e:=os.Stat(filepath.Join(tmp,exe));e!=nil||!s.Mode().IsRegular(){return errors.New("Bộ AI thiếu chương trình chạy.")}
 target:=filepath.Join(root,"ollama");if _,e=os.Stat(target);e==nil{return errors.New("Thư mục bộ AI đã tồn tại nhưng chưa hợp lệ.")}
 return os.Rename(tmp,target)
}
func safeArchivePath(root,name string)(string,error){
 name=strings.TrimSuffix(name,"/");if name==""||name=="."{return root,nil}
 if strings.ContainsAny(name,"\\:")||!filepath.IsLocal(filepath.FromSlash(name)){return "",errors.New("Đường dẫn không an toàn trong tệp tải.")}
 return filepath.Join(root,filepath.FromSlash(name)),nil
}
func extractOllama(ctx context.Context,archive,root string,isZip bool)error{
 var total int64;count:=0
 put:=func(name string,mode os.FileMode,size int64,r io.Reader)error{
  if ctx.Err()!=nil{return ctx.Err()};count++;total+=size;if count>20000||size<0||total>5<<30{return errors.New("Bộ AI vượt giới hạn giải nén.")}
  p,e:=safeArchivePath(root,name);if e!=nil{return e};if mode.IsDir(){return os.MkdirAll(p,0700)};if !mode.IsRegular(){return nil}
  if e=os.MkdirAll(filepath.Dir(p),0700);e!=nil{return e}
  f,e:=os.OpenFile(p,os.O_WRONLY|os.O_CREATE|os.O_EXCL,0600|mode.Perm()&0100);if e!=nil{return e}
  _,e=io.CopyN(f,r,size);ce:=f.Close();if e!=nil{return e};return ce
 }
 if isZip{z,e:=zip.OpenReader(archive);if e!=nil{return e};defer z.Close();for _,f:=range z.File{r,e:=f.Open();if e!=nil{return e};e=put(f.Name,f.Mode(),int64(f.UncompressedSize64),r);r.Close();if e!=nil{return e}};return nil}
 f,e:=os.Open(archive);if e!=nil{return e};defer f.Close();gz,e:=gzip.NewReader(f);if e!=nil{return e};defer gz.Close();tr:=tar.NewReader(gz)
 for{h,e:=tr.Next();if e==io.EOF{return nil};if e!=nil{return e};if e=put(h.Name,h.FileInfo().Mode(),h.Size,tr);e!=nil{return e}}
}
