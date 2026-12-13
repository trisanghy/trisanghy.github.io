package main
import("testing";"time")
func TestAutoUpdateIdleGate(t *testing.T){
 now:=time.Now()
 if !canRestartUpdate(now,"idle",now,true,false,false,false,false,0){t.Fatal("idle auto blocked")}
 if !canRestartUpdate(now,"install",now,false,true,false,false,false,0){t.Fatal("explicit install blocked")}
 for _,c:=range []struct{ui string; heartbeat time.Time;auto,manual,busy,initial,remote bool;queue int}{
 {"idle",now,false,false,false,false,false,0},{"busy",now,true,true,false,false,false,0},{"idle",now.Add(-4*time.Second),true,false,false,false,false,0},{"idle",now,true,false,true,false,false,0},{"idle",now,true,false,false,true,false,0},{"idle",now,true,false,false,false,true,0},{"idle",now,true,false,false,false,false,1},{"install",now,true,false,false,false,false,0},
 }{if canRestartUpdate(now,c.ui,c.heartbeat,c.auto,c.manual,c.busy,c.initial,c.remote,c.queue){t.Fatalf("unsafe restart allowed: %+v",c)}}
}
