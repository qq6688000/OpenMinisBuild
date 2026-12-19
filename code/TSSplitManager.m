#import "TSPrefix.h"

static const CGFloat kBackdropLevel = 8;
static const CGFloat kPaneLevel     = 10;
static const CGFloat kChromeLevel   = 20;

@interface TSChromeWindow : UIWindow
@end
@implementation TSChromeWindow
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *v = [super hitTest:point withEvent:event];
    return (v == self) ? nil : v;
}
@end

@interface TSSplitManager ()
@property (nonatomic, strong) UIWindow *backdrop;
@property (nonatomic, strong) TSPane *topPane;
@property (nonatomic, strong) TSPane *bottomPane;
@property (nonatomic, strong) TSChromeWindow *chrome;
@property (nonatomic, strong) UIView *divider;
@property (nonatomic, strong) UIView *grabber;
@property (nonatomic, strong) UIButton *closeButton;
@property (nonatomic, strong) UIButton *swapButton;
@property (nonatomic, assign) BOOL launchedTop;
@property (nonatomic, assign) BOOL launchedBottom;
@property (nonatomic, assign) int attempts;
@property (nonatomic, assign) CGRect paneTopFrame;
@property (nonatomic, assign) CGRect paneBottomFrame;
@end

@implementation TSSplitManager

+ (instancetype)shared {
    static TSSplitManager *m;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ m = [[TSSplitManager alloc] init]; });
    return m;
}

- (UIWindowScene *)mainWindowScene {
    for (UIScene *s in [UIApplication sharedApplication].connectedScenes) {
        if ([s isKindOfClass:[UIWindowScene class]] && s.activationState == UISceneActivationStateForegroundActive) {
            return (UIWindowScene *)s;
        }
    }
    for (UIScene *s in [UIApplication sharedApplication].connectedScenes) {
        if ([s isKindOfClass:[UIWindowScene class]]) return (UIWindowScene *)s;
    }
    return nil;
}

- (BOOL)startSplitTop:(NSString *)top bottom:(NSString *)bottom {
    TSLog(@"startSplit top=%@ bottom=%@", top, bottom);
    if (!top.length || !bottom.length) return NO;
    if (self.active) [self stopSplit];

    _topBundleID = top;
    _bottomBundleID = bottom;
    if (_ratio <= 0.0) _ratio = 0.5;
    _launchedTop = NO;
    _launchedBottom = NO;
    _attempts = 0;
    [self prepareScenes];
    return YES;
}

- (void)prepareScenes {
    UIWindowScene *ws = [self mainWindowScene];
    if (!ws) {
        TSLog(@"no window scene; abort");
        return;
    }
    id sa = [TSSceneBridge sceneForBundleID:_topBundleID];
    id sb = [TSSceneBridge sceneForBundleID:_bottomBundleID];

    if (!sa && !_launchedTop) {
        _launchedTop = YES;
        [TSSceneBridge launchBundleID:_topBundleID];
    }
    if (!sb && !_launchedBottom) {
        _launchedBottom = YES;
        [TSSceneBridge launchBundleID:_bottomBundleID];
    }

    _attempts++;
    if ((sa && sb) || _attempts > 20) {
        TSLog(@"prepare done attempt=%d topScene=%d bottomScene=%d", _attempts, sa != nil, sb != nil);
        [self buildUIWithTop:sa bottom:sb];
        return;
    }
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [weakSelf prepareScenes];
    });
}

- (void)buildUIWithTop:(id)topScene bottom:(id)bottomScene {
    UIWindowScene *ws = [self mainWindowScene];
    if (!ws) return;

    _backdrop = [[UIWindow alloc] initWithWindowScene:ws];
    _backdrop.windowLevel = kBackdropLevel;
    _backdrop.backgroundColor = [UIColor colorWithRed:0.04 green:0.04 blue:0.05 alpha:1.0];
    _backdrop.rootViewController = [[UIViewController alloc] init];
    _backdrop.rootViewController.view.backgroundColor = _backdrop.backgroundColor;
    _backdrop.hidden = NO;

    _topPane = [[TSPane alloc] initWithWindowScene:ws level:kPaneLevel];
    _bottomPane = [[TSPane alloc] initWithWindowScene:ws level:kPaneLevel];

    _chrome = [[TSChromeWindow alloc] initWithWindowScene:ws];
    _chrome.windowLevel = kChromeLevel;
    _chrome.backgroundColor = [UIColor clearColor];
    _chrome.rootViewController = [[UIViewController alloc] init];
    _chrome.hidden = NO;

    [self buildChrome];
    [self updateLayoutAnimated:NO];

    BOOL okTop = [_topPane attachScene:topScene bundleID:_topBundleID];
    BOOL okBottom = [_bottomPane attachScene:bottomScene bundleID:_bottomBundleID];
    TSLog(@"attach result top=%d bottom=%d", okTop, okBottom);

    if (!okTop) [_topPane showPlaceholder:[NSString stringWithFormat:@"%@\n场景未就绪（见日志）", _topBundleID]];
    if (!okBottom) [_bottomPane showPlaceholder:[NSString stringWithFormat:@"%@\n场景未就绪（见日志）", _bottomBundleID]];

    [TSSceneBridge keepScene:topScene bundleID:_topBundleID];
    [TSSceneBridge keepScene:bottomScene bundleID:_bottomBundleID];
    [TSSceneBridge setFrame:_paneTopFrame forScene:topScene];
    [TSSceneBridge setFrame:_paneBottomFrame forScene:bottomScene];
    [TSSceneBridge pushFrame:_paneTopFrame toScene:topScene];
    [TSSceneBridge pushFrame:_paneBottomFrame toScene:bottomScene];
    dispatch_async(dispatch_get_main_queue(), ^{
        [TSSceneBridge acquireAssertions];
    });

    _active = YES;
    [[NSNotificationCenter defaultCenter] postNotificationName:@"TwinSplitStateChanged" object:nil];
    TSLog(@"split active ratio=%.2f", _ratio);
}

- (void)buildChrome {
    UIView *root = _chrome.rootViewController.view;

    _divider = [[UIView alloc] initWithFrame:CGRectZero];
    _divider.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.08];
    _divider.layer.cornerRadius = 6;
    [root addSubview:_divider];

    _grabber = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 96, 30)];
    _grabber.backgroundColor = [UIColor colorWithWhite:0.12 alpha:0.92];
    _grabber.layer.cornerRadius = 15;
    _grabber.layer.borderWidth = 1;
    _grabber.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.12].CGColor;
    _grabber.userInteractionEnabled = YES;
    [root addSubview:_grabber];

    UIView *bar1 = [[UIView alloc] initWithFrame:CGRectMake(38, 12, 20, 2)];
    bar1.backgroundColor = [UIColor colorWithWhite:1 alpha:0.55];
    bar1.layer.cornerRadius = 1;
    [_grabber addSubview:bar1];
    UIView *bar2 = [[UIView alloc] initWithFrame:CGRectMake(38, 17, 20, 2)];
    bar2.backgroundColor = [UIColor colorWithWhite:1 alpha:0.35];
    bar2.layer.cornerRadius = 1;
    [_grabber addSubview:bar2];

    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handlePan:)];
    [_grabber addGestureRecognizer:pan];

    _closeButton = [self circleButton:@"✕" action:@selector(tapClose)];
    [root addSubview:_closeButton];

    _swapButton = [self circleButton:@"⇅" action:@selector(tapSwap)];
    [root addSubview:_swapButton];
}

- (UIButton *)circleButton:(NSString *)title action:(SEL)action {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    b.frame = CGRectMake(0, 0, 36, 36);
    [b setTitle:title forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    [b setTitleColor:[UIColor colorWithWhite:1 alpha:0.85] forState:UIControlStateNormal];
    b.backgroundColor = [UIColor colorWithWhite:0.12 alpha:0.92];
    b.layer.cornerRadius = 18;
    b.layer.borderWidth = 1;
    b.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.12].CGColor;
    [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (void)updateLayoutAnimated:(BOOL)animated {
    UIWindowScene *ws = [self mainWindowScene];
    if (!ws || !_topPane) return;
    CGRect bounds = ws.coordinateSpace.bounds;
    UIEdgeInsets safe = UIEdgeInsetsZero;
    if (@available(iOS 11.0, *)) {
        safe = _chrome.safeAreaInsets;
        if (safe.top < 20) safe = UIEdgeInsetsMake(59, 0, 34, 0);
    }

    CGFloat gap = 14.0;
    CGFloat side = 10.0;
    CGFloat topY = safe.top + 6.0;
    CGFloat avail = bounds.size.height - topY - safe.bottom - 6.0 - gap;
    CGFloat hTop = floor((avail - gap) * _ratio);
    CGFloat hBottom = avail - hTop - gap;

    _paneTopFrame = CGRectMake(side, topY, bounds.size.width - side * 2, hTop);
    _paneBottomFrame = CGRectMake(side, CGRectGetMaxY(_paneTopFrame) + gap, bounds.size.width - side * 2, hBottom);

    [_topPane applyFrame:_paneTopFrame animated:animated];
    [_bottomPane applyFrame:_paneBottomFrame animated:animated];

    _chrome.frame = bounds;
    _divider.frame = CGRectMake(side, CGRectGetMaxY(_paneTopFrame) + 3.5, bounds.size.width - side * 2, 7);
    _grabber.center = CGPointMake(bounds.size.width / 2.0, gap / 2.0 + CGRectGetMaxY(_paneTopFrame));
    _closeButton.center = CGPointMake(bounds.size.width - side - 30, _grabber.center.y);
    _swapButton.center = CGPointMake(side + 30, _grabber.center.y);

    [TSSceneBridge setFrame:_paneTopFrame forScene:_topPane.scene];
    [TSSceneBridge setFrame:_paneBottomFrame forScene:_bottomPane.scene];
}

- (void)handlePan:(UIPanGestureRecognizer *)pan {
    UIWindowScene *ws = [self mainWindowScene];
    if (!ws) return;
    CGRect bounds = ws.coordinateSpace.bounds;
    CGPoint p = [pan locationInView:_chrome];
    CGFloat safeTop = _chrome.safeAreaInsets.top > 20 ? _chrome.safeAreaInsets.top : 59;
    CGFloat safeBottom = _chrome.safeAreaInsets.bottom > 0 ? _chrome.safeAreaInsets.bottom : 34;
    CGFloat topY = safeTop + 6.0;
    CGFloat avail = bounds.size.height - topY - safeBottom - 6.0 - 14.0;
    CGFloat r = (p.y - topY) / avail;
    r = MAX(0.2, MIN(0.8, r));
    _ratio = r;

    if (pan.state == UIGestureRecognizerStateChanged) {
        [self updateLayoutAnimated:NO];
    } else if (pan.state == UIGestureRecognizerStateEnded ||
               pan.state == UIGestureRecognizerStateCancelled) {
        [self updateLayoutAnimated:YES];
        [TSSceneBridge pushFrame:_paneTopFrame toScene:_topPane.scene];
        [TSSceneBridge pushFrame:_paneBottomFrame toScene:_bottomPane.scene];
        TSLog(@"ratio=%.3f", _ratio);
    }
}

- (void)tapClose {
    TSLog(@"close tapped");
    [self stopSplit];
}

- (void)tapSwap {
    TSLog(@"swap tapped");
    [self swapPanes];
}

- (void)swapPanes {
    if (!self.active) return;
    NSString *t = _topBundleID;
    _topBundleID = _bottomBundleID;
    _bottomBundleID = t;

    id topScene = _topPane.scene;
    _topPane.scene = _bottomPane.scene;
    _bottomPane.scene = topScene;

    NSString *tb = _topPane.bundleID;
    _topPane.bundleID = _bottomPane.bundleID;
    _bottomPane.bundleID = tb;

    [TSSceneBridge setFrame:_paneTopFrame forScene:_topPane.scene];
    [TSSceneBridge setFrame:_paneBottomFrame forScene:_bottomPane.scene];
    [TSSceneBridge pushFrame:_paneTopFrame toScene:_topPane.scene];
    [TSSceneBridge pushFrame:_paneBottomFrame toScene:_bottomPane.scene];
    [[NSNotificationCenter defaultCenter] postNotificationName:@"TwinSplitStateChanged" object:nil];
    TSLog(@"swap -> top=%@ bottom=%@", _topBundleID, _bottomBundleID);
}

- (void)refreshSceneForPane:(TSPane *)pane bundleID:(NSString *)bundleID {
    id scene = [TSSceneBridge sceneForBundleID:bundleID];
    if (!scene) {
        [TSSceneBridge launchBundleID:bundleID];
        return;
    }
    [pane detach];
    [pane attachScene:scene bundleID:bundleID];
    [pane setDimmed:NO];
}

- (void)stopSplit {
    TSLog(@"stopSplit");
    _active = NO;
    [TSSceneBridge releaseAssertions];

    UIWindowScene *ws = [self mainWindowScene];
    CGRect full = ws ? ws.coordinateSpace.bounds : [UIScreen mainScreen].bounds;

    id topScene = _topPane.scene;
    id bottomScene = _bottomPane.scene;
    if (topScene) {
        [TSSceneBridge releaseScene:topScene];
        [TSSceneBridge pushFrame:full toScene:topScene];
    }
    if (bottomScene) {
        [TSSceneBridge releaseScene:bottomScene];
        [TSSceneBridge pushFrame:full toScene:bottomScene];
    }
    [_topPane detach];
    [_bottomPane detach];

    [_chrome setHidden:YES];
    [_topPane.window setHidden:YES];
    [_bottomPane.window setHidden:YES];
    [_backdrop setHidden:YES];

    _chrome = nil;
    _topPane = nil;
    _bottomPane = nil;
    _backdrop = nil;

    [[NSNotificationCenter defaultCenter] postNotificationName:@"TwinSplitStateChanged" object:nil];
}

@end
