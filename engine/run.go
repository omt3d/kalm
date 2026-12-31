package main

import (
	"context"
	"fmt"
	"net"
	"net/http"
	"os"
	"os/exec"
	"os/signal"
	"path/filepath"
	"strings"
	"syscall"
	"time"
)

const (
	helperPath  = "/Library/PrivilegedHelperTools/kalm/pac-all"
	prefsFile   = "/Library/Preferences/SystemConfiguration/preferences.plist"
	maxLogBytes = 1 << 20
)

func logPath() string { return filepath.Join(home(), "Library/Logs/Kalm.Proxy.log") }

// logf writes to stderr, which launchd sends to logPath. Never log bodies, headers or accounts.
func logf(format string, args ...any) {
	fmt.Fprintf(os.Stderr, "%s %s\n", time.Now().Format("2006-01-02 15:04:05"), fmt.Sprintf(format, args...))
}

func runEngine() error {
	if st, err := os.Stat(logPath()); err == nil && st.Size() > maxLogBytes {
		os.Truncate(logPath(), 0)
	}
	ca, err := ensureCA()
	if err != nil {
		return fmt.Errorf("certificate: %w", err)
	}
	e := newEngine(ca)
	e.stats.flushEvery = 2 * time.Second
	defer e.stats.close()
	srv := &http.Server{Handler: e, ReadHeaderTimeout: 15 * time.Second, IdleTimeout: 2 * time.Minute,
		ErrorLog: discardLog}
	var listeners []net.Listener
	for _, port := range []int{proxyPort, pacPort} {
		l, err := listenRetry(port)
		if err != nil {
			for _, prev := range listeners {
				prev.Close()
			}
			return err
		}
		listeners = append(listeners, l)
	}
	failed := make(chan error, len(listeners))
	for _, l := range listeners {
		go func() { failed <- srv.Serve(l) }()
	}
	logf("Kalm %s started", version)

	ctx, stop := signal.NotifyContext(context.Background(), syscall.SIGTERM, syscall.SIGINT)
	defer stop()
	go watchNetworks(ctx)
	replaced := make(chan struct{})
	go watchExecutable(ctx, replaced)
	select {
	case <-ctx.Done():
	case <-replaced:
		logf("app was updated, restarting")
	case err := <-failed:
		return err
	}
	srv.Close()
	return nil
}

// listenRetry waits for the previous engine (or another user's session) to let go of the port.
func listenRetry(port int) (net.Listener, error) {
	addr := fmt.Sprintf("127.0.0.1:%d", port)
	for i := 0; ; i++ {
		l, err := net.Listen("tcp4", addr)
		if err == nil {
			return l, nil
		}
		if i == 0 {
			logf("waiting for %s: %v", addr, err)
		}
		if i >= 60 {
			return nil, err
		}
		time.Sleep(time.Second)
	}
}

func applyAll() (string, error) {
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	out, err := exec.CommandContext(ctx, "/usr/bin/sudo", "-n", helperPath).CombinedOutput()
	return strings.TrimSpace(string(out)), err
}

// watchNetworks applies the PAC at every start and whenever network settings change
// (new adapter, new VPN).
func watchNetworks(ctx context.Context) {
	var last time.Time
	tick := time.NewTicker(10 * time.Second)
	defer tick.Stop()
	for {
		if st, err := os.Stat(prefsFile); err == nil && !st.ModTime().Equal(last) {
			first := last.IsZero()
			last = st.ModTime()
			if _, err := os.Stat(helperPath); err == nil {
				if n := networkStatus(); first || len(n.Missing) > 0 {
					if out, err := applyAll(); err != nil {
						logf("apply networks: %v %s", err, out)
					}
				}
			} else {
				last = time.Time{} // not installed yet, look again
			}
		}
		select {
		case <-ctx.Done():
			return
		case <-tick.C:
		}
	}
}

func watchExecutable(ctx context.Context, replaced chan<- struct{}) {
	exe, err := os.Executable()
	if err != nil {
		return
	}
	start, err := os.Stat(exe)
	if err != nil {
		return
	}
	tick := time.NewTicker(3 * time.Second)
	defer tick.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case <-tick.C:
		}
		if now, err := os.Stat(exe); err == nil && !os.SameFile(start, now) {
			close(replaced)
			return
		}
	}
}
