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
    if (![TSSplitManager shared].active) return result;
    return [TSSceneBridge gateSettingsForScene:scene proposed:result];
}

// ---------------- hook: FBScene -updateSettings:withTransitionContext:completion:（只观测） ----------------
static void (*orig_updateSettings)(id, SEL, id, id, id) = NULL;
static id ts_updateSettings(id self, SEL _cmd, id settings, id ctx, id completion) {
    if (orig_updateSettings) orig_updateSettings(self, _cmd, settings, ctx, completion);
    return nil;
}

// ---------------- hook: SBDeviceApplicationSceneHandle -saveSuspendSnapshot: ----------------
static void (*orig_saveSuspendSnapshot)(id, SEL, id) = NULL;
static void ts_saveSuspendSnapshot(id self, SEL _cmd, id snapshot) {
    if ([TSSplitManager shared].active) {
        id scene = TSMsg0(self, "scene");
        if (scene && [TSSceneBridge isKeepingScene:scene]) {
            TSLog(@"skip suspend snapshot %@", TSMsg0(scene, "identifier"));
            return;
        }
    }
    if (orig_saveSuspendSnapshot) orig_saveSuspendSnapshot(self, _cmd, snapshot);
}

static void ts_install_hook(Class cls, const char *selName, IMP newImp, IMP *origOut) {
    if (!cls) return;
    SEL sel = sel_registerName(selName);
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) {
        TSLog(@"hook miss %s %s", class_getName(cls), selName);
        return;
    }
    if (origOut) *origOut = method_getImplementation(m);
    method_setImplementation(m, newImp);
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

    Class fbScene = NSClassFromString(@"FBScene");
    if (fbScene) {
        ts_install_hook(fbScene, "updateSettings:withTransitionContext:completion:", (IMP)ts_updateSettings, (IMP *)&orig_updateSettings);
    }

    Class handleCls = NSClassFromString(@"SBDeviceApplicationSceneHandle");
    if (!handleCls) handleCls = NSClassFromString(@"SBApplicationSceneHandle");
    if (handleCls) {
        ts_install_hook(handleCls, "saveSuspendSnapshot:", (IMP)ts_saveSuspendSnapshot, (IMP *)&orig_saveSuspendSnapshot);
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

    ts_install_hooks();
    TSLog(@"hooks installed, scheduling UI");
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        @try { TSDumpAPISurface(); } @catch (NSException *e) { TSLog(@"probe exception %@", e.reason); }
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        TSInstallUI();
    });
}
