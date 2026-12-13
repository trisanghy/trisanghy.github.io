package main
import("context";"crypto/sha256";"encoding/hex";"errors";"io";"net/http";"os";"os/exec";"path/filepath";"strings")
const mingitURL="https://github.com/git-for-windows/git/releases/download/v2.56.1.windows.2/MinGit-2.56.1.2-64-bit.zip"
const mingitSHA="e9a9cad9be796c049d2bf709aadb728d85615011675b8e0c67548bda66f30d28"
func installMinGit(ctx context.Context)error{
 engine:=filepath.Join(dir,"engine");if e:=os.MkdirAll(engine,0700);e!=nil{return e}
 stage,e:=os.MkdirTemp(engine,"git-stage-");if e!=nil{return e};defer os.RemoveAll(stage)
 q,e:=http.NewRequestWithContext(ctx,"GET",mingitURL,nil);if e!=nil{return e}
 r,e:=(&http.Client{}).Do(q);if e!=nil{return e};defer r.Body.Close()
 if r.StatusCode!=200{return errors.New("Không tải được Git chính thức.")}
 f,e:=os.Create(filepath.Join(stage,"git.zip"));if e!=nil{return e}
 hash:=sha256.New();n,e:=io.Copy(io.MultiWriter(f,hash),io.LimitReader(r.Body,100<<20+1));ce:=f.Close()
 if e!=nil{return e};if ce!=nil{return ce};if n!=52686313||!strings.EqualFold(hex.EncodeToString(hash.Sum(nil)),mingitSHA){return errors.New("Git không khớp mã SHA256.")}
 dst:=filepath.Join(stage,"git");if e=os.Mkdir(dst,0700);e!=nil{return e}
 if e=extractOllama(ctx,filepath.Join(stage,"git.zip"),dst,true);e!=nil{return e}
 c:=exec.CommandContext(ctx,filepath.Join(dst,"cmd","git.exe"),"--version");prepare(c);if e=c.Run();e!=nil{return e}
 return os.Rename(dst,filepath.Join(engine,"git"))
}
