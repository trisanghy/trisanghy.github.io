package main
import "testing"
func TestQuotaFallback(t *testing.T){if !quotaError("HTTP 429 rate limit")||quotaError("compile failed"){t.Fatal("incorrect detection")};if nextFree(cloud)==""||nextFree("ollama/qwen3:4b")!=""{t.Fatal("invalid fallback")}}
