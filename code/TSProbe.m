#import "TSPrefix.h"

// 设备侧 API 探针：把关键私有选择器在不在全部写进日志，
// 这样 v0.1.1 不用盲猜，直接按日志补。
void TSDumpAPISurface(void) {
    NSDictionary<NSString *, NSArray<NSString *> *> *probes = @{
        @"UIScenePresentationManager": @[@"createPresenterForScene:",
                                         @"createPresenterForScene:withSessionRole:",
                                         @"_createPresenterForScene:",
                                         @"presenterForScene:",
                                         @"defaultPresentationContext",
                                         @"addObserver:"],
        @"_UIScenePresenter": @[@"activate", @"deactivate", @"presentationView",
                                @"setPriority:", @"setHostContext:",
                                @"setPresentationContext:", @"hostContext"],
        @"FBScene": @[@"uiPresentationManager", @"clientProcess", @"settings",
                      @"updateSettings:withTransitionContext:completion:", @"handle",
                      @"snapshot"],
        @"FBSceneManager": @[@"sharedInstance", @"sceneWithIdentifier:",
                             @"enumerateScenesWithBlock:", @"allScenes"],
        @"SBSceneManager": @[@"settingsForScene:proposedSettings:",
                             @"sceneHandleForScene:", @"existingSceneHandleForScene:",
                             @"sceneManagerForDisplayIdentity:"],
        @"SBMainDisplaySceneManager": @[@"sharedInstance", @"sceneHandleForScene:",
                                        @"sceneWithIdentifier:", @"sceneManagerForDisplayIdentity:"],
        @"SBSceneManagerCoordinator": @[@"sharedInstance", @"mainDisplaySceneManager",
                                        @"sceneDeactivationManager"],
        @"SBDeviceApplicationSceneHandle": @[@"saveSuspendSnapshot:", @"scene",
                                             @"application", @"sceneHandle"],
        @"SBDeviceApplicationSceneViewController": @[@"initWithSceneHandle:",
                                                     @"initWithSceneHandle:displayIdentity:",
                                                     @"initWithSceneHandle:sceneView:",
                                                     @"sceneHandle", @"sceneView"],
        @"UIApplicationSceneDeactivationManager": @[@"newAssertionWithReason:",
                                                     @"sharedManager"],
        @"SBApplicationController": @[@"sharedInstance", @"applicationWithBundleIdentifier:"],
        @"SBMainWorkspace": @[@"sharedInstance", @"requestTransitionWithOptions:builder:validator:",
                              @"handleHomeButtonPress"],
    };

    TSLog(@"---- API probe start ----");
    [probes enumerateKeysAndObjectsUsingBlock:^(NSString *clsName, NSArray *sels, BOOL *stop) {
        Class C = NSClassFromString(clsName);
        if (!C) { TSLog(@"probe %@ = MISSING CLASS", clsName); return; }
        NSMutableArray *present = [NSMutableArray array];
        NSMutableArray *absent = [NSMutableArray array];
        for (NSString *s in sels) {
            SEL sel = sel_registerName(s.UTF8String);
            BOOL inst = [C instancesRespondToSelector:sel];
            BOOL cls = [C respondsToSelector:sel];
            if (inst || cls) [present addObject:s]; else [absent addObject:s];
        }
        TSLog(@"probe %@ have=[%@] miss=[%@]", clsName,
              [present componentsJoinedByString:@","],
              [absent componentsJoinedByString:@","]);
    }];

    id mgr = TSMsg0(NSClassFromString(@"FBSceneManager"), "sharedInstance");
    if (mgr) {
        SEL enumSel = sel_registerName("enumerateScenesWithBlock:");
        if ([mgr respondsToSelector:enumSel]) {
            __block int n = 0;
            __block NSMutableString *sample = [NSMutableString string];
            ((void (*)(id, SEL, id))objc_msgSend)(mgr, enumSel, ^(id scene) {
                n++;
                if (n <= 6) {
                    [sample appendFormat:@"[%@:%@] ", TSMsg0(scene, "identifier"),
                                        [TSSceneBridge bundleIDForScene:scene]];
                }
            });
            TSLog(@"probe scenes count=%d sample=%@", n, sample);
        }
    }
    TSLog(@"---- API probe end ----");
}
