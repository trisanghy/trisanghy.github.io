package main
import("os";"path/filepath";"testing")
func TestXcodeProjectDetection(t *testing.T){p:=t.TempDir();if hasXcodeProject(p){t.Fatal("empty")};if e:=os.Mkdir(filepath.Join(p,"Demo.xcodeproj"),0700);e!=nil{t.Fatal(e)};if !hasXcodeProject(p){t.Fatal("missing")}}
