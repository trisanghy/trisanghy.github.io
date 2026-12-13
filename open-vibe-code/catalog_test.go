package main
import("testing";"strings")
func TestFreeCatalog(t *testing.T){
 model:=`{"id":"new-free","owned_by":"opencode","type":"chat","capabilities":{"tools":{"supported":true}},"cost":{"text":{"input":{"price":0},"output":{"price":0}}}}`
 paid:=strings.Replace(strings.Replace(model,"new-free","paid",1),`"price":0`,`"price":1`,1)
 unknown:=strings.Replace(strings.Replace(model,"new-free","unknown",1),`"output":{"price":0}`,`"output":{}`,1)
 out,e:=freeCatalog([]byte(`{"data":[`+model+","+paid+","+unknown+`]}`))
 if e!=nil||len(out)!=1||out[0]!="opencode/new-free"{t.Fatalf("%v %v",out,e)}
 if _,e:=freeCatalog([]byte(`{"data":[`+paid+`]}`));e==nil{t.Fatal("paid accepted")}
}
