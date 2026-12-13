package main
import("testing";"os")
func TestModelStats(t *testing.T){
 old:=store;defer func(){store=old}();store=State{}
 recordModelAttempt("opencode/a","error",true,&TokenUsage{Input:10,Output:2,Steps:1})
 recordModelAttempt("opencode/b","done",false,&TokenUsage{Input:20,Output:3,Steps:2})
 recordModelProbe(ProbeView{Model:"opencode/a",Status:"done"})
 a,b:=store.ModelStats["opencode/a"],store.ModelStats["opencode/b"]
 if a.Attempts!=1||a.Limited!=1||a.Input!=10||a.Status!="ok"||b.Successes!=1||b.Input!=20||b.ReportedSteps!=2{t.Fatalf("%+v %+v",a,b)}
}
func TestChooseModelKeepsSelection(t *testing.T){
 old,oldDir:=store,dir;defer func(){store=old;dir=oldDir}();dir=t.TempDir();store=State{Selected:"x",Chats:[]Chat{{ID:"x",Model:cloud,Session:"old"}}}
 if e:=chooseModel("ollama/test");e!=nil{t.Fatal(e)}
 c:=selected();if !c.FixedModel||c.Session!=""||c.Model!="ollama/test"{t.Fatalf("%+v",c)}
 if _,e:=os.Stat(dir+"/history.json");e!=nil{t.Fatal(e)}
}
