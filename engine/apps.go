package main

import (
	"os"
	"path/filepath"
	"sort"
	"strings"
	"time"
)

const kakaoPrefix = "com.kakao.KakaoTalk"

// bundlePath returns the outermost .app that contains an executable.
func bundlePath(exe string) string {
	if i := strings.Index(exe, ".app/Contents/"); i > 0 {
		return exe[:i+4]
	}
	return ""
}

func isKakaoTalk(app string) bool {
	bid, _ := appBundleStrings(app)
	return strings.HasPrefix(bid, kakaoPrefix)
}

func isApp(path string) bool {
	st, err := os.Stat(filepath.Join(path, "Contents/Info.plist"))
	return strings.HasSuffix(path, ".app") && err == nil && st.Mode().IsRegular()
}

// installedKakaoTalks scans the Applications folders, one folder deep.
func installedKakaoTalks() []string {
	var found []string
	for _, root := range []string{"/Applications", filepath.Join(home(), "Applications")} {
		for _, pattern := range []string{"*.app", "*/*.app"} {
			paths, _ := filepath.Glob(filepath.Join(root, pattern))
			for _, p := range paths {
				rel := strings.TrimPrefix(p, root)
				if strings.Contains(rel, "/.") || strings.Contains(rel, ".app/") { // backups, nested helpers
					continue
				}
				if isKakaoTalk(p) {
					found = append(found, p)
				}
			}
		}
	}
	return found
}

// protects reports whether the user wants Kalm to act on this app.
func (c Config) protects(app string) bool {
	if !c.Enabled || app == "" {
		return false
	}
	if rule, ok := c.Apps[app]; ok {
		return rule.Enabled
	}
	return c.AutoInclude && isKakaoTalk(app)
}

// knownApps lists every app to show: installed, configured, and seen by the engine.
func knownApps(c Config, s Stats) []string {
	set := map[string]bool{}
	for _, p := range installedKakaoTalks() {
		set[p] = true
	}
	for p, rule := range c.Apps {
		if rule.Manual || isApp(p) {
			set[p] = true
		}
	}
	for p := range s.Apps {
		if !set[p] && isApp(p) && (c.Apps[p].Manual || isKakaoTalk(p)) {
			set[p] = true
		}
	}
	out := make([]string, 0, len(set))
	for p := range set {
		out = append(out, p)
	}
	sort.Strings(out)
	return out
}

// runningApps maps .app paths to the start time of their main process.
func runningApps() map[string]time.Time {
	out := map[string]time.Time{}
	for _, pid := range userPIDs() {
		exe := processPath(pid)
		app := bundlePath(exe)
		if app == "" || filepath.Dir(exe) != filepath.Join(app, "Contents/MacOS") {
			continue
		}
		start := processStart(pid)
		if old, ok := out[app]; !ok || start.Before(old) {
			out[app] = start
		}
	}
	return out
}
