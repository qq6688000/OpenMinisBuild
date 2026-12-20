#import "TSPrefix.h"

static NSMutableDictionary<NSString *, NSValue *> *g_frames;      // sceneIdentifier -> pane frame
static NSMutableDictionary<NSString *, NSString *> *g_owners;     // sceneIdentifier -> bundleID
static NSMutableArray *g_assertions;
static NSMutableDictionary *g_originalSettings;

static void ts_registry_init(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        g_frames = [NSMutableDictionary dictionary];
        g_owners = [NSMutableDictionary dictionary];
        g_assertions = [NSMutableArray array];
        g_originalSettings = [NSMutableDictionary dictionary];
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
    @try {
        NSString *bid = [self frontmostBundleID];
        if (!bid.length) return nil;
        id app = [self frontmostApplication];
        for (NSString *name in @[@"activeScene", @"mainScene", @"scene"]) {
            id scene = TSMsg0(app, name.UTF8String);
            if (scene && [[self bundleIDForScene:scene] isEqualToString:bid]) return scene;
        }
        // 无权威单一 scene 时，只有同 bundle 唯一匹配才接受。
        return [self sceneForBundleID:bid];
    } @catch (NSException *e) {
        TSLog(@"front scene rejected %@", e.name);
        return nil;
    }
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
    @try {
        id mgr = [self sceneManager];
        NSMutableDictionary *matches = [NSMutableDictionary dictionary];
        void (^accept)(id) = ^(id scene) {
            if (![[self bundleIDForScene:scene] isEqualToString:bundleID]) return;
            NSString *key = TSMsg0(scene, "identifier");
            if ([key isKindOfClass:NSString.class] && key.length) matches[key] = scene;
        };
        id all = TSMsg0(mgr, "allScenes") ?: TSMsg0(mgr, "_scenes");
        if ([all isKindOfClass:NSDictionary.class]) all = [all allValues];
        if ([all conformsToProtocol:@protocol(NSFastEnumeration)]) {
            for (id scene in [all copy]) accept(scene);
        }
        if (TSSignature(mgr, "enumerateScenesWithBlock:", "v", 1) && TSObjectArguments(mgr, "enumerateScenesWithBlock:", 1)) {
            ((void (*)(id, SEL, id))objc_msgSend)(mgr, sel_registerName("enumerateScenesWithBlock:"), accept);
        }
        accept(TSMsg1(mgr, "sceneWithIdentifier:", bundleID));
        if (matches.count == 1) return matches.allValues.firstObject;
        if (matches.count > 1) TSLog(@"ambiguous scenes, refusing bundle=%@", bundleID);
    } @catch (NSException *e) { TSLog(@"scene lookup rejected %@", e.name); }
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

+ (BOOL)pushFrame:(CGRect)frame toScene:(id)scene {
    if (!scene || ![NSThread isMainThread]) return NO;
    @try {
        id settings = [TSMsg0(scene, "settings") mutableCopy];
        if (!settings || !TSSignature(scene, "updateSettings:withTransitionContext:completion:", "v", 3) ||
            !TSObjectArguments(scene, "updateSettings:withTransitionContext:completion:", 3)) return NO;
        NSMethodSignature *sig = [settings methodSignatureForSelector:sel_registerName("setFrame:")];
        if (!sig || sig.numberOfArguments != 3 || strcmp(TSType(sig.methodReturnType), "v") ||
            strcmp(TSType([sig getArgumentTypeAtIndex:2]), @encode(CGRect))) return NO;
        ((void (*)(id, SEL, CGRect))objc_msgSend)(settings, sel_registerName("setFrame:"), frame);
        // 不猜测 completion 的 ABI；保留其余原始设置，不构造空场景设置。
        [scene updateSettings:settings withTransitionContext:nil completion:nil];
        return YES; // 仅代表请求已提交，不代表设备端完成。
    } @catch (NSException *e) {
        TSLog(@"pushFrame rejected %@", e.name);
        return NO;
    }
}

+ (void)keepScene:(id)scene bundleID:(NSString *)bundleID {
    ts_registry_init();
    if (!scene) return;
    NSString *key = TSMsg0(scene, "identifier") ?: bundleID;
    id original = [TSMsg0(scene, "settings") copy];
    @synchronized (g_frames) {
        if (!g_owners[key] && original) g_originalSettings[key] = original;
        g_owners[key] = bundleID ?: @"?";
    }
    TSLog(@"keep scene key=%@ bundle=%@", key, bundleID);
}

+ (void)releaseScene:(id)scene {
    ts_registry_init();
    NSString *key = TSMsg0(scene, "identifier");
    if (!key) return;
    id original;
    @synchronized (g_frames) {
        original = g_originalSettings[key];
        [g_frames removeObjectForKey:key];
        [g_owners removeObjectForKey:key];
        [g_originalSettings removeObjectForKey:key];
    }
    if (original) {
        @try { [scene updateSettings:original withTransitionContext:nil completion:nil]; }
        @catch (NSException *e) { TSLog(@"restore settings failed %@", e.name); }
    }
    TSLog(@"release scene %@", key);
}

+ (void)setFrame:(CGRect)frame forScene:(id)scene {
    ts_registry_init();
    NSString *key = TSMsg0(scene, "identifier");
    if (!key) return;
    @synchronized (g_frames) { g_frames[key] = [NSValue valueWithCGRect:frame]; }
}

+ (BOOL)isKeepingScene:(id)scene {
    ts_registry_init();
    NSString *key = TSMsg0(scene, "identifier");
    @synchronized (g_frames) { return key && g_owners[key] != nil; }
}

+ (id)gateSettingsForScene:(id)scene proposed:(id)proposed {
    ts_registry_init();
    NSString *key = TSMsg0(scene, "identifier");
    if (!key) return proposed;
    NSValue *frameValue;
    @synchronized (g_frames) { frameValue = g_owners[key] ? g_frames[key] : nil; }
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
        @try { TSMsgV0(a, "relinquish"); } @catch (__unused NSException *e) {}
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
