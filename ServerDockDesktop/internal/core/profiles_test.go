package core

import (
	"encoding/base64"
	"errors"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

type memoryVault map[string]string

func (v memoryVault) Get(k string) (string, error) {
	if x, ok := v[k]; ok {
		return x, nil
	}
	return "", errors.New("missing")
}
func (v memoryVault) Set(k, val string) error { v[k] = val; return nil }
func (v memoryVault) Delete(k string) error   { delete(v, k); return nil }
func fixtureDraft() Draft {
	return Draft{Server: Server{Name: "Example", Host: "web.example.invalid", Port: 22, Username: "demo", Authentication: "password", Provider: "Vultr", Instance: "instance-1", Fingerprint: "SHA256:" + base64.RawStdEncoding.EncodeToString(make([]byte, 32))}, Secrets: Secrets{Password: "test-only-passphrase", Token: "test-only-cloud"}}
}
func TestProfileLifetimes(t *testing.T) {
	v := memoryVault{}
	store := NewStore(t.TempDir(), v)
	draft := fixtureDraft()
	p, err := store.Prepare(draft)
	if err != nil {
		t.Fatal(err)
	}
	saved, err := store.Save(p)
	if err != nil {
		t.Fatal(err)
	}
	b, err := os.ReadFile(store.Path())
	if err != nil || strings.Contains(string(b), "test-only-") {
		t.Fatal("profile contains secrets or missing")
	}
	if len(v) != 1 {
		t.Fatal("missing keyring entry")
	}
	p, err = store.Resolve(saved)
	if err != nil || p.Secrets != draft.Secrets {
		t.Fatal("missing secret")
	}
	changed := saved
	changed.Host = "other.example.invalid"
	if _, err = store.Prepare(Draft{Server: changed}); err == nil {
		t.Fatal("password followed another host")
	}
	changed = saved
	changed.Instance = "instance-2"
	next, err := store.Prepare(Draft{Server: changed})
	if err != nil || next.Secrets.Token != "" || next.Secrets.Password != draft.Secrets.Password {
		t.Fatal("wrong credential reuse policy")
	}
	moved, err := store.Save(next)
	if err != nil || len(v) != 1 || moved.Revision == saved.Revision {
		t.Fatal("credential rotation", err)
	}
	if _, err = store.Save(p); !errors.Is(err, ErrChanged) {
		t.Fatal("accepted outdated edit")
	}
	if err = store.Delete(saved.ID, saved.Revision); !errors.Is(err, ErrChanged) {
		t.Fatal("deleted updated host")
	}
	if err = store.Delete(moved.ID, moved.Revision); err != nil || len(v) != 0 {
		t.Fatal("failed cleanup", err)
	}
}

func TestSessionOnlyAndCorruptConfig(t *testing.T) {
	dir := t.TempDir()
	v := memoryVault{}
	s := NewStore(dir, v)
	d := fixtureDraft()
	d.Server.SessionOnly = true
	p, err := s.Prepare(d)
	if err != nil {
		t.Fatal(err)
	}
	saved, err := s.Save(p)
	if err != nil || len(v) != 0 {
		t.Fatal("stored ephemeral credentials")
	}
	if _, err = s.Resolve(saved); err != nil {
		t.Fatal(err)
	}
	if _, err = NewStore(dir, v).Resolve(saved); err == nil {
		t.Fatal("session leaked")
	}
	if err = os.WriteFile(filepath.Join(dir, "servers.json"), []byte("not json"), 0600); err != nil {
		t.Fatal(err)
	}
	if _, err = s.Save(p); err == nil {
		t.Fatal("overwrote malformed store")
	}
}
func TestValidateProfile(t *testing.T) {
	for _, host := range []string{"", "x/y", "a b", "user@example.com", "example.com:2222", "https://example.com", "-oProxyCommand", "bad\nhost"} {
		d := fixtureDraft()
		d.Server.Host = host
		if _, err := Normalize(d.Server); err == nil {
			t.Errorf("accepted %q", host)
		}
	}
	d := fixtureDraft()
	d.Server.Host = "[::1]"
	if s, err := Normalize(d.Server); err != nil || s.Address() != "[::1]:22" {
		t.Fatal("IPv6", err)
	}
}
