package main
import("reflect";"testing")
func TestInitialModels(t *testing.T){if got:=initialModels("paid",[]string{"free-a","free-b"});!reflect.DeepEqual(got,[]string{"free-a","free-b"}){t.Fatal(got)};if got:=initialModels("free-b",[]string{"free-a","free-b"});!reflect.DeepEqual(got,[]string{"free-b","free-a"}){t.Fatal(got)}}
