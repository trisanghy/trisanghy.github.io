package main
import "testing"
func TestGithubRepoName(t *testing.T){
 for _,s:=range []string{"https://trisanghy.github.io","https://github.com/trisanghy/trisanghy.github.io","trisanghy/trisanghy.github.io","trisanghy.github.io"}{r,e:=githubRepoName(s,"trisanghy");if e!=nil||r!="trisanghy/trisanghy.github.io"{t.Fatalf("%s: %s %v",s,r,e)}}
 for _,s:=range []string{"https://other.example/repo","https://github.com/user/repo/tree/main","../repo","https://a.github.io/path","https://user:pass@github.com/a/b"}{if _,e:=githubRepoName(s,"trisanghy");e==nil{t.Fatalf("accepted %s",s)}}
}
