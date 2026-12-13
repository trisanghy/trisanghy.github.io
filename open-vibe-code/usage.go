package main
import "encoding/json"
// Counts are reported by OpenCode per completed step, not estimates or quota remaining.
type TokenUsage struct {
 Input int64 `json:"input"`
 Output int64 `json:"output"`
 Reasoning int64 `json:"reasoning"`
 CacheRead int64 `json:"cacheRead"`
 CacheWrite int64 `json:"cacheWrite"`
 Steps int `json:"steps"`
}
func accumulateUsage(m *Message,line string){
 var e struct{Part struct{Tokens *struct{Input,Output,Reasoning int64;Cache struct{Read,Write int64}}}}
 if json.Unmarshal([]byte(line),&e)!=nil||e.Part.Tokens==nil{return}
 t:=e.Part.Tokens
 for _,n:=range []int64{t.Input,t.Output,t.Reasoning,t.Cache.Read,t.Cache.Write}{if n<0||n>1000000000{return}}
 if m.Usage==nil{m.Usage=&TokenUsage{}}
 u:=m.Usage;u.Input+=t.Input;u.Output+=t.Output;u.Reasoning+=t.Reasoning;u.CacheRead+=t.Cache.Read;u.CacheWrite+=t.Cache.Write;u.Steps++
}
