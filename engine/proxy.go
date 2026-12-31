package main

import (
	"bufio"
	"bytes"
	"compress/gzip"
	"crypto/tls"
	"encoding/json"
	"errors"
	"io"
	"log"
	"net"
	"net/http"
	"net/http/httputil"
	"net/url"
	"strconv"
	"strings"
	"sync"
	"time"
)

const (
	proxyPort = 59117
	pacPort   = 59118
	pacURL    = "http://127.0.0.1:59118/proxy.pac"
	loginPath = "/mac/account/login.json"
	maxLogin  = 8 << 20
)

var discardLog = log.New(io.Discard, "", 0)

var adHosts = map[string]bool{
	"serv.ds.kakao.com":            true,
	"info.ds.kakao.com":            true,
	"serv.dev.ds.kakao.com":        true,
	"optout-info.dev.ds.kakao.com": true,
}

// macOS retries DIRECT whenever a PAC proxy refuses or drops a connection, listed or not.
// That keeps logins working without Kalm, and it is why ads are answered (see answerAds)
// instead of refused: a refused ad request would simply go out directly.
const pacScript = `function FindProxyForURL(url, host) {
  host = host.toLowerCase();
  if (host === "katalk.kakao.com" || host === "serv.ds.kakao.com" || host === "info.ds.kakao.com" ||
      host === "serv.dev.ds.kakao.com" || host === "optout-info.dev.ds.kakao.com")
    return "PROXY 127.0.0.1:59117; DIRECT";
  return "DIRECT";
}
`

// client is the app behind one proxy connection.
type client struct {
	app     string // .app path, "" when unknown
	started time.Time
}

type engine struct {
	ca        *authority
	stats     *statsStore
	transport http.RoundTripper
	dial      func(network, addr string) (net.Conn, error)
	identify  func(remote, local net.Addr) client
	trusted   func() bool
	config    func() Config

	mu           sync.Mutex
	distrustedAt map[string]time.Time // apps that refused our certificate
}

func newEngine(ca *authority) *engine {
	dialer := &net.Dialer{Timeout: 10 * time.Second, KeepAlive: 30 * time.Second}
	e := &engine{
		ca:    ca,
		stats: &statsStore{s: loadStats()},
		transport: &freshTransport{Transport: &http.Transport{ // Proxy stays nil: never loop through the system proxy
			DialContext:         dialer.DialContext,
			ForceAttemptHTTP2:   true,
			DisableCompression:  true, // pass the server's encoding through untouched
			TLSHandshakeTimeout: 10 * time.Second,
			IdleConnTimeout:     maxIdle,
			MaxIdleConns:        8,
			MaxIdleConnsPerHost: 4,
			HTTP2:               &http.HTTP2Config{SendPingTimeout: 15 * time.Second, PingTimeout: 10 * time.Second},
		}},
		dial:         dialer.Dial,
		identify:     identifyClient,
		config:       cachedConfig(),
		distrustedAt: map[string]time.Time{},
	}
	e.trusted = cachedFor(30*time.Second, ca.trusted)
	return e
}

const maxIdle = 30 * time.Second

// freshTransport drops idle connections by wall clock. Go's own idle timers stop while the
// Mac sleeps, so the first login after waking would otherwise wait on a dead connection.
type freshTransport struct {
	*http.Transport
	mu   sync.Mutex
	last time.Time // wall clock only
}

func (t *freshTransport) RoundTrip(r *http.Request) (*http.Response, error) {
	now := time.Now().Round(0)
	t.mu.Lock()
	stale := now.Sub(t.last).Abs() > maxIdle
	t.last = now
	t.mu.Unlock()
	if stale {
		t.CloseIdleConnections()
	}
	return t.Transport.RoundTrip(r)
}

func cachedFor(d time.Duration, f func() bool) func() bool {
	var mu sync.Mutex
	var at time.Time
	var v bool
	return func() bool {
		mu.Lock()
		defer mu.Unlock()
		if at.IsZero() || time.Since(at) > d {
			v, at = f(), time.Now()
		}
		return v
	}
}

func identifyClient(remote, local net.Addr) client {
	r, ok1 := remote.(*net.TCPAddr)
	l, ok2 := local.(*net.TCPAddr)
	if !ok1 || !ok2 {
		return client{}
	}
	pid := pidForSocket(r.Port, l.Port)
	if pid == 0 {
		return client{}
	}
	// Web views connect from a WebKit helper; its responsible process is the app.
	for _, p := range []int{pid, responsiblePID(pid)} {
		if p > 0 {
			if app := bundlePath(processPath(p)); app != "" {
				return client{app: app, started: processStart(p)}
			}
		}
	}
	return client{}
}

func isLoopback(addr string) bool {
	host, _, err := net.SplitHostPort(addr)
	ip := net.ParseIP(host)
	return err == nil && ip != nil && ip.IsLoopback()
}

// ServeHTTP handles both ports: proxy requests, the PAC file and the status page.
func (e *engine) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	if !isLoopback(r.RemoteAddr) {
		http.Error(w, "forbidden", http.StatusForbidden)
		return
	}
	if r.Method != http.MethodConnect && !r.URL.IsAbs() {
		e.serveLocal(w, r)
		return
	}
	host, port := r.URL.Hostname(), r.URL.Port()
	if r.Method == http.MethodConnect {
		host, port, _ = net.SplitHostPort(r.Host)
	} else if port == "" {
		port = "80"
	}
	host = strings.ToLower(host)
	if (host != loginHost && !adHosts[host]) || (port != "443" && port != "80") {
		http.Error(w, "not handled by Kalm", http.StatusForbidden)
		return
	}
	local, _ := r.Context().Value(http.LocalAddrContextKey).(net.Addr)
	remote, _ := net.ResolveTCPAddr("tcp", r.RemoteAddr)
	c := e.identify(remote, local)
	cfg := e.config()

	var handler http.Handler // nil: pass through untouched
	switch {
	case adHosts[host]:
		if e.blocksAds(cfg, c) {
			handler = e.answerAds(c)
		}
	case port == "443" && e.rewritesLogin(cfg, c):
		handler = e.forwarder("https", c, true)
	}
	if r.Method != http.MethodConnect { // plain http://
		if handler == nil || host == loginHost {
			handler = e.forwarder("http", client{}, false)
		}
		handler.ServeHTTP(w, r)
		return
	}
	if port == "443" && handler != nil && !e.certificateWorks(c) {
		handler = nil // logging in matters more than blocking ads
	}
	e.connect(w, net.JoinHostPort(host, port), c, handler)
}

func (e *engine) blocksAds(cfg Config, c client) bool {
	if !cfg.protects(c.app) {
		return false
	}
	a := e.stats.update(c.app, func(a *AppStats) { a.LastAdRequest = time.Now() })
	return cfg.adfitActive(a, c.started)
}

func (e *engine) rewritesLogin(cfg Config, c client) bool {
	return cfg.protects(c.app) && cfg.countryActive(e.stats.get(c.app))
}

// certificateWorks is false when macOS or the app itself does not accept our certificate.
func (e *engine) certificateWorks(c client) bool {
	e.mu.Lock()
	refused := time.Since(e.distrustedAt[c.app]) < 10*time.Minute
	e.mu.Unlock()
	return !refused && e.trusted()
}

// answerAds replies to every ad request with an empty response.
func (e *engine) answerAds(c client) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		e.stats.update(c.app, func(a *AppStats) { a.AdsBlocked++ })
		w.Header().Set("Cache-Control", "no-store")
		w.WriteHeader(http.StatusNoContent)
	})
}

func (e *engine) connect(w http.ResponseWriter, addr string, c client, handler http.Handler) {
	var up net.Conn
	if handler == nil {
		var err error
		if up, err = e.dial("tcp", addr); err != nil {
			http.Error(w, "upstream unreachable", http.StatusBadGateway)
			return
		}
		defer up.Close()
	}
	conn, rw, err := http.NewResponseController(w).Hijack()
	if err != nil {
		return
	}
	defer conn.Close()
	conn.SetDeadline(time.Time{})
	if _, err := io.WriteString(conn, "HTTP/1.1 200 Connection Established\r\n\r\n"); err != nil {
		return
	}
	down := net.Conn(conn)
	if rw.Reader.Buffered() > 0 {
		down = &bufferedConn{Conn: conn, r: rw.Reader}
	}
	if handler != nil {
		e.intercept(down, c, handler)
		return
	}
	pipe(down, up)
}

// bufferedConn drains any bytes the HTTP server already read after CONNECT, then drops the reader.
type bufferedConn struct {
	net.Conn
	r *bufio.Reader
}

func (b *bufferedConn) Read(p []byte) (int, error) {
	if b.r != nil {
		n, err := b.r.Read(p)
		if b.r.Buffered() == 0 {
			b.r = nil
		}
		return n, err
	}
	return b.Conn.Read(p)
}
func (b *bufferedConn) CloseWrite() error {
	if t, ok := b.Conn.(*net.TCPConn); ok {
		return t.CloseWrite()
	}
	return nil
}

func pipe(a, b net.Conn) {
	copyHalf := func(dst, src net.Conn) {
		_, err := io.Copy(dst, src)
		if cw, ok := dst.(interface{ CloseWrite() error }); ok && err == nil {
			cw.CloseWrite()
			return
		}
		dst.Close()
		src.Close()
	}
	done := make(chan struct{})
	go func() {
		defer close(done)
		copyHalf(a, b)
	}()
	copyHalf(b, a)
	<-done
}

func (e *engine) intercept(conn net.Conn, c client, handler http.Handler) {
	tc := tls.Server(conn, &tls.Config{
		MinVersion: tls.VersionTLS12,
		NextProtos: []string{"http/1.1"},
		GetCertificate: func(*tls.ClientHelloInfo) (*tls.Certificate, error) {
			return e.ca.certificate()
		},
	})
	conn.SetDeadline(time.Now().Add(15 * time.Second))
	if err := tc.Handshake(); err != nil {
		var alert tls.AlertError
		var op *net.OpError
		if errors.As(err, &alert) || (errors.As(err, &op) && op.Op == "remote error") {
			e.mu.Lock()
			e.distrustedAt[c.app] = time.Now()
			e.mu.Unlock()
			logf("certificate refused by an app; passing it through for 10 minutes")
		}
		return
	}
	conn.SetDeadline(time.Time{})
	done := make(chan struct{})
	l := &oneConnListener{conn: tc, done: done}
	srv := &http.Server{
		Handler:           handler,
		ReadHeaderTimeout: 90 * time.Second, // also covers connections opened ahead of use
		IdleTimeout:       90 * time.Second,
		ErrorLog:          discardLog,
		ConnState: func(_ net.Conn, s http.ConnState) {
			if s == http.StateClosed || s == http.StateHijacked {
				l.finish()
			}
		},
	}
	srv.Serve(l)
}

// oneConnListener serves a single connection and then ends http.Server.Serve.
type oneConnListener struct {
	conn net.Conn
	done chan struct{}
	once sync.Once
	used bool
}

func (l *oneConnListener) Accept() (net.Conn, error) {
	if !l.used {
		l.used = true
		return l.conn, nil
	}
	<-l.done
	return nil, net.ErrClosed
}
func (l *oneConnListener) finish()        { l.once.Do(func() { close(l.done) }) }
func (l *oneConnListener) Close() error   { l.finish(); return nil }
func (l *oneConnListener) Addr() net.Addr { return l.conn.LocalAddr() }

func (e *engine) forwarder(scheme string, c client, login bool) http.Handler {
	return &httputil.ReverseProxy{
		Transport:     e.transport,
		FlushInterval: -1,
		ErrorLog:      discardLog,
		Rewrite: func(p *httputil.ProxyRequest) {
			host := p.In.Host
			if login {
				host = loginHost // never forward decrypted traffic anywhere else
			}
			p.Out.URL = &url.URL{Scheme: scheme, Host: host, Path: p.In.URL.Path, RawPath: p.In.URL.RawPath,
				RawQuery: p.In.URL.RawQuery, ForceQuery: p.In.URL.ForceQuery}
			p.Out.Host = host
			if login && isLogin(p.In) && p.In.Header.Get("Accept-Encoding") != "" {
				p.Out.Header.Set("Accept-Encoding", "gzip")
			}
		},
		ModifyResponse: func(resp *http.Response) error {
			if login && isLogin(resp.Request) && resp.StatusCode == http.StatusOK {
				e.handleLogin(resp, c)
			}
			return nil
		},
	}
}

func isLogin(r *http.Request) bool { return r.Method == http.MethodPost && r.URL.Path == loginPath }

// handleLogin edits the response when it is understood and otherwise passes it on unchanged.
func (e *engine) handleLogin(resp *http.Response, c client) {
	raw, err := io.ReadAll(io.LimitReader(resp.Body, maxLogin+1))
	if err != nil || len(raw) > maxLogin {
		resp.Body = struct {
			io.Reader
			io.Closer
		}{io.MultiReader(bytes.NewReader(raw), resp.Body), resp.Body}
		return
	}
	resp.Body.Close()
	resp.Body = io.NopCloser(bytes.NewReader(raw))

	body := raw
	switch strings.ToLower(resp.Header.Get("Content-Encoding")) {
	case "", "identity":
	case "gzip":
		zr, err := gzip.NewReader(bytes.NewReader(raw))
		if err != nil {
			return
		}
		defer zr.Close()
		if body, err = io.ReadAll(io.LimitReader(zr, maxLogin+1)); err != nil || len(body) > maxLogin {
			return
		}
	default:
		return
	}
	out, result, ok := rewriteLogin(body)
	if !ok {
		return
	}
	if result == loginRewritten {
		resp.Header.Del("Content-Encoding")
		resp.Header.Set("Content-Length", strconv.Itoa(len(out)))
		resp.ContentLength = int64(len(out))
		resp.TransferEncoding = nil
		resp.Body = io.NopCloser(bytes.NewReader(out))
	}
	e.stats.update(c.app, func(a *AppStats) {
		a.LastLogin, a.LastLoginResult = time.Now(), result
		if result == loginRewritten {
			a.CountryRewrites++
		}
	})
	e.stats.flush()
}

func (e *engine) serveLocal(w http.ResponseWriter, r *http.Request) {
	// Refuse other Host names so a web page cannot read this through DNS rebinding.
	if host, _, err := net.SplitHostPort(r.Host); err != nil || host != "127.0.0.1" || r.Method != http.MethodGet {
		http.Error(w, "forbidden", http.StatusForbidden)
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	switch r.URL.Path {
	case "/proxy.pac":
		w.Header().Set("Content-Type", "application/x-ns-proxy-autoconfig")
		io.WriteString(w, pacScript)
	case "/status":
		w.Header().Set("Content-Type", "application/json")
		json.NewEncoder(w).Encode(map[string]any{"name": "Kalm", "version": version})
	default:
		http.NotFound(w, r)
	}
}
