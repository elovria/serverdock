package main

import (
	"context"
	"encoding/base64"
	"errors"
	"io"
	"sync"
	"time"

	"github.com/elovria/serverdock/ServerDockDesktop/internal/core"
	"github.com/google/uuid"
)

// A bounded queue preserves byte boundaries, order and backpressure even if
// the WebView is slow. xterm maintains its own streaming UTF-8 decoder.
type terminalSession struct {
	id     string
	ctx    context.Context
	cancel context.CancelFunc
	queue  chan []byte
	shell  *core.Shell
	write  sync.Mutex
}

func (t *terminalSession) Write(data []byte) (int, error) {
	if len(data) == 0 {
		return 0, nil
	}
	chunk := append([]byte(nil), data...)
	select {
	case <-t.ctx.Done():
		return 0, io.ErrClosedPipe
	case t.queue <- chunk:
		return len(data), nil
	}
}
func (s *selection) endShell(id string) {
	s.mu.Lock()
	defer s.mu.Unlock()
	t := s.terminal
	if t == nil || id != "" && t.id != id {
		return
	}
	s.terminal = nil
	t.cancel()
	if t.shell != nil {
		t.shell.Close()
	}
}
func (d *Desktop) OpenShell(key string, cols, rows int) (string, error) {
	s, err := d.selected(key)
	if err != nil {
		return "", err
	}
	if s.demo {
		return "", offline
	}
	p, err := d.store.Resolve(s.server)
	if err != nil {
		return "", err
	}
	ctx, cancel := context.WithCancel(s.ctx)
	t := &terminalSession{id: uuid.NewString(), ctx: ctx, cancel: cancel, queue: make(chan []byte, 16)}
	s.mu.Lock()
	if s.terminal != nil {
		s.mu.Unlock()
		cancel()
		return "", errors.New("A terminal is already open")
	}
	s.terminal = t
	s.mu.Unlock()
	op, stop := context.WithTimeout(ctx, core.ConnectTimeout)
	defer stop()
	shell, err := core.StartShell(op, p, cols, rows, t)
	if err != nil {
		s.endShell(t.id)
		return "", err
	}
	s.mu.Lock()
	if s.terminal != t || ctx.Err() != nil {
		s.mu.Unlock()
		shell.Close()
		cancel()
		return "", context.Canceled
	}
	t.shell = shell
	s.mu.Unlock()
	go func() { _ = shell.Wait(); shell.Close(); close(t.queue) }()
	return t.id, nil
}
func (d *Desktop) session(key, id string) (*terminalSession, error) {
	s, err := d.selected(key)
	if err != nil {
		return nil, err
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.terminal == nil || s.terminal.id != id || s.terminal.shell == nil {
		return nil, io.ErrClosedPipe
	}
	return s.terminal, nil
}

type terminalOutput struct {
	Data   string `json:"data"`
	Closed bool   `json:"closed"`
}

func (d *Desktop) ReadShell(key, id string) (terminalOutput, error) {
	t, err := d.session(key, id)
	if err != nil {
		return terminalOutput{}, err
	}
	select {
	case <-t.ctx.Done():
		return terminalOutput{Closed: true}, nil
	case <-time.After(10 * time.Second):
		return terminalOutput{}, nil
	case chunk, ok := <-t.queue:
		if !ok {
			d.CloseShell(key, id)
			return terminalOutput{Closed: true}, nil
		}
		return terminalOutput{Data: base64.StdEncoding.EncodeToString(chunk)}, nil
	}
}
func (d *Desktop) WriteShell(key, id, data string) error {
	t, err := d.session(key, id)
	if err != nil {
		return err
	}
	t.write.Lock()
	defer t.write.Unlock()
	_, err = io.WriteString(t.shell, data)
	return err
}
func (d *Desktop) ResizeShell(key, id string, cols, rows int) error {
	t, err := d.session(key, id)
	if err != nil {
		return err
	}
	return t.shell.Resize(cols, rows)
}
func (d *Desktop) CloseShell(key, id string) {
	if s, err := d.selected(key); err == nil {
		s.endShell(id)
	}
}
