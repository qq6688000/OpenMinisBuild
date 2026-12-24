#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#include <os/lock.h>
#include <fcntl.h>
#include <sys/stat.h>
#include <string.h>
#include <stdlib.h>
#include <unistd.h>

// FrostBoost 0.5.1 — 对齐已验证的 ThermalFuse 实现。
// 关键差异（相对 0.5.0 崩溃版）：
//  1) 用 MSHookMessageEx（ellekit 导出的 substrate API），不再用纯 runtime。
//  2) %ctor 里 enabled=NO 时完全不装 hook（总开关关就彻底退出）。
//  3) initProduct: 里用 objc_msgSend 直接调 putDeviceInThermalSimulationMode:，
//     不用 NSInvocation（私有类方法签名不可靠，异常会打断 CommonProduct 初始化）。
//  4) 新增 NSDictionary +dictionaryWithContentsOfFile: hook，改写 ThermalMonitor
//     配置（expectsCPMSSupport=0 + 拉平亮度曲线）——这是解除降频的核心机制。
// 本文件用 -undefined dynamic_lookup 链接，MSHookMessageEx 由 ellekit 在运行时解析。

extern void MSHookMessageEx(Class cls, SEL sel, IMP imp, IMP *result);

#define FB_DIR  "/var/mobile/Library/Preferences"
#define FB_STAT FB_DIR "/com.minis.frostboost.status.plist"
#define FB_CONF FB_DIR "/com.minis.frostboost.plist"
#define FB_LOG  FB_DIR "/com.minis.frostboost.load.log"

// hook 位（诊断）
enum {
    FB_H_INIT      = 0x0001,
    FB_H_NOMINAL   = 0x0002,
    FB_H_TRYACT    = 0x0004,
    FB_H_SIMLIGHT  = 0x0008,
    FB_H_POWERZONE = 0x0010,
    FB_H_MCS      = 0x0020,
    FB_H_PRESSURE = 0x0040,
    FB_H_TSTATE   = 0x0080,
    FB_H_SENSOR   = 0x0100,
    FB_H_DICT     = 0x0200,
    FB_H_CLASSPROD = 0x4000,
    FB_H_CLASSHID  = 0x8000,
    FB_H_CLASSDICT = 0x10000
};

typedef struct {
    unsigned mask;
    int enabled, forceNominal, blockSensor;
    int nominalAt;
    uint32_t swallows;
    uint32_t seenCPU, fixedCPU, seenGPU, fixedGPU, seenPKG, fixedPKG;
    uint32_t dictPatches;
} FBState;

static FBState p;
static os_unfair_lock guard = OS_UNFAIR_LOCK_INIT;
static int fbTick = 0;
static int fbLogged = 0;

static void fbLog(NSString *msg) {
    if (!msg) return;
    int fd = open(FB_LOG, O_WRONLY | O_APPEND | O_CREAT, 0644);
    if (fd < 0) return;
    NSString *line = [NSString stringWithFormat:@"[%@] %@\n", [NSDate date], msg];
    const char *s = [line UTF8String];
    if (s) write(fd, s, strlen(s));
    close(fd);
}

static int fbBool(NSDictionary *d, NSString *key, int def) {
    id v = d ? d[key] : nil;
    if (!v) return def;
    return [v boolValue];
}

static void fbReload(void) {
    @autoreleasepool {
        NSDictionary *d = [NSDictionary dictionaryWithContentsOfFile:@FB_CONF];
        os_unfair_lock_lock(&guard);
        p.enabled    = fbBool(d, @"enabled", 1);
        p.forceNominal = fbBool(d, @"forceNominal", 1);
        p.blockSensor = fbBool(d, @"blockSensor", 1);
        os_unfair_lock_unlock(&guard);
    }
}

static void fbSwallows(void) {
    os_unfair_lock_lock(&guard);
    ++p.swallows;
    os_unfair_lock_unlock(&guard);
}

static void fbStatus(void) {
    os_unfair_lock_lock(&guard);
    NSDictionary *d = @{
        @"enabled": @(p.enabled), @"forceNominal": @(p.forceNominal),
        @"blockSensor": @(p.blockSensor),
        @"mask": @(p.mask),
        @"nominal": @(p.nominalAt != 0), @"nominalAt": @(p.nominalAt),
        @"swallows": @(p.swallows),
        @"seenCPU": @(p.seenCPU), @"fixedCPU": @(p.fixedCPU),
        @"seenGPU": @(p.seenGPU), @"fixedGPU": @(p.fixedGPU),
        @"seenPKG": @(p.seenPKG), @"fixedPKG": @(p.fixedPKG),
        @"dictPatches": @(p.dictPatches),
        @"pid": @(getpid()), @"at": @([[NSDate date] timeIntervalSince1970])
    };
    os_unfair_lock_unlock(&guard);
    [d writeToFile:@FB_STAT atomically:YES];
}

#pragma mark - CommonProduct 温控解除（对齐 ThermalFuse）

typedef id (*FBInitProductFn)(id, SEL, id);
typedef void (*FBVoidFn)(id, SEL);
typedef void (*FBVoidIntFn)(id, SEL, int);
typedef long long (*FBInt64Fn)(id, SEL);
typedef void (*FBVoidIntIdFn)(id, SEL, int, id);
typedef id (*FBDictFn)(id, SEL, id);

static FBInitProductFn impInitProduct;
static FBVoidFn impTryAction, impSimLight, impPowerZone, impMCS, impTState;
static FBInt64Fn impPressure;
static FBVoidIntIdFn impHandleTemp;
static FBDictFn impDictWithContents;

static id fbInitProduct(id self, SEL _cmd, id arg) {
    if (!impInitProduct) return nil;
    id r = impInitProduct(self, _cmd, arg);
    if (r && p.enabled && p.forceNominal) {
        @try {
            SEL mode = sel_registerName("putDeviceInThermalSimulationMode:");
            ((void(*)(id, SEL, NSString*))objc_msgSend)(r, mode, @"nominal");
            os_unfair_lock_lock(&guard);
            p.mask |= FB_H_NOMINAL;
            p.nominalAt = (int)time(NULL);
            os_unfair_lock_unlock(&guard);
            fbLog(@"CommonProduct 建实例后已切 nominal 模拟模式");
        } @catch (NSException *e) {
            fbLog([@"nominal 设置异常: " stringByAppendingString:e.reason]);
        }
    }
    return r;
}

static void fbTryTakeAction(id self, SEL _cmd) {
    (void)self; (void)_cmd;
    fbSwallows();
}
static void fbSimLight(id self, SEL _cmd) {
    (void)self; (void)_cmd;
    fbSwallows();
}
static void fbPowerZone(id self, SEL _cmd) {
    (void)self; (void)_cmd;
    fbSwallows();
}
static void fbMCS(id self, SEL _cmd) {
    (void)self; (void)_cmd;
    fbSwallows();
}
static long long fbPressure(id self, SEL _cmd) {
    (void)self; (void)_cmd;
    return 0;
}
static void fbSetState(id self, SEL _cmd, int st) {
    (void)self; (void)_cmd; (void)st;
    fbSwallows();
}
static void fbHandleTemp(id self, SEL _cmd, int type, id svc) {
    (void)self; (void)_cmd; (void)type; (void)svc;
    fbSwallows();
}

// ThermalMonitor 配置改写：expectsCPMSSupport=0 + 拉平亮度曲线（对齐 ThermalFuse）
static id fbPatchPlist(NSDictionary *src) {
    NSMutableDictionary *dict = [src mutableCopy];
    NSDictionary *bc = dict[@"backlightComponentControl"];
    if (![bc isKindOfClass:[NSDictionary class]]) return dict;
    NSMutableDictionary *m = [bc mutableCopy];
    for (NSString *key in @[@"BacklightBrightness", @"BacklightPower"]) {
        NSArray *arr = m[key];
        if ([arr isKindOfClass:[NSArray class]] && arr.count > 1) {
            NSMutableArray *a = [arr mutableCopy];
            id first = a.firstObject;
            for (NSUInteger i = 1; i < a.count; i++) a[i] = first;
            m[key] = a;
        }
    }
    m[@"expectsCPMSSupport"] = @0;
    dict[@"backlightComponentControl"] = m;
    os_unfair_lock_lock(&guard);
    ++p.dictPatches;
    os_unfair_lock_unlock(&guard);
    return dict;
}

static id fbDictWithContents(id self, SEL _cmd, id path) {
    if (!impDictWithContents) return nil;
    id result = impDictWithContents(self, _cmd, path);
    if ([path isKindOfClass:[NSString class]] &&
        [path rangeOfString:@"/System/Library/ThermalMonitor/"].location != NSNotFound &&
        [result isKindOfClass:[NSDictionary class]]) {
        return fbPatchPlist(result);
    }
    return result;
}

// 类存在且方法存在才 hook；缺方法就跳过，绝不 MSHookMessageEx(NULL)
static void fbHook(Class cls, const char *name, IMP imp, IMP *origOut, unsigned bit) {
    if (!cls) return;
    SEL s = sel_registerName(name);
    if (!class_getInstanceMethod(cls, s)) {
        fbLog([@"缺方法: " stringByAppendingString:[NSString stringWithUTF8String:name]]);
        return;
    }
    MSHookMessageEx(cls, s, imp, origOut);
    os_unfair_lock_lock(&guard);
    p.mask |= bit;
    os_unfair_lock_unlock(&guard);
    fbLog([@"hooked " stringByAppendingString:[NSString stringWithUTF8String:name]]);
}

static void fbInstall(void) {
    @autoreleasepool {
        Class prod = objc_getClass("CommonProduct");
        Class hid  = objc_getClass("HidSensors");
        Class dict = objc_getClass("NSDictionary");

        os_unfair_lock_lock(&guard);
        if (prod) p.mask |= FB_H_CLASSPROD;
        if (hid)  p.mask |= FB_H_CLASSHID;
        if (dict) p.mask |= FB_H_CLASSDICT;
        os_unfair_lock_unlock(&guard);

        if (!prod && !hid) {
            fbLog(@"CommonProduct/HidSensors 都不存在，接口与 iOS 16 不符，未挂 hook");
            return;
        }

        if (prod) {
            SEL initSel = sel_registerName("initProduct:");
            if (class_getInstanceMethod(prod, initSel)) {
                MSHookMessageEx(prod, initSel, (IMP)fbInitProduct, (IMP *)&impInitProduct);
                p.mask |= FB_H_INIT;
                fbLog(@"hooked CommonProduct.initProduct:");
            } else {
                fbLog(@"缺 CommonProduct.initProduct:，跳过");
            }

            fbHook(prod, "tryTakeAction", (IMP)fbTryTakeAction, (IMP*)&impTryAction, FB_H_TRYACT);
            fbHook(prod, "simulateLightThermalPressure", (IMP)fbSimLight, (IMP*)&impSimLight, FB_H_SIMLIGHT);
            fbHook(prod, "updatePowerzoneTelemetry", (IMP)fbPowerZone, (IMP*)&impPowerZone, FB_H_POWERZONE);
            fbHook(prod, "handleMCSThermalPressure", (IMP)fbMCS, (IMP*)&impMCS, FB_H_MCS);
            fbHook(prod, "thermalPressureLevel", (IMP)fbPressure, (IMP*)&impPressure, FB_H_PRESSURE);
            fbHook(prod, "setThermalState:", (IMP)fbSetState, (IMP*)&impTState, FB_H_TSTATE);
        }

        if (hid) {
            fbHook(hid, "handleTemperatureEvent:service:", (IMP)fbHandleTemp, (IMP*)&impHandleTemp, FB_H_SENSOR);
        }

        if (dict) {
            Class meta = object_getClass((id)dict);
            SEL s = sel_registerName("dictionaryWithContentsOfFile:");
            if (meta && class_getClassMethod(dict, s)) {
                MSHookMessageEx(meta, s, (IMP)fbDictWithContents, (IMP *)&impDictWithContents);
                if (!impDictWithContents) {
                    fbLog(@"dictionaryWithContentsOfFile: hook 失败，orig 为空，撤退");
                } else {
                    p.mask |= FB_H_DICT;
                    fbLog(@"hooked NSDictionary.dictionaryWithContentsOfFile:");
                }
            } else {
                fbLog(@"缺 dictionaryWithContentsOfFile:，跳过");
            }
        }
    }
}

__attribute__((constructor)) static void fbInit(void) {
    @autoreleasepool {
        const char *prog = getprogname();
        BOOL thermal = prog && strstr(prog, "thermalmonitord") != NULL;
        fbLog([NSString stringWithFormat:@"ctor prog=%s thermal=%d pid=%d",
               prog ? prog : "?", thermal, getpid()]);
        // 只在这个守护进程里接管。别处加载不挂任何 hook，避免影响前台应用。
        if (!thermal) return;
        fbReload();
        if (!p.enabled) {
            fbLog(@"enabled=0，不装 hook（总开关关闭），等待面板打开后热装");
        } else {
            fbInstall();
            fbStatus();
            fbLog([NSString stringWithFormat:@"0.5.2 loaded mask=%u enabled=%d forceNominal=%d",
                   p.mask, p.enabled, p.forceNominal]);
        }
        // 无论 enabled 状态都起 timer：支持"打开总开关后热装 hook"，不用重启进程。
        dispatch_source_t t = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0,
            dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_BACKGROUND, 0));
        dispatch_source_set_timer(t, dispatch_time(DISPATCH_TIME_NOW, 5ull * NSEC_PER_SEC),
                                  5ull * NSEC_PER_SEC, 1ull * NSEC_PER_SEC);
        dispatch_source_set_event_handler(t, ^{ @autoreleasepool {
            fbReload();
            // 热装：总开关从 0→1 且还没装 hook，就现在装。
            if (p.enabled && !(p.mask & FB_H_INIT)) {
                fbLog(@"检测到总开关打开，热装 hook");
                fbInstall();
                fbStatus();
            }
            if (++fbTick % 6 == 0) fbStatus();
            if (fbTick == 6 && !(p.mask & FB_H_NOMINAL) && p.enabled && p.forceNominal) {
                fbLog(@"nominal 30 秒未设置，检查 initProduct: 是否触发");
            }
        } });
        dispatch_resume(t);
    }
}
