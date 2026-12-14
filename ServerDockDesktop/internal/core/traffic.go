package core

import (
	"bytes"
	"context"
	"crypto/sha256"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"math"
	"net/http"
	"net/url"
	"regexp"
	"strconv"
	"strings"
	"time"

	"github.com/aws/aws-sdk-go-v2/aws"
	v4 "github.com/aws/aws-sdk-go-v2/aws/signer/v4"
)

type Traffic struct {
	Used            uint64    `json:"used"`
	Limit           *uint64   `json:"limit,omitempty"`
	Remaining       *uint64   `json:"remaining,omitempty"`
	UsagePercentage *float64  `json:"usagePercentage,omitempty"`
	Inbound         *uint64   `json:"inbound,omitempty"`
	Outbound        *uint64   `json:"outbound,omitempty"`
	NextReset       time.Time `json:"nextReset"`
	LastUpdated     time.Time `json:"lastUpdated"`
	QuotaSource     string    `json:"quotaSource"`
}

var noTraffic = errors.New("No metered transfer data for this month")
var badResponse = errors.New("The cloud provider returned invalid transfer data")

func Monthly(ctx context.Context, p Profile) (Traffic, error) {
	return monthly(ctx, p, time.Now().UTC(), http.DefaultTransport)
}
func monthly(ctx context.Context, p Profile, now time.Time, transport http.RoundTripper) (Traffic, error) {
	if !p.SupportsTraffic() {
		return Traffic{}, errors.New("This provider does not offer a supported transfer API")
	}
	if p.Instance == "" || p.Secrets.Token == "" {
		return Traffic{}, errors.New("Add the instance ID and read-only cloud credentials in Servers")
	}
	now = now.UTC()
	start := time.Date(now.Year(), now.Month(), 1, 0, 0, 0, 0, time.UTC)
	t := Traffic{NextReset: start.AddDate(0, 1, 0), LastUpdated: now, QuotaSource: "unknown"}
	client := &http.Client{Timeout: 20 * time.Second, Transport: transport, CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }}
	request := func(req *http.Request, into any) error {
		resp, err := client.Do(req)
		// The KiwiVM endpoint uses query parameters for authentication. Never log
		// raw URLs, request body, provider response text or connection errors.
		if err != nil {
			if ctx.Err() != nil {
				return ctx.Err()
			}
			return errors.New("Cloud request failed. Check your network and provider settings.")
		}
		defer resp.Body.Close()
		if resp.StatusCode != 200 {
			return fmt.Errorf("Cloud provider returned HTTP %d", resp.StatusCode)
		}
		data, err := io.ReadAll(io.LimitReader(resp.Body, 4<<20))
		if err != nil || json.Unmarshal(data, into) != nil {
			return badResponse
		}
		return nil
	}
	get := func(address string, into any) error {
		req, err := http.NewRequestWithContext(ctx, "GET", address, nil)
		if err != nil {
			return badResponse
		}
		if p.Provider != "BandwagonHost" {
			req.Header.Set("Authorization", "Bearer "+p.Secrets.Token)
		}
		return request(req, into)
	}
	id := url.PathEscape(p.Instance)
	switch p.Provider {
	case "BandwagonHost":
		params := url.Values{"veid": {p.Instance}, "api_key": {p.Secrets.Token}}
		var v struct {
			Error json.RawMessage `json:"error"`
			Used  json.RawMessage `json:"data_counter"`
			Limit json.RawMessage `json:"plan_monthly_data"`
			Reset json.RawMessage `json:"data_next_reset"`
		}
		if err := get("https://api.64clouds.com/v1/getServiceInfo?"+params.Encode(), &v); err != nil {
			return t, err
		}
		if len(v.Error) > 0 && strings.Trim(string(v.Error), "\"") != "0" {
			return t, errors.New("KiwiVM rejected the request. Verify the VEID and API key.")
		}
		parse := func(v json.RawMessage) (uint64, error) {
			return strconv.ParseUint(strings.Trim(string(v), "\""), 10, 64)
		}
		used, e1 := parse(v.Used)
		limit, e2 := parse(v.Limit)
		reset, e3 := parse(v.Reset)
		if e1 != nil || e2 != nil || e3 != nil || reset == 0 || reset > 253402300799 {
			return t, badResponse
		}
		t.Used = used
		t.Limit = &limit
		t.QuotaSource = "provider"
		t.NextReset = time.Unix(int64(reset), 0).UTC()
	case "Hetzner Cloud":
		var v struct {
			Server struct {
				Out   *uint64 `json:"outgoing_traffic"`
				In    *uint64 `json:"ingoing_traffic"`
				Limit *uint64 `json:"included_traffic"`
			} `json:"server"`
		}
		if err := get("https://api.hetzner.cloud/v1/servers/"+id, &v); err != nil {
			return t, err
		}
		if v.Server.Out == nil {
			return t, noTraffic
		}
		t.Used = *v.Server.Out
		t.Inbound = v.Server.In
		t.Outbound = v.Server.Out
		t.Limit = v.Server.Limit
		if t.Limit != nil {
			t.QuotaSource = "provider"
		}
	case "Vultr":
		base := "https://api.vultr.com/v2/instances/" + id
		var v struct {
			Instance struct {
				GB float64 `json:"allowed_bandwidth"`
			} `json:"instance"`
		}
		if err := get(base, &v); err != nil {
			return t, err
		}
		var records struct {
			Bandwidth map[string]struct {
				In  *uint64 `json:"incoming_bytes"`
				Out *uint64 `json:"outgoing_bytes"`
			} `json:"bandwidth"`
		}
		if err := get(base+"/bandwidth?date_range=32", &records); err != nil {
			return t, err
		}
		var in, out uint64
		found := false
		for day, x := range records.Bandwidth {
			stamp, err := time.Parse("2006-01-02", day)
			if err != nil || stamp.Before(start) || stamp.After(now) {
				continue
			}
			if x.In == nil || x.Out == nil || math.MaxUint64-in < *x.In || math.MaxUint64-out < *x.Out {
				return t, badResponse
			}
			in += *x.In
			out += *x.Out
			found = true
		}
		if !found {
			return t, noTraffic
		}
		t.Inbound = &in
		t.Outbound = &out
		t.Used = out
		if t.Limit = bytesGB(v.Instance.GB); t.Limit != nil {
			t.QuotaSource = "instance_plan"
		}
	case "AWS Lightsail":
		if !awsRegion.MatchString(p.Region) || p.Secrets.AccessID == "" {
			return t, errors.New("Supply a Lightsail region and access key ID")
		}
		call := func(action string, body map[string]any, into any) error {
			data, err := json.Marshal(body)
			if err != nil {
				return badResponse
			}
			req, err := http.NewRequestWithContext(ctx, "POST", "https://lightsail."+p.Region+".amazonaws.com/", bytes.NewReader(data))
			if err != nil {
				return badResponse
			}
			req.Header.Set("Content-Type", "application/x-amz-json-1.1")
			req.Header.Set("X-Amz-Target", "Lightsail_20161128."+action)
			credentials := aws.Credentials{AccessKeyID: p.Secrets.AccessID, SecretAccessKey: p.Secrets.Token, SessionToken: p.Secrets.SessionToken}
			if err := v4.NewSigner().SignHTTP(ctx, credentials, req, fmt.Sprintf("%x", sha256.Sum256(data)), "lightsail", p.Region, now); err != nil {
				return errors.New("Could not sign the Lightsail request")
			}
			return request(req, into)
		}
		sums := [2]uint64{}
		for i, metric := range []string{"NetworkIn", "NetworkOut"} {
			var result struct {
				MetricData []struct {
					Timestamp float64
					Sum       *float64
				}
			}
			err := call("GetInstanceMetricData", map[string]any{"instanceName": p.Instance, "metricName": metric, "startTime": start.Unix(), "endTime": now.Unix(), "period": 3600, "statistics": []string{"Sum"}, "unit": "Bytes"}, &result)
			if err != nil {
				return t, err
			}
			count := 0
			for _, point := range result.MetricData {
				if point.Timestamp < float64(start.Unix()) || point.Timestamp > float64(now.Unix()) || point.Sum == nil {
					continue
				}
				if *point.Sum < 0 || *point.Sum >= float64(math.MaxUint64-sums[i]) {
					return t, badResponse
				}
				sums[i] += uint64(math.Round(*point.Sum))
				count++
			}
			if count == 0 {
				return t, noTraffic
			}
		}
		if math.MaxUint64-sums[0] < sums[1] {
			return t, badResponse
		}
		t.Inbound = &sums[0]
		t.Outbound = &sums[1]
		t.Used = sums[0] + sums[1]
		if p.QuotaGB <= 0 {
			var instance struct{ Instance struct{ BundleID string } }
			if err := call("GetInstance", map[string]any{"instanceName": p.Instance}, &instance); err != nil {
				return t, err
			}
			if id := instance.Instance.BundleID; id != "" {
				var plans struct {
					Bundles []struct {
						BundleID             string
						TransferPerMonthInGB float64
					}
				}
				if err := call("GetBundles", map[string]any{}, &plans); err != nil {
					return t, err
				}
				for _, plan := range plans.Bundles {
					if plan.BundleID == id {
						t.Limit = bytesGB(plan.TransferPerMonthInGB)
						if t.Limit != nil {
							t.QuotaSource = "bundle"
						}
						break
					}
				}
			}
		}
	}
	if override := bytesGB(p.QuotaGB); override != nil {
		t.Limit = override
		t.QuotaSource = "override"
	}
	if t.Limit != nil && *t.Limit > 0 {
		remaining := *t.Limit - min(*t.Limit, t.Used)
		fraction := min(1, float64(t.Used)/float64(*t.Limit))
		t.Remaining = &remaining
		t.UsagePercentage = &fraction
	}
	return t, nil
}

var awsRegion = regexp.MustCompile(`^[a-z]{2}(-[a-z0-9]+)+-[0-9]+$`)

func bytesGB(gb float64) *uint64 {
	if gb <= 0 || gb > 1e9 || math.IsNaN(gb) {
		return nil
	}
	n := uint64(gb * 1e9)
	return &n
}
