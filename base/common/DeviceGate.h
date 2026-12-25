// DeviceGate.h -- iPhone/iPad allowlist for the iOS port. RootHide runs this in loaders and the root helper; use hardware model, not UIKit idiom.
#pragma once
#include <sys/sysctl.h>
#include <string.h>
#include <stdint.h>
#include <notify.h>
#if DEBUG
#include <stdio.h>
#include <errno.h>
#endif

#if DEBUG
// Test builds only: /tmp/msb-fakemodel holding a model (e.g. iPhone14,2) makes the tweak act as on that device. The apps are sandboxed and cannot read
// /tmp, so every process that can read it (SpringBoard, Settings, the helper) passes its verdict on in this state (1 = no iPad) and the apps follow it.
#define MSBD_DEVICE_FAKE_STATE "com.besiktasliseba.macstatusbaranddock.fakemodel"
static inline int MSBDFakeModelFile(char *m, size_t size) {   // 1 read, 0 no file, -1 not readable here (sandbox)
    FILE *f = fopen("/tmp/msb-fakemodel", "r");
    if (!f) return errno == ENOENT ? 0 : -1;
    int ok = fgets(m, (int)size, f) != NULL;
    fclose(f);
    if (ok) m[strcspn(m, "\r\n ")] = 0;
    return ok && m[0] ? 1 : 0;
}
static inline uint64_t MSBDFakeModelState(void) {
    int t = 0; uint64_t v = 0;
    if (notify_register_check(MSBD_DEVICE_FAKE_STATE, &t) != NOTIFY_STATUS_OK) return 0;
    notify_get_state(t, &v);
    notify_cancel(t);
    return v;
}
#endif

// 1 on an Apple mobile device supported by this port. Unknown model fails closed.
static inline int MSBDIsSupportedDevice(void) {
    static int supported = -1;
    if (supported >= 0) return supported;
    char m[64]; size_t n = sizeof(m) - 1;
    memset(m, 0, sizeof(m));
#if DEBUG
    int fake = MSBDFakeModelFile(m, sizeof(m));
    if (fake >= 0) {
        uint64_t unsupported = fake && strncmp(m, "iPhone", 6) != 0;
        if (MSBDFakeModelState() != unsupported) { int t = 0; if (notify_register_check(MSBD_DEVICE_FAKE_STATE, &t) == NOTIFY_STATUS_OK) notify_set_state(t, unsupported); }
        if (fake) return supported = !unsupported;
    } else if (MSBDFakeModelState()) return supported = 0;
    memset(m, 0, sizeof(m));
#endif
    if (sysctlbyname("hw.machine", m, &n, NULL, 0) != 0) return supported = 0;
    return supported = strncmp(m, "iPhone", 6) == 0;
}
