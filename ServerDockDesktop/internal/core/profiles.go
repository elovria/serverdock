// Package core implements ServerDock's SSH, SFTP and monitoring operations.
// The GUI and the headless CLI use the same profiles, pins and credentials.
package core

import (
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"net"
	"os"
	"path/filepath"
	"slices"
	"strconv"
	"strings"
	"sync"
	"unicode"

	"github.com/gofrs/flock"
	"github.com/google/uuid"
	"github.com/zalando/go-keyring"
)

const Version = "1.6.0-preview.1"
const keyringService = "io.github.elovria.ServerDock"

type Server struct {
	ID             string  `json:"id"`
	Revision       string  `json:"revision"`
	Name           string  `json:"name"`
	Host           string  `json:"host"`
	Port           int     `json:"port"`
	Username       string  `json:"username"`
	Authentication string  `json:"authentication"`
	KeyFile        string  `json:"keyFile,omitempty"`
	Fingerprint    string  `json:"fingerprint"`
	Provider       string  `json:"provider"`
	Instance       string  `json:"instance,omitempty"`
	Region         string  `json:"region,omitempty"`
	QuotaGB        float64 `json:"quotaGB,omitempty"`
	SessionOnly    bool    `json:"sessionOnly,omitempty"`
	HasLoginSecret bool    `json:"hasLoginSecret"`
	HasCloudSecret bool    `json:"hasCloudSecret"`
}

func (s Server) Address() string { return net.JoinHostPort(s.Host, strconv.Itoa(s.Port)) }
func (s Server) SupportsTraffic() bool {
	switch s.Provider {
	case "BandwagonHost", "Vultr", "Hetzner Cloud", "AWS Lightsail":
		return true
	}
	return false
}
func (s Server) sameLogin(other Server) bool {
	return s.Host == other.Host && s.Port == other.Port && s.Username == other.Username && s.Fingerprint == other.Fingerprint && s.Authentication == other.Authentication && s.KeyFile == other.KeyFile
}
func (s Server) sameCloud(other Server) bool {
	return s.Provider == other.Provider && s.Instance == other.Instance && s.Region == other.Region
}

type Secrets struct {
	Password     string `json:"password,omitempty"`
	Token        string `json:"token,omitempty"`
	AccessID     string `json:"accessID,omitempty"`
	SessionToken string `json:"sessionToken,omitempty"`
}
type Draft struct {
	Server     Server  `json:"server"`
	Secrets    Secrets `json:"secrets"`
	ClearLogin bool    `json:"clearLogin"`
	ClearCloud bool    `json:"clearCloud"`
}
type Profile struct {
	Server
	Secrets Secrets `json:"-"`
}

type document struct {
	Version int      `json:"version"`
	Servers []Server `json:"servers"`
}
type Vault interface {
	Get(string) (string, error)
	Set(string, string) error
	Delete(string) error
}
type SystemVault struct{}

func (SystemVault) Get(id string) (string, error) { return keyring.Get(keyringService, id) }
func (SystemVault) Set(id, val string) error      { return keyring.Set(keyringService, id, val) }
func (SystemVault) Delete(id string) error        { return keyring.Delete(keyringService, id) }

type Store struct {
	dir       string
	vault     Vault
	mu        sync.Mutex
	transient map[string]Secrets
}

func OpenStore() (*Store, error) {
	dir, err := os.UserConfigDir()
	if err != nil {
		return nil, err
	}
	return NewStore(filepath.Join(dir, "ServerDock"), SystemVault{}), nil
}
func NewStore(dir string, v Vault) *Store {
	return &Store{dir: dir, vault: v, transient: make(map[string]Secrets)}
}
func (s *Store) Path() string { return filepath.Join(s.dir, "servers.json") }
func (s *Store) List() ([]Server, error) {
	b, err := os.ReadFile(s.Path())
	if errors.Is(err, os.ErrNotExist) {
		return []Server{}, nil
	}
	if err != nil {
		return nil, err
	}
	var d document
	if err = json.Unmarshal(b, &d); err != nil || d.Version != 1 || d.Servers == nil {
		return nil, errors.New("Unreadable ServerDock configuration. The file has not been changed.")
	}
	seen := make(map[string]bool)
	for _, server := range d.Servers {
		if uuid.Validate(server.ID) != nil || uuid.Validate(server.Revision) != nil || seen[server.ID] {
			return nil, errors.New("Invalid server identifier in configuration")
		}
		seen[server.ID] = true
		if _, err := Normalize(server); err != nil {
			return nil, fmt.Errorf("Invalid profile %q: %w", server.Name, err)
		}
	}
	return d.Servers, nil
}

func cleanField(v string) bool { return !strings.ContainsFunc(v, unicode.IsControl) }
func validHost(v string) bool {
	if v == "" || len(v) > 253 || strings.ContainsAny(v, "/@\\?#") || strings.ContainsFunc(v, unicode.IsSpace) || !cleanField(v) {
		return false
	}
	if net.ParseIP(v) != nil {
		return true
	}
	for _, part := range strings.Split(strings.TrimSuffix(v, "."), ".") {
		if len(part) == 0 || len(part) > 63 || part[0] == '-' || part[len(part)-1] == '-' {
			return false
		}
		for _, r := range part {
			if !(r >= 'a' && r <= 'z' || r >= 'A' && r <= 'Z' || r >= '0' && r <= '9' || r == '-' || r == '_') {
				return false
			}
		}
	}
	return true
}

func Normalize(in Server) (Server, error) {
	s := in
	s.Host = strings.ToLower(strings.TrimSpace(s.Host))
	if strings.HasPrefix(s.Host, "[") && strings.HasSuffix(s.Host, "]") {
		s.Host = s.Host[1 : len(s.Host)-1]
	}
	if !validHost(s.Host) || s.Port < 1 || s.Port > 65535 {
		return s, errors.New("Enter an SSH hostname or IP address and a port from 1 to 65535")
	}
	s.Name = strings.TrimSpace(s.Name)
	s.Username = strings.TrimSpace(s.Username)
	if s.Name == "" || !cleanField(s.Name) || len(s.Name) > 256 {
		return s, errors.New("Enter a server name")
	}
	if s.Username == "" || len(s.Username) > 255 || !cleanField(s.Username) || strings.ContainsFunc(s.Username, unicode.IsSpace) {
		return s, errors.New("Enter an SSH username")
	}
	switch s.Authentication {
	case "password":
		s.KeyFile = ""
	case "key":
		if !filepath.IsAbs(s.KeyFile) || !cleanField(s.KeyFile) {
			return s, errors.New("Choose a local private key file")
		}
	default:
		return s, errors.New("Choose a password or a private key")
	}
	if s.Fingerprint != "" {
		hash, err := base64.RawStdEncoding.DecodeString(strings.TrimPrefix(s.Fingerprint, "SHA256:"))
		if err != nil || len(hash) != 32 || !strings.HasPrefix(s.Fingerprint, "SHA256:") {
			return s, errors.New("Invalid SSH fingerprint")
		}
	}
	if s.Provider == "" {
		s.Provider = "Generic Linux"
	}
	switch s.Provider {
	case "Generic Linux", "DigitalOcean", "Alibaba Cloud", "Tencent Cloud", "Oracle Cloud", "Vultr", "Hetzner Cloud", "BandwagonHost", "AWS Lightsail":
	default:
		return s, errors.New("Unknown cloud provider")
	}
	s.Region = strings.TrimSpace(s.Region)
	s.Instance = strings.TrimSpace(s.Instance)
	if !s.SupportsTraffic() {
		s.Region = ""
		s.Instance = ""
		s.QuotaGB = 0
	}
	if s.Provider != "AWS Lightsail" {
		s.Region = ""
	}
	if !cleanField(s.Region) || !cleanField(s.Instance) || s.QuotaGB < 0 || s.QuotaGB > 1e9 {
		return s, errors.New("Invalid traffic settings")
	}
	return s, nil
}

var ErrChanged = errors.New("The selected server changed. Reload it before continuing.")
var ErrUntrusted = errors.New("Verify and trust this SSH host key first")
var ErrHostMismatch = errors.New("SSH host key changed. Connection blocked. Verify the new fingerprint independently.")

func Find(servers []Server, id string) (Server, error) {
	for _, s := range servers {
		if s.ID == id {
			return s, nil
		}
	}
	return Server{}, ErrChanged
}
func (s *Store) getSecrets(server Server) (Secrets, error) {
	var secret Secrets
	if !server.HasLoginSecret && !server.HasCloudSecret {
		return secret, nil
	}
	if server.SessionOnly {
		s.mu.Lock()
		value, ok := s.transient[server.Revision]
		s.mu.Unlock()
		if !ok {
			return secret, errors.New("This profile uses a session-only secret. Re-enter it in the app or save it in your system keyring.")
		}
		return value, nil
	}
	value, err := s.vault.Get(server.Revision)
	if err != nil || json.Unmarshal([]byte(value), &secret) != nil {
		return secret, errors.New("Cannot read the system keyring. Unlock it or replace the saved credential.")
	}
	return secret, nil
}

func (s *Store) check(server Server) error {
	list, err := s.List()
	if err != nil {
		return err
	}
	current, err := Find(list, server.ID)
	if err != nil || current != server {
		return ErrChanged
	}
	return nil
}
func (s *Store) Resolve(server Server) (Profile, error) {
	if err := s.check(server); err != nil {
		return Profile{}, err
	}
	secret, err := s.getSecrets(server)
	return Profile{Server: server, Secrets: secret}, err
}

// Prepare builds a candidate without touching disk or the credential store.
// Credentials must never follow a change in account, server identity or provider.
func (s *Store) Prepare(d Draft) (Profile, error) {
	server, err := Normalize(d.Server)
	if err != nil {
		return Profile{}, err
	}
	if server.Fingerprint == "" {
		return Profile{}, ErrUntrusted
	}
	secret := d.Secrets
	if d.ClearLogin {
		secret.Password = ""
	}
	if !server.SupportsTraffic() || d.ClearCloud {
		secret.Token = ""
		secret.AccessID = ""
		secret.SessionToken = ""
	}
	if server.ID != "" {
		list, err := s.List()
		if err != nil {
			return Profile{}, err
		}
		prev, err := Find(list, server.ID)
		if err != nil || prev.Revision != server.Revision {
			return Profile{}, ErrChanged
		}
		reuseLogin := !d.ClearLogin && prev.HasLoginSecret && server.sameLogin(prev) && secret.Password == ""
		reuseCloud := !d.ClearCloud && prev.HasCloudSecret && server.sameCloud(prev) && secret.Token == ""
		if reuseLogin || reuseCloud {
			old, err := s.getSecrets(prev)
			if err != nil {
				return Profile{}, err
			}
			if reuseLogin {
				secret.Password = old.Password
			}
			if reuseCloud {
				secret.AccessID = old.AccessID
				secret.Token = old.Token
				secret.SessionToken = old.SessionToken
			}
		}
	} else {
		server.Revision = ""
	}
	if server.Authentication == "password" && secret.Password == "" {
		return Profile{}, errors.New("Enter the SSH password for this account")
	}
	if secret.Token == "" {
		secret.AccessID = ""
		secret.SessionToken = ""
	}
	if server.Provider != "AWS Lightsail" {
		secret.AccessID = ""
		secret.SessionToken = ""
	}
	if secret.Token != "" && (server.Instance == "" || server.Provider == "AWS Lightsail" && (server.Region == "" || secret.AccessID == "")) {
		return Profile{}, errors.New("Complete the cloud instance and API settings, or leave them empty for SSH only")
	}
	server.HasLoginSecret = secret.Password != ""
	server.HasCloudSecret = secret.Token != ""
	if !server.HasLoginSecret && !server.HasCloudSecret {
		server.SessionOnly = false
	}
	return Profile{Server: server, Secrets: secret}, nil
}

func (s *Store) write(servers []Server) error {
	data, err := json.MarshalIndent(document{Version: 1, Servers: servers}, "", "  ")
	if err != nil {
		return err
	}
	f, err := os.CreateTemp(s.dir, ".servers-*.tmp")
	if err != nil {
		return err
	}
	defer os.Remove(f.Name())
	if _, err = f.Write(data); err == nil {
		err = f.Sync()
	}
	closeErr := f.Close()
	if err != nil {
		return err
	}
	if closeErr != nil {
		return closeErr
	}
	return os.Rename(f.Name(), s.Path())
}

func (s *Store) lock() (*flock.Flock, error) {
	if err := os.MkdirAll(s.dir, 0700); err != nil {
		return nil, err
	}
	l := flock.New(filepath.Join(s.dir, "config.lock"))
	ok, err := l.TryLock()
	if err != nil {
		return nil, err
	}
	if !ok {
		return nil, errors.New("Another ServerDock window is saving. Try again.")
	}
	return l, nil
}
func (s *Store) forget(old Server) error {
	if !old.HasLoginSecret && !old.HasCloudSecret {
		return nil
	}
	if old.SessionOnly {
		s.mu.Lock()
		delete(s.transient, old.Revision)
		s.mu.Unlock()
		return nil
	}
	if err := s.vault.Delete(old.Revision); err != nil && !errors.Is(err, keyring.ErrNotFound) {
		return errors.New("Profile changed, but the old credential could not be removed from the system keyring")
	}
	return nil
}

// Save uses a new credential ID before atomically replacing the profile. A failed
// write cannot leave a stored host pointing at the wrong password.
func (s *Store) Save(p Profile) (Server, error) {
	lock, err := s.lock()
	if err != nil {
		return Server{}, err
	}
	defer lock.Close()
	servers, err := s.List()
	if err != nil {
		return Server{}, err
	}
	server := p.Server
	var prev Server
	pos := -1
	if server.ID == "" {
		server.ID = uuid.NewString()
	} else {
		pos = slices.IndexFunc(servers, func(s Server) bool { return s.ID == server.ID })
		if pos < 0 || servers[pos].Revision != server.Revision {
			return Server{}, ErrChanged
		}
		prev = servers[pos]
	}
	server.Revision = uuid.NewString()
	if server.HasLoginSecret || server.HasCloudSecret {
		if server.SessionOnly {
			s.mu.Lock()
			s.transient[server.Revision] = p.Secrets
			s.mu.Unlock()
		} else {
			data, err := json.Marshal(p.Secrets)
			if err != nil {
				return Server{}, err
			}
			if err := s.vault.Set(server.Revision, string(data)); err != nil {
				return Server{}, errors.New("System keyring unavailable. Unlock it or choose session-only credentials.")
			}
		}
	}
	if pos < 0 {
		servers = append(servers, server)
	} else {
		servers[pos] = server
	}
	if err := s.write(servers); err != nil {
		_ = s.forget(server)
		return Server{}, err
	}
	return server, s.forget(prev)
}

func (s *Store) Delete(id, revision string) error {
	lock, err := s.lock()
	if err != nil {
		return err
	}
	defer lock.Close()
	servers, err := s.List()
	if err != nil {
		return err
	}
	pos := slices.IndexFunc(servers, func(v Server) bool { return v.ID == id })
	if pos < 0 || servers[pos].Revision != revision {
		return ErrChanged
	}
	old := servers[pos]
	if err := s.write(slices.Delete(servers, pos, pos+1)); err != nil {
		return err
	}
	return s.forget(old)
}
