package main
import("strings";"testing")
func TestGoArchiveSelection(t *testing.T){
 asset:=goAsset{Filename:"go1.27.5.windows-amd64.zip",OS:"windows",Arch:"amd64",Kind:"archive",SHA256:strings.Repeat("a",64),Size:1}
 r:=[]goRelease{{Version:"go1.27.5",Stable:true,Files:[]goAsset{asset}}}
 if got,e:=chooseGoArchive(r,"windows","amd64");e!=nil||got.Filename!=asset.Filename{t.Fatalf("%+v %v",got,e)}
 r[0].Files[0].Filename="../bad.zip";if _,e:=chooseGoArchive(r,"windows","amd64");e==nil{t.Fatal("bad filename")}
 r[0].Files[0]=asset;r[0].Stable=false;if _,e:=chooseGoArchive(r,"windows","amd64");e==nil{t.Fatal("unstable")}
}
