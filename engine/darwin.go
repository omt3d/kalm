package main

/*
#cgo LDFLAGS: -framework CoreFoundation -framework Security
#include <CoreFoundation/CoreFoundation.h>
#include <Security/Security.h>
#include <arpa/inet.h>
#include <dlfcn.h>
#include <libproc.h>
#include <stdlib.h>
#include <sys/proc_info.h>
#include <unistd.h>

// PID of the process that owns the TCP socket 127.0.0.1:local -> 127.0.0.1:remote, or 0.
static int kalm_pid_for_socket(int local, int remote) {
	int size = proc_listpids(PROC_UID_ONLY, getuid(), NULL, 0);
	if (size <= 0) return 0;
	size += 64 * (int)sizeof(pid_t);
	pid_t *pids = calloc(1, (size_t)size);
	if (!pids) return 0;
	size = proc_listpids(PROC_UID_ONLY, getuid(), pids, size);
	int count = size / (int)sizeof(pid_t), found = 0;
	pid_t self = getpid();
	for (int i = 0; i < count && !found; i++) {
		if (pids[i] <= 0 || pids[i] == self) continue;
		int bytes = proc_pidinfo(pids[i], PROC_PIDLISTFDS, 0, NULL, 0);
		if (bytes <= 0) continue;
		bytes += 32 * (int)sizeof(struct proc_fdinfo);
		struct proc_fdinfo *fds = malloc((size_t)bytes);
		if (!fds) break;
		bytes = proc_pidinfo(pids[i], PROC_PIDLISTFDS, 0, fds, bytes);
		for (int j = 0; j < bytes / (int)sizeof(struct proc_fdinfo); j++) {
			if (fds[j].proc_fdtype != PROX_FDTYPE_SOCKET) continue;
			struct socket_fdinfo info;
			if (proc_pidfdinfo(pids[i], fds[j].proc_fd, PROC_PIDFDSOCKETINFO, &info, sizeof info) != sizeof info) continue;
			if (info.psi.soi_kind != SOCKINFO_TCP) continue;
			struct in_sockinfo *in = &info.psi.soi_proto.pri_tcp.tcpsi_ini;
			if (ntohs((uint16_t)in->insi_lport) == local && ntohs((uint16_t)in->insi_fport) == remote) {
				found = pids[i];
				break;
			}
		}
		free(fds);
	}
	free(pids);
	return found;
}

// The app a helper process (such as WebKit networking) works for.
static int kalm_responsible_pid(int pid) {
	static pid_t (*fn)(pid_t);
	static int looked;
	if (!looked) {
		fn = (pid_t (*)(pid_t))dlsym(RTLD_DEFAULT, "responsibility_get_pid_responsible_for_pid");
		looked = 1;
	}
	return fn ? fn(pid) : pid;
}

static long long kalm_start_time_us(int pid) {
	struct proc_bsdinfo info;
	if (proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, sizeof info) != sizeof info) return 0;
	return (long long)info.pbi_start_tvsec * 1000000 + (long long)info.pbi_start_tvusec;
}

static char *kalm_cfstring(CFStringRef s) {
	if (!s || CFGetTypeID(s) != CFStringGetTypeID()) return NULL;
	CFIndex max = CFStringGetMaximumSizeForEncoding(CFStringGetLength(s), kCFStringEncodingUTF8) + 1;
	char *out = malloc((size_t)max);
	if (out && !CFStringGetCString(s, out, max, kCFStringEncodingUTF8)) { free(out); out = NULL; }
	return out;
}

// Reads CFBundleIdentifier and CFBundleShortVersionString in one Info.plist parse.
static void kalm_app_plist(const char *path, char **bundle_id, char **short_ver) {
	*bundle_id = NULL;
	*short_ver = NULL;
	CFURLRef url = CFURLCreateFromFileSystemRepresentation(NULL, (const UInt8 *)path, (CFIndex)strlen(path), false);
	if (!url) return;
	CFReadStreamRef in = CFReadStreamCreateWithFile(NULL, url);
	CFRelease(url);
	if (!in) return;
	if (CFReadStreamOpen(in)) {
		CFPropertyListRef plist = CFPropertyListCreateWithStream(NULL, in, 0, kCFPropertyListImmutable, NULL, NULL);
		if (plist) {
			if (CFGetTypeID(plist) == CFDictionaryGetTypeID()) {
				*bundle_id = kalm_cfstring(CFDictionaryGetValue((CFDictionaryRef)plist, CFSTR("CFBundleIdentifier")));
				*short_ver = kalm_cfstring(CFDictionaryGetValue((CFDictionaryRef)plist, CFSTR("CFBundleShortVersionString")));
			}
			CFRelease(plist);
		}
		CFReadStreamClose(in);
	}
	CFRelease(in);
}

static char *kalm_language(void) {
	CFArrayRef langs = CFLocaleCopyPreferredLanguages();
	char *out = NULL;
	if (langs) {
		if (CFArrayGetCount(langs) > 0) out = kalm_cfstring(CFArrayGetValueAtIndex(langs, 0));
		CFRelease(langs);
	}
	return out;
}

// 1 when macOS accepts leaf + issuer + root as a TLS server certificate for host.
static int kalm_trusts(const void *leaf, int leafLen, const void *issuer, int issuerLen,
                       const void *root, int rootLen, const char *host) {
	const void *der[] = {leaf, issuer, root};
	int len[] = {leafLen, issuerLen, rootLen}, ok = 0;
	CFMutableArrayRef chain = CFArrayCreateMutable(NULL, 3, &kCFTypeArrayCallBacks);
	for (int i = 0; i < 3; i++) {
		CFDataRef d = CFDataCreate(NULL, der[i], len[i]);
		SecCertificateRef c = SecCertificateCreateWithData(NULL, d);
		CFRelease(d);
		if (c) { CFArrayAppendValue(chain, c); CFRelease(c); }
	}
	if (CFArrayGetCount(chain) == 3) {
		CFStringRef name = CFStringCreateWithCString(NULL, host, kCFStringEncodingUTF8);
		SecPolicyRef policy = SecPolicyCreateSSL(true, name);
		SecTrustRef trust = NULL;
		if (SecTrustCreateWithCertificates(chain, policy, &trust) == errSecSuccess) {
			SecTrustSetNetworkFetchAllowed(trust, false);
			ok = SecTrustEvaluateWithError(trust, NULL) ? 1 : 0;
			CFRelease(trust);
		}
		CFRelease(policy);
		CFRelease(name);
	}
	CFRelease(chain);
	return ok;
}
*/
import "C"

import (
	"os"
	"path/filepath"
	"strings"
	"sync"
	"time"
	"unsafe"
)

func pidForSocket(local, remote int) int {
	return int(C.kalm_pid_for_socket(C.int(local), C.int(remote)))
}

func responsiblePID(pid int) int { return int(C.kalm_responsible_pid(C.int(pid))) }

func processPath(pid int) string {
	buf := make([]byte, C.PROC_PIDPATHINFO_MAXSIZE)
	n := C.proc_pidpath(C.int(pid), unsafe.Pointer(&buf[0]), C.uint32_t(len(buf)))
	if n <= 0 {
		return ""
	}
	return string(buf[:n])
}

func processStart(pid int) time.Time {
	us := int64(C.kalm_start_time_us(C.int(pid)))
	if us == 0 {
		return time.Time{}
	}
	return time.UnixMicro(us)
}

func userPIDs() []int {
	uid := C.uint32_t(C.getuid())
	size := C.proc_listpids(C.PROC_UID_ONLY, uid, nil, 0)
	if size <= 0 {
		return nil
	}
	pids := make([]C.pid_t, int(size)/4+64)
	size = C.proc_listpids(C.PROC_UID_ONLY, uid, unsafe.Pointer(&pids[0]), C.int(len(pids)*4))
	var out []int
	for _, p := range pids[:max(0, int(size)/4)] {
		if p > 0 {
			out = append(out, int(p))
		}
	}
	return out
}

type plistEntry struct {
	modTime  time.Time
	size     int64
	bundleID string
	version  string
}

var (
	plistMu    sync.Mutex
	plistCache = map[string]plistEntry{}
)

// appBundleStrings returns CFBundleIdentifier and CFBundleShortVersionString, cached by Info.plist mtime/size.
func appBundleStrings(app string) (bundleID, version string) {
	plistPath := filepath.Join(app, "Contents/Info.plist")
	st, err := os.Stat(plistPath)
	if err != nil || !st.Mode().IsRegular() {
		return "", ""
	}
	plistMu.Lock()
	if hit, ok := plistCache[app]; ok && hit.modTime.Equal(st.ModTime()) && hit.size == st.Size() {
		plistMu.Unlock()
		return hit.bundleID, hit.version
	}
	plistMu.Unlock()

	p := C.CString(plistPath)
	var cBid, cVer *C.char
	C.kalm_app_plist(p, &cBid, &cVer)
	C.free(unsafe.Pointer(p))
	if cBid != nil {
		bundleID = C.GoString(cBid)
		C.free(unsafe.Pointer(cBid))
	}
	if cVer != nil {
		version = C.GoString(cVer)
		C.free(unsafe.Pointer(cVer))
	}

	plistMu.Lock()
	if len(plistCache) >= 256 {
		clear(plistCache)
	}
	plistCache[app] = plistEntry{modTime: st.ModTime(), size: st.Size(), bundleID: bundleID, version: version}
	plistMu.Unlock()
	return bundleID, version
}

func systemTrusts(chain [][]byte, host string) bool {
	if len(chain) != 3 || len(chain[0]) == 0 || len(chain[1]) == 0 || len(chain[2]) == 0 {
		return false
	}
	h := C.CString(host)
	defer C.free(unsafe.Pointer(h))
	return C.kalm_trusts(unsafe.Pointer(&chain[0][0]), C.int(len(chain[0])), unsafe.Pointer(&chain[1][0]), C.int(len(chain[1])),
		unsafe.Pointer(&chain[2][0]), C.int(len(chain[2])), h) == 1
}

var korean = sync.OnceValue(func() bool {
	s := C.kalm_language()
	if s == nil {
		return false
	}
	defer C.free(unsafe.Pointer(s))
	return strings.HasPrefix(C.GoString(s), "ko")
})
