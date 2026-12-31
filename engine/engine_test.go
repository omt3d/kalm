package main

import (
	"bufio"
	"compress/gzip"
	"crypto/tls"
	"crypto/x509"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"path/filepath"
	"strings"
	"sync/atomic"
	"testing"
	"time"
)

func TestRewriteLogin(t *testing.T) {
	big := `{"status":0,"id":9007199254740993,"a":[{"countryIso":"KR"}],"countryCode":"KR","t":"\ud55c <b>"}`
	for _, c := range []struct {
		name, in, out, result string
		ok                    bool
	}{
		{"nested, other bytes untouched", big, strings.Replace(big, `Iso":"KR`, `Iso":"US`, 1), loginRewritten, true},
		{"spaces", `{ "status" : 0 , "countryIso" : "KR" }`, `{ "status" : 0 , "countryIso" : "US" }`, loginRewritten, true},
		{"already foreign", `{"status":0,"countryIso":"JP"}`, "", loginNotNeeded, true},
		{"missing", `{"status":0,"x":"countryIso","y":"KR"}`, "", loginUnknown, true},
		{"two matches", `{"status":0,"countryIso":"KR","b":{"countryIso":"KR"}}`, "", loginUnknown, true},
		{"value array", `{"status":0,"countryIso":["KR"]}`, "", loginUnknown, true},
		{"failed login", `{"status":-100,"countryIso":"KR"}`, "", "", false},
		{"no status", `{"countryIso":"KR"}`, "", "", false},
		{"not json", `<html>`, "", "", false},
		{"empty", ``, "", "", false},
	} {
		out, result, ok := rewriteLogin([]byte(c.in))
		want := c.out
		if want == "" {
			want = c.in
		}
		if string(out) != want || result != c.result || ok != c.ok {
			t.Errorf("%s: got %q %q %v", c.name, out, result, ok)
		}
	}
}

const testApp = "/Applications/KakaoTalk.app"

type fixture struct {
	e      *engine
	cfg    Config
	who    client
	ca     *authority
	up     *httptest.Server
	proxy  *httptest.Server
	seen   chan *http.Request
	trust  bool
	client *http.Client
}

// newFixture runs proxy + fake Kakao server; the client trusts both CAs.
func newFixture(t *testing.T, login http.HandlerFunc) *fixture {
	t.Setenv("KALM_STATE_DIR", t.TempDir())
	ca, err := createCA()
	if err != nil {
		t.Fatal(err)
	}
	f := &fixture{ca: ca, cfg: defaultConfig(), trust: true, seen: make(chan *http.Request, 10),
		who: client{testApp, time.Now().Add(-time.Hour)}}
	f.cfg.Apps[testApp] = AppRule{Enabled: true}
	f.up = httptest.NewUnstartedServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		f.seen <- r.Clone(r.Context())
		login(w, r)
	}))
	f.up.EnableHTTP2 = true
	f.up.StartTLS()
	upAddr := f.up.Listener.Addr().String()
	f.e = newEngine(ca)
	f.e.dial = func(network, _ string) (net.Conn, error) { return net.Dial(network, upAddr) }
	upTLS := f.up.Client().Transport.(*http.Transport).TLSClientConfig.Clone()
	upTLS.ServerName = "example.com" // httptest certificate
	f.e.transport = &http.Transport{Dial: func(network, _ string) (net.Conn, error) { return net.Dial(network, upAddr) },
		TLSClientConfig: upTLS, DisableCompression: true, ForceAttemptHTTP2: true}
	f.e.identify = func(net.Addr, net.Addr) client { return f.who }
	f.e.config = func() Config { return f.cfg }
	f.e.trusted = func() bool { return f.trust }
	f.proxy = httptest.NewServer(f.e)
	pool := x509.NewCertPool()
	pool.AddCert(ca.root)
	pu, _ := url.Parse(f.proxy.URL)
	f.client = &http.Client{Timeout: 5 * time.Second, Transport: &http.Transport{Proxy: http.ProxyURL(pu),
		TLSClientConfig: &tls.Config{RootCAs: pool}, DisableCompression: true, DisableKeepAlives: true}}
	t.Cleanup(func() { f.proxy.Close(); f.up.Close() })
	return f
}

func plainLogin(w http.ResponseWriter, _ *http.Request) {
	io.WriteString(w, `{"status":0,"countryIso":"KR"}`)
}

func (f *fixture) post(t *testing.T, path string) (string, *http.Response) {
	t.Helper()
	req, _ := http.NewRequest("POST", "https://"+loginHost+path, strings.NewReader("a=1"))
	req.Header.Set("X-Test", "1")
	req.Header.Set("Accept-Encoding", "br, gzip")
	resp, err := f.client.Do(req)
	if err != nil {
		t.Fatal(err)
	}
	defer resp.Body.Close()
	body, err := io.ReadAll(resp.Body)
	if err != nil {
		t.Fatal(err)
	}
	return string(body), resp
}

func TestLoginRewrittenThroughProxy(t *testing.T) {
	f := newFixture(t, func(w http.ResponseWriter, _ *http.Request) {
		w.Header().Set("Content-Encoding", "gzip")
		w.Header().Set("X-Up", "yes")
		zw := gzip.NewWriter(w)
		io.WriteString(zw, `{"status":0,"countryIso":"KR"}`)
		zw.Close()
	})
	body, resp := f.post(t, loginPath)
	if body != `{"status":0,"countryIso":"US"}` || resp.Header.Get("Content-Encoding") != "" || resp.Header.Get("X-Up") != "yes" {
		t.Fatalf("%q %v", body, resp.Header)
	}
	r := <-f.seen
	if r.Host != loginHost || r.Header.Get("X-Test") != "1" || r.Header.Get("X-Forwarded-For") != "" || r.Header.Get("Via") != "" ||
		r.Header.Get("Accept-Encoding") != "gzip" || r.UserAgent() != "Go-http-client/1.1" {
		t.Errorf("request changed: %v %v", r.Host, r.Header)
	}
	if s := loadStats().Apps[testApp]; s.CountryRewrites != 1 || s.LastLoginResult != loginRewritten {
		t.Errorf("%+v", s)
	}
}

func TestOtherPathsUntouched(t *testing.T) {
	f := newFixture(t, plainLogin)
	if body, _ := f.post(t, "/mac/account/other.json?x=%2F&y"); !strings.Contains(body, `"KR"`) {
		t.Fatal(body)
	}
	if r := <-f.seen; r.RequestURI != "/mac/account/other.json?x=%2F&y" || r.Header.Get("Accept-Encoding") != "br, gzip" {
		t.Fatal(r.RequestURI, r.Header)
	}
}

func TestPassThroughWhenNotSelected(t *testing.T) {
	for name, change := range map[string]func(*fixture){
		"app disabled":    func(f *fixture) { f.cfg.Apps[testApp] = AppRule{} },
		"paused":          func(f *fixture) { f.cfg.Enabled = false },
		"country off":     func(f *fixture) { f.cfg.Methods.Country = Off },
		"unknown process": func(f *fixture) { f.who = client{} },
		"not trusted":     func(f *fixture) { f.trust = false },
	} {
		t.Run(name, func(t *testing.T) {
			f := newFixture(t, plainLogin)
			change(f)
			// Passed through means the client sees the server's own certificate, not ours.
			_, err := f.client.Post("https://"+loginHost+loginPath, "", nil)
			var unknown x509.UnknownAuthorityError
			var host x509.HostnameError
			if !errors.As(err, &unknown) && !errors.As(err, &host) {
				t.Fatalf("intercepted: %v", err)
			}
		})
	}
}

func TestRefusedCertificateFallsBack(t *testing.T) {
	f := newFixture(t, plainLogin)
	tr := f.client.Transport.(*http.Transport)
	tr.TLSClientConfig = &tls.Config{RootCAs: x509.NewCertPool()}
	f.client.Get("https://" + loginHost + "/")
	time.Sleep(100 * time.Millisecond)
	if f.e.certificateWorks(f.who) {
		t.Fatal("still intercepting after the app refused the certificate")
	}
}

func TestAdBlocking(t *testing.T) {
	f := newFixture(t, plainLogin)
	f.cfg.Methods = Methods{Country: Main, Adfit: Main}
	get := func() error { // nil means Kalm answered with an empty response
		resp, err := f.client.Get("https://serv.ds.kakao.com/")
		if err != nil {
			return err
		}
		resp.Body.Close()
		if resp.StatusCode != http.StatusNoContent {
			return errors.New(resp.Status)
		}
		return nil
	}
	blocked := func(err error) bool { return err == nil }
	if err := get(); !blocked(err) {
		t.Fatal("main:", err)
	}
	f.cfg.Methods.Adfit = Backup
	if err := get(); !blocked(err) {
		t.Fatal("backup before login:", err)
	}
	f.post(t, loginPath)
	if err := get(); blocked(err) {
		t.Fatal("backup after a rewritten login must not block")
	}
	f.cfg.Methods.Country = Off
	if err := get(); !blocked(err) {
		t.Fatal("backup alone acts as main:", err)
	}
	f.cfg.Apps[testApp] = AppRule{}
	if err := get(); blocked(err) {
		t.Fatal("disabled app blocked")
	}
	if n := loadStats().Apps[testApp].AdsBlocked; n != 3 {
		t.Fatal("count", n)
	}
}

func TestOnlyKnownHosts(t *testing.T) {
	f := newFixture(t, plainLogin)
	if _, err := f.client.Get("https://example.org/"); err == nil || !strings.Contains(err.Error(), "Forbidden") {
		t.Fatal(err)
	}
	for host, want := range map[string]int{"127.0.0.1:59118": 200, "evil.example:59118": 403} {
		req, _ := http.NewRequest("GET", f.proxy.URL+"/proxy.pac", nil)
		req.Host = host
		resp, err := http.DefaultClient.Do(req)
		if err != nil || resp.StatusCode != want {
			t.Fatal(host, resp, err)
		}
	}
}

func TestCAOnlySignsOurHosts(t *testing.T) {
	t.Setenv("KALM_STATE_DIR", t.TempDir())
	ca, err := createCA()
	if err != nil {
		t.Fatal(err)
	}
	if again, err := loadCA(); err != nil || !again.issuer.Equal(ca.issuer) {
		t.Fatal(err)
	}
	roots, mid := x509.NewCertPool(), x509.NewCertPool()
	roots.AddCert(ca.root)
	mid.AddCert(ca.issuer)
	check := func(host string) error {
		leaf, err := ca.issue([]string{host})
		if err != nil {
			t.Fatal(err)
		}
		_, err = leaf.Leaf.Verify(x509.VerifyOptions{DNSName: host, Roots: roots, Intermediates: mid})
		return err
	}
	for _, host := range interceptHosts() {
		if err := check(host); err != nil {
			t.Error(host, err)
		}
	}
	for _, host := range []string{"example.com", "kakao.com", "accounts.kakao.com"} {
		if check(host) == nil {
			t.Error("can impersonate", host)
		}
	}
	if ca.trusted() {
		t.Fatal("a fresh CA must not be trusted")
	}
}

func TestBackupCountryNeedsAdRequest(t *testing.T) {
	c := defaultConfig()
	c.Methods = Methods{Country: Backup, Adfit: Main}
	c.MethodsChangedAt = time.Now()
	if c.countryActive(AppStats{LastAdRequest: time.Now().Add(-time.Hour)}) {
		t.Error("old ad request counted")
	}
	if !c.countryActive(AppStats{LastAdRequest: time.Now().Add(time.Second)}) {
		t.Error("new ad request ignored")
	}
}

func TestAppState(t *testing.T) {
	c := defaultConfig()
	start := time.Now().Add(-time.Minute)
	ok := AppStats{LastLogin: time.Now(), LastLoginResult: loginRewritten}
	if s := appState(c, ok, true, start); s != "protected" {
		t.Error(s)
	}
	if s := appState(c, AppStats{}, true, start); s != "needs_relaunch" {
		t.Error(s)
	}
	if s := appState(c, ok, true, time.Time{}); s != "waiting" {
		t.Error(s)
	}
	if s := appState(c, ok, false, start); s != "off" {
		t.Error(s)
	}
	c.Methods.Country = Off
	if s := appState(c, ok, true, start); s != "needs_relaunch" {
		t.Error("still on changed country:", s)
	}
}

func TestIdentifyOwnSocket(t *testing.T) {
	l, _ := net.Listen("tcp4", "127.0.0.1:0")
	defer l.Close()
	conn, err := net.Dial("tcp4", l.Addr().String())
	if err != nil {
		t.Fatal(err)
	}
	defer conn.Close()
	start := time.Now()
	if pid := pidForSocket(conn.LocalAddr().(*net.TCPAddr).Port, l.Addr().(*net.TCPAddr).Port); pid != 0 {
		t.Fatal("own process must be skipped, got", pid)
	}
	t.Log("full scan took", time.Since(start))
}

func TestPACCoversEveryHost(t *testing.T) {
	for _, host := range interceptHosts() {
		if !strings.Contains(pacScript, `"`+host+`"`) {
			t.Error("missing", host)
		}
	}
}

func TestConfigDefaultAndSaved(t *testing.T) {
	t.Setenv("KALM_STATE_DIR", t.TempDir())
	if got := loadConfig(); got.Methods != (Methods{Country: Main, Adfit: Backup}) {
		t.Fatalf("default methods: got %+v", got.Methods)
	}
	if err := updateConfig(func(c *Config) error {
		c.Methods = Methods{Country: Main, Adfit: Main}
		return nil
	}); err != nil {
		t.Fatal(err)
	}
	if got := loadConfig(); got.Methods != (Methods{Country: Main, Adfit: Main}) {
		t.Fatalf("saved main/main changed: got %+v", got.Methods)
	}
}

func TestStatsStoreCoalescing(t *testing.T) {
	t.Setenv("KALM_STATE_DIR", t.TempDir())
	st := &statsStore{s: loadStats(), flushEvery: 5 * time.Second}
	for range 20 {
		st.update(testApp, func(a *AppStats) { a.AdsBlocked++ })
	}
	if _, err := os.Stat(statePath("stats.json")); !os.IsNotExist(err) {
		t.Fatalf("expected coalesced write to still be pending, got err=%v", err)
	}
	st.close()
	if got := loadStats().Apps[testApp].AdsBlocked; got != 20 {
		t.Fatalf("expected 20 after close flush, got %d", got)
	}
}

func TestCachedConfigReloadsOnUpdate(t *testing.T) {
	t.Setenv("KALM_STATE_DIR", t.TempDir())
	get := cachedConfig()
	if c := get(); !c.Enabled || c.Methods.Adfit != Backup {
		t.Fatalf("unexpected default: %+v", c)
	}
	if err := updateConfig(func(c *Config) error {
		c.Enabled = false
		c.Methods.Adfit = Main
		return nil
	}); err != nil {
		t.Fatal(err)
	}
	if c := get(); c.Enabled || c.Methods.Adfit != Main {
		t.Fatalf("cached config did not reload after update: %+v", c)
	}
	os.Remove(statePath("config.json"))
	if c := get(); !c.Enabled {
		t.Fatalf("cached config did not reset when file removed: %+v", c)
	}
}

func TestBufferedConnReleasesReader(t *testing.T) {
	a, b := net.Pipe()
	defer a.Close()
	defer b.Close()
	go func() {
		io.WriteString(b, "tail")
	}()
	br := bufio.NewReader(strings.NewReader("head-"))
	bc := &bufferedConn{Conn: a, r: br}
	buf := make([]byte, 5)
	if n, err := io.ReadFull(bc, buf); err != nil || string(buf[:n]) != "head-" {
		t.Fatalf("got %q %v", buf[:n], err)
	}
	if bc.r != nil {
		t.Fatal("expected bufio.Reader to be dropped once drained")
	}
	buf2 := make([]byte, 4)
	if n, err := io.ReadFull(bc, buf2); err != nil || string(buf2[:n]) != "tail" {
		t.Fatalf("got %q %v", buf2[:n], err)
	}
}

func TestReadLogTail(t *testing.T) {
	dir := t.TempDir()
	empty := filepath.Join(dir, "empty.log")
	os.WriteFile(empty, []byte("  \n\n"), 0o600)
	if got := readLogTail(empty, 200); got != "" {
		t.Fatalf("empty log produced %q", got)
	}
	big := filepath.Join(dir, "big.log")
	var sb strings.Builder
	for i := 1; i <= 5000; i++ {
		fmt.Fprintf(&sb, "2026-12-31 20:00:00 line-%04d %s\n", i, strings.Repeat("x", 40))
	}
	os.WriteFile(big, []byte(sb.String()), 0o600)
	got := readLogTail(big, 200)
	lines := strings.Split(got, "\n")
	if len(lines) != 200 || !strings.Contains(lines[0], "line-4801") || !strings.Contains(lines[199], "line-5000") {
		t.Fatalf("unexpected tail: len=%d first=%q last=%q", len(lines), lines[0], lines[len(lines)-1])
	}
}

func TestAppBundleStringsCache(t *testing.T) {
	app := filepath.Join(t.TempDir(), "Sample.app")
	plistDir := filepath.Join(app, "Contents")
	os.MkdirAll(plistDir, 0o755)
	plist := filepath.Join(plistDir, "Info.plist")
	write := func(ver string) {
		xml := `<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict>` +
			`<key>CFBundleIdentifier</key><string>com.kakao.KakaoTalkMac</string>` +
			`<key>CFBundleShortVersionString</key><string>` + ver + `</string></dict></plist>`
		if err := os.WriteFile(plist, []byte(xml), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	write("26.5.0")
	if bid, ver := appBundleStrings(app); bid != "com.kakao.KakaoTalkMac" || ver != "26.5.0" {
		t.Fatalf("got %q %q", bid, ver)
	}
	future := time.Now().Add(2 * time.Second)
	write("26.11.0")
	os.Chtimes(plist, future, future)
	if _, ver := appBundleStrings(app); ver != "26.11.0" {
		t.Fatalf("cache did not refresh on mtime change: %q", ver)
	}
}

// After sleep Go still believes an idle connection is young; the wall clock says otherwise.
func TestIdleConnectionsDroppedAfterSleep(t *testing.T) {
	f := newFixture(t, plainLogin)
	var opened atomic.Int32
	up := httptest.NewUnstartedServer(http.HandlerFunc(plainLogin))
	up.EnableHTTP2 = true
	up.Config.ConnState = func(_ net.Conn, s http.ConnState) {
		if s == http.StateNew {
			opened.Add(1)
		}
	}
	up.StartTLS()
	defer up.Close()
	ft := newEngine(f.ca).transport.(*freshTransport)
	ft.TLSClientConfig = up.Client().Transport.(*http.Transport).TLSClientConfig
	get := func(want int32) {
		t.Helper()
		r, _ := http.NewRequest("GET", up.URL, nil)
		resp, err := ft.RoundTrip(r)
		if err != nil {
			t.Fatal(err)
		}
		if resp.ProtoMajor != 2 {
			t.Fatalf("not HTTP/2: %s", resp.Proto)
		}
		io.Copy(io.Discard, resp.Body)
		resp.Body.Close()
		if n := opened.Load(); n != want {
			t.Fatalf("connections opened: %d, want %d", n, want)
		}
	}
	get(1)
	get(1) // reused while fresh
	ft.last = ft.last.Add(-time.Hour)
	get(2)
}

func TestCLILinkLeavesOtherProgramsAlone(t *testing.T) {
	t.Setenv("HOME", t.TempDir())
	const app = "/Applications/Kalm.app"
	linkCLI(app)
	if _, err := os.Lstat(cliLink()); err == nil {
		t.Fatal("made ~/.local/bin by itself")
	}
	os.MkdirAll(filepath.Dir(cliLink()), 0o755)
	for _, c := range []struct{ before, after string }{
		{"", app + "/Contents/Helpers/kalm"},
		{"/Volumes/Old/Kalm.app/Contents/Helpers/kalm", app + "/Contents/Helpers/kalm"},
		{"/opt/other/kalm", "/opt/other/kalm"},
	} {
		os.Remove(cliLink())
		if c.before != "" {
			os.Symlink(c.before, cliLink())
		}
		linkCLI(app)
		if dst, _ := os.Readlink(cliLink()); dst != c.after {
			t.Errorf("%q became %q, want %q", c.before, dst, c.after)
		}
	}
}

func TestInvalidMethodsBecomeDefaults(t *testing.T) {
	t.Setenv("KALM_STATE_DIR", t.TempDir())
	os.WriteFile(statePath("config.json"), []byte(`{"methods":{"country":"x","adfit":"y"}}`), 0o600)
	if m := loadConfig().Methods; m != defaultConfig().Methods {
		t.Errorf("got %+v", m)
	}
}
