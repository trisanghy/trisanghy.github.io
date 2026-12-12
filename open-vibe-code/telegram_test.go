package main
import("context";"testing";"time")
func TestTelegramPairingAndScope(t *testing.T){
 old:=telegram;defer func(){telegram=old}()
 ctx,cc:=context.WithCancel(context.Background());defer cc()
 s:=&telegramSession{ctx:ctx,close:cc,code:"secret",expires:time.Now().Add(time.Minute),chat:"demo",project:"demo"};telegram=s
 m:=&tgMessage{Text:"/start secret"};m.From.ID=42;m.Chat.ID=42;m.Chat.Type="group"
 if s.handle(m)!=""||s.pending!=0{t.Fatal("group accepted")}
 m.Chat.Type="private";m.Text="/start wrong";if s.handle(m)!=""||s.pending!=0{t.Fatal("bad pairing")}
 m.Text="/start secret";if s.handle(m)==""||s.pending!=42||s.owner!=0{t.Fatal("not pending approval")}
 m.From.ID=99;m.Chat.ID=99;if s.handle(m)!=""||s.pending!=42{t.Fatal("pairing hijacked")}
 s.owner=42;if s.handle(m)!=""{t.Fatal("unauthorized user")}
 m.From.ID=42;m.Chat.ID=42;m.Text="/build";if s.handle(m)==""{t.Fatal("expected scope refusal")}
}

func TestTelegramLastResult(t *testing.T){
 c:=&Chat{Messages:[]Message{{Role:"user",Text:"secret prompt"},{Role:"assistant",Text:"result",Status:"done",Tools:[]string{"secret log"}}}}
 if got:=telegramLastResult(c);got!="Phản hồi gần nhất (done):\nresult"{t.Fatal(got)}
 c.Messages=append(c.Messages,Message{Role:"assistant",Status:"running"});if got:=telegramLastResult(c);got!="Trợ lý đang xử lý yêu cầu mới nhất."{t.Fatal(got)}
}
