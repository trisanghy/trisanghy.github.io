package main
import("context";"encoding/base64";"errors";"fmt";"io/fs";"net/url";"os";"path/filepath";"regexp";"strings";"time";"unicode/utf8")
type CloudProject struct{
 Repo string `json:"repo"`
 Branch string `json:"branch"`
 Head string `json:"head"`
 Status string `json:"status"`
 Message string `json:"message"`
 CI string `json:"ci,omitempty"`
 CIURL string `json:"ciUrl,omitempty"`
}
const cloudBranch="vibecode/app"
var cloudRepoPattern=regexp.MustCompile("^[A-Za-z0-9-]{1,39}/[A-Za-z0-9_.-]{1,90}$")
var shaPattern=regexp.MustCompile("^[a-f0-9]{40}$")
func cloudName(s string)string{
 s=strings.ToLower(strings.TrimSpace(s));s=regexp.MustCompile("[^a-z0-9-]+").ReplaceAllString(s,"-");s=strings.Trim(s,"-");if s==""{s="ung-dung"};if len(s)>55{s=s[:55]};return s+"-"+uid()[:6]
}
func beginCloudProject(name,idea string)error{
 if !ready||githubState.Status!="done"{return errors.New("Kết nối GitHub trước khi tạo ứng dụng.")}
 if running{return errors.New("Đang thực hiện việc khác.")}
 account:=githubState.Account
 ctx,cc:=context.WithTimeout(context.Background(),3*time.Minute);cancel=cc;running=true;store.Notice="Đang tạo kho mã nguồn riêng trên GitHub.";save()
 go func(){
  cp,e:=createCloudRepo(ctx,account,cloudName(name))
  mu.Lock();defer mu.Unlock();cc();cancel=nil;running=false
  if e!=nil{store.Notice=e.Error();save();return}
  if e=workspaceAction("newProject",Req{Text:name});e!=nil{store.Notice="Đã tạo "+cp.Repo+" nhưng chưa tạo được thư mục trên máy.";save();return}
  c:=selected();if store.CloudProjects==nil{store.CloudProjects=map[string]CloudProject{}};store.CloudProjects[c.Project]=cp
  store.Notice="Đã tạo kho riêng. Khi AI làm xong, bấm Lưu mã nguồn và chạy kiểm tra.";save()
  if strings.TrimSpace(idea)!=""{startRequest(c,"Tạo ứng dụng mới theo mô tả: "+idea,nil,nil)}
 }()
 return nil
}
func createCloudRepo(ctx context.Context,account,name string)(CloudProject,error){
 var p CloudProject;var v struct{FullName string `json:"full_name"`; DefaultBranch string `json:"default_branch"`; Private bool}
 if e:=ghAPI(ctx,"POST","user/repos",map[string]any{"name":name,"private":true,"auto_init":true,"description":"Ứng dụng tạo bằng Open Vibe Code"},&v);e!=nil{return p,e}
 if !v.Private||!strings.EqualFold(v.FullName,account+"/"+name)||!cloudRepoPattern.MatchString(v.FullName){return p,errors.New("Không xác minh được kho riêng mới tạo.")}
 var h struct{Object struct{SHA string}}
 if e:=ghAPI(ctx,"GET","repos/"+v.FullName+"/git/ref/heads/"+url.PathEscape(v.DefaultBranch),nil,&h);e!=nil{return p,errors.New("Đã tạo kho "+v.FullName+" nhưng chưa đọc được phiên bản đầu tiên.")}
 if !shaPattern.MatchString(h.Object.SHA){return p,errors.New("Phiên bản đầu tiên không hợp lệ.")}
 if e:=ghAPI(ctx,"POST","repos/"+v.FullName+"/git/refs",map[string]string{"ref":"refs/heads/"+cloudBranch,"sha":h.Object.SHA},nil);e!=nil{return p,errors.New("Đã tạo kho "+v.FullName+" nhưng chưa tạo được nhánh làm việc.")}
 return CloudProject{Repo:v.FullName,Branch:cloudBranch,Head:h.Object.SHA,Status:"new",Message:"Kho riêng đã tạo. Chưa gửi mã nguồn."},nil
}
var cloudSecret=regexp.MustCompile("(?i)(-----BEGIN [A-Z ]*PRIVATE KEY-----|gh[pousr]_[a-z0-9]{25,}|github_pat_[a-z0-9_]{25,}|AKIA[A-Z0-9]{16}|sk-[a-z0-9_-]{24,})")
func cloudFileAllowed(rel string)bool{
 for _,part:=range strings.Split(filepath.ToSlash(rel),"/"){n:=strings.ToLower(part);if n==".github"||n==".env"||strings.HasPrefix(n,".env.")||n=="credentials"||n=="secrets"||n=="credentials.json"||n=="hosts.yml"||n==".npmrc"||n==".pypirc"||n==".ssh"||strings.HasSuffix(n,".pem")||strings.HasSuffix(n,".key")||strings.HasSuffix(n,".pfx")||strings.HasSuffix(n,".p12")||strings.HasSuffix(n,".jks")||strings.HasSuffix(n,".keystore"){return false}}
 return true
}
type cloudFile struct{path string;data []byte}
func cloudFiles(ctx context.Context,root string)([]cloudFile,error){
 var out []cloudFile;var total int64
 e:=sourceFiles(ctx,root,func(p,rel string,i fs.FileInfo)error{
 if !cloudFileAllowed(rel){return nil}
 if i.Size()>2<<20||total+i.Size()>10<<20||len(out)>=300{return errors.New("Bản mã nguồn quá lớn cho lần lưu trực tiếp (10 MB, 300 tệp).")}
 b,e:=os.ReadFile(p);if e!=nil{return e};if cloudSecret.Match(b){return fmt.Errorf("Tệp %s có dấu hiệu chứa mã bí mật. Hãy bỏ mã bí mật trước khi lưu.",rel)}
 total+=int64(len(b));out=append(out,cloudFile{filepath.ToSlash(rel),b});return nil
 });return out,e
}
func cloudWorkflow(files []cloudFile)string{
 found:=map[string]bool{};for _,f:=range files{found[f.path]=true}
 pre:="name: Kiem tra ung dung\non: [push, workflow_dispatch]\npermissions:\n  contents: read\njobs:\n  check:\n    runs-on: ubuntu-latest\n    timeout-minutes: 15\n    steps:\n      - uses: actions/checkout@v4\n"
 switch{
 case found["go.mod"]:return pre+"      - uses: actions/setup-go@v5\n        with:\n          go-version-file: go.mod\n      - run: go test ./...\n      - run: go build ./...\n"
 case found["package.json"]&&found["package-lock.json"]:return pre+"      - uses: actions/setup-node@v4\n        with:\n          node-version: '22'\n      - run: npm ci\n      - run: npm run build --if-present\n      - run: npm test --if-present\n"
 case found["index.html"]:return pre+"      - name: Kiem tra tep HTML co noi dung\n        run: test -s index.html\n"
 default:return ""
 }
}
func publishCloud(ctx context.Context,root string,p CloudProject)(CloudProject,error){
 if !cloudRepoPattern.MatchString(p.Repo)||p.Branch!=cloudBranch||!shaPattern.MatchString(p.Head){return p,errors.New("Kho làm việc không hợp lệ.")}
 var v struct{Object struct{SHA string}}
 base:="repos/"+p.Repo
 if e:=ghAPI(ctx,"GET",base+"/git/ref/heads/"+cloudBranch,nil,&v);e!=nil{return p,e}
 if v.Object.SHA!=p.Head{return p,errors.New("Kho GitHub đã có thay đổi bên ngoài. Không ghi đè.")}
 files,e:=cloudFiles(ctx,root);if e!=nil{return p,e};if len(files)==0{return p,errors.New("Chưa có mã nguồn để lưu.")}
 workflow:=cloudWorkflow(files)
 if workflow!=""{files=append(files,cloudFile{".github/workflows/ovc.yml",[]byte(workflow)})}
 tree:=[]map[string]string{}
 for _,f:=range files{
  entry:=map[string]string{"path":f.path,"mode":"100644","type":"blob"}
  if utf8.Valid(f.data)&&!strings.ContainsRune(string(f.data),0){entry["content"]=string(f.data)}else{
   var b struct{SHA string};if e:=ghAPI(ctx,"POST",base+"/git/blobs",map[string]string{"content":base64.StdEncoding.EncodeToString(f.data),"encoding":"base64"},&b);e!=nil{return p,e};if !shaPattern.MatchString(b.SHA){return p,errors.New("Không xác minh được tệp GitHub.")};entry["sha"]=b.SHA
  };tree=append(tree,entry)
 }
 var t,c struct{SHA string}
 if e:=ghAPI(ctx,"POST",base+"/git/trees",map[string]any{"tree":tree},&t);e!=nil{return p,e}
 if !shaPattern.MatchString(t.SHA){return p,errors.New("Không xác minh được mã nguồn.")}
 if e:=ghAPI(ctx,"POST",base+"/git/commits",map[string]any{"message":"Save application from Open Vibe Code","tree":t.SHA,"parents":[]string{p.Head}},&c);e!=nil{return p,e}
 if !shaPattern.MatchString(c.SHA){return p,errors.New("Không xác minh được phiên bản mới.")}
 if e:=ghAPI(ctx,"PATCH",base+"/git/refs/heads/"+cloudBranch,map[string]any{"sha":c.SHA,"force":false},nil);e!=nil{return p,e}
 p.Head=c.SHA;p.Status="saved";p.CI="";p.CIURL="";p.Message="Đã lưu mã nguồn lên kho riêng."
 if workflow!=""{p.CI="waiting";p.Message+=" GitHub sẽ chạy kiểm tra."}else{p.Message+=" Chưa có mẫu kiểm tra tự động phù hợp loại ứng dụng này."}
 return p,nil
}
func beginCloudSave()error{
 c:=selected();if c==nil||githubState.Status!="done"{return errors.New("Kết nối GitHub và chọn ứng dụng trước.")}
 p,ok:=store.CloudProjects[c.Project];if !ok{return errors.New("Ứng dụng này chưa có kho riêng do VibeCode tạo.")}
 if !strings.EqualFold(strings.Split(p.Repo,"/")[0],githubState.Account){return errors.New("Đăng nhập đúng tài khoản sở hữu kho.")}
 root,e:=validProject(c.Project);if e!=nil{return e}
 ctx,cc:=context.WithTimeout(context.Background(),5*time.Minute);cancel=cc;running=true;store.Notice="Đang lưu mã nguồn lên GitHub.";save()
 go func(){v,e:=publishCloud(ctx,root,p);mu.Lock();defer mu.Unlock();cc();running=false;cancel=nil;if e!=nil{store.Notice=e.Error()}else{store.CloudProjects[root]=v;store.Notice=v.Message};save()}()
 return nil
}
func beginCloudCheck()error{
 c:=selected();if c==nil||githubState.Status!="done"{return errors.New("Chưa kết nối GitHub.")}
 p,ok:=store.CloudProjects[c.Project];if !ok{return errors.New("Chưa có kho mã nguồn.")}
 root:=c.Project
 go func(){ctx,cc:=context.WithTimeout(context.Background(),25*time.Second);defer cc();var v struct{Runs []struct{Status,Conclusion string;HeadSHA string `json:"head_sha"`; HTMLURL string `json:"html_url"`} `json:"workflow_runs"`}
 e:=ghAPI(ctx,"GET","repos/"+p.Repo+"/actions/runs?branch="+url.QueryEscape(cloudBranch)+"&per_page=10",nil,&v)
 mu.Lock();defer mu.Unlock();cur,ok:=store.CloudProjects[root];if !ok||cur.Head!=p.Head{return};if e!=nil{store.Notice=e.Error();save();return}
 for _,r:=range v.Runs{if r.HeadSHA==p.Head{cur.CI=r.Status;if r.Status=="completed"{cur.CI=r.Conclusion};if strings.HasPrefix(r.HTMLURL,"https://github.com/"+p.Repo+"/actions/runs/"){cur.CIURL=r.HTMLURL};break}};store.CloudProjects[root]=cur;save()}()
 return nil
}
