package core

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"io"
	"net"
	"os"
	"strings"
	"sync"
	"time"

	"golang.org/x/crypto/ssh"
)

const MaxOutput = 2 << 20
const ConnectTimeout = 15 * time.Second

type Identity struct {
	Algorithm   string `json:"algorithm"`
	Fingerprint string `json:"fingerprint"`
}
type Result struct {
	ExitCode  int    `json:"exitCode"`
	Stdout    string `json:"stdout"`
	Stderr    string `json:"stderr"`
	Truncated bool   `json:"truncated,omitempty"`
}

type limitWriter struct {
	b        bytes.Buffer
	overflow bool
}

func (l *limitWriter) Write(p []byte) (int, error) {
	n := min(MaxOutput-l.b.Len(), len(p))
	if n < len(p) {
		l.overflow = true
	}
	_, _ = l.b.Write(p[:n])
	return len(p), nil
}

// Establish the encrypted transport with a deadline, including key exchange.
// After the handshake, per-operation contexts take over.
func handshake(ctx context.Context, s Server, config *ssh.ClientConfig) (*ssh.Client, error) {
	ctx, cancel := context.WithTimeout(ctx, ConnectTimeout)
	defer cancel()
	raw, err := (&net.Dialer{KeepAlive: 30 * time.Second}).DialContext(ctx, "tcp", s.Address())
	if err != nil {
		return nil, err
	}
	stop := context.AfterFunc(ctx, func() { _ = raw.Close() })
	defer stop()
	if deadline, ok := ctx.Deadline(); ok {
		_ = raw.SetDeadline(deadline)
	}
	conn, chans, reqs, err := ssh.NewClientConn(raw, s.Address(), config)
	if err != nil {
		_ = raw.Close()
		if ctx.Err() != nil {
			return nil, ctx.Err()
		}
		return nil, err
	}
	if !stop() {
		_ = conn.Close()
		return nil, ctx.Err()
	}
	_ = raw.SetDeadline(time.Time{})
	return ssh.NewClient(conn, chans, reqs), nil
}

// Probe deliberately stops at host-key verification, before user authentication.
func Probe(ctx context.Context, host string, port int) (Identity, error) {
	s, err := Normalize(Server{Name: "Probe", Host: host, Port: port, Username: "probe", Authentication: "password"})
	if err != nil {
		return Identity{}, err
	}
	var identity Identity
	observed := errors.New("SSH host key received")
	conn, err := handshake(ctx, s, &ssh.ClientConfig{User: "probe", HostKeyCallback: func(_ string, _ net.Addr, key ssh.PublicKey) error {
		identity = Identity{Algorithm: key.Type(), Fingerprint: ssh.FingerprintSHA256(key)}
		return observed
	}})
	if conn != nil {
		conn.Close()
	}
	if identity.Fingerprint != "" && errors.Is(err, observed) {
		return identity, nil
	}
	if err == nil {
		err = errors.New("No SSH host key received")
	}
	return Identity{}, err
}

func auth(p Profile) (ssh.AuthMethod, error) {
	switch p.Authentication {
	case "password":
		if p.Secrets.Password == "" {
			return nil, errors.New("SSH password required")
		}
		return ssh.Password(p.Secrets.Password), nil
	case "key":
		st, err := os.Stat(p.KeyFile)
		if err != nil {
			return nil, fmt.Errorf("Cannot read private key: %w", err)
		}
		if !st.Mode().IsRegular() || st.Size() > 1<<20 {
			return nil, errors.New("Choose a regular SSH private key file")
		}
		data, err := os.ReadFile(p.KeyFile)
		if err != nil {
			return nil, err
		}
		var signer ssh.Signer
		if p.Secrets.Password != "" {
			signer, err = ssh.ParsePrivateKeyWithPassphrase(data, []byte(p.Secrets.Password))
		} else {
			signer, err = ssh.ParsePrivateKey(data)
		}
		if err != nil {
			return nil, errors.New("Cannot open the private key. Check its format and passphrase.")
		}
		return ssh.PublicKeys(signer), nil
	default:
		return nil, errors.New("Unknown SSH authentication method")
	}
}

func Dial(ctx context.Context, p Profile) (*ssh.Client, error) {
	if p.Fingerprint == "" {
		return nil, ErrUntrusted
	}
	method, err := auth(p)
	if err != nil {
		return nil, err
	}
	return handshake(ctx, p.Server, &ssh.ClientConfig{
		User: p.Username, Auth: []ssh.AuthMethod{method},
		HostKeyCallback: func(_ string, _ net.Addr, k ssh.PublicKey) error {
			if ssh.FingerprintSHA256(k) != p.Fingerprint {
				return ErrHostMismatch
			}
			return nil
		},
	})
}

func QuoteArgs(args []string) string {
	parts := make([]string, len(args))
	for i, v := range args {
		parts[i] = "'" + strings.ReplaceAll(v, "'", "'\\''") + "'"
	}
	return strings.Join(parts, " ") + "\n"
}

// A nonzero process result is distinct from a failed transport.
func Run(ctx context.Context, c *ssh.Client, script string) (Result, error) {
	if err := ctx.Err(); err != nil {
		return Result{}, err
	}
	stop := context.AfterFunc(ctx, func() { _ = c.Close() })
	defer stop()
	session, err := c.NewSession()
	if err != nil {
		return Result{}, err
	}
	defer session.Close()
	var stdout, stderr limitWriter
	session.Stdin = strings.NewReader(script)
	session.Stdout = &stdout
	session.Stderr = &stderr
	err = session.Run("sh -s")
	if ctx.Err() != nil {
		return Result{}, ctx.Err()
	}
	result := Result{Stdout: stdout.b.String(), Stderr: stderr.b.String(), Truncated: stdout.overflow || stderr.overflow}
	if err != nil {
		var status *ssh.ExitError
		if !errors.As(err, &status) {
			return Result{}, err
		}
		result.ExitCode = status.ExitStatus()
	}
	return result, nil
}

type Shell struct {
	client  *ssh.Client
	session *ssh.Session
	input   io.WriteCloser
	once    sync.Once
}

func StartShell(ctx context.Context, p Profile, cols, rows int, out io.Writer) (*Shell, error) {
	c, err := Dial(ctx, p)
	if err != nil {
		return nil, err
	}
	stop := context.AfterFunc(ctx, func() { _ = c.Close() })
	defer stop()
	session, err := c.NewSession()
	if err != nil {
		c.Close()
		return nil, err
	}
	term := &Shell{client: c, session: session}
	session.Stdout = out
	session.Stderr = out
	if term.input, err = session.StdinPipe(); err == nil {
		err = session.RequestPty("xterm-256color", max(rows, 2), max(cols, 8), ssh.TerminalModes{ssh.ECHO: 1, ssh.TTY_OP_ISPEED: 38400, ssh.TTY_OP_OSPEED: 38400})
	}
	if err == nil {
		err = session.Shell()
	}
	if err != nil {
		term.Close()
		return nil, err
	}
	return term, nil
}
func (s *Shell) Resize(cols, rows int) error {
	return s.session.WindowChange(max(2, rows), max(8, cols))
}
func (s *Shell) Write(p []byte) (int, error) { return s.input.Write(p) }
func (s *Shell) Wait() error                 { return s.session.Wait() }
func (s *Shell) Close()                      { s.once.Do(func() { s.client.Close() }) }
