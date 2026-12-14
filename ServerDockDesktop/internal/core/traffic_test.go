package core

import (
	"context"
	"errors"
	"fmt"
	"io"
	"net/http"
	"strings"
	"testing"
	"time"
)

type mockHTTP func(*http.Request) (*http.Response, error)

func (f mockHTTP) RoundTrip(r *http.Request) (*http.Response, error) { return f(r) }
func reply(body string) (*http.Response, error) {
	return &http.Response{StatusCode: 200, Body: io.NopCloser(strings.NewReader(body)), Header: make(http.Header)}, nil
}

func TestTrafficAPIs(t *testing.T) {
	now := time.Date(2026, 12, 14, 13, 30, 0, 0, time.UTC)
	for _, test := range []struct {
		name        string
		used, limit uint64
	}{
		{"Vultr", 60, 2_000_000_000}, {"Hetzner Cloud", 88, 999}, {"BandwagonHost", 90, 300}, {"AWS Lightsail", 52, 3_000_000_000},
	} {
		t.Run(test.name, func(t *testing.T) {
			p := Profile{Server: Server{Instance: "instance1", Provider: test.name, Region: "ap-southeast-1"}, Secrets: Secrets{Token: "mock-token", AccessID: "sample", SessionToken: "session"}}
			transport := mockHTTP(func(r *http.Request) (*http.Response, error) {
				if r.URL.Scheme != "https" {
					t.Fatal("non HTTPS request")
				}
				switch r.Host {
				case "api.vultr.com":
					if r.Header.Get("Authorization") != "Bearer mock-token" {
						t.Fatal("missing authorization")
					}
					if strings.HasSuffix(r.URL.Path, "/bandwidth") {
						if r.URL.Query().Get("date_range") != "32" {
							t.Fatal("wrong date range")
						}
						return reply(`{"bandwidth":{"2026-11-30":{"incoming_bytes":1,"outgoing_bytes":555},"2026-12-01":{"incoming_bytes":2,"outgoing_bytes":10},"2026-12-14":{"incoming_bytes":2,"outgoing_bytes":50},"2026-12-15":{"incoming_bytes":1,"outgoing_bytes":870}}}`)
					}
					return reply(`{"instance":{"allowed_bandwidth":2}}`)
				case "api.hetzner.cloud":
					return reply(`{"server":{"ingoing_traffic":14,"outgoing_traffic":88,"included_traffic":999}}`)
				case "api.64clouds.com":
					if r.URL.Query().Get("api_key") != "mock-token" || r.URL.Query().Get("veid") != "instance1" {
						t.Fatal("missing key")
					}
					return reply(`{"error":0,"data_counter":"90","plan_monthly_data":300,"data_next_reset":"1798761600"}`)
				case "lightsail.ap-southeast-1.amazonaws.com":
					if r.Method != "POST" || !strings.HasPrefix(r.Header.Get("Authorization"), "AWS4-HMAC-SHA256 ") || r.Header.Get("X-Amz-Security-Token") != "session" {
						t.Fatal("invalid signed request")
					}
					switch r.Header.Get("X-Amz-Target") {
					case "Lightsail_20161128.GetInstance":
						return reply(`{"instance":{"bundleId":"tiny"}}`)
					case "Lightsail_20161128.GetBundles":
						return reply(`{"bundles":[{"bundleId":"tiny","transferPerMonthInGb":3}]}`)
					case "Lightsail_20161128.GetInstanceMetricData":
						data, _ := io.ReadAll(r.Body)
						sum := 22
						if strings.Contains(string(data), "NetworkOut") {
							sum = 30
						}
						return reply(fmt.Sprintf(`{"metricData":[{"timestamp":%d,"sum":%d}]}`, now.Unix()-3600, sum))
					}
				}
				t.Fatal("unexpected API")
				return nil, nil
			})
			result, err := monthly(context.Background(), p, now, transport)
			if err != nil || result.Used != test.used || result.Limit == nil || *result.Limit != test.limit || *result.Remaining != test.limit-test.used {
				t.Fatal(result, err)
			}
			if result.NextReset.Year() != 2027 || result.NextReset.Month() != 1 || result.NextReset.Day() != 1 {
				t.Fatal("bad next reset")
			}
		})
	}
}

func TestMissingTrafficAndRedaction(t *testing.T) {
	p := Profile{Server: Server{Provider: "Hetzner Cloud", Instance: "100"}, Secrets: Secrets{Token: "fixture-only-token"}}
	for _, value := range []string{"null", "0"} {
		r, err := monthly(context.Background(), p, time.Now(), mockHTTP(func(*http.Request) (*http.Response, error) {
			return reply(`{"server":{"outgoing_traffic":` + value + `}}`)
		}))
		if value == "null" && !errors.Is(err, noTraffic) {
			t.Fatal("null treated as zero")
		}
		if value == "0" && (err != nil || r.Used != 0) {
			t.Fatal("known zero rejected")
		}
	}
	p.Provider = "BandwagonHost"
	_, err := monthly(context.Background(), p, time.Now(), mockHTTP(func(r *http.Request) (*http.Response, error) { return nil, errors.New(r.URL.String()) }))
	if err == nil || strings.Contains(err.Error(), p.Secrets.Token) {
		t.Fatal("request or token leaked into error")
	}
}
