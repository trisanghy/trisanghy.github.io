package brand

import (
 "bytes"
 "encoding/binary"
 "image"
 "image/color"
 "image/png"
 "math"
)
func lineDist(x,y,x1,y1,x2,y2 float64)float64{
 dx,dy:=x2-x1,y2-y1;t:=((x-x1)*dx+(y-y1)*dy)/(dx*dx+dy*dy)
 if t<0{t=0}else if t>1{t=1}
 return math.Hypot(x-x1-t*dx,y-y1-t*dy)
}
func sample(x,y float64)color.NRGBA{
 // Rounded rectangle with a teal gradient and a simple white code glyph.
 qx:=math.Max(math.Abs(x-.5)-.30,0);qy:=math.Max(math.Abs(y-.5)-.30,0)
 if math.Hypot(qx,qy)>.18{return color.NRGBA{}}
 mix:=math.Min(1,math.Max(0,.65*y+.35*x))
 c:=color.NRGBA{uint8(30-8*mix),uint8(151-65*mix),uint8(115-49*mix),255}
 for _,l:=range [][4]float64{{.34,.35,.21,.50},{.21,.50,.34,.65},{.66,.35,.79,.50},{.79,.50,.66,.65},{.56,.30,.44,.70}}{
  if lineDist(x,y,l[0],l[1],l[2],l[3])<.035{return color.NRGBA{246,255,251,255}}
 }
 return c
}
func PNG(size int)([]byte,error){
 img:=image.NewNRGBA(image.Rect(0,0,size,size))
 // 4 samples/pixel, premultiplied averaging for transparent edges.
 for y:=0;y<size;y++{for x:=0;x<size;x++{
  var a,r,g,b int
  for _,oy:=range []float64{.25,.75}{for _,ox:=range []float64{.25,.75}{c:=sample((float64(x)+ox)/float64(size),(float64(y)+oy)/float64(size));v:=int(c.A);a+=v;r+=int(c.R)*v;g+=int(c.G)*v;b+=int(c.B)*v}}
  if a>0{img.SetNRGBA(x,y,color.NRGBA{uint8(r/a),uint8(g/a),uint8(b/a),uint8(a/4)})}
 }}
 var out bytes.Buffer;e:=png.Encode(&out,img);return out.Bytes(),e
}
func ICO()([]byte,error){
 p,e:=PNG(256);if e!=nil{return nil,e}
 var b bytes.Buffer
 // One 256x256 PNG icon (supported by current Windows).
 b.Write([]byte{0,0,1,0,1,0,0,0,0,0,1,0,32,0})
 _=binary.Write(&b,binary.LittleEndian,uint32(len(p)));_=binary.Write(&b,binary.LittleEndian,uint32(22));b.Write(p)
 return b.Bytes(),nil
}
func ICNS()([]byte,error){
 var payload bytes.Buffer
 for _,v:=range []struct{kind string;size int}{{"ic07",128},{"ic08",256},{"ic09",512},{"ic10",1024}}{
  p,e:=PNG(v.size);if e!=nil{return nil,e};payload.WriteString(v.kind);_=binary.Write(&payload,binary.BigEndian,uint32(len(p)+8));payload.Write(p)
 }
 var b bytes.Buffer;b.WriteString("icns");_=binary.Write(&b,binary.BigEndian,uint32(payload.Len()+8));b.Write(payload.Bytes());return b.Bytes(),nil
}
