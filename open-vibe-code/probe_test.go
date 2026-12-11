package main
import("context";"os";"testing";"time")
func TestProbeRejectsFakeResponse(t *testing.T){
 if probeResponse("OVC_OK_123","OVC_OK_123"){t.Fatal("raw stdout accepted")}
 if !probeResponse(`{"type":"text","part":{"text":"OVC_OK_123"}}`,"OVC_OK_123"){t.Fatal("valid event rejected")}
 if probeResponse(`{"type":"error","error":{"message":"failed"}}`,"OVC_OK_123"){t.Fatal("error accepted")}
}
func TestLiveAI(t *testing.T){
 if os.Getenv("OVC_LIVE_AI")!="1"{t.Skip("Live network test is opt-in")}
 old:=dir;dir=t.TempDir();defer func(){dir=old}()
 a,e:=installAgent();if e!=nil{t.Fatalf("Real OpenCode setup failed: %v",e)}
 ctx,cc:=context.WithTimeout(context.Background(),3*time.Minute);defer cc()
 v,e:=runProbe(ctx,a,cloud);if e!=nil{t.Fatalf("Live model check failed: %s",v.Message)}
 t.Logf("LIVE PASS: %s, %s, %.2fs",v.Model,v.Machine,v.Seconds)
}
