package main
import(
 "context"
 "os"
 "os/exec"
 "path/filepath"
 "strings"
 "testing"
 "time"
)
func TestBuildRealProject(t *testing.T){
 if _,e:=exec.LookPath("go");e!=nil{t.Skip("Go not installed")}
 t.Setenv("GOTOOLCHAIN","local")
 oldDir,oldStore,oldBuild,oldDiag,oldAuto,oldRun,oldReady,oldCancel,oldActive:=dir,store,buildView,buildDiagnostic,autoRepair,running,ready,cancel,active
 defer func(){dir,store,buildView,buildDiagnostic,autoRepair,running,ready,cancel,active=oldDir,oldStore,oldBuild,oldDiag,oldAuto,oldRun,oldReady,oldCancel,oldActive}()
 dir=t.TempDir();root:=t.TempDir();store=State{};autoRepair=false;ready=false
 write:=func(n,s string){t.Helper();if e:=os.WriteFile(filepath.Join(root,n),[]byte(s),0600);e!=nil{t.Fatal(e)}}
 write("go.mod","module smoke\n\ngo 1.23\n");write("main.go","package main\nfunc main() {}\n")
 write("main_test.go","package main\nimport \"testing\"\nfunc TestSmoke(t *testing.T){}\n")
 ctx,cc:=context.WithTimeout(context.Background(),5*time.Minute);defer cc()
 running=true;buildView=BuildView{};executeBuild(ctx,"demo",root,0)
 if buildView.Status!="done"||buildView.Percent!=100||running{t.Fatalf("successful build not recognized: %+v %s",buildView,buildDiagnostic)}
 write("main_test.go","package main\nimport \"testing\"\nfunc TestSmoke(t *testing.T){t.Fatal(\"intentional failure fixture\")}\n")
 running=true;buildView=BuildView{};executeBuild(ctx,"demo",root,0)
 if buildView.Status!="error"||buildView.Percent>=100||running||!strings.Contains(buildDiagnostic,"intentional failure fixture"){t.Fatalf("failure not recognized: %+v %s",buildView,buildDiagnostic)}
}
