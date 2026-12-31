// Kalm engine and command line tool. See ../docs/cli-contract.md.
package main

import (
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"time"
)

var version = "dev" // set by scripts/build.sh

type appInfo struct {
	Path            string     `json:"path"`
	Name            string     `json:"name"`
	BundleID        string     `json:"bundle_id"`
	Version         string     `json:"version"`
	Enabled         bool       `json:"enabled"`
	Manual          bool       `json:"manual"`
	Missing         bool       `json:"missing"`
	Running         bool       `json:"running"`
	CountryRewrites int        `json:"country_rewrites"`
	AdsBlocked      int        `json:"ads_blocked"`
	LastLogin       *time.Time `json:"last_login"`
	State           string     `json:"state"`
}

type status struct {
	Version       string         `json:"version"`
	Setup         string         `json:"setup"`
	SetupProblems []string       `json:"setup_problems"`
	EngineRunning bool           `json:"engine_running"`
	Enabled       bool           `json:"enabled"`
	LaunchAtLogin bool           `json:"launch_at_login"`
	AutoInclude   bool           `json:"auto_include"`
	Methods       Methods        `json:"methods"`
	Networks      Networks       `json:"networks"`
	Totals        map[string]int `json:"totals"`
	Apps          []appInfo      `json:"apps"`
}

// appState explains one app to the user. started is zero when it is not running.
func appState(c Config, a AppStats, protected bool, started time.Time) string {
	if !protected || (c.Methods.Country == Off && c.Methods.Adfit == Off) {
		return "off"
	}
	if started.IsZero() {
		return "waiting"
	}
	loggedIn := a.LastLogin.After(started)
	if c.countryActive(a) {
		if !loggedIn {
			return "needs_relaunch"
		}
		if a.countryWorked(started) || c.adfitActive(a, started) {
			return "protected"
		}
		return "needs_relaunch"
	}
	if loggedIn && a.LastLoginResult == loginRewritten {
		return "needs_relaunch" // still on the changed country
	}
	return "protected"
}

func collect() status {
	c, s := loadConfig(), loadStats()
	st := status{Version: version, Setup: "partial", Enabled: c.Enabled, AutoInclude: c.AutoInclude, Methods: c.Methods,
		SetupProblems: []string{}, Totals: map[string]int{"country_rewrites": 0, "ads_blocked": 0}, Apps: []appInfo{}}
	st.EngineRunning = engineVersion() != ""
	st.Networks = networkStatus()
	if app, err := ownApp(); err == nil {
		st.SetupProblems = setupProblems(app, st.Networks, st.EngineRunning)
	}
	_, helperErr := os.Stat(helperPath)
	switch {
	case len(st.SetupProblems) == 0:
		st.Setup = "ready"
	case helperErr != nil && slices.Contains(st.SetupProblems, "certificate"):
		st.Setup = "none"
	}
	_, err := os.Stat(agentPath(guiLabel))
	st.LaunchAtLogin = err == nil
	running := runningApps()
	for _, path := range knownApps(c, s) {
		a, started := s.Apps[path], running[path]
		bid, ver := appBundleStrings(path)
		only := c
		only.Enabled = true
		info := appInfo{Path: path, Name: strings.TrimSuffix(filepath.Base(path), ".app"),
			BundleID: bid, Version: ver,
			Enabled: only.protects(path), Manual: c.Apps[path].Manual, Missing: !isApp(path), Running: !started.IsZero(),
			CountryRewrites: a.CountryRewrites, AdsBlocked: a.AdsBlocked,
			State: appState(c, a, c.protects(path), started)}
		if !a.LastLogin.IsZero() {
			info.LastLogin = &a.LastLogin
		}
		st.Totals["country_rewrites"] += a.CountryRewrites
		st.Totals["ads_blocked"] += a.AdsBlocked
		st.Apps = append(st.Apps, info)
	}
	return st
}

func printStatus(st status) {
	yes := func(b bool, y, n string) string {
		if b {
			return y
		}
		return n
	}
	fmt.Printf("Kalm %s  %s\n", st.Version, yes(st.Enabled, msg("켜짐", "on"), msg("일시 정지", "paused")))
	fmt.Println(msg("설치:", "Setup:"), st.Setup, strings.Join(st.SetupProblems, ", "))
	fmt.Println(msg("엔진:", "Engine:"), yes(st.EngineRunning, msg("실행 중", "running"), msg("중지됨", "stopped")))
	fmt.Printf("%s country=%s adfit=%s\n", msg("방식:", "Methods:"), st.Methods.Country, st.Methods.Adfit)
	fmt.Printf("%s %d/%d", msg("네트워크:", "Networks:"), st.Networks.Total-len(st.Networks.Missing)-len(st.Networks.Conflicts), st.Networks.Total)
	if m := append(slices.Clone(st.Networks.Missing), st.Networks.Conflicts...); len(m) > 0 {
		fmt.Printf("  (%s %s)", msg("미적용:", "not applied:"), strings.Join(m, ", "))
	}
	fmt.Println()
	for _, a := range st.Apps {
		fmt.Printf("  %-14s %s  %s %d, %s %d\n", a.State, a.Path, msg("국가 변경", "country"), a.CountryRewrites, msg("광고 차단", "ads"), a.AdsBlocked)
	}
}

func onOff(s string) (bool, error) {
	switch s {
	case "on":
		return true, nil
	case "off":
		return false, nil
	}
	return false, errors.New("use on or off")
}

func set(key, value string) error {
	switch key {
	case "country", "adfit":
		role := Role(value)
		if !role.valid() {
			return errors.New("use main, backup or off")
		}
		return updateConfig(func(c *Config) error {
			m := &c.Methods.Country
			if key == "adfit" {
				m = &c.Methods.Adfit
			}
			if *m != role {
				*m, c.MethodsChangedAt = role, time.Now()
			}
			return nil
		})
	}
	on, err := onOff(value)
	if err != nil {
		return err
	}
	switch key {
	case "enabled":
		return updateConfig(func(c *Config) error { c.Enabled = on; return nil })
	case "auto-include":
		return updateConfig(func(c *Config) error {
			if c.AutoInclude && !on { // keep what is protected today
				for _, p := range knownApps(*c, loadStats()) {
					if _, ok := c.Apps[p]; !ok {
						c.Apps[p] = AppRule{Enabled: true}
					}
				}
			}
			c.AutoInclude = on
			return nil
		})
	case "launch-at-login":
		if !on {
			if err := os.Remove(agentPath(guiLabel)); err != nil && !os.IsNotExist(err) {
				return err
			}
			return nil
		}
		app, err := ownApp()
		if err != nil {
			return err
		}
		return guiAgent(app).write()
	}
	return fmt.Errorf("unknown setting %q", key)
}

func appCommand(action, path string) error {
	if real, err := filepath.EvalSymlinks(path); err == nil {
		path = real
	}
	path = filepath.Clean(path)
	return updateConfig(func(c *Config) error {
		rule, known := c.Apps[path]
		switch action {
		case "add":
			if !isApp(path) {
				return errors.New(msg("앱이 아님", "That is not an app."))
			}
			manual := !slices.Contains(installedKakaoTalks(), path)
			c.Apps[path] = AppRule{Enabled: true, Manual: manual}
		case "enable", "disable":
			if !known && !isApp(path) {
				return errors.New(msg("앱 없음", "App not found."))
			}
			rule.Enabled = action == "enable"
			c.Apps[path] = rule
		case "remove":
			delete(c.Apps, path)
		default:
			return errors.New("use enable, disable, add or remove")
		}
		return nil
	})
}

const usage = `kalm status [--json]
kalm set enabled|auto-include|launch-at-login on|off
kalm set country|adfit main|backup|off
kalm app enable|disable|add|remove <path>
kalm apply-all | restart | logs | setup | uninstall`

func readLogTail(path string, maxLines int) string {
	f, err := os.Open(path)
	if err != nil {
		return ""
	}
	defer f.Close()
	const tailBytes = 128 << 10
	seeked := false
	if st, err := f.Stat(); err == nil && st.Size() > tailBytes {
		if _, err := f.Seek(-tailBytes, io.SeekEnd); err == nil {
			seeked = true
		}
	}
	data, err := io.ReadAll(f)
	if err != nil {
		return ""
	}
	raw := string(data)
	if seeked {
		if _, rest, ok := strings.Cut(raw, "\n"); ok {
			raw = rest
		}
	}
	text := strings.TrimSpace(raw)
	if text == "" {
		return ""
	}
	lines := strings.Split(text, "\n")
	if len(lines) > maxLines {
		lines = lines[len(lines)-maxLines:]
	}
	return strings.Join(lines, "\n")
}

func run(args []string) error {
	if len(args) == 0 {
		args = []string{"status"}
	}
	switch {
	case args[0] == "status":
		st := collect()
		if slices.Contains(args, "--json") {
			return json.NewEncoder(os.Stdout).Encode(st)
		}
		printStatus(st)
		return nil
	case args[0] == "set" && len(args) == 3:
		return set(args[1], args[2])
	case args[0] == "app" && len(args) == 3:
		return appCommand(args[1], args[2])
	case args[0] == "apply-all":
		out, err := applyAll()
		if err != nil {
			if _, serr := os.Stat(helperPath); serr != nil {
				return errors.New(msg("설치 필요", "Setup is needed."))
			}
			return fmt.Errorf("%s %s", msg("일부 네트워크 적용 실패:", "Some networks could not be changed."), out)
		}
		fmt.Println(out)
		return nil
	case args[0] == "restart":
		if err := launchctl("kickstart", "-k", target(engineLabel)); err != nil {
			return err
		}
		return waitEngine()
	case args[0] == "logs":
		if out := readLogTail(logPath(), 200); out != "" {
			fmt.Println(out)
		}
		return nil
	case args[0] == "setup":
		return setup()
	case args[0] == "uninstall":
		return uninstall()
	case args[0] == "engine":
		return runEngine()
	case args[0] == "version":
		fmt.Println(version)
		return nil
	}
	return errors.New(usage)
}

func main() {
	if err := run(os.Args[1:]); err != nil {
		if errors.Is(err, errCancelled) {
			fmt.Fprintln(os.Stderr, msg("취소됨", "Cancelled."))
			os.Exit(3)
		}
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}
