package main
import "testing"
func TestReportedModel(t *testing.T){c:=Chat{};m:=Message{Model:"opencode/requested"}
 parseEvent(&c,&m,`{"type":"text","part":{"text":"hello","modelID":"actual","providerID":"opencode"}}`)
 if m.Model!="opencode/requested"||m.ReportedModel!="opencode/actual"{t.Fatalf("%+v",m)}
 old:=Message{};parseEvent(&c,&old,`{"type":"text","part":{"text":"hi"}}`);if old.ReportedModel!=""{t.Fatal("invented model")}
}
