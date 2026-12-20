#import "TSPrefix.h"

BOOL TSIsDisabled(void);
BOOL TSBootTick(void);
void TSResetSafeMode(void);
void TSInstallUI(void);
void TSDumpAPISurface(void);

static BOOL g_hooksInstalled = NO;

// 早于 Objective-C 日志和场景初始化写入，区分“未注入”和“入口失败”。
static void ts_early_marker(void) {
    const char *prog = getprogname();
    const char *name = prog ?: "<null>";
    (void)mkdir(TS_LOG_DIR_C, 0755);
    int fd = open(TS_LOG_DIR_C "/load.marker", O_WRONLY | O_CREAT | O_APPEND, 0644);
    if (fd < 0) return;
    char line[160];
    int n = snprintf(line, sizeof(line), "process=%s pid=%d\\n", name, (int)getpid());
    if (n > 0) (void)write(fd, line, (size_t)(n < (int)sizeof(line) ? n : (int)sizeof(line)));
    close(fd);
}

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
    const char *prog = getprogname();
    ts_early_marker();
    if (!prog || (strcmp(prog, "SpringBoard") != 0 && strncmp(prog, "SpringBoard-", 12) != 0)) return;

    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        @autoreleasepool {
            @try {
                TSLog(@"=== TwinSplit %s loading process=%s ===", TS_VERSION, prog);
                // 启动计数/停用标记的磁盘访问不占用 SpringBoard 主线程。
                if (TSIsDisabled() || !TSBootTick()) {
                    TSLog(@"safe mode: skipping activation"); return;
                }
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    @try { ts_install_hooks(); TSInstallUI(); }
                    @catch (NSException *e) { TSLog(@"setup rejected %@", e.name); }
                });
            } @catch (NSException *e) { TSLog(@"startup rejected %@", e.name); }
        }
    });
}
