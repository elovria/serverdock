package core

import (
	"os/exec"
	"runtime"
	"strings"
	"testing"
	"time"
)

const first = `cpu 40 0 10 50 0 0 0 0
cores 2
MemTotal 2048
MemFree 300
Cached 700
Buffers 24
SwapTotal 10
SwapFree 4
disk 1000 234
load 0.1 0.3 0.4
uptime 100
route eth0
net lo 999 999
net eth0 1024 100
net docker0 20000 100
os "Ubuntu 26.04"
`

func TestMetricsAndCounterReset(t *testing.T) {
	now := time.Now()
	previous, err := parseSample(first, now)
	if err != nil {
		t.Fatal(err)
	}
	next := strings.NewReplacer("40 0 10 50", "60 0 15 125", "1024 100", "3072 200", "uptime 100", "uptime 102").Replace(first)
	current, err := parseSample(next, now.Add(2*time.Second))
	if err != nil {
		t.Fatal(err)
	}
	m := difference(current, previous)
	if m.CPUUsage != 0.25 || m.MemUsed != 1024*1024 || m.DiskUsed != 234*1024 || m.SwapUsed != 6*1024 || m.Download != 1024 || m.Upload != 50 || m.Network != "eth0" || m.OS != "Ubuntu 26.04" {
		t.Fatalf("%+v", m)
	}
	current.Uptime = 3
	m = difference(current, previous)
	if m.Download != 0 || m.CPUUsage != 0 {
		t.Fatal("reboot misreported")
	}
	if _, err := parseSample("cpu 8", now); err == nil {
		t.Fatal("accepted partial data")
	}
	if _, err := parseSample(strings.Replace(first, "load 0.1", "load NaN", 1), now); err == nil {
		t.Fatal("accepted NaN")
	}
}

func TestNativeLinuxCounters(t *testing.T) {
	if runtime.GOOS != "linux" {
		t.Skip("requires a Linux host")
	}
	cmd := exec.Command("sh", "-s")
	cmd.Stdin = strings.NewReader(CollectScript)
	b, err := cmd.CombinedOutput()
	if err != nil {
		t.Fatal(err)
	}
	m, err := parseSample(string(b), time.Now())
	if err != nil {
		t.Fatal(err)
	}
	if m.MemTotal == 0 || m.DiskTotal == 0 || m.Cores < 1 || m.Uptime <= 0 {
		t.Fatal("invalid live metrics")
	}
}
