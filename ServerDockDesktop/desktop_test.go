package main

import (
	"context"
	"encoding/base64"
	"errors"
	"github.com/elovria/serverdock/ServerDockDesktop/internal/core"
	"sync"
	"testing"
	"time"
)

func TestIsolatedDemo(t *testing.T) {
	d := newDesktop(core.NewStore(t.TempDir(), nil), true)
	defer d.shutdown()
	view, err := d.Overview()
	if err != nil || !view.Demo || !view.Isolated || len(view.Servers) != 2 {
		t.Fatal(view, err)
	}
	if !errors.Is(d.SetDemo(false), offline) {
		t.Fatal("isolated demo opened real profiles")
	}
	s := view.Servers[0]
	key, err := d.Select(s.ID, s.Revision)
	if err != nil {
		t.Fatal(err)
	}
	if _, err = d.Status(key); err != nil {
		t.Fatal(err)
	}
	for _, h := range []int{1, 6, 24, 168, 720} {
		points, err := d.History(key, h)
		if err != nil || len(points) != 361 || points[360].At-points[0].At != int64(h)*3600000 {
			t.Fatalf("invalid history for %d", h)
		}
	}
	if _, err = d.Traffic(key); err != nil {
		t.Fatal(err)
	}
	if l, err := d.Files(key, "."); err != nil || len(l.Entries) != 7 {
		t.Fatal(l, err)
	}
	if _, err = d.Transfer(key, "upload", "/tmp"); !errors.Is(err, offline) {
		t.Fatal(err)
	}
	if _, err = d.OpenShell(key, 80, 30); !errors.Is(err, offline) {
		t.Fatal(err)
	}
	if _, err = d.Probe(t.Context(), "localhost", 22); !errors.Is(err, offline) {
		t.Fatal(err)
	}
	if _, err = d.Save(t.Context(), core.Draft{}, true); !errors.Is(err, offline) {
		t.Fatal(err)
	}
	if err = d.Remove(s.ID, s.Revision); !errors.Is(err, offline) {
		t.Fatal(err)
	}
	if _, err = d.ChooseKey(); !errors.Is(err, offline) {
		t.Fatal(err)
	}
	d.Disconnect(key)
	if _, err = d.Files(key, "."); !errors.Is(err, core.ErrChanged) {
		t.Fatal(err)
	}
}

func TestChangingHostDuringNativeDialog(t *testing.T) {
	store := core.NewStore(t.TempDir(), nil)
	d := newDesktop(store, false)
	defer d.shutdown()
	add := func(name string) core.Server {
		s, err := store.Save(core.Profile{Server: core.Server{Name: name, Host: "127.0.0.1", Port: 22, Username: "u", Authentication: "password"}})
		if err != nil {
			t.Fatal(err)
		}
		return s
	}
	a := add("A")
	b := add("B")
	key, _ := d.Select(a.ID, a.Revision)
	entered := make(chan struct{})
	release := make(chan struct{})
	done := make(chan error, 1)
	d.dialogs.choose = func(hidden bool) (string, error) { close(entered); <-release; return "sample.txt", nil }
	go func() { _, err := d.Transfer(key, "upload", "/tmp"); done <- err }()
	select {
	case <-entered:
	case <-time.After(3 * time.Second):
		t.Fatal("dialog didn't open")
	}
	if _, err := d.Transfer(key, "upload", "/tmp"); !errors.Is(err, busy) {
		t.Fatal(err)
	}
	next, err := d.Select(b.ID, b.Revision)
	if err != nil {
		t.Fatal(err)
	}
	close(release)
	if err = <-done; !errors.Is(err, core.ErrChanged) {
		t.Fatal(err)
	}
	d.Disconnect(key)
	if _, err = d.selected(next); err != nil {
		t.Fatal("stale closure disconnected new host")
	}
	if _, err = d.Status(key); !errors.Is(err, core.ErrChanged) {
		t.Fatal(err)
	}
}

func TestApprovalBindsEndpointAndKey(t *testing.T) {
	d := newDesktop(core.NewStore(t.TempDir(), nil), false)
	defer d.shutdown()
	draft := core.Draft{Server: core.Server{Host: "localhost", Port: 22, Fingerprint: "example"}}
	if _, err := d.verify(draft, true); !errors.Is(err, core.ErrUntrusted) {
		t.Fatal("trusted arbitrary pin")
	}
	d.probeHost, d.probePort, d.probeKey = "localhost", 22, "example"
	if _, err := d.verify(draft, false); !errors.Is(err, core.ErrUntrusted) {
		t.Fatal("missing approval")
	}
	if _, err := d.verify(draft, true); err != nil {
		t.Fatal(err)
	}
	draft.Server.Port = 2222
	if _, err := d.verify(draft, true); !errors.Is(err, core.ErrUntrusted) {
		t.Fatal("approval followed a new port")
	}
	for _, name := range []string{"/foo/..", "/foo/drive:name", "/evil\\local", "/"} {
		if suggestedName(name) != "download" {
			t.Fatal(name)
		}
	}
}

func TestTerminalOrderingAndCancellation(t *testing.T) {
	ctx, cancel := context.WithCancel(t.Context())
	defer cancel()
	tty := &terminalSession{ctx: ctx, cancel: cancel, queue: make(chan []byte, 1)}
	bytes := []byte("中")
	_, _ = tty.Write(bytes[:1])
	bytes[0] = 0
	var wg sync.WaitGroup
	wg.Go(func() { _, _ = tty.Write(bytes[1:]) })
	data := append(<-tty.queue, (<-tty.queue)...)
	if string(data) != "中" {
		t.Fatal(base64.StdEncoding.EncodeToString(data))
	}
	_, _ = tty.Write(bytes)
	wg.Go(func() {
		if _, err := tty.Write(bytes); err == nil {
			t.Error("cancelled write succeeded")
		}
	})
	cancel()
	wg.Wait()
}
