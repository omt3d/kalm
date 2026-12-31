// Puts the Kalm PAC on every network service, or takes it off again.
//
//   kalm-net            (root) apply to all services
//   kalm-net restore    (root) put the previous settings back
//   kalm-net status     list the current location: state<TAB>name
//
// The installed copy /Library/PrivilegedHelperTools/kalm/pac-all may be run without a
// password, but only without arguments (see /etc/sudoers.d/kalm). All paths are fixed.
#include <CoreFoundation/CoreFoundation.h>
#include <SystemConfiguration/SystemConfiguration.h>
#include <fcntl.h>
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

#define PAC_URL CFSTR("http://127.0.0.1:59118/proxy.pac")
#define DATA_DIR "/Library/Application Support/Kalm"
#define BASE_DIR DATA_DIR "/proxy-baselines"

enum state { OURS, FREE, CONFLICT, NONE };

static int flag(CFDictionaryRef d, CFStringRef key) {
    int v = 0;
    CFNumberRef n = d ? CFDictionaryGetValue(d, key) : NULL;
    if (n && CFGetTypeID(n) == CFNumberGetTypeID()) CFNumberGetValue(n, kCFNumberIntType, &v);
    return v;
}

static int has_our_url(CFDictionaryRef d) {
    CFTypeRef url = d ? CFDictionaryGetValue(d, kSCPropNetProxiesProxyAutoConfigURLString) : NULL;
    return url && CFEqual(url, PAC_URL);
}

static enum state classify(CFDictionaryRef d) {
    if (has_our_url(d)) return flag(d, kSCPropNetProxiesProxyAutoConfigEnable) ? OURS : FREE;
    // Someone else's proxy (company network, other tools): leave it alone.
    if (flag(d, kSCPropNetProxiesProxyAutoConfigEnable) || flag(d, kSCPropNetProxiesHTTPSEnable) ||
        flag(d, kSCPropNetProxiesHTTPEnable) || flag(d, kSCPropNetProxiesSOCKSEnable)) return CONFLICT;
    return FREE;
}

static void utf8(CFStringRef s, char *out, size_t size) {
    if (!s || !CFStringGetCString(s, out, (CFIndex)size, kCFStringEncodingUTF8)) strlcpy(out, "?", size);
}

static int baseline_path(CFStringRef id, char *out, size_t size) {
    char name[256];
    utf8(id, name, sizeof name);
    if (strchr(name, '/') || name[0] == '.' || name[0] == '?') return 0;
    return snprintf(out, size, BASE_DIR "/%s.plist", name) < (int)size;
}

static int save_baseline(const char *path, CFDictionaryRef config) {
    CFDataRef data = CFPropertyListCreateData(NULL, config, kCFPropertyListXMLFormat_v1_0, 0, NULL);
    if (!data) return 0;
    char tmp[1100];
    snprintf(tmp, sizeof tmp, "%s.tmp", path);
    unlink(tmp);
    int fd = open(tmp, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0600);
    int ok = fd >= 0 && write(fd, CFDataGetBytePtr(data), (size_t)CFDataGetLength(data)) == CFDataGetLength(data);
    if (fd >= 0) close(fd);
    CFRelease(data);
    return ok && rename(tmp, path) == 0;
}

static CFDictionaryRef load_baseline(const char *path) {
    CFURLRef url = CFURLCreateFromFileSystemRepresentation(NULL, (const UInt8 *)path, (CFIndex)strlen(path), false);
    CFReadStreamRef in = CFReadStreamCreateWithFile(NULL, url);
    CFRelease(url);
    CFPropertyListRef plist = NULL;
    if (in && CFReadStreamOpen(in)) {
        plist = CFPropertyListCreateWithStream(NULL, in, 0, kCFPropertyListImmutable, NULL, NULL);
        CFReadStreamClose(in);
    }
    if (in) CFRelease(in);
    if (plist && CFGetTypeID(plist) != CFDictionaryGetTypeID()) { CFRelease(plist); plist = NULL; }
    return plist;
}

static void set_int(CFMutableDictionaryRef d, CFStringRef key, int v) {
    CFNumberRef n = CFNumberCreate(NULL, kCFNumberIntType, &v);
    CFDictionarySetValue(d, key, n);
    CFRelease(n);
}

static CFMutableDictionaryRef copy_config(CFDictionaryRef d) {
    return d ? CFDictionaryCreateMutableCopy(NULL, 0, d)
             : CFDictionaryCreateMutable(NULL, 0, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
}

static int status(SCPreferencesRef prefs) {
    SCNetworkSetRef set = SCNetworkSetCopyCurrent(prefs);
    CFArrayRef services = set ? SCNetworkSetCopyServices(set) : NULL;
    if (!services) return 1;
    for (CFIndex i = 0; i < CFArrayGetCount(services); i++) {
        SCNetworkServiceRef s = (SCNetworkServiceRef)CFArrayGetValueAtIndex(services, i);
        SCNetworkProtocolRef p = SCNetworkServiceCopyProtocol(s, kSCNetworkProtocolTypeProxies);
        enum state st = p ? classify(SCNetworkProtocolGetConfiguration(p)) : NONE;
        char name[512];
        utf8(SCNetworkServiceGetName(s), name, sizeof name);
        if (st != NONE) printf("%s\t%s\n", st == OURS ? "ok" : st == CONFLICT ? "conflict" : "missing", name);
        if (p) CFRelease(p);
    }
    return 0;
}

static int change(SCPreferencesRef prefs, int restore) {
    umask(077);
    mkdir(DATA_DIR, 0700);
    mkdir(BASE_DIR, 0700);
    if (!SCPreferencesLock(prefs, true)) { fprintf(stderr, "lock: %s\n", SCErrorString(SCError())); return 1; }
    int changed = 0, already = 0, conflict = 0, failed = 0;
    CFArrayRef services = SCNetworkServiceCopyAll(prefs);
    for (CFIndex i = 0; services && i < CFArrayGetCount(services); i++) {
        SCNetworkServiceRef s = (SCNetworkServiceRef)CFArrayGetValueAtIndex(services, i);
        SCNetworkProtocolRef p = SCNetworkServiceCopyProtocol(s, kSCNetworkProtocolTypeProxies);
        if (!p) continue;
        CFDictionaryRef now = SCNetworkProtocolGetConfiguration(p);
        CFMutableDictionaryRef next = copy_config(now);
        char path[1024];
        int have_path = baseline_path(SCNetworkServiceGetServiceID(s), path, sizeof path), ok = 1, touch = 0;
        if (restore) {
            if (has_our_url(now)) {
                CFDictionaryRef base = have_path ? load_baseline(path) : NULL;
                CFStringRef keys[] = {kSCPropNetProxiesProxyAutoConfigEnable, kSCPropNetProxiesProxyAutoConfigURLString,
                                      kSCPropNetProxiesProxyAutoDiscoveryEnable};
                // Only the keys Kalm changed; anything else the user edited since stays.
                for (int k = 0; k < 3; k++) {
                    CFTypeRef v = base ? CFDictionaryGetValue(base, keys[k]) : NULL;
                    if (v) CFDictionarySetValue(next, keys[k], v);
                    else CFDictionaryRemoveValue(next, keys[k]);
                }
                if (has_our_url(next)) {
                    CFDictionaryRemoveValue(next, keys[0]);
                    CFDictionaryRemoveValue(next, keys[1]);
                }
                if (base) CFRelease(base);
                touch = 1;
            }
        } else {
            enum state st = classify(now);
            if (st == OURS) already++;
            else if (st == CONFLICT) conflict++;
            else {
                // Our URL switched off means the saved baseline is still the right one.
                if (!has_our_url(now)) ok = have_path && save_baseline(path, next);
                set_int(next, kSCPropNetProxiesProxyAutoConfigEnable, 1);
                CFDictionarySetValue(next, kSCPropNetProxiesProxyAutoConfigURLString, PAC_URL);
                set_int(next, kSCPropNetProxiesProxyAutoDiscoveryEnable, 0);
                touch = ok;
            }
        }
        if (touch) ok = SCNetworkProtocolSetConfiguration(p, next);
        if (!ok) failed++;
        else if (touch) changed++;
        CFRelease(next);
        CFRelease(p);
    }
    if (changed && (!SCPreferencesCommitChanges(prefs) || !SCPreferencesApplyChanges(prefs))) {
        fprintf(stderr, "save: %s\n", SCErrorString(SCError()));
        failed += changed;
        changed = 0;
    }
    SCPreferencesUnlock(prefs);
    printf("%s=%d already=%d conflict=%d failed=%d\n", restore ? "restored" : "applied", changed, already, conflict, failed);
    return failed ? 1 : 0;
}

int main(int argc, char **argv) {
    SCPreferencesRef prefs = SCPreferencesCreate(NULL, CFSTR("Kalm"), NULL);
    if (!prefs) { fprintf(stderr, "Cannot open network preferences\n"); return 1; }
    if (argc == 2 && !strcmp(argv[1], "status")) return status(prefs);
    int restore = argc == 2 && !strcmp(argv[1], "restore");
    if (argc != 1 && !restore) { fprintf(stderr, "usage: kalm-net [restore|status]\n"); return 2; }
    if (geteuid() != 0) { fprintf(stderr, "needs root\n"); return 1; }
    return change(prefs, restore);
}
