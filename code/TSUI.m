#import "TSPrefix.h"

static const CGFloat kEdgeCaptureWidth = 26.0;
static const CGFloat kEdgeWindowLevel = 31.0;
static const NSInteger kVisibleApps = 8;

@interface TSEdgeWindow : UIWindow
@end

@implementation TSEdgeWindow
- (BOOL)pointInside:(CGPoint)p withEvent:(UIEvent *)event {
    // 只有右侧 26pt 是触发区，其余区域完全穿透，不留悬浮按钮。
    if (p.x < self.bounds.size.width - kEdgeCaptureWidth) return NO;
    if (p.y < 72.0 || p.y > self.bounds.size.height - 72.0) return NO;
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
@property (nonatomic, copy) NSString *selectedBundleID;
@property (nonatomic, assign) CGPoint startPoint;
@property (nonatomic, assign) NSInteger selectedIndex;
@property (nonatomic, assign) CGFloat pullDistance;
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
    if (!ws) {
        TSLog(@"edge launcher deferred: no foreground scene");
        __weak typeof(self) weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [weakSelf install];
        });
        return;
    }
    if (self.window) return;

    _window = [[TSEdgeWindow alloc] initWithWindowScene:ws];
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

    [self layoutWindow];
    TSLog(@"edge launcher installed: invisible right-edge gesture, no handle/picker");
}

- (void)layoutWindow {
    UIWindowScene *ws = [self scene];
    if (!ws) return;
    _window.frame = ws.coordinateSpace.bounds;
    _root.frame = _window.bounds;
}

- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gr {
    if ([TSSplitManager shared].active) return NO;
    UIPanGestureRecognizer *pan = (UIPanGestureRecognizer *)gr;
    CGPoint v = [pan velocityInView:_root];
    // 只接受从右边缘向左拉，避免和上下滑动、返回手势抢入口。
    if (v.x > -80.0) return NO;
    return fabs(v.x) > fabs(v.y) * 0.75;
}

- (NSArray<NSDictionary *> *)availableAppsExcluding:(NSString *)origin {
    NSMutableArray *out = [NSMutableArray array];
    for (NSDictionary *app in [TSSceneBridge installedApps]) {
        NSString *bid = app[@"bundleID"];
        if (!bid.length || [bid isEqualToString:origin]) continue;
        if ([bid hasPrefix:@"com.apple.springboard"]) continue;
        [out addObject:app];
        if (out.count >= kVisibleApps) break;
    }
    return out;
}

- (void)edgePan:(UIPanGestureRecognizer *)pan {
    CGPoint point = [pan locationInView:_root];
    if (pan.state == UIGestureRecognizerStateBegan) {
        _startPoint = point;
        _pullDistance = 0;
        _originBundleID = [TSSceneBridge frontmostBundleID];
        _candidates = [self availableAppsExcluding:_originBundleID];
        _selectedIndex = NSNotFound;
        _selectedBundleID = nil;
        TSLog(@"edge begin origin=%@ apps=%lu", _originBundleID ?: @"<unknown>", (unsigned long)_candidates.count);
        if (!_originBundleID.length || !_candidates.count) {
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
        }
        [self updateDragAt:point];
        return;
    }

    if (pan.state == UIGestureRecognizerStateEnded || pan.state == UIGestureRecognizerStateCancelled) {
        BOOL commit = _shelf && _selectedBundleID.length && _pullDistance > 145.0;
        NSString *origin = _originBundleID;
        NSString *second = _selectedBundleID;
        BOOL secondOnTop = point.y < CGRectGetMidY(_root.bounds);
        TSLog(@"edge end pull=%.1f selected=%@ commit=%d target=%@", _pullDistance, second ?: @"<none>", commit, secondOnTop ? @"top" : @"bottom");
        [self clearDragUI];
        if (commit && origin.length && second.length && ![origin isEqualToString:second]) {
            NSString *top = secondOnTop ? second : origin;
            NSString *bottom = secondOnTop ? origin : second;
            [[TSSplitManager shared] startSplitTop:top bottom:bottom];
        }
    }
}

- (void)showShelfAt:(CGFloat)y {
    CGRect b = _root.bounds;
    NSInteger count = MIN((NSInteger)_candidates.count, kVisibleApps);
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
        NSDictionary *app = _candidates[i];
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
    _hint.text = @"拖过应用图标，再拖到上半屏或下半屏";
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
    NSInteger idx = (NSInteger)floor(local / row);
    if (idx < 0 || idx >= (NSInteger)_candidates.count) return;
    if (idx == _selectedIndex) return;
    _selectedIndex = idx;
    _selectedBundleID = _candidates[idx][@"bundleID"];
    for (NSInteger i = 0; i < (NSInteger)_candidates.count; i++) {
        UIView *r = [_shelf viewWithTag:0x5300 + i];
        r.backgroundColor = (i == idx) ? [UIColor colorWithRed:0.20 green:0.48 blue:0.95 alpha:0.72] : UIColor.clearColor;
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
