package main
import(
 "archive/zip"
 "context"
 "errors"
 "fmt"
 "io"
 "os"
 "path/filepath"
 "strings"
 "time"
)
func validAPK(p string)bool{
 info,e:=os.Lstat(p);if e!=nil||!info.Mode().IsRegular()||info.Size()==0||info.Size()>1<<30{return false}
 z,e:=zip.OpenReader(p);if e!=nil{return false};defer z.Close()
 for _,f:=range z.File{if f.Name=="AndroidManifest.xml"&&f.UncompressedSize64>0{return true}}
 return false
}
// Only collect debug APKs from a conventional Gradle output directory.
func collectAPK(root string)([]string,error){
 root,e:=filepath.Abs(root);if e!=nil{return nil,e};root,e=filepath.EvalSymlinks(root);if e!=nil{return nil,e}
 var paths []string
 for _,rel:=range []string{"app/build/outputs/apk","build/outputs/apk"}{
  p:=filepath.Join(root,filepath.FromSlash(rel))
  real,e:=filepath.EvalSymlinks(p);if os.IsNotExist(e){continue};if e!=nil{return nil,e}
  inside,e:=filepath.Rel(root,real);if e!=nil||!filepath.IsLocal(inside)||inside=="."{return nil,errors.New("Thư mục kết quả có liên kết ngoài dự án.")}
  e=filepath.WalkDir(real,func(path string,d os.DirEntry,e error)error{
   if e!=nil{return e};if d.Type()&os.ModeSymlink!=0{return nil}
   if d.IsDir(){return nil}
   n:=strings.ToLower(d.Name());if !strings.HasSuffix(n,".apk")||!strings.Contains(n,"debug")||strings.Contains(n,"androidtest"){return nil}
   if validAPK(path){paths=append(paths,path);if len(paths)>20{return errors.New("Có quá nhiều bản APK.")}}
   return nil
  });if e!=nil{return nil,e}
 }
 if len(paths)==0{return nil,errors.New("Không tìm thấy APK debug hợp lệ.")}
 return paths,nil
}
func beginAPKExport(root string)error{
 ctx,cc:=context.WithTimeout(context.Background(),30*time.Minute);cancel=cc;running=true
 store.Notice="Đang tạo APK Android…";save()
 go func(){
  out,e:=exportAPK(ctx,root)
  mu.Lock();cc();running=false;cancel=nil
  if e!=nil{store.Notice="Chưa xuất được APK: "+e.Error()}else{store.Notice="Đã xuất APK debug. Chưa ký phát hành cửa hàng ứng dụng."}
  save();mu.Unlock()
  if e==nil{_ = openNative(out)}
 }()
 return nil
}
func exportAPK(ctx context.Context,root string)(string,error){
 if e:=ensureAndroid(ctx,root);e!=nil{return "",e}
 if e:=runExtra(ctx,gradleCommand(root,"assembleDebug"));e!=nil{return "",errors.New("Tạo APK thất bại. Bấm Chạy thử để kiểm tra lỗi.")}
 ar:=androidRoot(root);paths,e:=collectAPK(ar);if e!=nil{return "",e}
 out:=filepath.Join(dir,"exports",uid()[:12]);if e=os.MkdirAll(out,0700);e!=nil{return "",e}
 ok:=false;defer func(){if !ok{os.RemoveAll(out)}}()
 for i,p:=range paths{
  if ctx.Err()!=nil{return "",ctx.Err()}
  name:=fmt.Sprintf("%02d-%s",i+1,filepath.Base(p))
  f,e:=os.Open(p);if e!=nil{return "",e}
  dest:=filepath.Join(out,name);w,e:=os.OpenFile(dest,os.O_CREATE|os.O_EXCL|os.O_WRONLY,0600);if e!=nil{f.Close();return "",e}
  _,e=io.Copy(w,f);f.Close();ce:=w.Close();if e!=nil{return "",e};if ce!=nil{return "",ce}
  if !validAPK(dest){return "",errors.New("APK sao chép không hợp lệ.")}
 }
 ok=true;return out,nil
}
