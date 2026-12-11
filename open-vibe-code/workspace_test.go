package main
import("context";"os";"path/filepath";"testing")
func TestSnapshotCopiesSource(t *testing.T){
 src:=t.TempDir();dst:=t.TempDir()
 if e:=os.WriteFile(filepath.Join(src,"main.txt"),[]byte("hello"),0600);e!=nil{t.Fatal(e)}
 if e:=os.Mkdir(filepath.Join(src,"node_modules"),0700);e!=nil{t.Fatal(e)}
 if e:=os.WriteFile(filepath.Join(src,"node_modules","skip"),[]byte("x"),0600);e!=nil{t.Fatal(e)}
 if e:=copySource(context.Background(),src,dst);e!=nil{t.Fatal(e)}
 b,e:=os.ReadFile(filepath.Join(dst,"main.txt"));if e!=nil||string(b)!="hello"{t.Fatalf("%s %v",b,e)}
 if _,e=os.Stat(filepath.Join(dst,"node_modules"));!os.IsNotExist(e){t.Fatal("cache copied")}
 if e:=copySource(context.Background(),src,dst);e==nil{t.Fatal("overwrote file")}
}
