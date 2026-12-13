package main
import("testing";"strings")
func TestCloudSafety(t *testing.T){
 for _,s:=range []string{".github/workflows/evil.yml","a/.env.local","private.pem","x/.npmrc","key.p12"}{if cloudFileAllowed(s){t.Fatal(s)}}
 if !cloudFileAllowed("src/main.go"){t.Fatal("source rejected")}
 if !strings.Contains(cloudWorkflow([]cloudFile{{path:"go.mod"}}),"go test ./..."){t.Fatal("missing Go checks")}
 if cloudWorkflow([]cloudFile{{path:"Cargo.toml"}})!=""{t.Fatal("unsupported CI falsely claimed")}
}
