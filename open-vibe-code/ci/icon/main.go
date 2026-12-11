package main
import("os";"path/filepath";"openvibecode/internal/brand")
func main(){
 if len(os.Args)!=2{panic("output directory required")}
 p:=os.Args[1];if e:=os.MkdirAll(p,0755);e!=nil{panic(e)}
 ico,e:=brand.ICO();if e!=nil{panic(e)};if e=os.WriteFile(filepath.Join(p,"OpenVibeCode.ico"),ico,0644);e!=nil{panic(e)}
 icns,e:=brand.ICNS();if e!=nil{panic(e)};if e=os.WriteFile(filepath.Join(p,"OpenVibeCode.icns"),icns,0644);e!=nil{panic(e)}
}
