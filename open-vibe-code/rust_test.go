package main
import "testing"
func TestRustHost(t *testing.T){for _,x:=range []struct{o,a,w string}{{"windows","amd64","x86_64-pc-windows-msvc"},{"darwin","arm64","aarch64-apple-darwin"}}{v,e:=rustHost(x.o,x.a);if e!=nil||v!=x.w{t.Fatalf("%s %v",v,e)}};if _,e:=rustHost("unknown","amd64");e==nil{t.Fatal("unsupported platform")}}
