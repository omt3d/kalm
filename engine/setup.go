package main

import (
	"bytes"
	"context"
	"crypto/sha1"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"os"
	"os/exec"
	"os/user"
	"path/filepath"
	"strings"
	"text/template"
	"time"
)

const (
	engineLabel = "dev.omt3d.Kalm.Proxy"
	guiLabel    = "dev.omt3d.Kalm"
	sudoersPath = "/etc/sudoers.d/kalm"
)

var errCancelled = errors.New("cancelled")

func msg(ko, en string) string {
	if korean() {
		return ko
	}
	return en
}

// ownApp returns the Kalm.app this binary lives in.
func ownApp() (string, error) {
	exe, err := os.Executable()
	if err == nil {
		exe, err = filepath.EvalSymlinks(exe)
	}
	if err != nil {
		return "", err
	}
	app := bundlePath(exe)
	if app == "" {
		return "", errors.New("not inside Kalm.app")
	}
	return app, nil
}

func resource(app, name string) string { return filepath.Join(app, "Contents/Resources", name) }
func netTool(app string) string        { return filepath.Join(app, "Contents/Helpers/kalm-net") }

func agentPath(label string) string {
	return filepath.Join(home(), "Library/LaunchAgents", label+".plist")
}

var agentTemplate = template.Must(template.New("agent").Funcs(template.FuncMap{"x": func(s string) string {
	return strings.NewReplacer("&", "&amp;", "<", "&lt;", ">", "&gt;").Replace(s)
}}).Parse(`<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>{{x .Label}}</string>
  <key>AssociatedBundleIdentifiers</key><string>dev.omt3d.Kalm</string>
  <key>ProgramArguments</key><array>{{range .Args}}<string>{{x .}}</string>{{end}}</array>
  <key>RunAtLoad</key><true/>
{{- if .KeepAlive}}
  <key>KeepAlive</key><true/>
  <key>ThrottleInterval</key><integer>3</integer>
  <key>ProcessType</key><string>Interactive</string>
{{- else}}
  <key>LimitLoadToSessionType</key><string>Aqua</string>
{{- end}}
  <key>StandardErrorPath</key><string>{{x .Log}}</string>
</dict></plist>
`))

type agent struct {
	Label     string
	Args      []string
	KeepAlive bool
	Log       string
}

func (a agent) plist() []byte {
	var b bytes.Buffer
	agentTemplate.Execute(&b, a)
	return b.Bytes()
}

func engineAgent(app string) agent {
	return agent{engineLabel, []string{filepath.Join(app, "Contents/Helpers/kalm"), "engine"}, true, logPath()}
}

func guiAgent(app string) agent {
	return agent{guiLabel, []string{filepath.Join(app, "Contents/MacOS/Kalm"), "--background"}, false, guiLogPath()}
}

func guiLogPath() string { return filepath.Join(home(), "Library/Logs/Kalm.log") }

func (a agent) installed() bool {
	data, err := os.ReadFile(agentPath(a.Label))
	return err == nil && bytes.Equal(data, a.plist())
}

func (a agent) write() error {
	if err := os.MkdirAll(filepath.Dir(agentPath(a.Label)), 0o755); err != nil {
		return err
	}
	return writeAtomic(agentPath(a.Label), a.plist(), 0o644)
}

func target(label string) string { return fmt.Sprintf("gui/%d/%s", os.Getuid(), label) }

func launchctl(args ...string) error {
	out, err := exec.Command("/bin/launchctl", args...).CombinedOutput()
	if err != nil {
		return fmt.Errorf("launchctl %s: %s", args[0], strings.TrimSpace(string(out)))
	}
	return nil
}

func startEngineAgent(app string) error {
	if err := engineAgent(app).write(); err != nil {
		return err
	}
	launchctl("bootout", target(engineLabel))
	launchctl("enable", target(engineLabel))
	var err error
	for range 20 { // bootout finishes asynchronously
		if err = launchctl("bootstrap", fmt.Sprintf("gui/%d", os.Getuid()), agentPath(engineLabel)); err == nil {
			return waitEngine()
		}
		time.Sleep(500 * time.Millisecond)
	}
	return err
}

func waitEngine() error {
	for range 75 {
		if engineVersion() != "" {
			return nil
		}
		time.Sleep(200 * time.Millisecond)
	}
	return errors.New(msg("엔진 시작 실패. 로그 확인 필요.", "The engine did not start. Check the log."))
}

var localHTTP = &http.Client{Timeout: 800 * time.Millisecond, Transport: &http.Transport{DisableKeepAlives: true}}

func engineVersion() string {
	resp, err := localHTTP.Get(fmt.Sprintf("http://127.0.0.1:%d/status", pacPort))
	if err != nil {
		return ""
	}
	defer resp.Body.Close()
	var v struct{ Name, Version string }
	if json.NewDecoder(io.LimitReader(resp.Body, 4096)).Decode(&v) != nil || v.Name != "Kalm" {
		return ""
	}
	return v.Version
}

type Networks struct {
	Total     int      `json:"total"`
	Missing   []string `json:"missing"`
	Conflicts []string `json:"conflicts"` // services that already use another proxy; left alone
}

func networkStatus() Networks {
	n := Networks{Missing: []string{}, Conflicts: []string{}}
	app, err := ownApp()
	if err != nil {
		return n
	}
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	out, _ := exec.CommandContext(ctx, netTool(app), "status").Output()
	for line := range strings.Lines(string(out)) {
		state, name, ok := strings.Cut(strings.TrimRight(line, "\n"), "\t")
		if !ok {
			continue
		}
		n.Total++
		switch state {
		case "missing":
			n.Missing = append(n.Missing, name)
		case "conflict":
			n.Conflicts = append(n.Conflicts, name)
		}
	}
	return n
}

func sameFile(a, b string) bool {
	x, err1 := os.ReadFile(a)
	y, err2 := os.ReadFile(b)
	return err1 == nil && err2 == nil && bytes.Equal(x, y)
}

func helperReady(app string) bool {
	if _, err := os.Stat(sudoersPath); err != nil || !sameFile(helperPath, netTool(app)) {
		return false
	}
	return exec.Command("/usr/bin/sudo", "-n", "-l", helperPath).Run() == nil
}

func setupProblems(app string, n Networks, engineRunning bool) []string {
	p := []string{}
	if ca, err := loadCA(); err != nil || !ca.trusted() {
		p = append(p, "certificate")
	}
	if n.Total > 0 && len(n.Missing) == n.Total-len(n.Conflicts) && len(n.Missing) > 0 {
		p = append(p, "pac")
	}
	if !helperReady(app) {
		p = append(p, "helper")
	}
	if !engineAgent(app).installed() || !engineRunning {
		p = append(p, "engine")
	}
	return p
}

func ensureCA() (*authority, error) {
	ca, err := loadCA()
	if err == nil {
		return ca, nil
	}
	if _, serr := os.Stat(caCertPath()); serr == nil { // expired or damaged: root setup removes its trust
		os.Rename(caCertPath(), statePath("ca/old.pem"))
	}
	return createCA()
}

// asRoot runs a bundled script after one macOS administrator prompt.
func asRoot(prompt, script string, args ...string) error {
	src := `on run argv
set cmd to "/bin/zsh"
repeat with a in (rest of argv)
set cmd to cmd & " " & quoted form of (a as text)
end repeat
do shell script cmd with prompt (item 1 of argv) with administrator privileges
end run`
	cmd := exec.Command("/usr/bin/osascript", append([]string{"-e", src, prompt, script}, args...)...)
	out, err := cmd.CombinedOutput()
	if err == nil {
		return nil
	}
	text := strings.TrimSpace(string(out))
	if strings.Contains(text, "(-128)") {
		return errCancelled
	}
	return errors.New(text)
}

func loginKeychain() string {
	out, err := exec.Command("/usr/bin/security", "default-keychain", "-d", "user").Output()
	if p := strings.Trim(strings.TrimSpace(string(out)), `"`); err == nil && p != "" {
		return p
	}
	return filepath.Join(home(), "Library/Keychains/login.keychain-db")
}

// security runs /usr/bin/security for this user; macOS shows its own confirmation when needed.
func security(args ...string) error {
	out, err := exec.Command("/usr/bin/security", args...).CombinedOutput()
	if err == nil {
		return nil
	}
	text := strings.TrimSpace(string(out))
	if strings.Contains(strings.ToLower(text), "cancel") { // errAuthorizationCanceled
		return errCancelled
	}
	return errors.New(text)
}

// trustRoot trusts the local root for TLS, in this user account only.
func trustRoot() error {
	return security("add-trusted-cert", "-r", "trustRoot", "-p", "ssl", "-k", loginKeychain(), caCertPath())
}

func untrustRoot(path string) error {
	cert, _, err := readCert(path)
	if err != nil {
		return nil // nothing there
	}
	sum := sha1.Sum(cert.Raw)
	hash := strings.ToUpper(hex.EncodeToString(sum[:]))
	if exec.Command("/usr/bin/security", "find-certificate", "-a", "-Z", "-c", cert.Subject.CommonName, loginKeychain()).Run() != nil {
		return nil
	}
	if err := security("remove-trusted-cert", path); errors.Is(err, errCancelled) {
		return err
	}
	security("delete-certificate", "-Z", hash, loginKeychain())
	return nil
}

func setup() error {
	app, err := ownApp()
	if err != nil {
		return err
	}
	if strings.HasPrefix(app, "/Volumes/") || strings.Contains(app, "/AppTranslocation/") {
		return errors.New(msg("Kalm을 응용 프로그램 폴더로 옮긴 뒤 다시 열기", "Move Kalm to the Applications folder and open it again."))
	}
	if err := os.MkdirAll(stateDir(), 0o700); err != nil {
		return err
	}
	os.Chmod(stateDir(), 0o700)
	first := !loadConfig().SetupDone
	ca, err := ensureCA()
	if err != nil {
		return err
	}
	if !engineAgent(app).installed() || engineVersion() != version {
		if err := startEngineAgent(app); err != nil {
			return err
		}
	}
	if !ca.trusted() {
		if err := trustRoot(); err != nil {
			return err
		}
	}
	if old := statePath("ca/old.pem"); untrustRoot(old) == nil {
		os.Remove(old)
	}
	if !helperReady(app) || len(networkStatus().Missing) > 0 {
		me, err := user.Current()
		if err != nil {
			return err
		}
		if err := asRoot(msg("Kalm 광고 차단용 네트워크 설정 추가", "Kalm wants to add the network settings it needs to block ads."),
			resource(app, "root_setup.sh"), netTool(app), stateDir(), me.Username); err != nil {
			return err
		}
	}
	if first {
		if err := guiAgent(app).write(); err != nil {
			return err
		}
		if err := updateConfig(func(c *Config) error { c.SetupDone = true; return nil }); err != nil {
			return err
		}
	} else if _, err := os.Stat(agentPath(guiLabel)); err == nil {
		if err := guiAgent(app).write(); err != nil { // the app may have moved
			return err
		}
	}
	linkCLI(app)
	launchctl("kickstart", "-k", target(engineLabel)) // forget cached "not trusted"
	if err := waitEngine(); err != nil {
		return err
	}
	if p := setupProblems(app, networkStatus(), engineVersion() != ""); len(p) > 0 {
		return fmt.Errorf(msg("설치 미완료: %s", "Setup is incomplete: %s"), strings.Join(p, ", "))
	}
	return nil
}

func cliLink() string { return filepath.Join(home(), ".local/bin/kalm") }

// ownsCLILink: the link is ours, not another program that is also called kalm.
func ownsCLILink() bool {
	dst, err := os.Readlink(cliLink())
	return err == nil && strings.HasSuffix(dst, ".app/Contents/Helpers/kalm")
}

// linkCLI offers `kalm` in Terminal, only where ~/.local/bin is already in use.
func linkCLI(app string) {
	if st, err := os.Stat(filepath.Dir(cliLink())); err != nil || !st.IsDir() {
		return
	}
	if ownsCLILink() {
		os.Remove(cliLink())
	}
	os.Symlink(filepath.Join(app, "Contents/Helpers/kalm"), cliLink())
}

func uninstall() error {
	app, err := ownApp()
	if err != nil {
		return err
	}
	me, err := user.Current()
	if err != nil {
		return err
	}
	if err := asRoot(msg("Kalm이 추가한 네트워크 설정 복원", "Kalm wants to restore the network settings."),
		resource(app, "root_uninstall.sh"), me.Username); err != nil {
		return err
	}
	if err := untrustRoot(caCertPath()); err != nil {
		return err
	}
	launchctl("bootout", target(engineLabel))
	os.Remove(agentPath(engineLabel))
	os.Remove(agentPath(guiLabel)) // no bootout: that would end the window that called us
	if ownsCLILink() {
		os.Remove(cliLink())
	}
	os.Remove(logPath())
	os.Remove(guiLogPath())
	return os.RemoveAll(stateDir())
}
