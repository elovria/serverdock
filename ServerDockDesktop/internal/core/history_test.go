package core

import (
	"github.com/google/uuid"
	"os"
	"path/filepath"
	"testing"
	"time"
)

func TestRetainMinuteSamples(t *testing.T) {
	store := NewStore(t.TempDir(), nil)
	h := NewHistory(store)
	s := DemoServers()[0]
	s.ID = uuid.NewString()
	at := time.Date(2026, 2, 1, 0, 0, 10, 0, time.UTC)
	for _, step := range []time.Duration{-32 * 24 * time.Hour, -24 * time.Hour, -time.Minute, 0, time.Second} {
		if err := h.Append(s.ID, DemoMetrics(s, at.Add(step))); err != nil {
			t.Fatal(err)
		}
	}
	points, err := NewHistory(store).Points(s.ID, at.Add(-30*24*time.Hour), at)
	if err != nil || len(points) != 3 || points[2].At != at.UnixMilli() || points[0].Memory <= 0 {
		t.Fatal(points, err)
	}
	dir, _ := h.path(s.ID)
	dailyFiles, _ := os.ReadDir(dir)
	if len(dailyFiles) != 2 {
		t.Fatal(dailyFiles)
	}
	if err := h.Forget(".."); err == nil {
		t.Fatal("accepted path traversal")
	}
	if err := h.Forget(s.ID); err != nil {
		t.Fatal(err)
	}
	if _, err := os.Stat(filepath.Join(h.dir, s.ID)); !os.IsNotExist(err) {
		t.Fatal(err)
	}
}

func TestInventory(t *testing.T) {
	result := parseInventory("processes", "  151 demo 2.1 6.4 server application\n42 bad NaN 2 1\n", false)
	if len(result.Processes) != 1 || result.Processes[0].Name != "server application" {
		t.Fatal(result)
	}
	result = parseInventory("services", "ssh.service loaded active running OpenBSD Secure Shell server\n", true)
	if !result.Limited || len(result.Services) != 1 || result.Services[0].Description != "OpenBSD Secure Shell server" {
		t.Fatal(result)
	}
}
