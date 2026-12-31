package main

import (
	"encoding/json"
	"os"
	"sync"
	"time"
)

// What the last successful login response looked like.
const (
	loginRewritten = "rewritten"  // KR changed to US
	loginNotNeeded = "not_needed" // country was not KR
	loginUnknown   = "unknown"    // response layout not recognised, left alone
)

type AppStats struct {
	CountryRewrites int       `json:"country_rewrites"`
	AdsBlocked      int       `json:"ads_blocked"`
	LastLogin       time.Time `json:"last_login,omitzero"`
	LastLoginResult string    `json:"last_login_result,omitempty"`
	LastAdRequest   time.Time `json:"last_ad_request,omitzero"`
}

type Stats struct {
	Apps map[string]AppStats `json:"apps"`
}

// loggedInSince: the country method has done its job for this run of the app.
func (a AppStats) countryWorked(started time.Time) bool {
	return !a.LastLogin.IsZero() && a.LastLogin.After(started) &&
		(a.LastLoginResult == loginRewritten || a.LastLoginResult == loginNotNeeded)
}

func (c Config) countryActive(a AppStats) bool {
	switch c.Methods.Country {
	case Main:
		return true
	case Backup:
		return c.Methods.Adfit == Off || a.LastAdRequest.After(c.MethodsChangedAt)
	}
	return false
}

func (c Config) adfitActive(a AppStats, started time.Time) bool {
	switch c.Methods.Adfit {
	case Main:
		return true
	case Backup:
		return c.Methods.Country == Off || !a.countryWorked(started)
	}
	return false
}

func loadStats() Stats {
	s := Stats{Apps: map[string]AppStats{}}
	if data, err := os.ReadFile(statePath("stats.json")); err == nil {
		if json.Unmarshal(data, &s) != nil || s.Apps == nil {
			s = Stats{Apps: map[string]AppStats{}}
		}
	}
	return s
}

// statsStore is owned by the engine process.
type statsStore struct {
	writeMu    sync.Mutex
	mu         sync.Mutex
	s          Stats
	flushEvery time.Duration
	dirty      bool
	closed     bool
	timer      *time.Timer
}

func (st *statsStore) get(app string) AppStats {
	st.mu.Lock()
	defer st.mu.Unlock()
	return st.s.Apps[app]
}

func (st *statsStore) update(app string, change func(*AppStats)) AppStats {
	st.mu.Lock()
	a := st.s.Apps[app]
	change(&a)
	st.s.Apps[app] = a
	st.dirty = true
	immediate := st.flushEvery <= 0 || st.closed
	if !immediate && st.timer == nil {
		st.timer = time.AfterFunc(st.flushEvery, st.flush)
	}
	st.mu.Unlock()
	if immediate {
		st.flush()
	}
	return a
}

func (st *statsStore) flush() {
	st.writeMu.Lock()
	defer st.writeMu.Unlock()
	st.mu.Lock()
	if st.timer != nil {
		st.timer.Stop()
		st.timer = nil
	}
	if !st.dirty {
		st.mu.Unlock()
		return
	}
	data, err := json.MarshalIndent(st.s, "", "  ")
	st.dirty = false
	st.mu.Unlock()
	if err == nil {
		err = writeAtomic(statePath("stats.json"), data, 0o600)
	}
	if err != nil {
		logf("stats: %v", err)
	}
}

func (st *statsStore) close() {
	st.mu.Lock()
	st.closed = true
	st.mu.Unlock()
	st.flush()
}
