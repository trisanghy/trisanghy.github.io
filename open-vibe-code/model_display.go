package main
import "strings"
func displayModelID(provider,model string)string{
 model=strings.TrimSpace(model);provider=strings.TrimSpace(provider)
 if model==""||len(model)>250||len(provider)>100||strings.ContainsAny(model+provider,"\r\n\x00"){return ""}
 if provider!=""&&!strings.HasPrefix(model,provider+"/"){return provider+"/"+model};return model
}
