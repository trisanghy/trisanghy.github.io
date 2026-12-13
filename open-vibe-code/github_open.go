package main
import("context";"errors";"net/url";"os";"os/exec";"path/filepath";"strings";"time")
type GithubRepoChoice struct{
 Name string `json:"full_name"`
 Branch string `json:"default_branch"`
 Private bool `json:"private"`
}
func githubRepoName(input,account string)(string,error){
 s:=strings.TrimSpace(input)
 if strings.HasPrefix(s,"https://"){
  u,e:=url.Parse(s);if e!=nil||u.User!=nil||u.RawQuery!=""||u.Fragment!=""||u.Port()!=""{return "",errors.New("Đường dẫn GitHub không hợp lệ.")}
  if u.Host=="github.com"{s=strings.Trim(strings.TrimSuffix(u.Path,".git"),"/")}else if strings.HasSuffix(u.Host,".github.io")&&(u.Path==""||u.Path=="/"){owner:=strings.TrimSuffix(u.Host,".github.io");s=owner+"/"+u.Host}else{return "",errors.New("Dùng địa chỉ kho github.com hoặc trang chủ github.io.")}
 }else if !strings.Contains(s,"/"){s=account+"/"+s}
 if !cloudRepoPattern.MatchString(s){return "",errors.New("Nhập tên kho theo dạng tài khoản/tên-kho.")}
 parts:=strings.Split(s,"/");if parts[1]=="."||parts[1]==".."{return "",errors.New("Tên kho không hợp lệ.")};return s,nil
}
var repoChoices []GithubRepoChoice
var repoListMessage string
func beginRepoList()error{
 if githubState.Status!="done"{return errors.New("Kết nối tài khoản GitHub trước.")}
 repoListMessage="Đang tải danh sách kho mã nguồn…"
 account:=githubState.Account
 go func(){ctx,cc:=context.WithTimeout(context.Background(),25*time.Second);defer cc();var choices []GithubRepoChoice
 e:=ghAPI(ctx,"GET","user/repos?affiliation=owner,collaborator,organization_member&sort=updated&per_page=100",nil,&choices)
 mu.Lock();defer mu.Unlock();if githubState.Account!=account{return}
 if e!=nil{repoListMessage=e.Error();return};repoChoices=nil;for _,p:=range choices{if cloudRepoPattern.MatchString(p.Name){repoChoices=append(repoChoices,p)}};repoListMessage="Chọn kho mã nguồn hoặc nhập đường dẫn kho khác."
 }()
 return nil
}
func localGit(ctx context.Context,root string,args ...string)error{
 git,e:=gitProgram();if e!=nil{return e}
 c:=exec.CommandContext(ctx,git,args...);c.Dir=root;c.Env=append(os.Environ(),"PATH="+toolPath(),"GIT_TERMINAL_PROMPT=0");prepare(c);return c.Run()
}
func beginOpenGithub(input string)error{
 if !ready||githubState.Status!="done"{return errors.New("Kết nối GitHub trước.")}
 repo,e:=githubRepoName(input,githubState.Account);if e!=nil{return e}
 if _,e=gitProgram();e!=nil{return errors.New("Máy chưa có Git. Kiểm tra thiết lập ban đầu.")}
 folder:=filepath.Join(dir,"projects");if e=os.MkdirAll(folder,0700);e!=nil{return e}
 p:=filepath.Join(folder,"github-"+uid()[:12]);ctx,cc:=context.WithTimeout(context.Background(),15*time.Minute);cancel=cc;running=true;store.Notice="Đang tải kho "+repo+" về máy…";save()
 go func(){
  // Use the official CLI's authenticated clone. No token in the URL or local repo config.
  c:=ghCmd(ctx,"repo","clone","https://github.com/"+repo,p,"--no-upstream","--","--depth=1","--no-recurse-submodules","-c","core.hooksPath="+os.DevNull)
  c.Env=append(c.Env,"GH_PROMPT_DISABLED=1","GIT_TERMINAL_PROMPT=0","GIT_CONFIG_COUNT=1","GIT_CONFIG_KEY_0=credential.helper","GIT_CONFIG_VALUE_0=")
  // The CLI manages its own HTTPS credentials. Do not change global Git settings.
  e:=runExtra(ctx,c)
  if e==nil{e=localGit(ctx,p,"switch","-c","vibecode/work-"+uid()[:8])}
  mu.Lock();defer mu.Unlock();cc();cancel=nil;running=false
  if e!=nil{os.RemoveAll(p);store.Notice="Không mở được kho "+repo+". Kiểm tra quyền truy cập, mạng hoặc Git.";save();return}
  newChat();n:=selected();n.Project=p;n.Title=repo;rememberProject(p)
  if store.LinkedRepos==nil{store.LinkedRepos=map[string]string{}};store.LinkedRepos[p]=repo
  store.Notice="Đã tải kho "+repo+". AI làm việc trên nhánh riêng tại máy. Chưa thay đổi GitHub.";save()
 }()
 return nil
}
