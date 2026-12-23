#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import "Policy.h"
#include <os/lock.h>
#include <sys/sysctl.h>
#include <sys/stat.h>
#include <stdlib.h>
#include <unistd.h>

#define FB_CONF "/var/mobile/Library/Preferences/com.minis.frostboost.plist"
#define FB_STAT "/var/mobile/Library/Preferences/com.minis.frostboost.status.plist"

static FBState policy;
static os_unfair_lock guard = OS_UNFAIR_LOCK_INIT;
static volatile int enabled = 1;
static unsigned mask;
static IMP previous[2];
static time_t confStamp;
static int tick;

static void fbReload(int force) {
    struct stat st;
    if (!force && stat(FB_CONF, &st) == 0 && st.st_mtime == confStamp) return;
    confStamp = stat(FB_CONF, &st) == 0 ? st.st_mtime : 0;
    NSDictionary *d = [NSDictionary dictionaryWithContentsOfFile:@FB_CONF];
    enabled = [d isKindOfClass:NSDictionary.class] && d[@"enabled"] ? [d[@"enabled"] boolValue] : 1;
    if (!enabled) { os_unfair_lock_lock(&guard); fbReset(&policy); os_unfair_lock_unlock(&guard); }
}

static int adjust(int i, __unsafe_unretained id object, int request, int source) {
    if (!enabled) return request;
    NSProcessInfo *p = NSProcessInfo.processInfo;
    uint64_t now = clock_gettime_nsec_np(CLOCK_MONOTONIC) / 1000000000ULL;
    os_unfair_lock_lock(&guard);
    int out = fbApply(&policy, i, (uintptr_t)(__bridge void *)object, source, request,
                      now, (int)p.thermalState, p.isLowPowerModeEnabled);
    os_unfair_lock_unlock(&guard);
    return out;
}
#define FB_SETTER(fn, i) \
static void fn(__unsafe_unretained id o, SEL s, int w, int src) { \
    int v = adjust(i, o, w, src); \
    ((void (*)(__unsafe_unretained id, SEL, int, int))previous[i])(o, s, v, src); \
}
FB_SETTER(cpu, 0)
FB_SETTER(gpu, 1)

static BOOL attach(Class cls, const char *name, IMP sub, int i) {
    SEL sel = sel_registerName(name);
    Method m = class_getInstanceMethod(cls, sel);
    if (!m || method_getNumberOfArguments(m) != 4) return NO;
    char ret[12] = {0}, a[12] = {0}, b[12] = {0};
    method_getReturnType(m, ret, sizeof ret);
    method_getArgumentType(m, 2, a, sizeof a);
    method_getArgumentType(m, 3, b, sizeof b);
    if (strcmp(ret, "v") || (strcmp(a, "i") && strcmp(a, "I")) ||
        (strcmp(b, "i") && strcmp(b, "I"))) return NO;
    IMP orig = method_getImplementation(m);
    if (!orig || orig == sub) return NO;
    previous[i] = orig;
    if (!class_addMethod(cls, sel, sub, method_getTypeEncoding(m))) {
        if (method_getImplementation(m) != orig) return NO;
        method_setImplementation(m, sub);
    }
    return class_getMethodImplementation(cls, sel) == sub;
}

static void fbStatus(void) {
    NSProcessInfo *p = NSProcessInfo.processInfo;
    os_unfair_lock_lock(&guard);
    uint32_t seenC = policy.seen[0], chgC = policy.changed[0];
    uint32_t seenG = policy.seen[1], chgG = policy.changed[1];
    os_unfair_lock_unlock(&guard);
    NSDictionary *d = @{ @"enabled": @(enabled), @"hooks": @(mask),
                         @"thermal": @((int)p.thermalState), @"lowPower": @(p.isLowPowerModeEnabled),
                         @"seenCPU": @(seenC), @"fixedCPU": @(chgC),
                         @"seenGPU": @(seenG), @"fixedGPU": @(chgG),
                         @"pid": @(getpid()), @"at": @([[NSDate date] timeIntervalSince1970]) };
    [d writeToFile:@FB_STAT atomically:YES];
}

__attribute__((constructor)) static void fbInit(void) {
    @autoreleasepool {
        if (strcmp(getprogname(), "thermalmonitord")) return;
        fbReload(1);
        char model[64] = {0}; size_t n = sizeof model;
        if (sysctlbyname("hw.machine", model, &n, NULL, 0) == 0 && !strcmp(model, "iPhone15,3") &&
            NSProcessInfo.processInfo.operatingSystemVersion.majorVersion == 16) {
            Class cls = objc_lookUpClass("MitigationController");
            if (cls && attach(cls, "setCPUPowerCeiling:fromDecisionSource:", (IMP)cpu, 0)) mask |= 1;
            if (cls && attach(cls, "setGPUPowerCeiling:fromDecisionSource:", (IMP)gpu, 1)) mask |= 2;
        }
        NSLog(@"[FrostBoost] 0.1.0 loaded hooks=%u enabled=%d", mask, enabled);
        fbStatus();
        dispatch_source_t t = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0,
            dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_BACKGROUND, 0));
        dispatch_source_set_timer(t, dispatch_time(DISPATCH_TIME_NOW, 5ull * NSEC_PER_SEC),
                                  5ull * NSEC_PER_SEC, 1ull * NSEC_PER_SEC);
        dispatch_source_set_event_handler(t, ^{ @autoreleasepool { fbReload(0); if (++tick % 6 == 0) fbStatus(); } });
        dispatch_resume(t);
    }
}
