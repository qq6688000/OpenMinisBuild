#import "TSPrefix.h"

static id (*gCMOrigSettingsForScene)(id, SEL, id, id) = NULL;
static BOOL gCMSceneHookInstalled = NO;

static id CMSettingsForScene(id self, SEL command, id scene, id proposed) {
    id result = gCMOrigSettingsForScene ? gCMOrigSettingsForScene(self, command, scene, proposed) : proposed;
    @try {
        return [TSSceneBridge gateSettingsForScene:scene proposed:result];
    } @catch (NSException *exception) {
        TSLog(@"scene settings gate failed open: %@", exception.name);
        return result;
    }
}

static void CMInstallSceneGate(void) {
    if (gCMSceneHookInstalled) return;
    Class cls = NSClassFromString(@"SBSceneManager");
    if (!cls) {
        TSLog(@"SBSceneManager unavailable; scene gate not installed");
        return;
    }
    SEL selector = sel_registerName("settingsForScene:proposedSettings:");
    Method method = class_getInstanceMethod(cls, selector);
    if (!method) {
        TSLog(@"scene settings selector unavailable");
        return;
    }
    const char *encoding = method_getTypeEncoding(method);
    NSMethodSignature *signature = [NSMethodSignature signatureWithObjCTypes:encoding];
    if (!signature || signature.numberOfArguments != 4 || *TSType(signature.methodReturnType) != '@' ||
        *TSType([signature getArgumentTypeAtIndex:2]) != '@' ||
        *TSType([signature getArgumentTypeAtIndex:3]) != '@') {
        TSLog(@"scene settings ABI rejected");
        return;
    }
    IMP original = method_getImplementation(method);
    if (class_addMethod(cls, selector, (IMP)CMSettingsForScene, encoding)) {
        gCMOrigSettingsForScene = (id (*)(id, SEL, id, id))original;
    } else {
        gCMOrigSettingsForScene = (id (*)(id, SEL, id, id))class_replaceMethod(cls, selector, (IMP)CMSettingsForScene, encoding);
    }
    gCMSceneHookInstalled = gCMOrigSettingsForScene != NULL;
    TSLog(@"scene settings gate installed=%d", gCMSceneHookInstalled);
}

__attribute__((constructor)) static void CardMergeInitialize(void) {
    const char *program = getprogname();
    if (!program || strcmp(program, "SpringBoard") != 0) return;

    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        @autoreleasepool {
            @try {
                TSLog(@"=== 卡片合流 %s start process=%s ===", TS_VERSION, program);
                if (TSIsDisabled() || !TSBootTick()) {
                    TSLog(@"safe mode active; hooks skipped");
                    return;
                }
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    @try {
                        CMInstallSceneGate();
                        TSInstallCardMerge();
                        TSInstallUI();
                    } @catch (NSException *exception) {
                        TSLog(@"delayed setup rejected %@", exception.name);
                    }
                });
            } @catch (NSException *exception) {
                TSLog(@"startup rejected %@", exception.name);
            }
        }
    });
}
