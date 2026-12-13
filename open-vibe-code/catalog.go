package main
import(
 "context"
 "encoding/json"
 "errors"
 "io"
 "net/http"
 "regexp"
 "sort"
 "strings"
 "sync"
 "time"
)
var catalogMu sync.RWMutex
var catalogRefresh sync.Mutex
var catalogModels []string
var catalogAt time.Time
var safeModelID=regexp.MustCompile(`^[a-zA-Z0-9][a-zA-Z0-9_.-]{0,120}$`)
type publicModel struct{
 ID string
 Type string
 Owned string `json:"owned_by"`
 Cost *struct{
  Text *struct{
   Input *struct{Price *float64;Cache *struct{Read,Write *float64}}
   Output *struct{Price *float64}
  }
  Multipliers json.RawMessage
 }
 Capabilities *struct{Tools *struct{Supported bool}}
}
func zeroPrice(p *float64)bool{return p!=nil&&*p==0}
func freeCatalog(raw []byte)([]string,error){
 var res struct{Data []json.RawMessage}
 if e:=json.Unmarshal(raw,&res);e!=nil{return nil,e}
 seen:=map[string]bool{};var result []string
 for _,rawModel:=range res.Data{
  var m publicModel
  // Skip unrecognized pricing schemas for individual models, never reject every free model because a paid model changes format.
  if json.Unmarshal(rawModel,&m)!=nil{continue}
  if m.Owned!="opencode"||m.Type!="chat"||!safeModelID.MatchString(m.ID)||m.Cost==nil||m.Cost.Text==nil||m.Cost.Text.Input==nil||m.Cost.Text.Output==nil||m.Capabilities==nil||m.Capabilities.Tools==nil||!m.Capabilities.Tools.Supported{continue}
  t:=m.Cost.Text
  if !zeroPrice(t.Input.Price)||!zeroPrice(t.Output.Price){continue}
  if t.Input.Cache!=nil&&((t.Input.Cache.Read!=nil&&!zeroPrice(t.Input.Cache.Read))||(t.Input.Cache.Write!=nil&&!zeroPrice(t.Input.Cache.Write))){continue}
  if x:=strings.TrimSpace(string(m.Cost.Multipliers));x!=""&&x!="null"&&x!="[]"&&x!="{}"{continue}
  id:="opencode/"+m.ID;if !seen[id]{seen[id]=true;result=append(result,id)}
 }
 if len(result)==0{return nil,errors.New("Không tìm thấy AI chat hỗ trợ công cụ có giá đầu vào và đầu ra bằng 0.")}
 sort.Strings(result);ordered:=[]string{}
 for _,id:=range free{if seen[id]{ordered=append(ordered,id);delete(seen,id)}}
 for _,id:=range result{if seen[id]{ordered=append(ordered,id)}}
 return ordered,nil
}
func freeChoices()[]string{
 catalogMu.RLock();defer catalogMu.RUnlock()
 if !catalogAt.IsZero(){return append([]string{},catalogModels...)}
 return append([]string{},free...)
}
func refreshFree(ctx context.Context)error{
 catalogRefresh.Lock();defer catalogRefresh.Unlock()
 catalogMu.RLock();fresh:=!catalogAt.IsZero()&&time.Since(catalogAt)<10*time.Minute;catalogMu.RUnlock();if fresh{return nil}
 q,e:=http.NewRequestWithContext(ctx,"GET","https://opencode.ai/inference/v1/models",nil);if e!=nil{return e}
 r,e:=(&http.Client{Timeout:12*time.Second}).Do(q);if e!=nil{return e};defer r.Body.Close()
 if r.StatusCode!=200{return errors.New("Không đọc được bảng giá chính thức.")}
 b,e:=io.ReadAll(io.LimitReader(r.Body,8<<20+1));if e!=nil||len(b)>8<<20{return errors.New("Danh sách AI quá lớn hoặc không đọc được.")}
 models,e:=freeCatalog(b);if e!=nil{return e}
 catalogMu.Lock();catalogModels=models;catalogAt=time.Now();catalogMu.Unlock();return nil
}
