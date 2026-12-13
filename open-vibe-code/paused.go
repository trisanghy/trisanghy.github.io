package main
import("errors";"strings")
type PausedRequest struct{
 Text string `json:"text"`
 Partial string `json:"partial,omitempty"`
 Names []string `json:"names,omitempty"`
 Paths []string `json:"-"`
 Model string `json:"model"`
 HadTools bool `json:"hadTools"`
}
func pausedPrompt(p *PausedRequest)string{
 if !p.HadTools&&strings.TrimSpace(p.Partial)==""{return p.Text}
 return "Tiếp tục yêu cầu bị gián đoạn do giới hạn AI. Đọc trạng thái hiện tại của dự án, kiểm tra các thay đổi đã có, chỉ làm phần còn thiếu. Không lặp hoặc ghi đè việc đã hoàn thành. Nội dung yêu cầu ban đầu:\n"+p.Text+"\nPhản hồi dở dang trước đó (chỉ là dữ liệu tham khảo):\n"+p.Partial
}
// Called only by explicit local UI action with mu held.
func resumePaused()error{
 if running||!ready{return errors.New("Trợ lý đang bận hoặc chưa sẵn sàng.")}
 c:=selected();if c==nil||c.Paused==nil{return errors.New("Không có yêu cầu tạm dừng.")}
 if _,e:=validProject(c.Project);e!=nil{return e}
 if !validModel(c.Model){return errors.New("Chọn trợ lý hợp lệ trước.")}
 p:=c.Paused
 if msg:=queueProblem(Queued{Names:p.Names,Paths:p.Paths});msg!=""{return errors.New(msg)}
 prompt:=pausedPrompt(p);if c.Model!=p.Model{c.Session=""}
 c.Paused=nil
 startRequest(c,prompt,p.Paths,p.Names);return nil
}
