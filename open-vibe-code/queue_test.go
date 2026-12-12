package main
import("testing")
func TestQueueScope(t *testing.T){
 old:=store;defer func(){store=old}()
 store=State{Queue:[]Queued{{ID:"a",Chat:"other",Project:"p"},{ID:"b",Chat:"current",Project:"q"},{ID:"c",Chat:"current",Project:"p"}}}
 if i:=nextQueueIndex(&Chat{ID:"current",Project:"p"});i!=2{t.Fatal(i)}
 if i:=nextQueueIndex(&Chat{ID:"unknown",Project:"p"});i!=-1{t.Fatal(i)}
 if queueProblem(Queued{Names:[]string{"lost.txt"}})==""{t.Fatal("missing attachments accepted")}
 if queueProblem(Queued{})!=""{t.Fatal("plain text rejected")}
}
