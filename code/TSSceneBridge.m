#import "TSPrefix.h"

static NSMutableDictionary<NSString *, NSValue *> *g_frames;      // sceneIdentifier -> pane frame
static NSMutableDictionary<NSString *, NSString *> *g_owners;     // sceneIdentifier -> bundleID
static NSMutableArray *g_assertions;

static void ts_registry_init(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        g_frames = [NSMutableDictionary dictionary];
        g_owners = [NSMutableDictionary dictionary];
        g_assertions = [NSMutableArray array];
    });
}

@implementation TSSceneBridge

+ (id)sceneManager {
    Class C = NSClassFromString(@"FBSceneManager");
    if (!C) return nil;
    return TSMsg0(C, "sharedInstance");
}

+ (NSString *)bundleIDForScene:(id)scene {
    id proc = TSMsg0(scene, "clientProcess");
    NSString *bid = TSMsg0(proc, "bundleIdentifier");
    if (!bid) bid = TSMsg0(proc, "applicationIdentifier");
    if (!bid) bid = TSMsg0(scene, "identifier");
    return bid;
}

+ (id)frontmostApplication {
    @try {
        // 不枚举并猜测后台应用；优先读取 SpringBoard 当前前台应用。
        id sb = [UIApplication sharedApplication];
        id direct = TSMsg0(sb, "_accessibilityFrontMostApplication");
        if (direct) return direct;
        NSArray *classes = @[@"SBUIController", @"SBApplicationController", @"SBMainWorkspace", @"SBWorkspaceController"];
        for (NSString *name in classes) {
            Class C = NSClassFromString(name);
            if (!C) continue;
            id obj = TSMsg0(C, "sharedInstance");
            if (!obj) obj = TSMsg0(C, "sharedController");
            id app = TSMsg0(obj, "frontmostApplication");
            if (!app) app = TSMsg0(obj, "frontmostApp");
            if (app) return app;
        }
    } @catch (NSException *e) {
        TSLog(@"frontmost lookup exception: %@", e.name);
    }
    return nil;
}

+ (id)frontmostScene {
    id app = [self frontmostApplication];
    for (NSString *sel in @[@"mainScene", @"scene", @"activeScene"]) {
        id scene = TSMsg0(app, sel.UTF8String);
        if (scene) return scene;
    }

    id mgr = [self sceneManager];
    id all = TSMsg0(mgr, "allScenes");
    if (!all) all = TSMsg0(mgr, "_scenes");
    if ([all isKindOfClass:[NSArray class]] || [all isKindOfClass:[NSSet class]]) {
        NSString *frontBid = TSMsg0(app, "bundleIdentifier");
        if (!frontBid) frontBid = TSMsg0(app, "applicationBundleIdentifier");
        for (id scene in all) {
            NSString *bid = [self bundleIDForScene:scene];
            if (frontBid.length && [bid isEqualToString:frontBid]) return scene;
        }
        // 无可靠前台身份时直接失败，不拿任意后台场景冒充当前应用。
    }
    return nil;
}

+ (NSString *)frontmostBundleID {
    @try {
        id app = [self frontmostApplication];
        for (NSString *name in @[@"bundleIdentifier", @"applicationBundleIdentifier", @"bundleID"]) {
            id value = TSMsg0(app, name.UTF8String);
            if ([value isKindOfClass:[NSString class]] && [value length] &&
                ![value hasPrefix:@"com.apple.springboard"]) return value;
        }
    } @catch (NSException *e) {
        TSLog(@"frontmost identity rejected: %@", e.name);
    }
    // 宁可提示识别失败，也不拿任意 scene 的 identifier 当 bundle ID。
    TSLog(@"frontmost application unresolved; launch cancelled");
    return nil;
}

+ (id)sceneForBundleID:(NSString *)bundleID {
    if (!bundleID.length) return nil;
    id mgr = [self sceneManager];
    if (!mgr) return nil;

    // 1) 直接按标识取
    id direct = TSMsg1(mgr, "sceneWithIdentifier:", bundleID);
    if (direct) return direct;

    // 2) 枚举匹配
    __block id hit = nil;
    SEL enumSel = sel_registerName("enumerateScenesWithBlock:");
    if ([mgr respondsToSelector:enumSel]) {
        void (^block)(id) = ^(id scene) {
            if (hit) return;
            NSString *bid = [TSSceneBridge bundleIDForScene:scene];
            if ([bid isEqualToString:bundleID]) hit = scene;
        };
        ((void (*)(id, SEL, id))objc_msgSend)(mgr, enumSel, block);
        if (hit) return hit;
    }

    // 3) allScenes / _scenes
    id all = TSMsg0(mgr, "allScenes");
    if (!all) all = TSMsg0(mgr, "_scenes");
    if ([all isKindOfClass:[NSArray class]] || [all isKindOfClass:[NSSet class]]) {
        for (id scene in all) {
            if ([[TSSceneBridge bundleIDForScene:scene] isEqualToString:bundleID]) return scene;
        }
    }
    return nil;
}

+ (BOOL)launchBundleID:(NSString *)bundleID {
    if (!bundleID.length) return NO;
    Class WS = NSClassFromString(@"LSApplicationWorkspace");
    id ws = WS ? TSMsg0(WS, "defaultWorkspace") : nil;
    if (!ws) return NO;
    BOOL ok = NO;
    @try {
        SEL s = sel_registerName("openApplicationWithBundleID:");
        if ([ws respondsToSelector:s]) {
            ok = ((BOOL (*)(id, SEL, id))objc_msgSend)(ws, s, bundleID);
        }
    } @catch (NSException *e) {
        TSLog(@"launch exception %@", e.reason);
    }
    TSLog(@"launch %@ -> %d", bundleID, ok);
    return ok;
}

+ (void)pushFrame:(CGRect)frame toScene:(id)scene {
    if (!scene) return;
    Class S = NSClassFromString(@"UIMutableApplicationSceneSettings");
    id settings = S ? [[S alloc] init] : nil;
    if (!settings) { TSLog(@"no UIMutableApplicationSceneSettings"); return; }
    @try {
        if (TSResponds(settings, "setFrame:")) {
            ((void (*)(id, SEL, CGRect))objc_msgSend)(settings, sel_registerName("setFrame:"), frame);
        }
        if (TSResponds(settings, "setForeground:")) {
            ((void (*)(id, SEL, BOOL))objc_msgSend)(settings, sel_registerName("setForeground:"), YES);
        }
        if (TSResponds(settings, "setDeactivationReasons:")) {
            ((void (*)(id, SEL, unsigned long long))objc_msgSend)(settings, sel_registerName("setDeactivationReasons:"), 0ULL);
        }
        if (TSResponds(settings, "setInterfaceOrientation:")) {
            ((void (*)(id, SEL, long))objc_msgSend)(settings, sel_registerName("setInterfaceOrientation:"), 1L);
        }
        [scene updateSettings:settings withTransitionContext:nil completion:^(BOOL ok, NSError *err) {
            TSLog(@"pushFrame %@ ok=%d err=%@", [TSSceneBridge bundleIDForScene:scene], ok, err.localizedDescription);
        }];
    } @catch (NSException *e) {
        TSLog(@"pushFrame exception %@", e.reason);
    }
}

+ (void)keepScene:(id)scene bundleID:(NSString *)bundleID {
    ts_registry_init();
    if (!scene) return;
    NSString *key = TSMsg0(scene, "identifier") ?: bundleID;
    g_owners[key] = bundleID ?: @"?";
    TSLog(@"keep scene key=%@ bundle=%@", key, bundleID);
}

+ (void)releaseScene:(id)scene {
    ts_registry_init();
    NSString *key = TSMsg0(scene, "identifier");
    if (!key) return;
    [g_frames removeObjectForKey:key];
    [g_owners removeObjectForKey:key];
    TSLog(@"release scene %@", key);
}

+ (void)setFrame:(CGRect)frame forScene:(id)scene {
    ts_registry_init();
    NSString *key = TSMsg0(scene, "identifier");
    if (!key) return;
    g_frames[key] = [NSValue valueWithCGRect:frame];
}

+ (BOOL)isKeepingScene:(id)scene {
    ts_registry_init();
    NSString *key = TSMsg0(scene, "identifier");
    return key && g_owners[key] != nil;
}

+ (id)gateSettingsForScene:(id)scene proposed:(id)proposed {
    ts_registry_init();
    NSString *key = TSMsg0(scene, "identifier");
    if (!key) return proposed;
    NSValue *frameValue = g_frames[key];
    if (!frameValue) return proposed;

    @try {
        id mutable = [proposed respondsToSelector:@selector(mutableCopy)] ? [proposed mutableCopy] : nil;
        if (!mutable) return proposed;
        if (TSResponds(mutable, "setFrame:")) {
            ((void (*)(id, SEL, CGRect))objc_msgSend)(mutable, sel_registerName("setFrame:"), frameValue.CGRectValue);
        }
        if (TSResponds(mutable, "setForeground:")) {
            ((void (*)(id, SEL, BOOL))objc_msgSend)(mutable, sel_registerName("setForeground:"), YES);
        }
        if (TSResponds(mutable, "setDeactivationReasons:")) {
            ((void (*)(id, SEL, unsigned long long))objc_msgSend)(mutable, sel_registerName("setDeactivationReasons:"), 0ULL);
        }
        return mutable;
    } @catch (NSException *e) {
        TSLog(@"gate exception %@", e.reason);
    }
    return proposed;
}

+ (id)assertionManager {
    Class Coord = NSClassFromString(@"SBSceneManagerCoordinator");
    id coord = Coord ? TSMsg0(Coord, "sharedInstance") : nil;
    id mgr = coord ? TSMsg0(coord, "sceneDeactivationManager") : nil;
    if (!mgr) {
        Class M = NSClassFromString(@"UIApplicationSceneDeactivationManager");
        mgr = M ? TSMsg0(M, "sharedManager") : nil;
    }
    return mgr;
}

+ (void)acquireAssertions {
    ts_registry_init();
    id mgr = [self assertionManager];
    if (!mgr) { TSLog(@"no deactivation manager"); return; }
    @try {
        id assertion = TSMsg1(mgr, "newAssertionWithReason:", @"TwinSplit keeping panes alive");
        if (!assertion) { TSLog(@"no assertion object"); return; }
        BOOL (^pred)(id) = ^BOOL(id scene) { return [TSSceneBridge isKeepingScene:scene]; };
        if (TSResponds(assertion, "acquireWithPredicate:transitionContext:")) {
            ((void (*)(id, SEL, id, id))objc_msgSend)(assertion, sel_registerName("acquireWithPredicate:transitionContext:"), pred, nil);
        } else if (TSResponds(assertion, "acquireWithPredicate:")) {
            ((void (*)(id, SEL, id))objc_msgSend)(assertion, sel_registerName("acquireWithPredicate:"), pred);
        } else {
            TSLog(@"assertion has no acquire selector");
            return;
        }
        [g_assertions addObject:assertion];
        TSLog(@"assertion acquired (%lu)", (unsigned long)g_assertions.count);
    } @catch (NSException *e) {
        TSLog(@"assertion exception %@", e.reason);
    }
}

+ (void)releaseAssertions {
    ts_registry_init();
    for (id a in g_assertions) {
        @try { TSMsg0(a, "relinquish"); } @catch (__unused NSException *e) {}
    }
    [g_assertions removeAllObjects];
    TSLog(@"assertions released");
}

+ (NSArray *)installedApps {
    static NSMutableArray *cache;
    if (cache.count) return cache;
    NSMutableArray *out = [NSMutableArray array];
    @try {
        Class WS = NSClassFromString(@"LSApplicationWorkspace");
        id ws = WS ? TSMsg0(WS, "defaultWorkspace") : nil;
        id all = ws ? TSMsg0(ws, "allInstalledApplications") : nil;
        for (id proxy in all) {
            NSString *bid = TSMsg0(proxy, "bundleIdentifier");
            if (!bid.length) continue;
            if ([bid hasPrefix:@"com.apple.springboard"]) continue;
            if (TSMsgB0(proxy, "isHidden")) continue;
            NSString *name = TSMsg0(proxy, "localizedName") ?: bid;
            UIImage *icon = nil;
            @try {
                SEL iconSel = sel_registerName("iconDataForVariant:");
                if ([proxy respondsToSelector:iconSel]) {
                    id data = ((id (*)(id, SEL, long))objc_msgSend)(proxy, iconSel, 2L);
                    if ([data isKindOfClass:[NSData class]]) icon = [UIImage imageWithData:data];
                }
            } @catch (__unused NSException *e) {}
            if (!icon) {
                @try {
                    if (TSResponds(proxy, "applicationIconImageForFormat:precomposed:")) {
                        icon = ((id (*)(id, SEL, long, BOOL))objc_msgSend)(proxy,
                                sel_registerName("applicationIconImageForFormat:precomposed:"), 0, NO);
                    }
                } @catch (__unused NSException *e) {}
            }
            NSMutableDictionary *d = [NSMutableDictionary dictionary];
            d[@"bundleID"] = bid;
            d[@"name"] = name;
            if (icon) d[@"icon"] = icon;
            [out addObject:d];
        }
        [out sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
            return [a[@"name"] localizedStandardCompare:b[@"name"]];
        }];
        cache = out;
    } @catch (NSException *e) {
        TSLog(@"installedApps exception %@", e.reason);
    }
    return out ?: @[];
}

@end
