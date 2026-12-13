package main
import "testing"
func TestUsageReportedSteps(t *testing.T){
 c:=Chat{};m:=Message{}
 parseEvent(&c,&m,`{"type":"step_finish","part":{"reason":"stop"}}`);if m.Usage!=nil{t.Fatal("missing telemetry counted")}
 parseEvent(&c,&m,`{"type":"step_finish","part":{"tokens":{"input":100,"output":20,"reasoning":5,"cache":{"read":30,"write":10}}}}`)
 parseEvent(&c,&m,`{"type":"step_finish","part":{"tokens":{"input":50,"output":10}}}`)
 if u:=m.Usage;u==nil||u.Input!=150||u.Output!=30||u.Reasoning!=5||u.CacheRead!=30||u.CacheWrite!=10||u.Steps!=2{t.Fatalf("%+v",u)}
 parseEvent(&c,&m,`{"type":"step_finish","part":{"tokens":{"input":-100}}}`);if m.Usage.Input!=150{t.Fatal("negative input accepted")}
}
