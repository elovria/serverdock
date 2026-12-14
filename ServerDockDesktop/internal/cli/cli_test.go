package cli

import (
	"bytes"
	"context"
	"encoding/json"
	"strings"
	"testing"

	"github.com/elovria/serverdock/ServerDockDesktop/internal/core"
)

func invoke(t *testing.T, store *core.Store, want int, stdin string, args ...string) object {
	t.Helper()
	var out, stderr bytes.Buffer
	got := Runner{Store: store, In: strings.NewReader(stdin), Out: &out, Err: &stderr}.Run(context.Background(), args)
	if got != want {
		t.Fatalf("%q: got exit %d, want %d: %s %s", args, got, want, out.String(), stderr.String())
	}
	if got != 0 && args[0] != "status" && args[0] != "traffic" || got == 2 {
		out, stderr = stderr, out
	}
	var obj object
	if stderr.Len() != 0 || json.Unmarshal(out.Bytes(), &obj) != nil || obj["schemaVersion"] != float64(1) {
		t.Fatalf("%q: unexpected JSON or mixed streams: %q %q", args, out.String(), stderr.String())
	}
	return obj
}
func errorCode(v object) string { return v["error"].(object)["code"].(string) }

func TestOfflineDiscovery(t *testing.T) {
	help := invoke(t, nil, 0, "", "help", "--json")
	if len(help["commands"].([]any)) != len(commands) {
		t.Fatal(help)
	}
	if invoke(t, nil, 0, "", "-v")["version"] != core.Version {
		t.Fatal("wrong version")
	}
	// Broken storage must not affect any offline action.
	demo := core.NewStore(t.TempDir(), nil)
	v := invoke(t, demo, 0, "", "--demo", "list")
	rows := v["servers"].([]any)
	if len(rows) != 2 || rows[0].(object)["demo"] != true {
		t.Fatal(v)
	}
	name := rows[0].(object)["id"].(string)
	for cmd, key := range map[string]string{"status": "statuses", "traffic": "traffic", "ls": "entries"} {
		v := invoke(t, demo, 0, "", "--demo", cmd, name)
		if len(v[key].([]any)) == 0 || v["demo"] != true {
			t.Fatal(v)
		}
	}
	if errorCode(invoke(t, demo, 1, "", "--demo", "exec", name, "--", "uname")) != "demo_read_only" {
		t.Fatal("demo wrote to a host")
	}
	v = invoke(t, demo, 0, "", "servers")
	if len(v["servers"].([]any)) != 0 {
		t.Fatal(v)
	}
}

func TestArgumentBoundaries(t *testing.T) {
	store := core.NewStore(t.TempDir(), nil)
	for _, a := range [][]string{{"unknown"}, {"servers", "any"}, {"exec"}, {"exec", "x"}, {"exec", "x", "--"}, {"exec", "x", "uname"}, {"exec", "x", "--stdin", "data"}, {"exec", "", "--", "uname"}, {"status", "--demo"}, {"files", "x", "--path", "relative"}, {"upload", "x", "a", "--to", "."}, {"download", "x", "/dir/", "--to", "b"}, {"shell", "x", "y"}} {
		if errorCode(invoke(t, store, 2, "", a...)) != "invalid_arguments" {
			t.Fatalf("accepted %q", a)
		}
	}
	s := core.Server{Name: "node", Host: "127.0.0.1", Port: 22, Authentication: "password", Username: "fixture", HasLoginSecret: true, SessionOnly: true}
	if _, err := store.Save(core.Profile{Server: s, Secrets: core.Secrets{Password: "hidden"}}); err != nil {
		t.Fatal(err)
	}
	for _, input := range []string{"", " \n", "bad\x00text", "\xff", strings.Repeat("x", core.MaxOutput+1)} {
		if errorCode(invoke(t, store, 2, input, "exec", "node", "--stdin")) != "invalid_arguments" {
			t.Fatal("unsafe stdin")
		}
	}
}

func TestSelectorsAndBatchFailures(t *testing.T) {
	store := core.NewStore(t.TempDir(), nil)
	s := core.Server{Name: "Shared", Host: "localhost", Port: 22, Authentication: "password", Username: "fixture", HasLoginSecret: true, SessionOnly: true}
	a, err := store.Save(core.Profile{Server: s, Secrets: core.Secrets{Password: "sensitive-value"}})
	if err != nil {
		t.Fatal(err)
	}
	s.Host = "127.0.0.1"
	if _, err = store.Save(core.Profile{Server: s}); err != nil {
		t.Fatal(err)
	}
	if errorCode(invoke(t, store, 2, "", "status", "sHaReD")) != "server_ambiguous" {
		t.Fatal("ambiguous match")
	}
	if errorCode(invoke(t, store, 2, "", "status", "other")) != "server_not_found" {
		t.Fatal("missing selector")
	}
	listing, _ := json.Marshal(invoke(t, store, 0, "", "servers"))
	if bytes.Contains(listing, []byte("sensitive-value")) || bytes.Contains(listing, []byte("revision")) {
		t.Fatal("sensitive data in listing")
	}
	for _, selector := range []string{"localhost", a.ID} {
		v := invoke(t, store, 1, "", "status", selector)
		rows := v["statuses"].([]any)
		if len(rows) != 1 || rows[0].(object)["ok"] != false || rows[0].(object)["error"] != core.ErrUntrusted.Error() {
			t.Fatal(v)
		}
	}
	v := invoke(t, store, 1, "", "status")
	if len(v["statuses"].([]any)) != 2 {
		t.Fatal(v)
	}
	if len(invoke(t, store, 0, "", "traffic")["traffic"].([]any)) != 0 {
		t.Fatal("included unsupported providers")
	}
	if errorCode(invoke(t, store, 1, "", "shell", a.ID)) != "shell_failed" {
		t.Fatal("missing TTY")
	}
}
