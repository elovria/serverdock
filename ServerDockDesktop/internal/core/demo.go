package core

import (
	"math"
	"path"
	"time"
)

// Offline examples never enter the profile store, SSH client or system keyring.
func DemoServers() []Server {
	return []Server{
		{ID: "00000000-0000-4000-8000-000000000001", Revision: "demo-web", Name: "Demo VPS", Host: "203.0.113.10", Port: 22, Username: "demo", Provider: "AWS Lightsail", Authentication: "key", HasCloudSecret: true},
		{ID: "00000000-0000-4000-8000-000000000002", Revision: "demo-backup", Name: "Backup", Host: "198.51.100.20", Port: 22, Username: "demo", Provider: "Vultr", Authentication: "key", HasCloudSecret: true},
	}
}
func DemoMetrics(server Server, at time.Time) Metrics {
	phase := float64(at.Unix()) / 3100
	if server.Revision == "demo-backup" {
		phase += 1.4
	}
	wave := phase + .13*math.Sin(phase*2.6) + .023*math.Sin(phase*9.1)
	cpu := .16 + .045*math.Sin(phase*1.5) + .022*math.Sin(wave*23) + .014*math.Cos(phase*46.3) + (.21+.09*math.Sin(phase*.18))*math.Pow(math.Max(0, math.Cos(wave*3.1)), 12)
	mem := .46 + .04*math.Sin(phase*.9) + .008*math.Sin(wave*11) + .01*math.Cos(phase*.075)
	disk := uint64(15_720_000_000)
	if server.Revision == "demo-backup" {
		disk = 29_210_000_000
	}
	return Metrics{Timestamp: at.UTC(), CPUUsage: cpu, CPUUser: cpu * .72, CPUSystem: cpu * .28, Cores: 4, MemTotal: 4 << 30, MemUsed: uint64(mem * (4 << 30)), MemFree: (4 << 30) - uint64(mem*(4<<30)),
		SwapTotal: 1 << 30, SwapUsed: 32 << 20, DiskUsed: disk, DiskTotal: 50_000_000_000,
		Download: 2_900_000 + 1_200_000*math.Sin(wave*1.3) + 400_000*math.Cos(phase*9.3) + 240_000*math.Sin(phase*.03), Upload: 600_000 + 350_000*math.Cos(wave*3) + 60_000*math.Sin(phase*12.5),
		Received: 259_610_000_000, Sent: 124_000_000_000, Network: "eth0",
		Load1: .63, Load5: .45, Load15: .32, Uptime: 17*86400 + 4*3600, OS: "Ubuntu 24.04 LTS"}
}
func DemoTraffic(server Server) Traffic {
	now := time.Now().UTC()
	used := uint64(422_480_000_000)
	if server.Revision == "demo-backup" {
		used = 168_340_000_000
	}
	limit := uint64(1_000_000_000_000)
	remaining := limit - used
	fraction := float64(used) / float64(limit)
	in := used / 3
	out := used - in
	if server.Provider == "Vultr" {
		out = used
	}
	return Traffic{Used: used, Limit: &limit, Remaining: &remaining, UsagePercentage: &fraction, Inbound: &in, Outbound: &out, NextReset: time.Date(now.Year(), now.Month()+1, 1, 0, 0, 0, 0, time.UTC), LastUpdated: now, QuotaSource: "demo"}
}
func DemoListing(dir string) Listing {
	if dir == "" || dir == "." {
		dir = "/home/demo"
	}
	list := Listing{Path: path.Clean(dir), Entries: []Entry{}}
	add := func(name string, size int64) {
		kind := "file"
		if size < 0 {
			kind = "directory"
			size = 0
		}
		list.Entries = append(list.Entries, Entry{Name: name, Path: path.Join(list.Path, name), Size: size, Kind: kind, ModifiedAt: time.Now().Add(-time.Duration(1+len(list.Entries)*3) * time.Hour).UTC()})
	}
	switch list.Path {
	case "/":
		add("home", -1)
	case "/home":
		add("demo", -1)
	case "/home/demo":
		add("backups", -1)
		add("logs", -1)
		add("www", -1)
		add(".profile", 817)
		add("compose.yaml", 3241)
		add("README.md", 862)
		add("site.tar.gz", 15_813_447)
	case "/home/demo/backups":
		add("database.tar.gz", 37_381_210)
	case "/home/demo/www":
		add("assets", -1)
		add("index.html", 22480)
	case "/home/demo/logs":
		add("access.log", 63215)
		add("error.log", 0)
	}
	return list
}

func DemoInventory() Inventory {
	return Inventory{
		Processes: []Process{{1812, "www-data", 8.3, 2.1, "nginx"}, {715, "postgres", 6.4, 13.5, "postgres"}, {903, "demo", 3.7, 7.1, "node"}, {1420, "redis", 2.6, 4.2, "redis-server"}, {667, "root", 1.1, 1.8, "dockerd"}, {611, "root", 0.3, 0.1, "sshd"}, {1, "root", 0.1, 0.2, "systemd"}},
		Services:  []Service{{"docker.service", "active", "running", "Docker Application Container Engine"}, {"nginx.service", "active", "running", "Web server"}, {"postgresql.service", "active", "exited", "PostgreSQL RDBMS"}, {"redis-server.service", "active", "running", "In-memory data store"}, {"ssh.service", "active", "running", "OpenBSD Secure Shell server"}, {"cron.service", "active", "running", "Regular background program processing daemon"}, {"unattended-upgrades.service", "inactive", "dead", "Unattended upgrades"}},
	}
}
