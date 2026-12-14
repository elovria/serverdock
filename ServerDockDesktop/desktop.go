package main

import (
	"context"
	"errors"
	"fmt"
	"path"
	"path/filepath"
	"runtime"
	"strings"
	"sync"
	"time"

	"github.com/elovria/serverdock/ServerDockDesktop/internal/core"
	"github.com/google/uuid"
)

type overview struct {
	Version      string        `json:"version"`
	Platform     string        `json:"platform"`
	Architecture string        `json:"architecture"`
	Demo         bool          `json:"demo"`
	Isolated     bool          `json:"isolated"`
	Servers      []core.Server `json:"servers"`
}

type dialogs struct {
	choose func(hidden bool) (string, error)
	save   func(filename string) (string, error)
	copy   func(value string) bool
}

// Every operation is bound to a selection and revision. Switching servers
// cancels outstanding calls, pending native dialogs and open SSH sessions.
type selection struct {
	key      string
	server   core.Server
	demo     bool
	ctx      context.Context
	cancel   context.CancelFunc
	sampler  core.Sampler
	mu       sync.Mutex
	transfer context.CancelFunc
	terminal *terminalSession
}

func (s *selection) stop() {
	s.cancel()
	s.endShell("")
	s.sampler.Close()
}

type Desktop struct {
	store     *core.Store
	history   *core.History
	dialogs   dialogs
	isolated  bool
	mu        sync.Mutex
	demo      bool
	active    *selection
	probeHost string
	probePort int
	probeKey  string
	transfers sync.WaitGroup
	closed    bool
}

func newDesktop(store *core.Store, demo bool) *Desktop {
	return &Desktop{store: store, history: core.NewHistory(store), demo: demo, isolated: demo}
}

var offline = errors.New("The offline demo cannot access real servers or files")
var busy = errors.New("Wait for the current transfer to finish or cancel it")

func (d *Desktop) list() ([]core.Server, error) {
	if d.demo {
		return core.DemoServers(), nil
	}
	return d.store.List()
}
func (d *Desktop) Overview() (overview, error) {
	d.mu.Lock()
	defer d.mu.Unlock()
	list, err := d.list()
	return overview{core.Version, runtime.GOOS, runtime.GOARCH, d.demo, d.isolated, list}, err
}
func (d *Desktop) stopLocked() {
	if d.active != nil {
		d.active.stop()
		d.active = nil
	}
}
func (d *Desktop) shutdown() {
	d.mu.Lock()
	d.closed = true
	d.stopLocked()
	d.mu.Unlock()
	d.transfers.Wait()
}
func (d *Desktop) SetDemo(enable bool) error {
	d.mu.Lock()
	defer d.mu.Unlock()
	if d.isolated && !enable {
		return offline
	}
	d.stopLocked()
	d.demo = enable
	d.probeKey = ""
	return nil
}
func (d *Desktop) Select(id, revision string) (string, error) {
	d.mu.Lock()
	defer d.mu.Unlock()
	if d.closed {
		return "", context.Canceled
	}
	servers, err := d.list()
	if err != nil {
		return "", err
	}
	s, err := core.Find(servers, id)
	if err != nil || s.Revision != revision {
		return "", core.ErrChanged
	}
	d.stopLocked()
	ctx, cancel := context.WithCancel(context.Background())
	d.active = &selection{key: uuid.NewString(), server: s, demo: d.demo, ctx: ctx, cancel: cancel}
	return d.active.key, nil
}
func (d *Desktop) Disconnect(key string) {
	d.mu.Lock()
	defer d.mu.Unlock()
	if d.active != nil && d.active.key == key {
		d.stopLocked()
	}
}
func (d *Desktop) selected(key string) (*selection, error) {
	d.mu.Lock()
	defer d.mu.Unlock()
	if d.closed || d.active == nil || d.active.key != key {
		return nil, core.ErrChanged
	}
	return d.active, nil
}
func (d *Desktop) live() error {
	d.mu.Lock()
	defer d.mu.Unlock()
	if d.demo {
		return offline
	}
	if d.closed {
		return context.Canceled
	}
	return nil
}
func (d *Desktop) ChooseKey() (string, error) {
	if err := d.live(); err != nil {
		return "", err
	}
	return d.dialogs.choose(true)
}
func (d *Desktop) Copy(value string) error {
	if !d.dialogs.copy(value) {
		return errors.New("Could not copy to the clipboard")
	}
	return nil
}
func (d *Desktop) Probe(ctx context.Context, host string, port int) (core.Identity, error) {
	if err := d.live(); err != nil {
		return core.Identity{}, err
	}
	id, err := core.Probe(ctx, host, port)
	if err == nil {
		d.mu.Lock()
		if !d.demo {
			d.probeHost = host
			d.probePort = port
			d.probeKey = id.Fingerprint
		}
		d.mu.Unlock()
	}
	return id, err
}

type saveResult struct {
	Server  core.Server `json:"server"`
	Warning string      `json:"warning"`
}

func (d *Desktop) verify(draft core.Draft, confirmed bool) (core.Server, error) {
	server := draft.Server
	d.mu.Lock()
	defer d.mu.Unlock()
	if d.demo {
		return core.Server{}, offline
	}
	var previous core.Server
	if server.ID != "" {
		list, err := d.store.List()
		if err != nil {
			return previous, err
		}
		previous, err = core.Find(list, server.ID)
		if err != nil || previous.Revision != server.Revision {
			return previous, core.ErrChanged
		}
		if previous.Host == server.Host && previous.Port == server.Port && previous.Fingerprint != "" && previous.Fingerprint == server.Fingerprint {
			return previous, nil
		}
	}
	if !confirmed || d.probeKey == "" || d.probeHost != server.Host || d.probePort != server.Port || d.probeKey != server.Fingerprint {
		return previous, core.ErrUntrusted
	}
	return previous, nil
}

// New pins must come from a local, credential-free probe and explicit approval.
// Dial re-checks the exact key before it can send authentication data.
func (d *Desktop) Save(ctx context.Context, draft core.Draft, confirmed bool) (saveResult, error) {
	previous, err := d.verify(draft, confirmed)
	if err != nil {
		return saveResult{}, err
	}
	p, err := d.store.Prepare(draft)
	if err != nil {
		return saveResult{}, err
	}
	client, err := core.Dial(ctx, p)
	if err != nil {
		return saveResult{}, err
	}
	client.Close()
	d.mu.Lock()
	defer d.mu.Unlock()
	if d.demo || d.closed || ctx.Err() != nil {
		return saveResult{}, context.Canceled
	}
	if d.active != nil && d.active.server.ID == p.ID {
		d.stopLocked()
	}
	saved, err := d.store.Save(p)
	if saved.ID == "" {
		return saveResult{}, err
	}
	d.probeKey = ""
	result := saveResult{Server: saved}
	if err != nil {
		result.Warning = err.Error()
	}
	if previous.ID != "" && (previous.Host != saved.Host || previous.Port != saved.Port || previous.Fingerprint != saved.Fingerprint) {
		if cleanup := d.history.Forget(saved.ID); cleanup != nil {
			result.Warning += " Could not remove previous samples."
		}
	}
	return result, nil
}
func (d *Desktop) Remove(id, revision string) error {
	d.mu.Lock()
	defer d.mu.Unlock()
	if d.demo {
		return offline
	}
	if d.active != nil && d.active.server.ID == id {
		d.stopLocked()
	}
	if err := d.store.Delete(id, revision); err != nil {
		return err
	}
	return d.history.Forget(id)
}

type sample struct {
	Metrics core.Metrics `json:"metrics"`
	Warning string       `json:"warning"`
}

func (d *Desktop) Status(key string) (sample, error) {
	s, err := d.selected(key)
	if err != nil {
		return sample{}, err
	}
	if s.demo {
		return sample{Metrics: core.DemoMetrics(s.server, time.Now())}, nil
	}
	ctx, cancel := context.WithTimeout(s.ctx, 30*time.Second)
	defer cancel()
	m, err := s.sampler.SampleStored(ctx, d.store, s.server)
	if err != nil {
		return sample{}, err
	}
	d.mu.Lock()
	defer d.mu.Unlock()
	if d.active != s {
		return sample{}, core.ErrChanged
	}
	r := sample{Metrics: m}
	if err = d.history.Append(s.server.ID, m); err != nil {
		r.Warning = "Cannot save trend data. Check free space and folder permissions."
	}
	return r, nil
}
func (d *Desktop) History(key string, hours int) ([]core.Point, error) {
	s, err := d.selected(key)
	if err != nil {
		return nil, err
	}
	switch hours {
	case 1, 6, 24, 168, 720:
	default:
		return nil, errors.New("Invalid time range")
	}
	now := time.Now().UTC()
	span := time.Duration(hours) * time.Hour
	if s.demo {
		points := make([]core.Point, 361)
		for i := range points {
			points[i] = core.PointOf(core.DemoMetrics(s.server, now.Add(-span+span*time.Duration(i)/360)))
		}
		return points, nil
	}
	return d.history.Points(s.server.ID, now.Add(-span), now)
}
func (d *Desktop) Traffic(key string) (core.Traffic, error) {
	s, err := d.selected(key)
	if err != nil {
		return core.Traffic{}, err
	}
	if s.demo {
		return core.DemoTraffic(s.server), nil
	}
	p, err := d.store.Resolve(s.server)
	if err != nil {
		return core.Traffic{}, err
	}
	ctx, cancel := context.WithTimeout(s.ctx, time.Minute)
	defer cancel()
	return core.Monthly(ctx, p)
}
func (d *Desktop) Inventory(key, kind string) (core.Inventory, error) {
	s, err := d.selected(key)
	if err != nil {
		return core.Inventory{}, err
	}
	if s.demo {
		return core.DemoInventory(), nil
	}
	p, err := d.store.Resolve(s.server)
	if err != nil {
		return core.Inventory{}, err
	}
	ctx, cancel := context.WithTimeout(s.ctx, 30*time.Second)
	defer cancel()
	return core.ReadInventory(ctx, p, kind)
}
func (d *Desktop) Files(key, remote string) (core.Listing, error) {
	s, err := d.selected(key)
	if err != nil {
		return core.Listing{}, err
	}
	if s.demo {
		return core.DemoListing(remote), nil
	}
	p, err := d.store.Resolve(s.server)
	if err != nil {
		return core.Listing{}, err
	}
	ctx, cancel := context.WithTimeout(s.ctx, 45*time.Second)
	defer cancel()
	return core.ListFiles(ctx, p, remote)
}

func (d *Desktop) CancelTransfer(key string) {
	s, err := d.selected(key)
	if err != nil {
		return
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.transfer != nil {
		s.transfer()
	}
}

func suggestedName(remote string) string {
	name := path.Base(remote)
	if name == "." || name == ".." || name == "/" || strings.ContainsAny(name, "\\:\x00\r\n") || !filepath.IsLocal(name) {
		return "download"
	}
	return name
}

// Local paths for file transfers come exclusively from native dialogs.
// Revalidate the bound revision after the user chooses the file.
func (d *Desktop) Transfer(key, direction, remote string) (string, error) {
	s, err := d.selected(key)
	if err != nil {
		return "", err
	}
	if s.demo {
		return "", offline
	}
	if direction != "upload" && direction != "download" || !strings.HasPrefix(remote, "/") {
		return "", fmt.Errorf("Invalid transfer")
	}
	ctx, cancel := context.WithTimeout(s.ctx, 30*time.Minute)
	defer cancel()
	s.mu.Lock()
	if s.transfer != nil {
		s.mu.Unlock()
		return "", busy
	}
	s.transfer = cancel
	s.mu.Unlock()
	defer func() { s.mu.Lock(); s.transfer = nil; s.mu.Unlock() }()
	var local string
	if direction == "upload" {
		local, err = d.dialogs.choose(false)
	} else {
		local, err = d.dialogs.save(suggestedName(remote))
	}
	if err != nil || local == "" {
		return "", err
	}
	d.mu.Lock()
	if d.active != s || d.closed {
		d.mu.Unlock()
		return "", core.ErrChanged
	}
	d.transfers.Add(1)
	d.mu.Unlock()
	defer d.transfers.Done()
	if err = ctx.Err(); err != nil {
		return "", err
	}
	p, err := d.store.Resolve(s.server)
	if err != nil {
		return "", err
	}
	if direction == "upload" {
		return core.Upload(ctx, p, local, remote)
	}
	if err = core.Download(ctx, p, remote, local); err != nil {
		return "", err
	}
	return local, nil
}
