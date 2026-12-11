package main
import("os";"path/filepath";"testing")
func TestAndroidDetection(t *testing.T){p:=t.TempDir();a:=filepath.Join(p,"android");if e:=os.MkdirAll(filepath.Join(a,"app","src","main"),0700);e!=nil{t.Fatal(e)};for n,s:=range map[string]string{"gradlew":"x","app/src/main/AndroidManifest.xml":"x","app/build.gradle.kts":"compileSdk = 35"}{if e:=os.WriteFile(filepath.Join(a,filepath.FromSlash(n)),[]byte(s),0600);e!=nil{t.Fatal(e)}};if androidRoot(p)!=a||androidPlatform(p)!="35"{t.Fatal("not detected")};if u,d,e:=androidArchive("darwin","arm64");e!=nil||u==""||len(d)!=64{t.Fatal("archive")}}
