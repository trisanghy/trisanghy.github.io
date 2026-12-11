package main

import (
	"context"
	"encoding/base64"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
)

func TestEventParsing(t *testing.T) {
	c := Chat{}
	m := Message{}
	parseEvent(&c, &m, `{"type":"text","sessionID":"ses_abc","part":{"type":"text","text":"Đã sửa lỗi"}}`)
	parseEvent(&c, &m, `{"type":"tool_use","part":{"tool":"bash","state":{"status":"completed","output":"test passed"}}}`)
	if c.Session != "ses_abc" || m.Text != "Đã sửa lỗi" || len(m.Tools) != 1 || !strings.Contains(m.Tools[0], "test passed") {
		t.Fatalf("bad event: %+v %+v", c, m)
	}
	parseEvent(&c, &m, `{"type":"error","error":{"message":"429"}}`)
	if m.Status != "error" {
		t.Fatal("error not detected")
	}
}
func TestAttachment(t *testing.T) {
	old := dir
	dir = t.TempDir()
	defer func() { dir = old }()
	p, n, e := saveAttachments([]Attachment{{Name: "../../test.log", Data: base64.StdEncoding.EncodeToString([]byte("hello"))}})
	if e != nil || len(p) != 1 || n[0] != "test.log" {
		t.Fatalf("%v %v %v", p, n, e)
	}
	b, e := os.ReadFile(p[0])
	if e != nil || string(b) != "hello" {
		t.Fatal("bad file")
	}
	if _, _, e = saveAttachments([]Attachment{{Name: "bad.exe", Data: "YQ=="}}); e == nil {
		t.Fatal("executable permitted")
	}
}
func TestProjectAndModel(t *testing.T) {
	p := t.TempDir()
	if _, e := validProject(p); e != nil {
		t.Fatal(e)
	}
	if _, e := validProject(filepath.Join(p, "missing")); e == nil {
		t.Fatal("missing folder accepted")
	}
	if !validModel(cloud) || validModel("openai/paid") || validModel("ollama/\nabc") {
		t.Fatal("invalid model policy")
	}
}
func TestProtectedBranch(t *testing.T) {
	if _, e := exec.LookPath("git"); e != nil {
		t.Skip("git absent")
	}
	p := t.TempDir()
	c := exec.Command("git", "init", "-b", "main")
	c.Dir = p
	if b, e := c.CombinedOutput(); e != nil {
		t.Skipf("git init: %s", b)
	}
	b, e := protectBranch(context.Background(), p)
	if e != nil || !strings.HasPrefix(b, "vibecode/") {
		t.Fatalf("%s %v", b, e)
	}
}
