package main

import (
 "archive/zip"
 "context"
 "errors"
 "fmt"
 "io"
 "io/fs"
 "os"
 "os/exec"
 "path/filepath"
 "runtime"
 "strings"
 "time"
)

type Snapshot struct {
 ID string `json:"id"`
 Project string `json:"project"`
 When string `json:"when"`
}
type Queued struct {
 ID string `json:"id"`
 Chat string `json:"chat"`
 Project string `json:"project"`
 Text string `json:"text"`
 Paths []string `json:"-"`
 Names []string `json:"names"`
}
// Queued attachments are kept in memory only. Do not dispatch them after restart.
func rememberProject(p string){
 if p==""{return}
 for _,x:=range store.Projects{if x==p{return}}
 store.Projects=append([]string{p},store.Projects...)
}
func startRequest(c *Chat,s string,paths,names []string){
 c.Messages=append(c.Messages,Message{Role:"user",Text:s,Files:names},Message{Role:"assistant",Status:"running"})
 running=true
 ctx,cc:=context.WithTimeout(context.Background(),45*time.Minute);cancel=cc
 save()
 go run(ctx,c.ID,c.Project,c.Model,c.Session,s,paths,false)
}
// Caller holds mu. FIFO within each conversation; never dispatch another project's request.
func nextQueueIndex(c *Chat)int{
 if c==nil{return -1};for i,q:=range store.Queue{if q.Chat==c.ID&&q.Project==c.Project{return i}};return -1
}
func queueProblem(q Queued)string{
 if len(q.Names)!=len(q.Paths){return "Tệp đính kèm đã mất sau khi khởi động lại. Hãy xóa yêu cầu này và gửi lại kèm tệp."}
 for _,p:=range q.Paths{if i,e:=os.Stat(p);e!=nil||!i.Mode().IsRegular(){return "Tệp đính kèm không còn trên máy. Hãy gửi lại yêu cầu."}}
 return ""
}
func resumeSelected()error{
 if running||!ready{return errors.New("Trợ lý chưa sẵn sàng hoặc đang bận.")}
 c:=selected();i:=nextQueueIndex(c);if i<0{return errors.New("Không có yêu cầu chờ cho cuộc trò chuyện đang mở.")}
 q:=store.Queue[i];if msg:=queueProblem(q);msg!=""{return errors.New(msg)}
 if _,e:=validProject(c.Project);e!=nil{return e}
 store.Queue=append(store.Queue[:i],store.Queue[i+1:]...)
 startRequest(c,q.Text,q.Paths,q.Names);return nil
}
func startNext(){
 if running||!ready||nextQueueIndex(selected())<0{return}
 if e:=resumeSelected();e!=nil{store.Notice="Hàng chờ tạm dừng: "+e.Error();save()}
}
func workspaceAction(action string,q Req)error{
 c:=selected()
 if action=="clearQueue"{store.Queue=nil;save();return nil}
 if action=="resumeQueue"{return resumeSelected()}
 if action=="removeQueued"{for i,x:=range store.Queue{if x.ID==q.ID{store.Queue=append(store.Queue[:i],store.Queue[i+1:]...);save();return nil}};return errors.New("Yêu cầu không còn trong hàng chờ.")}
 switch action{
 case "newProject":
  root:=filepath.Join(dir,"projects");if e:=os.MkdirAll(root,0700);e!=nil{return e}
  name:=strings.TrimSpace(q.Text);if name==""{name="Ứng dụng mới"}
  // The directory is generated, not derived from untrusted names.
  p:=filepath.Join(root,"app-"+uid()[:12]);if e:=os.Mkdir(p,0700);e!=nil{return e}
  newChat();c=selected();c.Title=name;c.Project=p;rememberProject(p);save();return nil
 case "openProject":
  found:=false;for _,p:=range store.Projects{if p==q.Project{found=true}}
  if !found{return errors.New("Không tìm thấy ứng dụng đã lưu.")}
  p,e:=validProject(q.Project);if e!=nil{return e};newChat();c=selected();c.Project=p;c.Title=filepath.Base(p);save();return nil
 case "restore":
  if c==nil{return errors.New("Chưa chọn ứng dụng.")}
  var s *Snapshot;for i:=range store.Snapshots{if store.Snapshots[i].ID==q.ID&&store.Snapshots[i].Project==c.Project{s=&store.Snapshots[i];break}}
  if s==nil{return errors.New("Không tìm thấy bản sao.")}
  root:=filepath.Join(dir,"projects");if e:=os.MkdirAll(root,0700);e!=nil{return e}
  p:=filepath.Join(root,"restored-"+uid()[:12]);if e:=os.Mkdir(p,0700);e!=nil{return e}
  ctx,cc:=context.WithCancel(context.Background());cancel=cc;running=true
  old:=*s
  go func(){e:=copySource(ctx,filepath.Join(dir,"snapshots",old.ID),p)
   mu.Lock();defer mu.Unlock();running=false;cancel=nil
   if e!=nil{os.RemoveAll(p);store.Notice="Không khôi phục được: "+e.Error();save();return}
   newChat();n:=selected();n.Project=p;n.Title="Khôi phục "+old.When;rememberProject(p);store.Notice="Đã khôi phục bản riêng.";save()
  }();return nil
 case "openFiles":
  if c==nil||c.Project==""{return errors.New("Chưa chọn ứng dụng.")}
  p,e:=validProject(c.Project);if e!=nil{return e};return openNative(p)
 case "exportSource":
  if c==nil||c.Project==""{return errors.New("Chưa chọn ứng dụng.")}
  p,e:=validProject(c.Project);if e!=nil{return e}
  folder:=filepath.Join(dir,"exports");if e=os.MkdirAll(folder,0700);e!=nil{return e}
  dst:=filepath.Join(folder,"source-"+uid()[:10]+".zip")
  ctx,cc:=context.WithCancel(context.Background());cancel=cc;running=true
  go func(){e:=exportZIP(ctx,p,dst);mu.Lock();running=false;cancel=nil;if e!=nil{store.Notice="Không xuất được bản sao: "+e.Error()}else{store.Notice="Đã xuất bản sao mã nguồn."};save();mu.Unlock();if e==nil{_ = openNative(folder)}}();return nil
 }
 return errors.New("Thao tác chưa được hỗ trợ.")
}
func openNative(p string)error{
 var c *exec.Cmd
 switch runtime.GOOS{case "windows":c=exec.Command("explorer.exe",p);case "darwin":c=exec.Command("open",p);default:c=exec.Command("xdg-open",p)}
 if e:=c.Start();e!=nil{return e};go c.Wait();return nil
}
func ignoredName(n string)bool{
 switch strings.ToLower(n){case ".git","node_modules","dist","build",".build","target",".next",".cache","__pycache__",".venv","venv","vendor","coverage":return true};return false
}
func sourceFiles(ctx context.Context,root string,fn func(string,string,fs.FileInfo)error)error{
 var total int64;count:=0
 return filepath.WalkDir(root,func(p string,d fs.DirEntry,e error)error{
  if e!=nil{return e};if ctx.Err()!=nil{return ctx.Err()};if p==root{return nil}
  if d.IsDir(){if ignoredName(d.Name()){return filepath.SkipDir};return nil}
  if d.Type()&os.ModeSymlink!=0{return nil};i,e:=d.Info();if e!=nil{return e};if !i.Mode().IsRegular(){return nil}
  count++;total+=i.Size();if count>30000||total>512<<20{return errors.New("Dự án vượt giới hạn bản sao 512 MB / 30.000 tệp.")}
  rel,e:=filepath.Rel(root,p);if e!=nil{return e};return fn(p,rel,i)
 })
}
func copySource(ctx context.Context,src,dst string)error{
 return sourceFiles(ctx,src,func(p,rel string,i fs.FileInfo)error{
  target:=filepath.Join(dst,rel);if e:=os.MkdirAll(filepath.Dir(target),0700);e!=nil{return e}
  f,e:=os.Open(p);if e!=nil{return e};defer f.Close()
  o,e:=os.OpenFile(target,os.O_WRONLY|os.O_CREATE|os.O_EXCL,0600|i.Mode().Perm()&0100);if e!=nil{return e}
  _,e=io.CopyN(o,f,i.Size());ce:=o.Close();if e!=nil{return e};return ce
 })
}
func autoSnapshot(ctx context.Context,project string)error{
 id:=uid();folder:=filepath.Join(dir,"snapshots",id)
 // Avoid recursively backing up application storage or its ancestors.
 if rel,e:=filepath.Rel(project,dir);e==nil&&(rel=="."||(!strings.HasPrefix(rel,".."+string(os.PathSeparator))&&rel!="..")){return errors.New("Hãy chọn thư mục ứng dụng riêng, không chọn thư mục dữ liệu Open Vibe Code.")}
 if e:=os.MkdirAll(folder,0700);e!=nil{return e}
 if e:=copySource(ctx,project,folder);e!=nil{os.RemoveAll(folder);return e}
 mu.Lock();defer mu.Unlock()
 store.Snapshots=append([]Snapshot{{ID:id,Project:project,When:time.Now().Format("02/01/2006 15:04:05")}},store.Snapshots...)
 // Keep at most 5 per project and 15 overall, bounding storage.
 kept:=make([]Snapshot,0,15);n:=map[string]int{}
 for _,s:=range store.Snapshots{if len(kept)>=15||n[s.Project]>=5{if len(s.ID)==36&&!strings.ContainsAny(s.ID,"/\\"){os.RemoveAll(filepath.Join(dir,"snapshots",s.ID))};continue};n[s.Project]++;kept=append(kept,s)}
 store.Snapshots=kept;save();return nil
}
func exportZIP(ctx context.Context,src,dst string)error{
 f,e:=os.OpenFile(dst,os.O_CREATE|os.O_EXCL|os.O_WRONLY,0600);if e!=nil{return e}
 z:=zip.NewWriter(f)
 e=sourceFiles(ctx,src,func(p,rel string,i fs.FileInfo)error{
  // Avoid exporting common credential files.
  name:=strings.ToLower(filepath.Base(rel));if name==".env"||strings.HasPrefix(name,".env.")||strings.HasSuffix(name,".pem")||strings.HasSuffix(name,".key"){return nil}
  w,e:=z.Create(filepath.ToSlash(rel));if e!=nil{return e};r,e:=os.Open(p);if e!=nil{return e};defer r.Close();_,e=io.CopyN(w,r,i.Size());return e
 })
 ze:=z.Close();fe:=f.Close();if e==nil{e=ze};if e==nil{e=fe};if e!=nil{os.Remove(dst);return fmt.Errorf("xuất bản sao: %w",e)};return nil
}
