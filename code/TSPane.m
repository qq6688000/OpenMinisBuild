#import "TSPrefix.h"

@interface TSPaneRootVC : UIViewController
@property (nonatomic, strong) UIView *host;
@end

@implementation TSPaneRootVC
- (void)loadView {
    UIView *v = [[UIView alloc] initWithFrame:[UIScreen mainScreen].bounds];
    v.backgroundColor = [UIColor blackColor];
    v.clipsToBounds = YES;
    self.view = v;
    self.host = v;
}
- (UIStatusBarStyle)preferredStatusBarStyle { return UIStatusBarStyleLightContent; }
@end

@implementation TSPane

- (instancetype)initWithWindowScene:(UIWindowScene *)ws level:(CGFloat)level {
    self = [super init];
    if (!self) return nil;
    _cornerRadius = 44.0;

    _window = [[UIWindow alloc] initWithWindowScene:ws];
    _window.windowLevel = level;
    _window.backgroundColor = [UIColor clearColor];
    _window.opaque = NO;
    _window.hidden = NO;

    TSPaneRootVC *vc = [[TSPaneRootVC alloc] init];
    _window.rootViewController = vc;

    [vc loadViewIfNeeded];
    _content = [[UIView alloc] initWithFrame:vc.host.bounds];
    _content.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _content.backgroundColor = [UIColor blackColor];
    _content.layer.cornerRadius = _cornerRadius;
    _content.layer.cornerCurve = kCACornerCurveContinuous;
    _content.clipsToBounds = YES;
    [vc.host addSubview:_content];

    TSLog(@"pane window created level=%.0f", level);
    return self;
}

- (void)applyFrame:(CGRect)frame animated:(BOOL)animated {
    void (^apply)(void) = ^{
        self.window.frame = frame;
        self.content.frame = self.window.rootViewController.view.bounds;
    };
    if (animated) {
        [UIView animateWithDuration:0.28 delay:0 usingSpringWithDamping:0.9 initialSpringVelocity:0.2
                            options:UIViewAnimationOptionBeginFromCurrentState animations:apply completion:nil];
    } else {
        apply();
    }
}

#pragma mark - 场景承载：先 presenter，再 SB 场景视图

- (id)presenterForScene:(id)scene {
    id mgr = TSMsg0(scene, "uiPresentationManager");
    NSString *managerSource = @"scene.uiPresentationManager";
    if (!mgr) {
        // FBScene.uiPresentationManager 可能不暴露；与已验证的原生方案一致，
        // 用 UIScenePresentationManager._initWithScene: 为该 scene 新建管理器。
        Class PMC = NSClassFromString(@"UIScenePresentationManager");
        SEL initSel = sel_registerName("_initWithScene:");
        if (PMC && [PMC instancesRespondToSelector:initSel]) {
            @try {
                mgr = ((id (*)(id, SEL, id))objc_msgSend)([PMC alloc], initSel, scene);
                managerSource = @"UIScenePresentationManager._initWithScene";
            } @catch (NSException *e) {
                TSLog(@"presentation manager init exception %@: %@", e.name, e.reason);
                mgr = nil;
            }
        }
    }
    if (!mgr) {
        TSLog(@"presentation manager unavailable: scene.uiPresentationManager=nil fallback=nil");
        return nil;
    }
    TSLog(@"presentationManager=%@ source=%@", NSStringFromClass([mgr class]), managerSource);

    // 已验证方案使用 createPresenterWithIdentifier:；保留旧候选只为兼容不同系统。
    NSString *pid = [@"com.minis.twinsplit.presenter." stringByAppendingString:NSUUID.UUID.UUIDString];
    if (TSResponds(mgr, "createPresenterWithIdentifier:")) {
        @try {
            id p = TSMsg1(mgr, "createPresenterWithIdentifier:", pid);
            TSLog(@"presenter via createPresenterWithIdentifier: -> %@", p ? NSStringFromClass([p class]) : @"nil");
            if (p) return p;
        } @catch (NSException *e) {
            TSLog(@"presenter createPresenterWithIdentifier: exception %@: %@", e.name, e.reason);
        }
    }
    struct { const char *sel; BOOL twoArgs; } cands[] = {
        {"createPresenterForScene:withSessionRole:", YES},
        {"_createPresenterForScene:withSessionRole:", YES},
        {"createPresenterForScene:", NO},
        {"_createPresenterForScene:", NO},
        {"presenterForScene:", NO},
    };
    for (int i = 0; i < (int)(sizeof(cands) / sizeof(cands[0])); i++) {
        const char *sel = cands[i].sel;
        if (!TSResponds(mgr, sel)) continue;
        @try {
            id p = cands[i].twoArgs
                ? TSMsg2(mgr, sel, scene, @"UIWindowSceneSessionRoleApplication")
                : TSMsg1(mgr, sel, scene);
            TSLog(@"presenter via %s -> %@", sel, p ? NSStringFromClass([p class]) : @"nil");
            if (p) return p;
        } @catch (NSException *e) {
            TSLog(@"presenter %s exception %@", sel, e.reason);
        }
    }
    return nil;
}

- (id)sceneHandleForScene:(id)scene {
    NSArray *managers = @[@"SBMainDisplaySceneManager", @"SBSceneManagerCoordinator"];
    // 不再以缺参数的 TSMsg1 调用双参数 selector。
    NSArray *sels = @[@"sceneHandleForScene:", @"existingSceneHandleForScene:"];
    for (NSString *clsName in managers) {
        Class C = NSClassFromString(clsName);
        if (!C) continue;
        id mgr = TSMsg0(C, "sharedInstance");
        if (!mgr) mgr = TSMsg0(C, "mainDisplaySceneManager");
        if (!mgr) continue;
        for (NSString *s in sels) {
            if (!TSResponds(mgr, s.UTF8String)) continue;
            @try {
                id h = TSMsg1(mgr, s.UTF8String, scene);
                TSLog(@"handle via %@ %@ -> %@", clsName, s, h ? NSStringFromClass([h class]) : @"nil");
                if (h) return h;
            } @catch (NSException *e) {
                TSLog(@"handle %@ %@ exception %@", clsName, s, e.reason);
            }
        }
    }
    return TSMsg0(scene, "handle");
}

- (UIView *)sceneViewForScene:(id)scene {
    id handle = [self sceneHandleForScene:scene];
    if (!handle) {
        TSLog(@"no scene handle");
        return nil;
    }
    Class VC = NSClassFromString(@"SBDeviceApplicationSceneViewController");
    if (!VC) { TSLog(@"no SBDeviceApplicationSceneViewController"); return nil; }

    // 只保留已明确为单对象参数的初始化形式，不猜 orientation 等 ABI。
    NSArray *inits = @[@"initWithSceneHandle:", @"initWithApplicationSceneHandle:"];
    for (NSString *s in inits) {
        SEL sel = sel_registerName(s.UTF8String);
        if (![VC instancesRespondToSelector:sel]) continue;
        @try {
            id vc = nil;
            if ([s hasSuffix:@"displayIdentity:"]) {
                id display = TSMsg0(NSClassFromString(@"FBDisplayManager"), "mainDisplay");
                if (!display) display = TSMsg0(NSClassFromString(@"FBDisplayManager"), "defaultDisplay");
                vc = TSMsg2([VC alloc], s.UTF8String, handle, display);
            } else {
                vc = TSMsg1([VC alloc], s.UTF8String, handle);
            }
            TSLog(@"sceneVC via %@ -> %@", s, vc ? NSStringFromClass([vc class]) : @"nil");
            if (!vc) continue;
            UIView *v = TSMsg0(vc, "view");
            if (v) {
                objc_setAssociatedObject(self, "ts_sceneVC", vc, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                return v;
            }
        } @catch (NSException *e) {
            TSLog(@"sceneVC %@ exception %@", s, e.reason);
        }
    }
    return nil;
}

- (BOOL)attachScene:(id)scene bundleID:(NSString *)bundleID {
    self.lastAttachError = nil;
    if (!scene) { self.lastAttachError = @"scene为空"; TSLog(@"attach: nil scene"); return NO; }

    UIView *view = nil;
    id presenter = nil;

    // 策略一：UIScenePresentationManager + _UIScenePresenter
    @try {
        presenter = [self presenterForScene:scene];
        if (presenter) {
            TSLog(@"presenter class=%@ viewResponds=%@ activateResponds=%@", NSStringFromClass([presenter class]),
                  TSResponds(presenter, "presentationView") ? @"yes" : @"no",
                  TSResponds(presenter, "activate") ? @"yes" : @"no");
            // 先取得原生 host view，再激活 presenter；与已验证的生命周期一致。
            view = TSMsg0(presenter, "presentationView") ?: TSMsg0(presenter, "_presentationView");
            if (view && TSResponds(presenter, "activate")) TSMsgV0(presenter, "activate");
            TSLog(@"presenter view=%@", view ? NSStringFromClass([view class]) : @"nil");
        }
    } @catch (NSException *e) {
        TSLog(@"attach presenter exception %@", e.reason);
    }

    // 策略二：SpringBoard 原生场景视图控制器
    if (!view) {
        @try {
            view = [self sceneViewForScene:scene];
            TSLog(@"sceneVC view=%@", view ? NSStringFromClass([view class]) : @"nil");
        } @catch (NSException *e) {
            TSLog(@"attach sceneVC exception %@", e.reason);
        }
    }

    if (![view isKindOfClass:UIView.class]) {
        self.lastAttachError = @"呈现器和系统场景控制器都未返回UIView";
        TSMsgV0(presenter, "deactivate");
        objc_setAssociatedObject(self, "ts_sceneVC", nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        TSLog(@"attach rejected: no UIView for %@", bundleID);
        return NO;
    }
    if (view.superview) {
        self.lastAttachError = @"返回的场景视图已有宿主";
        TSMsgV0(presenter, "deactivate");
        objc_setAssociatedObject(self, "ts_sceneVC", nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        TSLog(@"attach rejected: hosted UIView for %@", bundleID);
        return NO;
    }

    view.frame = self.content.bounds;
    view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.content addSubview:view];

    self.scene = scene;
    self.presenter = presenter;
    self.bundleID = bundleID;
    TSLog(@"attach OK %@ view=%@", bundleID, NSStringFromClass([view class]));
    return YES;
}

- (void)detach {
    @try {
        if (self.presenter && TSResponds(self.presenter, "deactivate")) {
            TSMsgV0(self.presenter, "deactivate");
        }
    } @catch (__unused NSException *e) {}
    for (UIView *v in self.content.subviews.copy) {
        if (v.tag == 0x7EEE) continue;
        [v removeFromSuperview];
    }
    objc_setAssociatedObject(self, "ts_sceneVC", nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    self.scene = nil;
    self.presenter = nil;
    self.bundleID = nil;
}

- (void)showPlaceholder:(NSString *)text {
    UILabel *l = [[UILabel alloc] initWithFrame:self.content.bounds];
    l.tag = 0x7EEE;
    l.numberOfLines = 0;
    l.textAlignment = NSTextAlignmentCenter;
    l.textColor = [UIColor colorWithWhite:1 alpha:0.75];
    l.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
    l.text = text;
    l.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.content addSubview:l];
}

- (void)setDimmed:(BOOL)dimmed {
    UIView *old = [self.content viewWithTag:0x7EED];
    if (!dimmed) { [old removeFromSuperview]; return; }
    if (old) return;
    UIView *shade = [[UIView alloc] initWithFrame:self.content.bounds];
    shade.tag = 0x7EED;
    shade.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    shade.backgroundColor = [UIColor colorWithWhite:0 alpha:0.35];
    shade.userInteractionEnabled = NO;
    [self.content addSubview:shade];
}

@end
