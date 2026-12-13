package main
import("strings";"testing")
func TestPausedPrompt(t *testing.T){p:=&PausedRequest{Text:"sửa lỗi"};if pausedPrompt(p)!=p.Text{t.Fatal("unexpected rewrite")};p.HadTools=true;if x:=pausedPrompt(p);!strings.Contains(x,"chỉ làm phần còn thiếu")||!strings.Contains(x,p.Text){t.Fatal(x)}}
