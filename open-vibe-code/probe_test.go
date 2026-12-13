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
 ctx,cc:=context.WithTimeout(context.Background(),10*time.Minute);defer cc()
 _,model,e:=prepareInitial(ctx);if e!=nil{t.Fatalf("Real first setup failed: %v",e)}
 t.Logf("LIVE FIRST SETUP PASS: %s, %s, %.2fs; tool warnings: %s",model,probeState.Machine,probeState.Seconds,initialState.Warning)
}
