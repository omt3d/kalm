package main

import (
	"encoding/json"
	"errors"
	"io/fs"
	"os"
	"path/filepath"
	"sync"
	"syscall"
	"time"
)

// Role of a blocking method.
type Role string

const (
	Main   Role = "main"
	Backup Role = "backup"
	Off    Role = "off"
)

func (r Role) valid() bool { return r == Main || r == Backup || r == Off }

type Methods struct {
	Country Role `json:"country"`
	Adfit   Role `json:"adfit"`
}

type AppRule struct {
	Enabled bool `json:"enabled"`
	Manual  bool `json:"manual,omitempty"`
}

type Config struct {
	SetupDone        bool               `json:"setup_done"` // first setup finished once
	Enabled          bool               `json:"enabled"`
	AutoInclude      bool               `json:"auto_include"`
	Methods          Methods            `json:"methods"`
	MethodsChangedAt time.Time          `json:"methods_changed_at"`
	Apps             map[string]AppRule `json:"apps"` // keyed by .app path
}

func defaultConfig() Config {
	return Config{Enabled: true, AutoInclude: true, Methods: Methods{Main, Backup}, Apps: map[string]AppRule{}}
}

func home() string {
	h, _ := os.UserHomeDir()
	return h
}

func stateDir() string {
	if d := os.Getenv("KALM_STATE_DIR"); d != "" { // tests
		return d
	}
	return filepath.Join(home(), "Library/Application Support/Kalm")
}

func statePath(name string) string { return filepath.Join(stateDir(), name) }

// loadConfig never fails: a missing or damaged file means defaults.
func loadConfig() Config {
	c := defaultConfig()
	data, err := os.ReadFile(statePath("config.json"))
	if err != nil {
		return c
	}
	if json.Unmarshal(data, &c) != nil {
		return defaultConfig()
	}
	if !c.Methods.Country.valid() {
		c.Methods.Country = defaultConfig().Methods.Country
	}
	if !c.Methods.Adfit.valid() {
		c.Methods.Adfit = defaultConfig().Methods.Adfit
	}
	if c.Apps == nil {
		c.Apps = map[string]AppRule{}
	}
	return c
}

// cachedConfig reloads config.json only when its file metadata changes.
func cachedConfig() func() Config {
	var mu sync.Mutex
	var info fs.FileInfo
	var cfg Config
	return func() Config {
		st, err := os.Stat(statePath("config.json"))
		mu.Lock()
		defer mu.Unlock()
		if err != nil {
			info = nil
			return defaultConfig()
		}
		if info != nil && os.SameFile(info, st) && st.ModTime().Equal(info.ModTime()) && st.Size() == info.Size() {
			return cfg
		}
		cfg = loadConfig()
		info = st
		return cfg
	}
}

// updateConfig applies change under a file lock so parallel CLI calls do not lose edits.
func updateConfig(change func(*Config) error) error {
	if err := os.MkdirAll(stateDir(), 0o700); err != nil {
		return err
	}
	lock, err := os.OpenFile(statePath("config.lock"), os.O_CREATE|os.O_RDWR, 0o600)
	if err != nil {
		return err
	}
	defer lock.Close()
	if err := syscall.Flock(int(lock.Fd()), syscall.LOCK_EX); err != nil {
		return err
	}
	c := loadConfig()
	if err := change(&c); err != nil {
		return err
	}
	return writeJSON("config.json", c)
}

func writeJSON(name string, v any) error {
	data, err := json.MarshalIndent(v, "", "  ")
	if err != nil {
		return err
	}
	return writeAtomic(statePath(name), data, 0o600)
}

func writeAtomic(path string, data []byte, mode fs.FileMode) error {
	if err := os.MkdirAll(filepath.Dir(path), 0o700); err != nil {
		return err
	}
	tmp, err := os.CreateTemp(filepath.Dir(path), "."+filepath.Base(path)+"-*")
	if err != nil {
		return err
	}
	_, werr := tmp.Write(data)
	err = errors.Join(werr, tmp.Chmod(mode), tmp.Close())
	if err == nil {
		err = os.Rename(tmp.Name(), path)
	}
	if err != nil {
		os.Remove(tmp.Name())
	}
	return err
}
