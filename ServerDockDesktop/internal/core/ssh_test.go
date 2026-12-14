package core

import (
	"bytes"
	"context"
	"crypto/ed25519"
	"crypto/rand"
	"errors"
	"io"
	"net"
	"os"
	"path"
	"path/filepath"
	"runtime"
	"strings"
	"sync/atomic"
	"syscall"
	"testing"
	"time"

	"github.com/pkg/sftp"
	"golang.org/x/crypto/ssh"
)

type delayedHandle struct {
	io.ReadWriteCloser
	beforeReply func()
}

func (w delayedHandle) Write(buf []byte) (int, error) {
	// SFTP replies start with a four-byte length and a message type. Delay
	// SSH_FXP_HANDLE after the file exists but before the client knows that.
	if len(buf) >= 5 && buf[4] == 102 {
		w.beforeReply()
	}
	return w.ReadWriteCloser.Write(buf)
}
func fixtureSSH(t *testing.T) (Profile, *atomic.Int32) {
	return fixtureWithOpenHook(t, nil)
}
func fixtureWithOpenHook(t *testing.T, beforeReply func()) (Profile, *atomic.Int32) {
	t.Helper()
	_, key, err := ed25519.GenerateKey(rand.Reader)
	if err != nil {
		t.Fatal(err)
	}
	signer, err := ssh.NewSignerFromKey(key)
	if err != nil {
		t.Fatal(err)
	}
	var calls atomic.Int32
	password := rand.Text()
	config := &ssh.ServerConfig{PasswordCallback: func(c ssh.ConnMetadata, pass []byte) (*ssh.Permissions, error) {
		calls.Add(1)
		if c.User() == "fixture" && string(pass) == password {
			return nil, nil
		}
		return nil, errors.New("refused")
	}}
	config.AddHostKey(signer)
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { ln.Close() })
	go func() {
		for {
			conn, err := ln.Accept()
			if err != nil {
				return
			}
			go func() {
				defer conn.Close()
				sc, chs, reqs, err := ssh.NewServerConn(conn, config)
				if err != nil {
					return
				}
				defer sc.Close()
				go ssh.DiscardRequests(reqs)
				for r := range chs {
					if r.ChannelType() != "session" {
						r.Reject(ssh.UnknownChannelType, "unsupported")
						continue
					}
					ch, requests, err := r.Accept()
					if err != nil {
						continue
					}
					go func() {
						defer ch.Close()
						for req := range requests {
							var arg struct{ Value string }
							switch req.Type {
							case "exec":
								if ssh.Unmarshal(req.Payload, &arg) != nil || arg.Value != "sh -s" {
									req.Reply(false, nil)
									continue
								}
								req.Reply(true, nil)
								input, _ := io.ReadAll(ch)
								if string(input) == CollectScript {
									_, _ = io.WriteString(ch, first)
									_, _ = ch.SendRequest("exit-status", false, ssh.Marshal(struct{ Code uint32 }{0}))
									return
								}
								if string(input) == "long" {
									_, _ = io.Copy(io.Discard, ch)
									time.Sleep(250 * time.Millisecond)
									return
								}
								_, _ = ch.Write(input)
								_, _ = ch.Stderr().Write([]byte("fixture error"))
								_, _ = ch.SendRequest("exit-status", false, ssh.Marshal(struct{ Code uint32 }{7}))
								return
							case "pty-req", "window-change":
								if req.WantReply {
									req.Reply(true, nil)
								}
							case "shell":
								req.Reply(true, nil)
								_, _ = io.Copy(ch, ch)
								return
							case "subsystem":
								if ssh.Unmarshal(req.Payload, &arg) != nil || arg.Value != "sftp" {
									req.Reply(false, nil)
									continue
								}
								req.Reply(true, nil)
								var transport io.ReadWriteCloser = ch
								if beforeReply != nil {
									transport = delayedHandle{ch, beforeReply}
								}
								serv, err := sftp.NewServer(transport)
								if err == nil {
									_ = serv.Serve()
									serv.Close()
								}
								return
							default:
								req.Reply(false, nil)
							}
						}
					}()
				}
			}()
		}
	}()
	return Profile{Server: Server{Name: "Loopback", Host: "127.0.0.1", Port: ln.Addr().(*net.TCPAddr).Port, Username: "fixture", Authentication: "password", Fingerprint: ssh.FingerprintSHA256(signer.PublicKey())}, Secrets: Secrets{Password: password}}, &calls
}

func TestHostVerificationAndCommand(t *testing.T) {
	p, calls := fixtureSSH(t)
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	key, err := Probe(ctx, p.Host, p.Port)
	if err != nil || key.Fingerprint != p.Fingerprint || calls.Load() != 0 {
		t.Fatal("probe", err, key.Algorithm)
	}
	changed := p
	changed.Fingerprint = fixtureDraft().Server.Fingerprint
	if _, err := Dial(ctx, changed); !errors.Is(err, ErrHostMismatch) || calls.Load() != 0 {
		t.Fatal("did not reject changed key before sending credentials", err)
	}
	changed.Fingerprint = ""
	if _, err := Dial(ctx, changed); !errors.Is(err, ErrUntrusted) {
		t.Fatal(err)
	}
	c, err := Dial(ctx, p)
	if err != nil {
		t.Fatal(err)
	}
	defer c.Close()
	script := QuoteArgs([]string{"printf", "a' b", "$HOME", "*", ""})
	if script != "'printf' 'a'\\'' b' '$HOME' '*' ''\n" {
		t.Fatal("argument quoting", script)
	}
	r, err := Run(ctx, c, script)
	if err != nil || r.ExitCode != 7 || r.Stdout != script || r.Stderr != "fixture error" {
		t.Fatal("command output", r, err)
	}
	short, stop := context.WithTimeout(ctx, 25*time.Millisecond)
	defer stop()
	if _, err := Run(short, c, "long"); !errors.Is(err, context.DeadlineExceeded) {
		t.Fatal("command timeout", err)
	}
}

// The test SSH server exposes the guest temp directory using SFTP paths.
func fixturePath(local string) string { return path.Join("/", filepath.ToSlash(local)) }

func TestSFTPNoOverwriteAndBinary(t *testing.T) {
	p, _ := fixtureSSH(t)
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	dir := t.TempDir()
	src := filepath.Join(t.TempDir(), "站点 [v1] 'test'.bin")
	payload := make([]byte, 262144)
	if _, err := rand.Read(payload); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(src, payload, 0600); err != nil {
		t.Fatal(err)
	}
	remote, err := Upload(ctx, p, src, fixturePath(dir))
	if err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(src, []byte("must not replace"), 0600); err != nil {
		t.Fatal(err)
	}
	if _, err := Upload(ctx, p, src, fixturePath(dir)); !errors.Is(err, ErrExists) {
		t.Fatal(err)
	}
	entries, err := ListFiles(ctx, p, fixturePath(dir))
	if err != nil || len(entries.Entries) != 1 || entries.Entries[0].Path != remote {
		t.Fatal("listing", entries, err)
	}
	out := filepath.Join(t.TempDir(), "out.bin")
	if err := Download(ctx, p, remote, out); err != nil {
		t.Fatal(err)
	}
	b, err := os.ReadFile(out)
	if err != nil || !bytes.Equal(payload, b) {
		t.Fatal("binary mismatch")
	}
	if err := Download(ctx, p, remote, out); !errors.Is(err, ErrExists) {
		t.Fatal(err)
	}
	t.Run("reject symlinks", func(t *testing.T) {
		link := filepath.Join(dir, "link")
		if err := os.Symlink(filepath.Join(dir, filepath.Base(src)), link); err != nil {
			if runtime.GOOS == "windows" && errors.Is(err, syscall.Errno(1314)) {
				t.Skip("Windows did not grant permission to create symlinks")
			}
			t.Fatal(err)
		}
		if err := Download(ctx, p, fixturePath(link), out+".new"); !errors.Is(err, ErrRegular) {
			t.Fatal(err)
		}
	})
	alreadyCancelled, cancelNow := context.WithCancel(ctx)
	cancelNow()
	if _, err = Upload(alreadyCancelled, p, src, fixturePath(dir)); err == nil {
		t.Fatal("ignored cancellation")
	}
	if pending, _ := filepath.Glob(filepath.Join(dir, ".serverdock-*")); len(pending) > 0 {
		t.Fatal("staging file was not cleaned up")
	}
}

func TestInteractiveShell(t *testing.T) {
	p, _ := fixtureSSH(t)
	ctx, cancel := context.WithTimeout(context.Background(), 4*time.Second)
	defer cancel()
	r, w := io.Pipe()
	defer r.Close()
	defer w.Close()
	term, err := StartShell(ctx, p, 100, 28, w)
	if err != nil {
		t.Fatal(err)
	}
	defer term.Close()
	if err := term.Resize(110, 40); err != nil {
		t.Fatal(err)
	}
	go func() { <-ctx.Done(); r.CloseWithError(ctx.Err()) }()
	input := []byte("你好\r\n")
	if _, err = term.Write(input); err != nil {
		t.Fatal(err)
	}
	output := make([]byte, len(input))
	if _, err = io.ReadFull(r, output); err != nil || !strings.EqualFold(string(output), string(input)) {
		t.Fatal("terminal", err)
	}
}

func TestCancelDuringUpload(t *testing.T) {
	p, _ := fixtureSSH(t)
	src := filepath.Join(t.TempDir(), "large.bin")
	f, err := os.Create(src)
	if err != nil {
		t.Fatal(err)
	}
	if err = f.Truncate(64 << 20); err != nil {
		t.Fatal(err)
	}
	f.Close()
	target := t.TempDir()
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	done := make(chan error, 1)
	go func() { _, err := Upload(ctx, p, src, fixturePath(target)); done <- err }()
	for {
		select {
		case err := <-done:
			t.Fatalf("expected staging file before completion: %v", err)
		case <-time.After(2 * time.Millisecond):
			files, _ := filepath.Glob(filepath.Join(target, ".serverdock-*.part"))
			if len(files) > 0 {
				cancel()
				if err := <-done; !errors.Is(err, context.Canceled) {
					t.Fatal(err)
				}
				items, err := os.ReadDir(target)
				if err != nil || len(items) != 0 {
					t.Fatal("partial file remained", items, err)
				}
				return
			}
		}
	}
}

func TestSamplingReusesOnlyVerifiedSession(t *testing.T) {
	p, auth := fixtureSSH(t)
	p.HasLoginSecret = true
	p.Provider = "Generic Linux"
	vault := memoryVault{}
	store := NewStore(t.TempDir(), vault)
	s, err := store.Save(p)
	if err != nil {
		t.Fatal(err)
	}
	sampler := new(Sampler)
	defer sampler.Close()
	op, cancel := context.WithTimeout(t.Context(), 8*time.Second)
	defer cancel()
	if _, err = sampler.SampleStored(op, store, s); err != nil {
		t.Fatal(err)
	}
	delete(vault, s.Revision)
	sampler.last.Timestamp = sampler.last.Timestamp.Add(-time.Second)
	if _, err = sampler.SampleStored(op, store, s); err != nil {
		t.Fatalf("unexpected second credential read: %v", err)
	}
	if auth.Load() != 1 {
		t.Fatalf("%d authentications", auth.Load())
	}
	if err = store.Delete(s.ID, s.Revision); err != nil {
		t.Fatal(err)
	}
	if _, err = sampler.SampleStored(op, store, s); !errors.Is(err, ErrChanged) || sampler.client != nil {
		t.Fatal("deleted profile retained an active sampler", err)
	}
}

func TestCancelBeforeCreateAcknowledgement(t *testing.T) {
	for _, delay := range []time.Duration{40 * time.Millisecond, 900 * time.Millisecond} {
		t.Run(delay.String(), func(t *testing.T) {
			ctx, cancel := context.WithTimeout(t.Context(), 7*time.Second)
			defer cancel()
			p, _ := fixtureWithOpenHook(t, func() { cancel(); time.Sleep(delay) })
			src := filepath.Join(t.TempDir(), "file.bin")
			if err := os.WriteFile(src, []byte("payload"), 0600); err != nil {
				t.Fatal(err)
			}
			dest := t.TempDir()
			_, err := Upload(ctx, p, src, fixturePath(dest))
			if !errors.Is(err, context.Canceled) {
				t.Fatalf("unexpected upload result: %v", err)
			}
			entries, err := os.ReadDir(dest)
			if err != nil || len(entries) > 0 {
				t.Fatalf("staging file left behind: %v %v", entries, err)
			}
		})
	}
}
