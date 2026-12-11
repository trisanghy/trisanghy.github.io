package main
import "testing"
func TestOfflineModelSize(t *testing.T){if localModelForRAM(8<<30)!="qwen3:4b"||localModelForRAM(24<<30)!="qwen3:8b"{t.Fatal("bad sizing")}}
func TestArchivePaths(t *testing.T){root:=t.TempDir();for _,s:=range []string{"../bad","/absolute","C:/bad","a\\b"}{if _,e:=safeArchivePath(root,s);e==nil{t.Fatalf("accepted %s",s)}};if _,e:=safeArchivePath(root,"lib/ollama");e!=nil{t.Fatal(e)}}
