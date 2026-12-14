package core

import (
	"context"
	"errors"
	"strconv"
	"strings"
)

// Use fixed read-only commands. Process arguments and environment variables can
// contain credentials, so the process table deliberately reads only "comm".
const processCommand = "LC_ALL=C ps -eo pid=,user=,pcpu=,pmem=,comm= --sort=-pcpu\n"
const serviceCommand = "LC_ALL=C SYSTEMD_COLORS=0 systemctl list-units --type=service --all --no-legend --no-pager --plain --full\n"

type Process struct {
	PID    int     `json:"pid"`
	User   string  `json:"user"`
	CPU    float64 `json:"cpu"`
	Memory float64 `json:"memory"`
	Name   string  `json:"name"`
}
type Service struct {
	Unit        string `json:"unit"`
	Active      string `json:"active"`
	State       string `json:"state"`
	Description string `json:"description"`
}

type Inventory struct {
	Processes []Process `json:"processes"`
	Services  []Service `json:"services"`
	Limited   bool      `json:"limited"`
}

func ReadInventory(ctx context.Context, p Profile, kind string) (Inventory, error) {
	var command, failure string
	switch kind {
	case "processes":
		command = processCommand
		failure = "Cannot read processes. Check whether ps from procps is installed."
	case "services":
		command = serviceCommand
		failure = "Cannot list services. The server must be running systemd."
	default:
		return Inventory{}, errors.New("Unknown inventory request")
	}
	c, err := Dial(ctx, p)
	if err != nil {
		return Inventory{}, err
	}
	defer c.Close()
	res, err := Run(ctx, c, command)
	if err != nil {
		return Inventory{}, err
	}
	if res.ExitCode != 0 {
		return Inventory{}, errors.New(failure)
	}
	if res.Truncated {
		res.Stdout = res.Stdout[:strings.LastIndex(res.Stdout, "\n")+1]
	}
	return parseInventory(kind, res.Stdout, res.Truncated), nil
}

func parseInventory(kind, text string, partial bool) Inventory {
	rows := Inventory{Processes: []Process{}, Services: []Service{}, Limited: partial}
	for line := range strings.SplitSeq(text, "\n") {
		fields := strings.Fields(line)
		if len(fields) < 4 {
			continue
		}
		if len(rows.Processes)+len(rows.Services) >= 2000 {
			rows.Limited = true
			break
		}
		if kind == "services" {
			if !strings.HasSuffix(fields[0], ".service") {
				continue
			}
			rows.Services = append(rows.Services, Service{fields[0], fields[2], fields[3], strings.Join(fields[4:], " ")})
		} else if len(fields) >= 5 {
			pid, e1 := strconv.Atoi(fields[0])
			cpu, e2 := strconv.ParseFloat(fields[2], 64)
			mem, e3 := strconv.ParseFloat(fields[3], 64)
			if e1 == nil && e2 == nil && e3 == nil && pid > 0 && cpu >= 0 && cpu <= 1e8 && mem >= 0 && mem <= 1e8 {
				rows.Processes = append(rows.Processes, Process{pid, fields[1], cpu, mem, strings.Join(fields[4:], " ")})
			}
		}
	}
	return rows
}
