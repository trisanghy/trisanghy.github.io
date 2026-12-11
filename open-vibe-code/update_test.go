package main
import("strings";"testing")
func TestUpdateVersion(t *testing.T){if !newer("0.10.0","0.9.0")||newer("0.9.0","0.10.0")||newer("1.0.0","1.0.0")||newer("../bad","0.1.0"){t.Fatal("version comparison")}}
func TestUpdateAsset(t *testing.T){a:=releaseAsset{Name:"OpenVibeCode-Windows-x64.zip",Digest:"sha256:"+strings.Repeat("a",64),Size:10,URL:"https://github.com/"+updateRepo+"/releases/download/ovc-v99.0.0/OpenVibeCode-Windows-x64.zip"};r:=[]ovcRelease{{Tag:"ovc-v99.0.0",Assets:[]releaseAsset{a}}};if v,_:=selectRelease(r,"windows");v!="99.0.0"{t.Fatal(v)};r[0].Assets[0].Digest="";if v,_:=selectRelease(r,"windows");v!=""{t.Fatal("missing digest accepted")}}
