#import "TSPrefix.h"

BOOL TSIsDisabled(void);
BOOL TSBootTick(void);
void TSResetSafeMode(void);
void TSInstallUI(void);
void TSDumpAPISurface(void);

static BOOL g_hooksInstalled = NO;

// ---------------- hook: SBSceneManager -settingsForScene:proposedSettings: ----------------
static id (*orig_settingsForScene)(id, SEL, id, id) = NULL;

static id ts_settingsForScene(id self, SEL _cmd, id scene, id proposed) {
    id result = orig_settingsForScene ? orig_settingsForScene(self, _cmd, scene, proposed) : proposed;
    @try { return [TSSceneBridge gateSettingsForScene:scene proposed:result]; }
    @catch (__unused NSException *e) { return result; }
}

// 已删除无作用的 FBScene 转发 hook 及快照拦截，缩小系统挂接面。

static void ts_install_hook(Class cls, const char *selName, IMP newImp, IMP *origOut) {
    if (!cls) return;
    SEL sel = sel_registerName(selName);
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) {
        TSLog(@"hook miss %s %s", class_getName(cls), selName);
        return;
    }
    NSMethodSignature *sig = [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(m)];
    if (sig.numberOfArguments != 4 || *TSType(sig.methodReturnType) != '@' ||
        *TSType([sig getArgumentTypeAtIndex:2]) != '@' ||
        *TSType([sig getArgumentTypeAtIndex:3]) != '@') {
        TSLog(@"hook signature rejected %s", selName); return;
    }
    if (origOut) *origOut = method_getImplementation(m);
    // 若方法来自父类，在目标类新增覆盖，绝不修改父类方法体。
    if (!class_addMethod(cls, sel, newImp, method_getTypeEncoding(m)))
        class_replaceMethod(cls, sel, newImp, method_getTypeEncoding(m));
    TSLog(@"hook ok %s %s type=%s", class_getName(cls), selName, method_getTypeEncoding(m));
}

static void ts_install_hooks(void) {
    if (g_hooksInstalled) return;
    g_hooksInstalled = YES;

    Class sceneMgr = NSClassFromString(@"SBSceneManager");
    if (sceneMgr) {
        ts_install_hook(sceneMgr, "settingsForScene:proposedSettings:", (IMP)ts_settingsForScene, (IMP *)&orig_settingsForScene);
    } else {
        TSLog(@"no SBSceneManager");
    }


}

__attribute__((constructor)) static void TwinSplitInit(void) {
    if (strcmp(getprogname(), "SpringBoard") != 0) return;

    TSLog(@"=== TwinSplit %s loading ===", TS_VERSION);

    if (TSIsDisabled()) {
        TSLog(@"safe mode: disabled file present, skipping");
        return;
    }
    if (!TSBootTick()) {
        TSLog(@"safe mode: too many bad starts, disabling");
        return;
    }

    @try { ts_install_hooks(); }
    @catch (NSException *e) { TSLog(@"hook setup rejected %@", e.name); return; }
    TSLog(@"hooks installed, scheduling UI");
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        @try { TSDumpAPISurface(); } @catch (NSException *e) { TSLog(@"probe exception %@", e.reason); }
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        @try { TSInstallUI(); } @catch (NSException *e) { TSLog(@"UI setup rejected %@", e.name); }
    });
}
