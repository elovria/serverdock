package core

import (
	"bufio"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"slices"
	"sync"
	"time"

	"github.com/google/uuid"
)

// Trend files contain only timestamps and four measurements. One sample per
// minute is retained for 30 days; no SSH names, paths, commands or secrets.
type Point struct {
	At       int64   `json:"at"`
	CPU      float64 `json:"cpu"`
	Memory   float64 `json:"memory"`
	Download float64 `json:"down"`
	Upload   float64 `json:"up"`
}

func PointOf(m Metrics) Point {
	return Point{m.Timestamp.UnixMilli(), m.CPUUsage, float64(m.MemUsed) / float64(max(1, m.MemTotal)), m.Download, m.Upload}
}

type History struct {
	dir  string
	mu   sync.Mutex
	last map[string]int64
}

func NewHistory(s *Store) *History {
	return &History{dir: filepath.Join(s.dir, "history"), last: make(map[string]int64)}
}
func (h *History) path(server string) (string, error) {
	if _, err := uuid.Parse(server); err != nil || filepath.Base(server) != server {
		return "", ErrChanged
	}
	return filepath.Join(h.dir, server), nil
}
func daily(t time.Time) string { return t.UTC().Format(time.DateOnly) + ".jsonl" }

func (h *History) Append(id string, m Metrics) error {
	h.mu.Lock()
	defer h.mu.Unlock()
	dir, err := h.path(id)
	if err != nil {
		return err
	}
	minute := m.Timestamp.Unix() / 60
	if last, ok := h.last[id]; ok && last == minute {
		return nil
	}
	if err = os.MkdirAll(dir, 0700); err != nil {
		return err
	}
	if last, ok := h.last[id]; !ok || minute/1440 != last/1440 {
		if err = prune(dir, m.Timestamp); err != nil {
			return err
		}
	}
	f, err := os.OpenFile(filepath.Join(dir, daily(m.Timestamp)), os.O_APPEND|os.O_CREATE|os.O_WRONLY, 0600)
	if err != nil {
		return err
	}
	err = json.NewEncoder(f).Encode(PointOf(m))
	closed := f.Close()
	if err != nil {
		return err
	}
	if closed == nil {
		h.last[id] = minute
	}
	return closed
}
func prune(dir string, now time.Time) error {
	entries, err := os.ReadDir(dir)
	if err != nil {
		return err
	}
	oldest := daily(now.Add(-30 * 24 * time.Hour))
	for _, e := range entries {
		if !e.Type().IsRegular() || e.Name() >= oldest {
			continue
		}
		if _, err := time.Parse(time.DateOnly+".jsonl", e.Name()); err == nil {
			if err = os.Remove(filepath.Join(dir, e.Name())); err != nil && !errors.Is(err, os.ErrNotExist) {
				return err
			}
		}
	}
	return nil
}
func (h *History) Points(id string, from, to time.Time) ([]Point, error) {
	h.mu.Lock()
	defer h.mu.Unlock()
	dir, err := h.path(id)
	if err != nil {
		return nil, err
	}
	if to.Before(from) || to.Sub(from) > 30*24*time.Hour {
		return nil, fmt.Errorf("Invalid time range")
	}
	collected := make(map[int64]Point)
	for day := from.UTC().Truncate(24 * time.Hour); !day.After(to); day = day.Add(24 * time.Hour) {
		file, err := os.Open(filepath.Join(dir, daily(day)))
		if errors.Is(err, os.ErrNotExist) {
			continue
		}
		if err != nil {
			return nil, err
		}
		scanner := bufio.NewScanner(file)
		for scanner.Scan() {
			var v Point
			if json.Unmarshal(scanner.Bytes(), &v) != nil || v.At < from.UnixMilli() || v.At > to.UnixMilli() {
				continue
			}
			collected[v.At/60000] = v
		}
		file.Close()
		if err := scanner.Err(); err != nil {
			return nil, err
		}
	}
	out := make([]Point, 0, len(collected))
	for _, p := range collected {
		out = append(out, p)
	}
	slices.SortFunc(out, func(a, b Point) int { return int(a.At - b.At) })
	return out, nil
}

// Delete only files with a recognized daily name inside this profile's directory.
func (h *History) Forget(id string) error {
	h.mu.Lock()
	defer h.mu.Unlock()
	dir, err := h.path(id)
	if err != nil {
		return err
	}
	delete(h.last, id)
	info, err := os.Lstat(dir)
	if errors.Is(err, os.ErrNotExist) {
		return nil
	}
	if err != nil {
		return err
	}
	if !info.IsDir() {
		return errors.New("Unexpected history location")
	}
	if err = prune(dir, time.Date(9999, 12, 31, 0, 0, 0, 0, time.UTC)); err != nil {
		return err
	}
	return os.Remove(dir)
}
