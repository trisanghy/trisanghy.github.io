package main
import "testing"
func TestTailnetOnly(t *testing.T){for _,x:=range []string{"100.64.0.1","100.127.255.254"}{if !isTailIP(x){t.Fatal(x)}};for _,x:=range []string{"127.0.0.1","192.168.1.1","100.128.0.1","8.8.8.8",""}{if isTailIP(x){t.Fatal(x)}}}
