#import "TSPrefix.h"

static const CGFloat kEdgeCaptureWidth = 48.0;
static const CGFloat kEdgeWindowLevel = 31.0;
static const NSInteger kVisibleApps = 8;

@interface TSEdgeWindow : UIWindow
@end

@implementation TSEdgeWindow
- (BOOL)pointInside:(CGPoint)p withEvent:(UIEvent *)event {
    // 右侧中部入口：扩大到可实际命中的 48pt × 自适应中部带。
    if ([TSSplitManager shared].active || [TSSplitManager shared].preparing) return NO;
    @try {
        id lock = TSMsg0(NSClassFromString(@"SBLockScreenManager"), "sharedInstance");
        if (TSMsgB0(lock, "isUILocked")) return NO;
    } @catch (__unused NSException *e) { return NO; }
    if (p.x < self.bounds.size.width - kEdgeCaptureWidth) return NO;
    CGFloat mid = CGRectGetMidY(self.bounds);
    CGFloat band = MIN(260.0, MAX(180.0, self.bounds.size.height * 0.30));
    if (p.y < mid - band || p.y > mid + band) return NO;
    return [super pointInside:p withEvent:event];
}
@end

@interface TSUI : NSObject <UIGestureRecognizerDelegate>
+ (instancetype)shared;
- (void)install;
@property (nonatomic, strong) TSEdgeWindow *window;
@property (nonatomic, strong) UIView *root;
@property (nonatomic, strong) UIView *shelf;
@property (nonatomic, strong) UIView *ghost;
@property (nonatomic, strong) UIView *topTarget;
@property (nonatomic, strong) UIView *bottomTarget;
@property (nonatomic, strong) UILabel *hint;
@property (nonatomic, strong) NSArray<NSDictionary *> *candidates;
@property (nonatomic, copy) NSString *originBundleID;
@property (nonatomic, strong) id originScene;
@property (nonatomic, copy) NSString *selectedBundleID;
@property (nonatomic, assign) CGPoint startPoint;
@property (nonatomic, assign) NSInteger selectedIndex;
@property (nonatomic, assign) CGFloat pullDistance;
@property (nonatomic, assign) NSInteger pageStart;
@property (nonatomic, assign) NSInteger pageDirection;
@property (nonatomic, strong) NSTimer *pageTimer;
@end

@implementation TSUI

+ (instancetype)shared {
    static TSUI *u;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ u = [[TSUI alloc] init]; });
    return u;
}

- (UIWindowScene *)scene {
    for (UIScene *s in [UIApplication sharedApplication].connectedScenes) {
        if (![s isKindOfClass:[UIWindowScene class]]) continue;
        if (s.activationState == UISceneActivationStateForegroundActive) return (UIWindowScene *)s;
    }
    for (UIScene *s in [UIApplication sharedApplication].connectedScenes) {
        if ([s isKindOfClass:[UIWindowScene class]]) return (UIWindowScene *)s;
    }
    return nil;
}

- (void)install {
    UIWindowScene *ws = [self scene];
    CGRect bounds = ws ? ws.coordinateSpace.bounds : [UIScreen mainScreen].bounds;
    if (CGRectIsEmpty(bounds)) {
        TSLog(@"edge launcher deferred: empty display bounds");
        __weak typeof(self) weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [weakSelf install];
        });
        return;
    }
    if (self.window) return;

    _window = ws ? [[TSEdgeWindow alloc] initWithWindowScene:ws]
                 : [[TSEdgeWindow alloc] initWithFrame:bounds];
    _window.windowLevel = kEdgeWindowLevel;
    _window.backgroundColor = UIColor.clearColor;
    _window.opaque = NO;
    _window.rootViewController = [[UIViewController alloc] init];
    _root = _window.rootViewController.view;
    _root.backgroundColor = UIColor.clearColor;
    _root.userInteractionEnabled = YES;
    _window.hidden = NO;

    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(edgePan:)];
    pan.minimumNumberOfTouches = 1;
    pan.maximumNumberOfTouches = 1;
    pan.cancelsTouchesInView = NO;
    pan.delegate = self;
    [_root addGestureRecognizer:pan];
    UITapGestureRecognizer *diagnostic = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(copyDiagnostics)];
    diagnostic.numberOfTapsRequired = 2;
    [_root addGestureRecognizer:diagnostic];

    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(screenChanged:) name:UIDeviceOrientationDidChangeNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(screenChanged:) name:UISceneDidActivateNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(startFailed:) name:@"TwinSplitStartFailed" object:nil];
    [self layoutWindow];
    UIView *handle = [[UIView alloc] initWithFrame:CGRectMake(_root.bounds.size.width - 7.0,
                                                               _root.bounds.size.height * 0.5 - 42.0,
                                                               5.0, 84.0)];
    handle.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.72];
    handle.layer.cornerRadius = 2.5;
    handle.userInteractionEnabled = NO;
    handle.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin;
    [_root addSubview:handle];
    TSLog(@"edge launcher installed: visible handle + right-edge gesture");
}

- (void)startFailed:(NSNotification *)note {
    [self showHint:[note.object isKindOfClass:NSString.class] ? note.object : @"启动失败，已还原"];
}

- (void)screenChanged:(NSNotification *)note {
    [self clearDragUI];
    for (UIGestureRecognizer *gr in _root.gestureRecognizers) {
        gr.enabled = NO;
        gr.enabled = YES;
    }
    [self layoutWindow];
}

- (void)layoutWindow {
    UIWindowScene *ws = [self scene];
    if (!ws) return;
    _window.frame = ws.coordinateSpace.bounds;
    _root.frame = _window.bounds;
}

- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gr {
    if ([TSSplitManager shared].active || [TSSplitManager shared].preparing) return NO;
    UIPanGestureRecognizer *pan = (UIPanGestureRecognizer *)gr;
    CGPoint v = [pan velocityInView:_root];
    // 只接受从右边缘向左拉，避免和上下滑动、返回手势抢入口。
    if (v.x > -40.0) return NO;
    return fabs(v.x) > fabs(v.y) * 0.55;
}

- (NSArray<NSDictionary *> *)availableAppsExcluding:(NSString *)origin {
    NSMutableArray *out = [NSMutableArray array];
    for (NSDictionary *app in [TSSceneBridge installedApps]) {
        NSString *bid = app[@"bundleID"];
        if (!bid.length || [bid isEqualToString:origin]) continue;
        if ([bid hasPrefix:@"com.apple.springboard"]) continue;
        [out addObject:app];
        // 保留完整候选；应用栈支持停留翻页。
    }
    return out;
}

- (void)edgePan:(UIPanGestureRecognizer *)pan {
    @try { [self handleEdgePan:pan]; }
    @catch (NSException *e) {
        [self clearDragUI];
        TSLog(@"edge callback cancelled %@", e.name);
    }
}

- (void)handleEdgePan:(UIPanGestureRecognizer *)pan {
    CGPoint point = [pan locationInView:_root];
    if (pan.state == UIGestureRecognizerStateBegan) {
        [self clearDragUI];
        CGPoint travel = [pan translationInView:_root];
        _startPoint = CGPointMake(point.x - travel.x, point.y - travel.y);
        _pageStart = 0;
        _pullDistance = 0;
        _originBundleID = [TSSceneBridge frontmostBundleID];
        _originScene = [TSSceneBridge frontmostScene];
        if (![[TSSceneBridge bundleIDForScene:_originScene] isEqualToString:_originBundleID]) _originScene = nil;
        _candidates = [self availableAppsExcluding:_originBundleID];
        _selectedIndex = NSNotFound;
        _selectedBundleID = nil;
        TSLog(@"edge begin origin=%@ apps=%lu", _originBundleID ?: @"<unknown>", (unsigned long)_candidates.count);
        if (!_originBundleID.length || !_originScene || !_candidates.count) {
            [self showHint:_originBundleID.length ? @"没有可拉出的应用" : @"没有识别到当前应用"];
            return;
        }
        [self showShelfAt:_startPoint.y];
        return;
    }

    if (pan.state == UIGestureRecognizerStateChanged) {
        _pullDistance = MAX(0.0, _startPoint.x - point.x);
        if (!_shelf) return;
        if (point.x > _root.bounds.size.width - 150.0) {
            [self selectCandidateAtY:point.y];
            _pageDirection = point.y < CGRectGetMinY(_shelf.frame) + 18.0 ? -1 :
                (point.y > CGRectGetMaxY(_shelf.frame) - 18.0 ? 1 : 0);
        } else {
            _pageDirection = 0;
        }
        if (_pageDirection && !_pageTimer) {
            _pageTimer = [NSTimer scheduledTimerWithTimeInterval:0.65 target:self selector:@selector(pageShelf:) userInfo:nil repeats:YES];
            [[NSRunLoop mainRunLoop] addTimer:_pageTimer forMode:NSRunLoopCommonModes];
        } else if (!_pageDirection) {
            [_pageTimer invalidate]; _pageTimer = nil;
        }
        [self updateDragAt:point];
        return;
    }

    if (pan.state == UIGestureRecognizerStateCancelled || pan.state == UIGestureRecognizerStateFailed) {
        TSLog(@"edge cancelled: cleanup only");
        [self clearDragUI];
        return;
    }
    if (pan.state == UIGestureRecognizerStateEnded) {
        _pullDistance = MAX(0.0, _startPoint.x - point.x);
        BOOL topHit = _topTarget && CGRectContainsPoint(_topTarget.frame, point);
        BOOL bottomHit = _bottomTarget && CGRectContainsPoint(_bottomTarget.frame, point);
        BOOL commit = _shelf && _selectedBundleID.length && _pullDistance > 145.0 && (topHit || bottomHit);
        // 手势期间若前台应用发生变化则取消，不把后台应用误当当前应用。
        if (commit && ![[TSSceneBridge frontmostBundleID] isEqualToString:_originBundleID]) commit = NO;
        id originScene = _originScene;
        NSString *origin = _originBundleID;
        NSString *second = _selectedBundleID;
        BOOL secondOnTop = topHit;
        TSLog(@"edge end pull=%.1f selected=%@ commit=%d target=%@", _pullDistance, second ?: @"<none>", commit, secondOnTop ? @"top" : @"bottom");
        [self clearDragUI];
        if (commit && origin.length && second.length && ![origin isEqualToString:second]) {
            NSString *top = secondOnTop ? second : origin;
            NSString *bottom = secondOnTop ? origin : second;
            if (![[TSSplitManager shared] startSplitTop:top bottom:bottom originScene:originScene])
                [self showHint:@"场景不明确或正在启动，已取消"];
        }
    }
}

- (NSInteger)visibleRowCount {
    NSInteger fit = MAX(1, (NSInteger)floor((_root.bounds.size.height - 196.0) / 52.0));
    return MIN(kVisibleApps, fit);
}

- (void)pageShelf:(NSTimer *)timer {
    NSInteger n = [self visibleRowCount];
    NSInteger last = _candidates.count ? ((NSInteger)_candidates.count - 1) / n * n : 0;
    NSInteger next = MAX(0, MIN(last, _pageStart + _pageDirection * n));
    if (next == _pageStart || !_shelf) return;
    _pageStart = next;
    _selectedIndex = NSNotFound;
    _selectedBundleID = nil;
    [self showShelfAt:_startPoint.y];
    TSLog(@"edge page=%ld", (long)(_pageStart / n + 1));
}

- (void)showShelfAt:(CGFloat)y {
    [_shelf removeFromSuperview];
    [_hint removeFromSuperview];
    CGRect b = _root.bounds;
    NSInteger count = MIN((NSInteger)_candidates.count - _pageStart, [self visibleRowCount]);
    CGFloat row = 52.0;
    CGFloat height = row * count + 12.0;
    CGFloat top = MAX(86.0, MIN(b.size.height - height - 86.0, y - height * 0.5));

    _shelf = [[UIView alloc] initWithFrame:CGRectMake(b.size.width - 104.0, top, 92.0, height)];
    _shelf.backgroundColor = [UIColor colorWithWhite:0.055 alpha:0.96];
    _shelf.layer.cornerRadius = 24.0;
    _shelf.layer.borderWidth = 1.0;
    _shelf.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.18].CGColor;
    _shelf.layer.shadowColor = UIColor.blackColor.CGColor;
    _shelf.layer.shadowOpacity = 0.35;
    _shelf.layer.shadowRadius = 16.0;
    _shelf.layer.shadowOffset = CGSizeMake(-4, 0);
    [_root addSubview:_shelf];

    for (NSInteger i = 0; i < count; i++) {
        NSDictionary *app = _candidates[_pageStart + i];
        UIView *rowView = [[UIView alloc] initWithFrame:CGRectMake(6, 6 + i * row, 80, row - 2)];
        rowView.tag = 0x5300 + i;
        UIImage *icon = app[@"icon"];
        if (icon) {
            UIImageView *iv = [[UIImageView alloc] initWithImage:icon];
            iv.frame = CGRectMake(7, 5, 38, 38);
            iv.layer.cornerRadius = 9;
            iv.clipsToBounds = YES;
            [rowView addSubview:iv];
        }
        UILabel *name = [[UILabel alloc] initWithFrame:CGRectMake(47, 5, 29, 38)];
        name.text = app[@"name"];
        name.textColor = [UIColor colorWithWhite:1 alpha:0.86];
        name.font = [UIFont systemFontOfSize:9 weight:UIFontWeightMedium];
        name.numberOfLines = 2;
        name.lineBreakMode = NSLineBreakByTruncatingTail;
        [rowView addSubview:name];
        [_shelf addSubview:rowView];
    }

    _hint = [[UILabel alloc] initWithFrame:CGRectMake(18, top - 42, b.size.width - 36, 30)];
    NSInteger n = [self visibleRowCount];
    _hint.text = [NSString stringWithFormat:@"%ld/%ld 页 · 栈顶/底停留翻页 · 左拖放置", (long)(_pageStart / n + 1), (long)MAX(1, ((NSInteger)_candidates.count + n - 1) / n)];
    _hint.textAlignment = NSTextAlignmentCenter;
    _hint.textColor = [UIColor colorWithWhite:1 alpha:0.78];
    _hint.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
    _hint.backgroundColor = [UIColor colorWithWhite:0.05 alpha:0.90];
    _hint.layer.cornerRadius = 15;
    _hint.clipsToBounds = YES;
    [_root addSubview:_hint];
}

- (void)selectCandidateAtY:(CGFloat)y {
    if (!_shelf || !_candidates.count) return;
    CGFloat row = 52.0;
    CGFloat local = y - _shelf.frame.origin.y - 6.0;
    NSInteger localIndex = (NSInteger)floor(local / row);
    if (localIndex < 0 || localIndex >= [self visibleRowCount]) return;
    NSInteger idx = _pageStart + localIndex;
    if (idx < 0 || idx >= (NSInteger)_candidates.count) return;
    if (idx == _selectedIndex) return;
    _selectedIndex = idx;
    _selectedBundleID = _candidates[idx][@"bundleID"];
    for (NSInteger i = 0; i < [self visibleRowCount]; i++) {
        UIView *r = [_shelf viewWithTag:0x5300 + i];
        r.backgroundColor = (_pageStart + i == idx) ? [UIColor colorWithRed:0.20 green:0.48 blue:0.95 alpha:0.72] : UIColor.clearColor;
        r.layer.cornerRadius = 14;
    }
    NSString *name = _candidates[idx][@"name"] ?: _selectedBundleID;
    _hint.text = [NSString stringWithFormat:@"%@：继续拖到上半屏或下半屏", name];
    TSLog(@"edge candidate %@ (%@)", _selectedBundleID, name);
}

- (void)updateDragAt:(CGPoint)p {
    if (!_shelf) return;
    CGRect b = _root.bounds;
    BOOL committedZone = _pullDistance > 145.0 && _selectedBundleID.length;
    if (!committedZone) {
        [_topTarget removeFromSuperview];
        [_bottomTarget removeFromSuperview];
        _topTarget = nil;
        _bottomTarget = nil;
        [_ghost removeFromSuperview];
        _ghost = nil;
        return;
    }
    if (!_topTarget) {
        CGFloat side = 12.0;
        CGFloat mid = CGRectGetMidY(b);
        _topTarget = [self targetViewWithFrame:CGRectMake(side, 70, b.size.width - side * 2, mid - 82)];
        _bottomTarget = [self targetViewWithFrame:CGRectMake(side, mid + 12, b.size.width - side * 2, b.size.height - mid - 82)];
        [_root insertSubview:_topTarget belowSubview:_shelf];
        [_root insertSubview:_bottomTarget belowSubview:_shelf];
        _ghost = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 132, 70)];
        _ghost.backgroundColor = [UIColor colorWithWhite:0.06 alpha:0.94];
        _ghost.layer.cornerRadius = 20;
        _ghost.layer.borderWidth = 1;
        _ghost.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.25].CGColor;
        UILabel *ghostText = [[UILabel alloc] initWithFrame:CGRectMake(8, 8, 116, 54)];
        ghostText.tag = 0x5399;
        ghostText.textAlignment = NSTextAlignmentCenter;
        ghostText.textColor = UIColor.whiteColor;
        ghostText.font = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
        ghostText.numberOfLines = 2;
        ghostText.text = _candidates[_selectedIndex][@"name"];
        [_ghost addSubview:ghostText];
        [_root addSubview:_ghost];
    }
    _ghost.center = CGPointMake(MAX(76.0, MIN(b.size.width - 76.0, p.x - 54.0)), p.y);
    BOOL top = p.y < CGRectGetMidY(b);
    _topTarget.backgroundColor = top ? [UIColor colorWithRed:0.18 green:0.48 blue:1 alpha:0.22] : [UIColor colorWithWhite:1 alpha:0.06];
    _bottomTarget.backgroundColor = top ? [UIColor colorWithWhite:1 alpha:0.06] : [UIColor colorWithRed:0.18 green:0.48 blue:1 alpha:0.22];
    _hint.text = top ? @"松手：应用放在上窗，当前应用在下窗" : @"松手：当前应用在上窗，应用放在下窗";
}

- (UIView *)targetViewWithFrame:(CGRect)frame {
    UIView *v = [[UIView alloc] initWithFrame:frame];
    v.layer.cornerRadius = 26.0;
    v.layer.borderWidth = 1.0;
    v.layer.borderColor = [UIColor colorWithRed:0.35 green:0.65 blue:1 alpha:0.7].CGColor;
    v.userInteractionEnabled = NO;
    return v;
}

- (void)clearDragUI {
    [_pageTimer invalidate];
    _pageTimer = nil;
    _pageDirection = 0;
    _originBundleID = nil;
    _originScene = nil;
    _candidates = nil;
    [_shelf removeFromSuperview];
    [_ghost removeFromSuperview];
    [_topTarget removeFromSuperview];
    [_bottomTarget removeFromSuperview];
    [_hint removeFromSuperview];
    _shelf = nil;
    _ghost = nil;
    _topTarget = nil;
    _bottomTarget = nil;
    _hint = nil;
    _selectedBundleID = nil;
    _selectedIndex = NSNotFound;
}

- (void)copyDiagnostics {
    @try { TSDumpAPISurface(); } @catch (__unused NSException *e) {}
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        NSString *log = [NSString stringWithContentsOfFile:TS_LOG_FILE encoding:NSUTF8StringEncoding error:NULL] ?: @"暂无日志";
        NSArray *lines = [log componentsSeparatedByString:@"\n"];
        if (lines.count > 60) lines = [lines subarrayWithRange:NSMakeRange(lines.count - 60, 60)];
        NSString *tail = [lines componentsJoinedByString:@"\n"];
        NSString *pattern = @"(?im)^.*(?:token|password|authorization|udid|api[_-]?key).*$|[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}";
        NSRegularExpression *redact = [NSRegularExpression regularExpressionWithPattern:pattern options:NSRegularExpressionCaseInsensitive error:NULL];
        tail = [redact stringByReplacingMatchesInString:tail options:0 range:NSMakeRange(0, tail.length) withTemplate:@"[已脱敏]"];
        NSString *report = [NSString stringWithFormat:@"双子分屏 %s\n系统 %@\n边缘入口诊断（未包含设备唯一标识）\n%@", TS_VERSION, [UIDevice currentDevice].systemVersion, tail];
        dispatch_async(dispatch_get_main_queue(), ^{
            [UIPasteboard generalPasteboard].string = report;
            [self showHint:@"脱敏诊断已复制"];
        });
    });
}

- (void)showHint:(NSString *)text {
    CGRect b = _root.bounds;
    UILabel *l = [[UILabel alloc] initWithFrame:CGRectMake(18, b.size.height - 96, b.size.width - 36, 36)];
    l.text = text;
    l.textAlignment = NSTextAlignmentCenter;
    l.textColor = UIColor.whiteColor;
    l.backgroundColor = [UIColor colorWithWhite:0.05 alpha:0.92];
    l.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    l.layer.cornerRadius = 18;
    l.clipsToBounds = YES;
    [_root addSubview:l];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [l removeFromSuperview];
    });
}

@end

void TSInstallUI(void) {
    [[TSUI shared] install];
}
