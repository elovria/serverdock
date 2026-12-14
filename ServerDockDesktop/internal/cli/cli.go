// Package cli implements the schemaVersion 1 JSON contract without starting a GUI.
package cli

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"runtime"
	"slices"
	"strings"
	"sync"
	"time"
	"unicode/utf8"

	"github.com/elovria/serverdock/ServerDockDesktop/internal/core"
	"golang.org/x/term"
)

type spec struct {
	Name        string   `json:"name"`
	Usage       string   `json:"usage"`
	Description string   `json:"description"`
	Aliases     []string `json:"aliases"`
}

var commands = []spec{
	{"servers", "serverdock servers", "Read saved servers, host trust and traffic capabilities without connecting.", []string{"list"}},
	{"status", "serverdock status [SERVER]", "Read live metrics from one server or all profiles.", []string{}},
	{"traffic", "serverdock traffic [SERVER]", "Read monthly provider usage for one or all supported profiles.", []string{}},
	{"files", "serverdock files SERVER [--path DIRECTORY]", "List remote entries, including hidden files. Defaults to the SSH home directory.", []string{"ls"}},
	{"upload", "serverdock upload SERVER LOCAL_FILE --to REMOTE_DIRECTORY", "Upload a regular file to an absolute remote directory without overwriting.", []string{}},
	{"download", "serverdock download SERVER REMOTE_FILE --to LOCAL_FILE", "Use an absolute remote path and a new local filename.", []string{}},
	{"exec", "serverdock exec SERVER (-- COMMAND [ARG ...] | --stdin)", "Pass literal arguments after --, or pipe a UTF-8 sh script to --stdin. Timeout 60 seconds.", []string{}},
	{"shell", "serverdock shell SERVER", "Interactive SSH session. Use exec for automation.", []string{"ssh"}},
	{"version", "serverdock version", "Report installed version and platform.", []string{"--version", "-v"}},
	{"help", "serverdock help [COMMAND | --json]", "Use --demo before a command to explore offline data.", []string{"-h", "--help"}},
}

const instructions = "SERVER is a UUID, exact name or host. Exit 0 means success, 1 operation failure, 2 invalid arguments or selector. Read errors on stderr. Check each status or traffic result on stdout even on exit 1."

type object = map[string]any

func lookup(name string) *spec {
	for i, c := range commands {
		if c.Name == name || slices.Contains(c.Aliases, name) {
			return &commands[i]
		}
	}
	return nil
}

type Runner struct {
	In       io.Reader
	Out, Err io.Writer
	Store    *core.Store
	Demo     bool
}

func (r Runner) json(w io.Writer, v object, code int) int {
	v["schemaVersion"] = 1
	if err := json.NewEncoder(w).Encode(v); err != nil {
		return 1
	}
	return code
}
func (r Runner) fail(code int, kind, msg, usage string) int {
	e := object{"code": kind, "message": msg}
	if usage != "" {
		e["usage"] = usage
	}
	return r.json(r.Err, object{"error": e}, code)
}

type serverRef struct {
	ID   string `json:"id"`
	Name string `json:"name"`
}

func ref(s core.Server) serverRef { return serverRef{ID: s.ID, Name: s.Name} }
func PublicServer(s core.Server) object {
	return object{"id": s.ID, "name": s.Name, "host": s.Host, "port": s.Port, "username": s.Username, "provider": s.Provider, "operatingSystem": "", "authentication": s.Authentication, "hostKeyTrusted": s.Fingerprint != "", "supportsTrafficAPI": s.SupportsTraffic()}
}
func (r Runner) Run(ctx context.Context, args []string) int {
	if len(args) > 0 && args[0] == "--demo" {
		r.Demo = true
		args = args[1:]
	}
	if len(args) == 0 {
		args = []string{"help"}
	}
	c := lookup(args[0])
	if c == nil {
		return r.fail(2, "invalid_arguments", "Unknown command", "serverdock help")
	}
	a := args[1:]
	invalid := func() int { return r.fail(2, "invalid_arguments", "Check the command arguments.", c.Usage) }
	if c.Name == "help" {
		switch {
		case len(a) == 0:
			fmt.Fprintln(r.Out, "ServerDock "+core.Version)
			for _, item := range commands {
				fmt.Fprintln(r.Out, "  "+item.Usage)
			}
			fmt.Fprintln(r.Out, instructions)
			return 0
		case len(a) == 1 && a[0] == "--json":
			return r.json(r.Out, object{"instructions": instructions, "commands": commands}, 0)
		case len(a) == 1 && lookup(a[0]) != nil:
			c = lookup(a[0])
			fmt.Fprintln(r.Out, c.Usage+"\n"+c.Description)
			return 0
		default:
			return invalid()
		}
	}
	if len(a) == 1 && (a[0] == "--help" || a[0] == "-h") {
		fmt.Fprintln(r.Out, c.Usage+"\n"+c.Description)
		return 0
	}
	switch c.Name {
	case "version":
		if len(a) != 0 {
			return invalid()
		}
		return r.json(r.Out, object{"version": core.Version, "build": "1", "platform": runtime.GOOS, "arch": runtime.GOARCH}, 0)
	case "servers":
		if len(a) != 0 {
			return invalid()
		}
	case "status", "traffic":
		if len(a) > 1 {
			return invalid()
		}
	case "files":
		if len(a) != 1 && !(len(a) == 3 && a[1] == "--path" && (a[2] == "." || strings.HasPrefix(a[2], "/"))) {
			return invalid()
		}
	case "upload", "download":
		if len(a) != 4 || a[2] != "--to" || a[1] == "" || a[3] == "" {
			return invalid()
		}
		if c.Name == "upload" && !strings.HasPrefix(a[3], "/") || c.Name == "download" && (!strings.HasPrefix(a[1], "/") || strings.HasSuffix(a[1], "/")) {
			return invalid()
		}
	case "exec":
		if !(len(a) == 2 && a[1] == "--stdin") && !(len(a) >= 3 && a[1] == "--" && a[2] != "") {
			return invalid()
		}
	case "shell":
		if len(a) != 1 {
			return invalid()
		}
	}
	if len(a) > 0 && (strings.TrimSpace(a[0]) == "" || strings.HasPrefix(a[0], "--")) {
		return invalid()
	}
	var list []core.Server
	var err error
	if r.Demo {
		list = core.DemoServers()
	} else {
		if r.Store == nil {
			r.Store, err = core.OpenStore()
		}
		if err == nil {
			list, err = r.Store.List()
		}
		if err != nil {
			return r.fail(1, "configuration_failed", err.Error(), "")
		}
	}
	if c.Name == "servers" {
		rows := make([]object, 0, len(list))
		for _, s := range list {
			row := PublicServer(s)
			if r.Demo {
				row["demo"] = true
			}
			rows = append(rows, row)
		}
		return r.json(r.Out, object{"servers": rows}, 0)
	}
	if len(a) > 0 {
		var matches []core.Server
		for _, server := range list {
			if strings.EqualFold(a[0], server.ID) {
				matches = []core.Server{server}
				break
			}
			if strings.EqualFold(a[0], server.Name) || strings.EqualFold(a[0], server.Host) {
				matches = append(matches, server)
			}
		}
		if len(matches) == 0 {
			return r.fail(2, "server_not_found", "No matching server.", "serverdock servers")
		}
		if len(matches) > 1 {
			return r.fail(2, "server_ambiguous", "More than one match. Use its UUID.", "serverdock servers")
		}
		list = matches
	} else if c.Name == "traffic" {
		list = slices.DeleteFunc(list, func(s core.Server) bool { return !s.SupportsTraffic() })
	}
	if c.Name == "status" || c.Name == "traffic" {
		return r.batch(ctx, c.Name, list)
	}
	server := list[0]
	if r.Demo {
		if c.Name != "files" {
			return r.fail(1, "demo_read_only", "The offline demo does not open connections or change files.", "")
		}
		dir := "."
		if len(a) == 3 {
			dir = a[2]
		}
		l := core.DemoListing(dir)
		return r.json(r.Out, object{"demo": true, "server": ref(server), "path": l.Path, "entries": l.Entries}, 0)
	}
	var script string
	if c.Name == "exec" {
		if a[1] == "--stdin" {
			if f, ok := r.In.(*os.File); ok && term.IsTerminal(int(f.Fd())) {
				return invalid()
			}
			data, err := io.ReadAll(io.LimitReader(r.In, core.MaxOutput+1))
			if err != nil || len(data) > core.MaxOutput || !utf8.Valid(data) || strings.ContainsRune(string(data), 0) || strings.TrimSpace(string(data)) == "" {
				return invalid()
			}
			script = string(data)
		} else {
			script = core.QuoteArgs(a[2:])
		}
	}
	profile, err := r.Store.Resolve(server)
	if err != nil {
		return r.fail(1, "credentials_failed", err.Error(), "")
	}
	timeout := time.Minute
	if c.Name == "download" || c.Name == "upload" {
		timeout = 30 * time.Minute
	}
	op, cancel := context.WithTimeout(ctx, timeout)
	defer cancel()
	switch c.Name {
	case "exec":
		client, e := core.Dial(op, profile)
		if e != nil {
			return r.fail(1, "remote_command_failed", e.Error(), "")
		}
		defer client.Close()
		res, e := core.Run(op, client, script)
		if e != nil {
			return r.fail(1, "remote_command_failed", e.Error(), "")
		}
		result := object{"ok": res.ExitCode == 0, "server": ref(server), "stdout": res.Stdout, "stderr": res.Stderr, "exitCode": res.ExitCode}
		if res.Truncated {
			result["truncated"] = true
		}
		if res.ExitCode != 0 {
			result["error"] = object{"code": "remote_command_failed", "message": fmt.Sprintf("Remote command exited with status %d.", res.ExitCode)}
			return r.json(r.Err, result, 1)
		}
		return r.json(r.Out, result, 0)
	case "files":
		dir := "."
		if len(a) == 3 {
			dir = a[2]
		}
		l, e := core.ListFiles(op, profile, dir)
		if e != nil {
			return r.fail(1, "directory_failed", e.Error(), "")
		}
		return r.json(r.Out, object{"server": ref(server), "path": l.Path, "entries": l.Entries}, 0)
	case "upload", "download":
		var dest string
		if c.Name == "upload" {
			dest, err = core.Upload(op, profile, a[1], a[3])
		} else {
			dest, err = filepath.Abs(a[3])
			if err == nil {
				err = core.Download(op, profile, a[1], dest)
			}
		}
		if err != nil {
			return r.fail(1, c.Name+"_failed", err.Error(), "")
		}
		return r.json(r.Out, object{"server": ref(server), "path": dest, "ok": true}, 0)
	case "shell":
		if err = r.interactive(ctx, profile); err != nil {
			return r.fail(1, "shell_failed", err.Error(), "")
		}
		return 0
	}
	return invalid()
}

func (r Runner) batch(ctx context.Context, cmd string, servers []core.Server) int {
	type item struct {
		Server  serverRef     `json:"server"`
		OK      bool          `json:"ok"`
		Error   string        `json:"error,omitempty"`
		Metrics *core.Metrics `json:"metrics,omitempty"`
		*core.Traffic
	}
	rows := make([]item, len(servers))
	var wg sync.WaitGroup
	slots := make(chan struct{}, 4)
	for i, s := range servers {
		slots <- struct{}{}
		wg.Go(func() {
			defer func() { <-slots }()
			row := item{Server: ref(s)}
			defer func() { row.OK = row.Error == ""; rows[i] = row }()
			if r.Demo {
				if cmd == "status" {
					m := core.DemoMetrics(s, time.Now())
					row.Metrics = &m
				} else {
					t := core.DemoTraffic(s)
					row.Traffic = &t
				}
				return
			}
			p, err := r.Store.Resolve(s)
			if err != nil {
				row.Error = err.Error()
				return
			}
			op, cancel := context.WithTimeout(ctx, time.Minute)
			defer cancel()
			if cmd == "status" {
				sampler := new(core.Sampler)
				defer sampler.Close()
				m, e := sampler.Sample(op, p)
				if e != nil {
					row.Error = e.Error()
				} else {
					row.Metrics = &m
				}
			} else {
				t, e := core.Monthly(op, p)
				if e != nil {
					row.Error = e.Error()
				} else {
					row.Traffic = &t
				}
			}
		})
	}
	wg.Wait()
	exit := 0
	for _, row := range rows {
		if !row.OK {
			exit = 1
		}
	}
	key := "statuses"
	if cmd == "traffic" {
		key = "traffic"
	}
	result := object{key: rows}
	if r.Demo {
		result["demo"] = true
	}
	return r.json(r.Out, result, exit)
}
func (r Runner) interactive(ctx context.Context, p core.Profile) error {
	f, ok := r.In.(*os.File)
	if !ok || !term.IsTerminal(int(f.Fd())) {
		return errors.New("An interactive terminal is required. Use exec for automation.")
	}
	fd := int(f.Fd())
	screen, restore := terminalOutput(r.Out, fd)
	defer restore()
	cols, rows, err := term.GetSize(screen)
	if err != nil {
		cols, rows = 100, 30
	}
	op, cancel := context.WithTimeout(ctx, core.ConnectTimeout)
	defer cancel()
	shell, err := core.StartShell(op, p, cols, rows, r.Out)
	if err != nil {
		return err
	}
	defer shell.Close()
	state, err := term.MakeRaw(fd)
	if err != nil {
		return err
	}
	defer term.Restore(fd, state)
	done := make(chan struct{})
	defer close(done)
	go func() { _, _ = io.Copy(shell, r.In); shell.Close() }()
	go func() {
		tick := time.NewTicker(350 * time.Millisecond)
		defer tick.Stop()
		for {
			select {
			case <-ctx.Done():
				shell.Close()
				return
			case <-done:
				return
			case <-tick.C:
				if w, h, e := term.GetSize(screen); e == nil && (w != cols || h != rows) {
					cols, rows = w, h
					_ = shell.Resize(w, h)
				}
			}
		}
	}()
	return shell.Wait()
}
