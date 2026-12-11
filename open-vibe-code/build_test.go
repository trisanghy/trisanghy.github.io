package main
import("os";"path/filepath";"testing")
func TestBuildPlan(t *testing.T){
 root:=t.TempDir()
 if _,_,_,e:=planBuild(root);e==nil{t.Fatal("unknown project accepted")}
 if e:=os.WriteFile(filepath.Join(root,"package.json"),[]byte(`{"scripts":{"build":"vite build","test":"vitest run"}}`),0600);e!=nil{t.Fatal(e)}
 steps,b,x,e:=planBuild(root);if e!=nil||!b||!x||len(steps)!=3{t.Fatalf("%+v %v %v %v",steps,b,x,e)}
}
func TestTailLimit(t *testing.T){var w tailWriter;for i:=0;i<100;i++{w.Write(make([]byte,1000))};if len(w.data)!=32768{t.Fatal(len(w.data))}}
