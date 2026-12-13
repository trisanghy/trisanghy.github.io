package main
import("errors";"strings";"time")
type ModelStat struct{
 Attempts int `json:"attempts"`
 Successes int `json:"successes"`
 Limited int `json:"limited"`
 ReportedSteps int `json:"reportedSteps"`
 Input int64 `json:"input"`
 Output int64 `json:"output"`
 Status string `json:"status"`
 At time.Time `json:"at"`
}
// Caller holds mu. These are observed attempts from this app, not provider quotas.
func recordModelAttempt(model,status string,limited bool,u *TokenUsage){
 if model==""{return}
 if store.ModelStats==nil{store.ModelStats=map[string]ModelStat{}}
 x:=store.ModelStats[model];x.Attempts++
 if limited{x.Limited++;x.Status="limited"}else if status=="done"{x.Successes++;x.Status="ok"}else if status=="stopped"{x.Status="stopped"}else{x.Status="error"}
 if u!=nil{x.Input+=u.Input;x.Output+=u.Output;x.ReportedSteps+=u.Steps}
 x.At=time.Now();store.ModelStats[model]=x
}
func recordModelProbe(v ProbeView){
 if v.Model==""{return};if store.ModelStats==nil{store.ModelStats=map[string]ModelStat{}}
 x:=store.ModelStats[v.Model]
 if v.Status=="done"{x.Status="ok"}else if strings.Contains(v.Message,"giới hạn lượt"){x.Status="limited"}else{x.Status="error"}
 x.At=time.Now();store.ModelStats[v.Model]=x
}
func chooseModel(model string)error{
 c:=selected();if c==nil{return errors.New("Chưa có cuộc trò chuyện.")}
 if !validModel(model){return errors.New("Trợ lý không còn khả dụng trong danh sách.")}
 if c.Model!=model{c.Session=""};c.Model=model;c.FixedModel=true
 if strings.HasPrefix(model,"opencode/"){c.Mode="auto"}else{c.Mode="offline"}
 save();return nil
}
