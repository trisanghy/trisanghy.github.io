package main
import(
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
 "strings"
 "sync"
 "time"
)
var androidMu sync.Mutex
func androidRoot(root string)string{
 if root==""{return ""}
 for _,p:=range []string{filepath.Join(root,"android"),root}{
  if (hasFile(p,"gradlew")||hasFile(p,"gradlew.bat"))&&(hasFile(p,"app/src/main/AndroidManifest.xml")||hasFile(p,"AndroidManifest.xml")){return p}
 }
 return ""
}
func androidPlatform(root string)string{
 p:=androidRoot(root);if p!=""{
  for _,f:=range []string{"app/build.gradle","app/build.gradle.kts","variables.gradle","build.gradle","build.gradle.kts","gradle/libs.versions.toml"}{
   b,e:=os.ReadFile(filepath.Join(p,filepath.FromSlash(f)));if e!=nil||len(b)>1<<20{continue}
   m:=regexp.MustCompile(`(?m)\bcompileSdk(?:Version)?\s*(?:=\s*)?["']?([0-9]{2})\b`).FindStringSubmatch(string(b));if len(m)==2{return m[1]}
  }
 }
 return "36"
}
func sdkReady(p,api string)bool{
 if p==""||!filepath.IsAbs(p){return false}
 n:="adb";if runtime.GOOS=="windows"{n+=".exe"}
 return hasFile(p,filepath.Join("platform-tools",n))&&hasFile(p,filepath.Join("platforms","android-"+api,"android.jar"))
}
func privateSDK()string{return filepath.Join(dir,"engine","android-sdk")}
func sdkCandidates()[]string{
 h,_:=os.UserHomeDir()
 return []string{privateSDK(),os.Getenv("ANDROID_HOME"),os.Getenv("ANDROID_SDK_ROOT"),filepath.Join(h,"Library","Android","sdk"),filepath.Join(os.Getenv("LOCALAPPDATA"),"Android","Sdk")}
}
func sdkRoot()string{
 for _,p:=range sdkCandidates(){if filepath.IsAbs(p){if i,e:=os.Stat(filepath.Join(p,"platform-tools"));e==nil&&i.IsDir(){return p}}}
 return ""
}
func javaHome()string{
 n:="java";if runtime.GOOS=="windows"{n+=".exe"}
 h,_:=os.UserHomeDir();_ = h
 for _,p:=range []string{filepath.Join(dir,"engine","java17"),os.Getenv("JAVA_HOME"),"/Applications/Android Studio.app/Contents/jbr/Contents/Home",filepath.Join(os.Getenv("ProgramFiles"),"Android","Android Studio","jbr")}{
  if filepath.IsAbs(p)&&hasFile(p,filepath.Join("bin",n)){return p}
 }
 if p,e:=exec.LookPath(n);e==nil{if q,x:=filepath.EvalSymlinks(p);x==nil{p=q};root:=filepath.Dir(filepath.Dir(p));compiler:="javac";if runtime.GOOS=="windows"{compiler+=".exe"};if hasFile(root,filepath.Join("bin",compiler)){return root}}
 return ""
}
func javaBin()string{if p:=javaHome();p!=""{return filepath.Join(p,"bin")};return ""}
func androidEnv(env []string)[]string{
 if p:=sdkRoot();p!=""{env=append(env,"ANDROID_HOME="+p,"ANDROID_SDK_ROOT="+p)}
 if p:=javaHome();p!=""{env=append(env,"JAVA_HOME="+p)}
 return env
}
func gradleCommand(root string,args ...string)*exec.Cmd{
 p:=androidRoot(root);var c *exec.Cmd
 if runtime.GOOS=="windows"{c=exec.Command("cmd.exe",append([]string{"/d","/c","gradlew.bat","--no-daemon"},args...)...)}else{c=exec.Command("sh",append([]string{"./gradlew","--no-daemon"},args...)...)}
 c.Dir=p;c.Env=append(toolEnv(),"PATH="+toolPath(),"CI=true");prepare(c);return c
}
func ensureAndroid(ctx context.Context,root string)error{
 api:=androidPlatform(root)
 if !sdkReady(sdkRoot(),api){return errors.New("Chưa có bộ Android phù hợp. Mở Công cụ khác > Chuẩn bị Android để xem và xác nhận điều khoản một lần.")}
 return ensureJava(ctx)
}
func beginAndroidSetup(){
 root:="";if c:=selected();c!=nil{root=c.Project}
 api:=androidPlatform(root)
 ctx,cc:=context.WithTimeout(context.Background(),60*time.Minute);running=true;cancel=cc;store.Notice="Đang chuẩn bị bộ Android…";save()
 go func(){e:=prepareAndroid(ctx,api);mu.Lock();cc();running=false;cancel=nil;if e!=nil{store.Notice="Chưa chuẩn bị được Android: "+e.Error()}else{store.Notice="Bộ Android đã sẵn sàng. Có thể bấm Chạy thử."};save();mu.Unlock()}()
}
func androidArchive(platform,arch string)(string,string,error){
 name,digest:="",""
 switch platform{
 case "windows":if arch=="amd64"{name="win";digest="90ae805d20434428bffcb699c290860f19bb5f66a67e6b330067e3de801fb04a"}
 case "darwin":if arch=="amd64"{name="mac_x86_64";digest="c5a6378ab5cf7e0d5701921405115befff13e9ff7417fb588389338f8bd050f3"}else if arch=="arm64"{name="mac_arm64";digest="835b62a26162b229b441d1f6d4680383815a270809eb33522c0d480fa5002c4e"}
 }
 if name==""{return "","",errors.New("Chưa hỗ trợ cấu hình này.")}
 return "https://dl.google.com/android/repository/commandlinetools-"+name+"-15859902_latest.zip",digest,nil
}
func verifiedArchive(ctx context.Context,u,digest,folder,label string,maxBytes int64)(string,error){
 if !regexp.MustCompile("^[a-fA-F0-9]{64}$").MatchString(digest){return "",errors.New("Thiếu mã xác thực.")}
 if e:=os.MkdirAll(folder,0700);e!=nil{return "",e}
 f,e:=os.CreateTemp(folder,"download-");if e!=nil{return "",e};name:=f.Name();ok:=false;defer func(){f.Close();if !ok{os.Remove(name)}}()
 q,e:=http.NewRequestWithContext(ctx,"GET",u,nil);if e!=nil{return "",e}
 r,e:=(&http.Client{}).Do(q);if e!=nil{return "",e};defer r.Body.Close()
 if r.StatusCode!=200{return "",fmt.Errorf("HTTP %d",r.StatusCode)}
 hash:=sha256.New();w:=io.MultiWriter(f,hash);buf:=make([]byte,256<<10);var n int64;lastMB:=int64(-1)
 for{nr,er:=r.Body.Read(buf);if nr>0{n+=int64(nr);if n>maxBytes{return "",errors.New("Tệp vượt giới hạn tải.")};if _,e=w.Write(buf[:nr]);e!=nil{return "",e};if n/(20<<20)!=lastMB{lastMB=n/(20<<20);toolNotice(fmt.Sprintf("Đang tải %s: %d MB",label,n>>20))}};if er==io.EOF{break};if er!=nil{return "",er}}
 if e=f.Close();e!=nil{return "",e};if !strings.EqualFold(hex.EncodeToString(hash.Sum(nil)),digest){return "",errors.New("Tệp tải không khớp SHA-256.")}
 ok=true;return name,nil
}
func ensureJava(ctx context.Context)error{
 if javaHome()!=""{return nil}
 if runtime.GOOS!="windows"&&runtime.GOOS!="darwin"{return errors.New("Chưa hỗ trợ tự chuẩn bị Java.")}
 plat:="windows";if runtime.GOOS=="darwin"{plat="mac"}
 arch:="x64";if runtime.GOARCH=="arm64"{arch="aarch64"}else if runtime.GOARCH!="amd64"{return errors.New("Cấu hình Java chưa hỗ trợ.")}
 q,e:=http.NewRequestWithContext(ctx,"GET","https://api.adoptium.net/v3/assets/latest/17/hotspot?architecture="+arch+"&image_type=jdk&os="+plat+"&vendor=eclipse",nil);if e!=nil{return e}
 res,e:=(&http.Client{Timeout:30*time.Second}).Do(q);if e!=nil{return e}
 var assets []struct{Binary struct{Package struct{Link,Checksum,Name string;Size int64}}}
 e=json.NewDecoder(io.LimitReader(res.Body,4<<20)).Decode(&assets);res.Body.Close();if e!=nil||res.StatusCode!=200||len(assets)==0{return errors.New("Không tìm được Java chính thức.")}
 a:=assets[0].Binary.Package
 if !strings.HasPrefix(a.Link,"https://github.com/adoptium/temurin17-binaries/releases/download/")||a.Size<=0||a.Size>300<<20{return errors.New("Gói Java không hợp lệ.")}
 engine:=filepath.Join(dir,"engine");archive,e:=verifiedArchive(ctx,a.Link,a.Checksum,engine,"Java",300<<20);if e!=nil{return e};defer os.Remove(archive)
 tmp,e:=os.MkdirTemp(engine,"java-");if e!=nil{return e};defer os.RemoveAll(tmp)
 if e=extractOllama(ctx,archive,tmp,strings.HasSuffix(a.Name,".zip"));e!=nil{return e}
 entries,e:=os.ReadDir(tmp);if e!=nil{return e}
 n:="java";if runtime.GOOS=="windows"{n+=".exe"}
 for _,d:=range entries{if !d.IsDir(){continue};p:=filepath.Join(tmp,d.Name());if runtime.GOOS=="darwin"{p=filepath.Join(p,"Contents","Home")};if hasFile(p,filepath.Join("bin",n)){return os.Rename(p,filepath.Join(engine,"java17"))}}
 return errors.New("Bộ Java thiếu chương trình chạy.")
}
func prepareAndroid(ctx context.Context,api string)error{
 androidMu.Lock();defer androidMu.Unlock()
 if e:=ensureJava(ctx);e!=nil{return e}
 if sdkReady(sdkRoot(),api){return nil}
 root:=privateSDK();manager:=filepath.Join(root,"cmdline-tools","latest","bin","sdkmanager");if runtime.GOOS=="windows"{manager+=".bat"}
 if !hasFile(filepath.Dir(manager),filepath.Base(manager)){
  u,d,e:=androidArchive(runtime.GOOS,runtime.GOARCH);if e!=nil{return e}
  engine:=filepath.Join(dir,"engine");a,e:=verifiedArchive(ctx,u,d,engine,"bộ Android",250<<20);if e!=nil{return e};defer os.Remove(a)
  tmp,e:=os.MkdirTemp(engine,"sdk-");if e!=nil{return e};defer os.RemoveAll(tmp)
  if e=extractOllama(ctx,a,tmp,true);e!=nil{return e}
  if e=os.MkdirAll(filepath.Dir(filepath.Dir(filepath.Dir(manager))),0700);e!=nil{return e}
  if e=os.Rename(filepath.Join(tmp,"cmdline-tools"),filepath.Join(root,"cmdline-tools","latest"));e!=nil{return e}
 }
 if !regexp.MustCompile("^[0-9]{2}$").MatchString(api){return errors.New("Phiên bản Android không hợp lệ.")}
 toolNotice("Đang cài các thành phần Android đã chọn…")
 args:=[]string{"--sdk_root="+root,"platform-tools","platforms;android-"+api,"build-tools;"+api+".0.0"}
 var c *exec.Cmd
 if runtime.GOOS=="windows"{
  // Avoid passing filesystem paths through the command shell. Set SDK root via environment.
  args=args[1:];c=exec.Command("cmd.exe",append([]string{"/d","/c","sdkmanager.bat"},args...)...);c.Dir=filepath.Dir(manager)
 }else{c=exec.Command(manager,args...)}
 c.Env=append(toolEnv(),"ANDROID_HOME="+root,"ANDROID_SDK_ROOT="+root,"JAVA_HOME="+javaHome())
 // Only the explicit consent action reaches here; accept prompts for these named packages.
 c.Stdin=strings.NewReader(strings.Repeat("y\n",20));prepare(c)
 if e:=runExtra(ctx,c);e!=nil{return fmt.Errorf("Cài thành phần Android chưa thành công: %w",e)}
 if !sdkReady(root,api){return errors.New("Chưa tìm thấy nền tảng Android sau khi cài.")}
 return nil
}
