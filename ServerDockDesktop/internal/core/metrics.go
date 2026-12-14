package core

import (
	"context"
	"errors"
	"fmt"
	"math"
	"strconv"
	"strings"
	"sync"
	"time"

	"golang.org/x/crypto/ssh"
)

// The sampler needs only /proc, sh, awk and df. Rates are derived locally from
// successive counters so that server clock skew cannot create negative speeds.
const CollectScript = `set -e
export LC_ALL=C
awk '/^cpu /{print "cpu",$2,$3,$4,$5,$6+0,$7+0,$8+0,$9+0} /^cpu[0-9]+ /{cores++} END{print "cores",cores+0}' /proc/stat
awk '/^(MemTotal|MemAvailable|MemFree|Buffers|Cached|SwapTotal|SwapFree):/{print substr($1,1,length($1)-1),$2}' /proc/meminfo
df -Pk / | awk 'END{print "disk",$2,$3}'
awk '{print "load",$1,$2,$3}' /proc/loadavg
awk '{print "uptime",$1}' /proc/uptime
awk '$2=="00000000"{print "route",$1; exit}' /proc/net/route 2>/dev/null || true
awk -F'[: \t]+' '/:/{sub(/^[ \t]+/,""); print "net",$1,$2,$10}' /proc/net/dev
if [ -r /etc/os-release ]; then sed -n 's/^PRETTY_NAME=//p' /etc/os-release | head -n1 | sed 's/^/os /'; fi
`

type Metrics struct {
	Timestamp  time.Time `json:"timestamp"`
	CPUUsage   float64   `json:"cpuUsage"`
	CPUUser    float64   `json:"cpuUser"`
	CPUSystem  float64   `json:"cpuSystem"`
	CPUWait    float64   `json:"cpuIOWait"`
	Cores      int       `json:"cpuCores"`
	MemTotal   uint64    `json:"memoryTotal"`
	MemUsed    uint64    `json:"memoryUsed"`
	MemFree    uint64    `json:"memoryAvailable"`
	MemCache   uint64    `json:"memoryCache"`
	MemBuffers uint64    `json:"memoryBuffers"`
	SwapTotal  uint64    `json:"swapTotal"`
	SwapUsed   uint64    `json:"swapUsed"`
	DiskTotal  uint64    `json:"diskTotal"`
	DiskUsed   uint64    `json:"diskUsed"`
	Download   float64   `json:"networkDownloadRate"`
	Upload     float64   `json:"networkUploadRate"`
	Received   uint64    `json:"networkReceivedTotal"`
	Sent       uint64    `json:"networkSentTotal"`
	Network    string    `json:"networkInterface"`
	Load1      float64   `json:"load1"`
	Load5      float64   `json:"load5"`
	Load15     float64   `json:"load15"`
	Uptime     float64   `json:"uptime"`
	OS         string    `json:"operatingSystem"`
}
type counters struct {
	Metrics
	cpu [8]uint64
}

func parseSample(text string, at time.Time) (counters, error) {
	c := counters{Metrics: Metrics{Timestamp: at, OS: "Linux", Network: "—"}}
	fields := map[string][]string{}
	var network [][]string
	for _, line := range strings.Split(text, "\n") {
		f := strings.Fields(line)
		if len(f) < 2 {
			continue
		}
		if f[0] == "net" {
			network = append(network, f[1:])
			continue
		}
		fields[f[0]] = f[1:]
	}
	var malformed error
	number := func(k string, i int) uint64 {
		if len(fields[k]) > i {
			n, err := strconv.ParseUint(fields[k][i], 10, 64)
			if err == nil && n <= math.MaxUint64/1024 {
				return n
			}
		}
		malformed = fmt.Errorf("Missing or invalid Linux metric: %s", k)
		return 0
	}
	decimal := func(k string, i int) float64 {
		if len(fields[k]) > i {
			n, err := strconv.ParseFloat(fields[k][i], 64)
			if err == nil && n >= 0 && !math.IsNaN(n) && !math.IsInf(n, 0) {
				return n
			}
		}
		malformed = fmt.Errorf("Missing or invalid Linux metric: %s", k)
		return 0
	}
	kb := func(k string) uint64 {
		if len(fields[k]) == 0 {
			return 0
		}
		return number(k, 0) * 1024
	}
	for i := range c.cpu {
		c.cpu[i] = number("cpu", i)
	}
	c.Cores = max(1, int(number("cores", 0)))
	c.MemTotal = kb("MemTotal")
	c.MemFree = kb("MemAvailable")
	c.MemBuffers = kb("Buffers")
	c.MemCache = kb("Cached")
	if len(fields["MemAvailable"]) == 0 {
		c.MemFree = kb("MemFree") + c.MemCache + c.MemBuffers
	}
	c.MemFree = min(c.MemFree, c.MemTotal)
	c.MemUsed = c.MemTotal - c.MemFree
	c.SwapTotal = kb("SwapTotal")
	c.SwapUsed = c.SwapTotal - min(c.SwapTotal, kb("SwapFree"))
	c.DiskTotal = number("disk", 0) * 1024
	c.DiskUsed = number("disk", 1) * 1024
	c.Load1 = decimal("load", 0)
	c.Load5 = decimal("load", 1)
	c.Load15 = decimal("load", 2)
	c.Uptime = decimal("uptime", 0)
	if malformed != nil {
		return c, malformed
	}
	if c.MemTotal == 0 || c.DiskTotal == 0 {
		return c, errors.New("Missing Linux memory or disk totals")
	}
	if len(fields["os"]) > 0 {
		c.OS = strings.Trim(strings.Join(fields["os"], " "), "\"'")
	}
	route := strings.Join(fields["route"], "")
	for _, row := range network {
		if len(row) != 3 || row[0] == "lo" {
			continue
		}
		rx, e1 := strconv.ParseUint(row[1], 10, 64)
		tx, e2 := strconv.ParseUint(row[2], 10, 64)
		if e1 != nil || e2 != nil {
			continue
		}
		if row[0] == route || c.Network == "—" || rx+tx > c.Received+c.Sent {
			c.Network = row[0]
			c.Received = rx
			c.Sent = tx
		}
		if row[0] == route {
			break
		}
	}
	return c, nil
}

func difference(now, before counters) Metrics {
	out := now.Metrics
	seconds := now.Timestamp.Sub(before.Timestamp).Seconds()
	if seconds <= 0 || now.Uptime < before.Uptime {
		return out
	}
	delta := func(n, o uint64) uint64 {
		if o > n {
			return 0
		}
		return n - o
	}
	if now.Network == before.Network {
		out.Download = float64(delta(now.Received, before.Received)) / seconds
		out.Upload = float64(delta(now.Sent, before.Sent)) / seconds
	}
	var d [8]uint64
	total := 0.0
	for i := range d {
		d[i] = delta(now.cpu[i], before.cpu[i])
		total += float64(d[i])
	}
	if total > 0 {
		out.CPUUsage = 1 - float64(d[3]+d[4])/total
		out.CPUUser = float64(d[0]+d[1]) / total
		out.CPUSystem = float64(d[2]+d[5]+d[6]) / total
		out.CPUWait = float64(d[4]) / total
	}
	return out
}

func fetchSample(ctx context.Context, c *ssh.Client) (counters, error) {
	result, err := Run(ctx, c, CollectScript)
	if err != nil {
		return counters{}, err
	}
	if result.ExitCode != 0 || result.Truncated {
		return counters{}, errors.New("Linux sampling failed. Check shell access, /proc, awk and df.")
	}
	return parseSample(result.Stdout, time.Now().UTC())
}

// A Sampler owns one host's SSH session. Serialize refreshes and discard the
// previous counters whenever the host, credentials or transport changes.
type Sampler struct {
	mu     sync.Mutex
	client *ssh.Client
	server Server
	last   counters
}

func (s *Sampler) reset() {
	if s.client != nil {
		_ = s.client.Close()
	}
	s.client = nil
	s.last = counters{}
}
func (s *Sampler) Close() { s.mu.Lock(); defer s.mu.Unlock(); s.reset() }

// SampleStored checks the selected revision on every refresh, but opens the
// system keyring only for a new SSH connection. Never cache passphrases here.
func (s *Sampler) SampleStored(ctx context.Context, store *Store, server Server) (Metrics, error) {
	if err := store.check(server); err != nil {
		s.Close()
		return Metrics{}, err
	}
	return s.sample(ctx, server, func() (Profile, error) { return store.Resolve(server) })
}
func (s *Sampler) Sample(ctx context.Context, p Profile) (Metrics, error) {
	return s.sample(ctx, p.Server, func() (Profile, error) { return p, nil })
}
func (s *Sampler) sample(ctx context.Context, server Server, resolve func() (Profile, error)) (m Metrics, err error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if ctx.Err() != nil {
		return Metrics{}, ctx.Err()
	}
	if s.client != nil && s.server == server && time.Since(s.last.Timestamp) < 800*time.Millisecond {
		return s.last.Metrics, nil
	}
	defer func() {
		if err != nil {
			s.reset()
		}
	}()
	if s.client == nil || s.server != server || time.Since(s.last.Timestamp) > time.Minute {
		s.reset()
		s.server = server
		p, e := resolve()
		if e != nil {
			return Metrics{}, e
		}
		s.client, err = Dial(ctx, p)
		if err != nil {
			return Metrics{}, err
		}
		s.last, err = fetchSample(ctx, s.client)
		if err != nil {
			return Metrics{}, err
		}
		select {
		case <-ctx.Done():
			return Metrics{}, ctx.Err()
		case <-time.After(700 * time.Millisecond):
		}
	}
	current, err := fetchSample(ctx, s.client)
	if err != nil {
		return Metrics{}, err
	}
	current.Metrics = difference(current, s.last)
	s.last = current
	return current.Metrics, nil
}
