package brand
import("bytes";"encoding/binary";"image/png";"testing")
func TestIconFormats(t *testing.T){
 ico,e:=ICO();if e!=nil{t.Fatal(e)}
 if len(ico)<22||binary.LittleEndian.Uint32(ico[18:22])!=22{t.Fatal("invalid ICO")}
 p,e:=png.Decode(bytes.NewReader(ico[22:]));if e!=nil||p.Bounds().Dx()!=256{t.Fatalf("invalid PNG: %v",e)}
 icns,e:=ICNS();if e!=nil||string(icns[:4])!="icns"||int(binary.BigEndian.Uint32(icns[4:8]))!=len(icns){t.Fatal("invalid ICNS")}
}
