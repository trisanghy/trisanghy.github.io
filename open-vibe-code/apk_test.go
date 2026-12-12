package main
import("archive/zip";"os";"path/filepath";"testing")
func TestCollectAPK(t *testing.T){
 root:=t.TempDir();p:=filepath.Join(root,"app","build","outputs","apk","debug");if e:=os.MkdirAll(p,0700);e!=nil{t.Fatal(e)}
 if _,e:=collectAPK(root);e==nil{t.Fatal("empty output accepted")}
 for _,n:=range []string{"app-debug.apk","app-release.apk","app-debug-androidTest.apk"}{
 f,e:=os.Create(filepath.Join(p,n));if e!=nil{t.Fatal(e)};z:=zip.NewWriter(f);w,e:=z.Create("AndroidManifest.xml");if e!=nil{t.Fatal(e)};if _,e=w.Write([]byte("fixture"));e!=nil{t.Fatal(e)};if e=z.Close();e!=nil{t.Fatal(e)};if e=f.Close();e!=nil{t.Fatal(e)}
 }
 paths,e:=collectAPK(root);if e!=nil||len(paths)!=1||filepath.Base(paths[0])!="app-debug.apk"{t.Fatalf("%v %v",paths,e)}
}

func TestAPKRejectOutsideDirectory(t *testing.T){
 root:=t.TempDir();p:=filepath.Join(root,"app","build","outputs");if e:=os.MkdirAll(p,0700);e!=nil{t.Fatal(e)}
 other:=t.TempDir();if e:=os.Symlink(other,filepath.Join(p,"apk"));e!=nil{t.Skip("Symlink unavailable")}
 if _,e:=collectAPK(root);e==nil{t.Fatal("outside directory accepted")}
}
