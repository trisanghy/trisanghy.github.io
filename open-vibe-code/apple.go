package main
import(
 "context"
 "errors"
 "os"
 "os/exec"
 "path/filepath"
 "runtime"
 "strings"
 "time"
)
func hasXcodeProject(root string)bool{
 if root==""{return false}
 entries,e:=os.ReadDir(root);if e!=nil{return false}
 for _,x:=range entries{if x.IsDir()&&(strings.HasSuffix(x.Name(),".xcodeproj")||strings.HasSuffix(x.Name(),".xcworkspace")){return true}}
 return false
}
func xcodeHome()string{
 if runtime.GOOS!="darwin"{return ""}
 home,_:=os.UserHomeDir()
 for _,p:=range []string{os.Getenv("DEVELOPER_DIR"),"/Applications/Xcode.app/Contents/Developer",filepath.Join(home,"Applications","Xcode.app","Contents","Developer")}{
  if filepath.IsAbs(p)&&hasFile(p,"usr/bin/xcodebuild"){return p}
 }
 return ""
}
func appleEnv(env []string)[]string{
 if p:=xcodeHome();p!=""{env=append(env,"DEVELOPER_DIR="+p)}
 return env
}
func xcodeReady(ctx context.Context)bool{
 p:=xcodeHome();if p==""{return false}
 c:=exec.CommandContext(ctx,filepath.Join(p,"usr","bin","xcodebuild"),"-checkFirstLaunchStatus");c.Env=appleEnv(os.Environ());prepare(c);return c.Run()==nil
}
func ensureApple(ctx context.Context,full bool)error{
 if runtime.GOOS!="darwin"{
  if !full{if _,e:=exec.LookPath("swift");e==nil{return nil}}
  return errors.New("Dự án Apple cần máy Mac có bộ công cụ phù hợp.")
 }
 if full{if !xcodeReady(ctx){return errors.New("Xcode chưa sẵn sàng. Chọn Công cụ khác > Chuẩn bị Xcode.")};return nil}
 if xcodeReady(ctx){return nil}
 c:=exec.CommandContext(ctx,"xcode-select","-p");prepare(c)
 if c.Run()==nil{return nil}
 return errors.New("Chưa có bộ công cụ Apple. Chọn Công cụ khác > Chuẩn bị Xcode.")
}
func beginPlatformSetup(action string)error{
 if action=="prepareCpp"&&runtime.GOOS!="windows"{return errors.New("Bộ công cụ C++ này chỉ dành cho Windows.")}
 if action!="prepareCpp"&&runtime.GOOS!="darwin"{return errors.New("Xcode chỉ cài được trên Mac.")}
 ctx,cc:=context.WithTimeout(context.Background(),60*time.Minute);cancel=cc;running=true;store.Notice="Đang kiểm tra thành phần hệ thống…";save()
 go func(){
  msg,e:=preparePlatform(ctx,action)
  mu.Lock();cc();running=false;cancel=nil
  if e!=nil{store.Notice="Chưa chuẩn bị được: "+e.Error()}else{store.Notice=msg};save();mu.Unlock()
 }()
 return nil
}
func preparePlatform(ctx context.Context,action string)(string,error){
 if action=="prepareCpp"{
  if rustPrerequisites(ctx)==nil{return "Bộ C++ Microsoft đã có trên máy.",nil}
  // Launch the official installer page rather than accept elevation or licenses silently.
  c:=exec.Command("rundll32.exe","url.dll,FileProtocolHandler","https://visualstudio.microsoft.com/visual-cpp-build-tools/")
  if e:=c.Start();e!=nil{return "",e};go c.Wait();return "Đã mở trang bộ C++ chính thức. Microsoft có thể yêu cầu xác nhận cài đặt.",nil
 }
 if action=="prepareIOS"{
  if !xcodeReady(ctx){return "",errors.New("Cần hoàn tất Xcode trước khi tải thành phần iOS.")}
  toolNotice("Đang tải thành phần iOS từ Apple…")
  c:=exec.Command(filepath.Join(xcodeHome(),"usr","bin","xcodebuild"),"-downloadPlatform","iOS");c.Env=appleEnv(os.Environ());prepare(c)
  if e:=runExtra(ctx,c);e!=nil{return "",e};return "Apple báo đã tải xong thành phần iOS.",nil
 }
 if xcodeReady(ctx){return "Xcode đã sẵn sàng.",nil}
 if p:=xcodeHome();p!=""{
  app:=filepath.Dir(filepath.Dir(p))
  c:=exec.Command("open",app);if e:=c.Start();e!=nil{return "",e};go c.Wait()
  return "Đã mở Xcode. Hoàn tất màn hình thiết lập và điều khoản Apple, rồi kiểm tra lại.",nil
 }
 if exec.CommandContext(ctx,"xcode-select","-p").Run()!=nil{
  c:=exec.Command("xcode-select","--install");if e:=c.Start();e==nil{go c.Wait()}
 }
 c:=exec.Command("open","macappstore://itunes.apple.com/app/id497799835")
 if e:=c.Start();e!=nil{return "",e};go c.Wait()
 return "Đã mở App Store và yêu cầu bộ công cụ Apple nếu còn thiếu. Apple có thể yêu cầu đăng nhập, dung lượng và xác nhận.",nil
}
