#import "TSPrefix.h"

static const CGFloat kHandleLevel = 30;

@interface TSFloatWindow : UIWindow
@end
@implementation TSFloatWindow
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *v = [super hitTest:point withEvent:event];
    return (v == self) ? nil : v;
}
@end

@interface TSUI : NSObject <UIGestureRecognizerDelegate>
+ (instancetype)shared;
- (void)install;
@property (nonatomic, strong) TSFloatWindow *window;
@property (nonatomic, strong) UIButton *handle;
@property (nonatomic, strong) UIView *panel;
@property (nonatomic, strong) UIView *dim;
@property (nonatomic, copy) NSString *slotA;
@property (nonatomic, copy) NSString *slotB;
@property (nonatomic, assign) BOOL pickingB;
@property (nonatomic, strong) UIScrollView *logScroll;
@property (nonatomic, strong) UILabel *labelA;
@property (nonatomic, strong) UILabel *labelB;
@property (nonatomic, strong) UIButton *primary;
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
        if ([s isKindOfClass:[UIWindowScene class]] && s.activationState == UISceneActivationStateForegroundActive) {
            return (UIWindowScene *)s;
        }
    }
    return nil;
}

- (void)install {
    UIWindowScene *ws = [self scene];
    if (!ws) {
        TSLog(@"UI install deferred: no scene");
        __weak typeof(self) weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [weakSelf install];
        });
        return;
    }
    if (self.window) return;

    _window = [[TSFloatWindow alloc] initWithWindowScene:ws];
    _window.windowLevel = kHandleLevel;
    _window.backgroundColor = [UIColor clearColor];
    _window.rootViewController = [[UIViewController alloc] init];
    _window.hidden = NO;

    UIView *root = _window.rootViewController.view;

    _handle = [UIButton buttonWithType:UIButtonTypeSystem];
    _handle.frame = CGRectMake(0, 0, 40, 96);
    _handle.backgroundColor = [UIColor colorWithWhite:0.10 alpha:0.85];
    _handle.layer.cornerRadius = 20;
    _handle.layer.borderWidth = 1;
    _handle.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.18].CGColor;
    [_handle setTitle:@"‖" forState:UIControlStateNormal];
    [_handle setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    _handle.titleLabel.font = [UIFont systemFontOfSize:18 weight:UIFontWeightBold];
    [_handle addTarget:self action:@selector(togglePanel) forControlEvents:UIControlEventTouchUpInside];
    [root addSubview:_handle];

    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handleMoved:)];
    [_handle addGestureRecognizer:pan];

    _slotA = [[NSUserDefaults standardUserDefaults] stringForKey:@"TwinSplitTop"];
    _slotB = [[NSUserDefaults standardUserDefaults] stringForKey:@"TwinSplitBottom"];

    [self layoutHandle];
    TSLog(@"UI installed");
}

- (void)layoutHandle {
    UIWindowScene *ws = [self scene];
    if (!ws) return;
    CGRect b = ws.coordinateSpace.bounds;
    _window.frame = b;
    CGFloat y = [[NSUserDefaults standardUserDefaults] doubleForKey:@"TwinSplitHandleY"];
    if (y <= 0) y = b.size.height * 0.5;
    _handle.center = CGPointMake(b.size.width - 6, y);
}

- (void)handleMoved:(UIPanGestureRecognizer *)pan {
    CGPoint c = [_handle.superview convertPoint:[pan locationInView:_handle.superview] toView:nil];
    CGRect b = _window.bounds;
    c.x = b.size.width - 6;
    c.y = MAX(120, MIN(b.size.height - 120, c.y));
    _handle.center = c;
    if (pan.state == UIGestureRecognizerStateEnded) {
        [[NSUserDefaults standardUserDefaults] setDouble:c.y forKey:@"TwinSplitHandleY"];
    }
}

- (UILabel *)row:(NSString *)caption y:(CGFloat)y action:(SEL)action tag:(NSInteger)tag {
    UIView *root = _panel;
    UIView *row = [[UIView alloc] initWithFrame:CGRectMake(0, y, 300, 56)];
    row.tag = tag;
    row.backgroundColor = [UIColor colorWithWhite:1 alpha:0.06];
    row.layer.cornerRadius = 14;
    [root addSubview:row];

    UILabel *cap = [[UILabel alloc] initWithFrame:CGRectMake(14, 0, 46, 56)];
    cap.text = caption;
    cap.textColor = [UIColor colorWithWhite:1 alpha:0.5];
    cap.font = [UIFont systemFontOfSize:13];
    [row addSubview:cap];

    UILabel *val = [[UILabel alloc] initWithFrame:CGRectMake(64, 0, 220, 56)];
    val.text = @"未选择";
    val.textColor = [UIColor whiteColor];
    val.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
    [row addSubview:val];

    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:action];
    [row addGestureRecognizer:tap];
    return val;
}

- (void)togglePanel {
    if (_panel) { [self closePanel]; return; }
    [self openPanel];
}

- (void)openPanel {
    UIWindowScene *ws = [self scene];
    if (!ws) return;
    UIView *root = _window.rootViewController.view;
    CGRect b = ws.coordinateSpace.bounds;

    _dim = [[UIView alloc] initWithFrame:b];
    _dim.backgroundColor = [UIColor colorWithWhite:0 alpha:0.45];
    [_dim addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(closePanel)]];
    [root addSubview:_dim];

    _panel = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 300, 400)];
    _panel.center = CGPointMake(b.size.width / 2, b.size.height / 2);
    _panel.backgroundColor = [UIColor colorWithWhite:0.09 alpha:0.98];
    _panel.layer.cornerRadius = 26;
    _panel.layer.borderWidth = 1;
    _panel.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.10].CGColor;
    [root addSubview:_panel];

    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(20, 18, 200, 28)];
    title.text = @"双子分屏";
    title.textColor = [UIColor whiteColor];
    title.font = [UIFont systemFontOfSize:20 weight:UIFontWeightBold];
    [_panel addSubview:title];

    UILabel *ver = [[UILabel alloc] initWithFrame:CGRectMake(170, 22, 110, 20)];
    ver.text = [NSString stringWithFormat:@"v%s", TS_VERSION];
    ver.textAlignment = NSTextAlignmentRight;
    ver.textColor = [UIColor colorWithWhite:1 alpha:0.35];
    ver.font = [UIFont systemFontOfSize:12];
    [_panel addSubview:ver];

    _labelA = [self row:@"上窗" y:56 action:@selector(pickA) tag:101];
    _labelB = [self row:@"下窗" y:118 action:@selector(pickB) tag:102];
    [self refreshRows];

    _primary = [UIButton buttonWithType:UIButtonTypeSystem];
    _primary.frame = CGRectMake(20, 190, 260, 48);
    _primary.backgroundColor = [UIColor colorWithRed:0.30 green:0.62 blue:1.0 alpha:1.0];
    _primary.layer.cornerRadius = 14;
    [_primary setTitle:@"开始分屏" forState:UIControlStateNormal];
    [_primary setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    _primary.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    [_primary addTarget:self action:@selector(tapPrimary) forControlEvents:UIControlEventTouchUpInside];
    [_panel addSubview:_primary];

    UIButton *logBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    logBtn.frame = CGRectMake(112, 250, 88, 40);
    [logBtn setTitle:@"查看日志" forState:UIControlStateNormal];
    [logBtn setTitleColor:[UIColor colorWithWhite:1 alpha:0.7] forState:UIControlStateNormal];
    [logBtn addTarget:self action:@selector(tapLog) forControlEvents:UIControlEventTouchUpInside];
    [_panel addSubview:logBtn];

    UIButton *safeBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    safeBtn.frame = CGRectMake(204, 250, 88, 40);
    [safeBtn setTitle:@"解除安全模式" forState:UIControlStateNormal];
    [safeBtn setTitleColor:[UIColor colorWithWhite:1 alpha:0.7] forState:UIControlStateNormal];
    [safeBtn addTarget:self action:@selector(tapSafeMode) forControlEvents:UIControlEventTouchUpInside];
    [_panel addSubview:safeBtn];

    UIButton *probeBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    probeBtn.frame = CGRectMake(20, 250, 88, 40);
    [probeBtn setTitle:@"诊断" forState:UIControlStateNormal];
    [probeBtn setTitleColor:[UIColor colorWithWhite:1 alpha:0.7] forState:UIControlStateNormal];
    [probeBtn addTarget:self action:@selector(tapProbe) forControlEvents:UIControlEventTouchUpInside];
    [_panel addSubview:probeBtn];

    TSLog(@"panel opened");
}

- (void)refreshRows {
    _labelA.text = [self displayNameFor:_slotA];
    _labelB.text = [self displayNameFor:_slotB];
    BOOL on = [TSSplitManager shared].active;
    [_primary setTitle:(on ? @"重新分屏" : @"开始分屏") forState:UIControlStateNormal];
}

- (NSString *)displayNameFor:(NSString *)bid {
    if (!bid.length) return @"未选择";
    for (NSDictionary *d in [TSSceneBridge installedApps]) {
        if ([d[@"bundleID"] isEqualToString:bid]) return d[@"name"];
    }
    return bid;
}

- (void)closePanel {
    [_panel removeFromSuperview];
    [_dim removeFromSuperview];
    _panel = nil;
    _dim = nil;
    _logScroll = nil;
}

- (void)pickA { _pickingB = NO; [self showPicker]; }
- (void)pickB { _pickingB = YES; [self showPicker]; }

- (void)showPicker {
    if (_logScroll) { [_logScroll removeFromSuperview]; _logScroll = nil; }
    NSArray *apps = [TSSceneBridge installedApps];
    TSLog(@"picker apps=%lu", (unsigned long)apps.count);

    UIScrollView *sv = [[UIScrollView alloc] initWithFrame:CGRectMake(16, 296, 268, 88)];
    sv.backgroundColor = [UIColor colorWithWhite:0 alpha:0.25];
    sv.layer.cornerRadius = 12;
    CGFloat y = 0;
    for (NSDictionary *d in apps) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        b.frame = CGRectMake(0, y, 268, 48);
        b.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
        [b setTitle:[NSString stringWithFormat:@"  %@", d[@"name"]] forState:UIControlStateNormal];
        [b setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
        b.titleLabel.font = [UIFont systemFontOfSize:14];
        if (d[@"icon"]) [b setImage:d[@"icon"] forState:UIControlStateNormal];
        b.imageView.layer.cornerRadius = 8;
        b.imageView.clipsToBounds = YES;
        b.tag = [apps indexOfObject:d];
        [b addTarget:self action:@selector(appTapped:) forControlEvents:UIControlEventTouchUpInside];
        [sv addSubview:b];
        y += 48;
    }
    sv.contentSize = CGSizeMake(268, y);
    [_panel addSubview:sv];
    _logScroll = sv;

    if (!apps.count) {
        UILabel *empty = [[UILabel alloc] initWithFrame:CGRectMake(0, 20, 268, 40)];
        empty.text = @"读取应用列表失败，看日志";
        empty.textAlignment = NSTextAlignmentCenter;
        empty.textColor = [UIColor colorWithWhite:1 alpha:0.6];
        empty.font = [UIFont systemFontOfSize:13];
        [sv addSubview:empty];
    }
}

- (void)appTapped:(UIButton *)b {
    NSArray *apps = [TSSceneBridge installedApps];
    if (b.tag < 0 || b.tag >= (NSInteger)apps.count) return;
    NSString *bid = apps[b.tag][@"bundleID"];
    if (_pickingB) _slotB = bid; else _slotA = bid;
    [[NSUserDefaults standardUserDefaults] setObject:_slotA forKey:@"TwinSplitTop"];
    [[NSUserDefaults standardUserDefaults] setObject:_slotB forKey:@"TwinSplitBottom"];
    TSLog(@"picked %@ -> %@", _pickingB ? @"bottom" : @"top", bid);
    [_logScroll removeFromSuperview];
    _logScroll = nil;
    [self refreshRows];
}

- (void)tapPrimary {
    if (!_slotA.length || !_slotB.length) {
        [self flash:@"先把上下两个应用选好"];
        return;
    }
    if ([_slotA isEqualToString:_slotB]) {
        [self flash:@"两个窗不能是同一个应用"];
        return;
    }
    [self closePanel];
    [[TSSplitManager shared] startSplitTop:_slotA bottom:_slotB];
}

- (void)tapLog {
    [_logScroll removeFromSuperview];
    NSString *text = [NSString stringWithContentsOfFile:TS_LOG_FILE encoding:NSUTF8StringEncoding error:NULL];
    NSArray *lines = [text componentsSeparatedByString:@"\n"];
    if (lines.count > 40) lines = [lines subarrayWithRange:NSMakeRange(lines.count - 40, 40)];
    NSString *tail = [lines componentsJoinedByString:@"\n"];
    if (!tail.length) tail = @"（暂无日志）";

    UITextView *tv = [[UITextView alloc] initWithFrame:CGRectMake(16, 296, 268, 88)];
    tv.backgroundColor = [UIColor colorWithWhite:0 alpha:0.35];
    tv.textColor = [UIColor colorWithWhite:1 alpha:0.85];
    tv.font = [UIFont monospacedSystemFontOfSize:9 weight:UIFontWeightRegular];
    tv.editable = NO;
    tv.text = tail;
    tv.layer.cornerRadius = 12;
    [_panel addSubview:tv];
    _logScroll = (UIScrollView *)tv;
    [tv scrollRangeToVisible:NSMakeRange(tv.text.length, 0)];
}

- (void)tapProbe {
    TSDumpAPISurface();
    [self flash:@"诊断已写入日志"];
}

- (void)tapSafeMode {
    TSResetSafeMode();
    [self flash:@"已解除安全模式"];
}

- (void)flash:(NSString *)msg {
    UILabel *l = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, 260, 34)];
    l.text = msg;
    l.textAlignment = NSTextAlignmentCenter;
    l.textColor = [UIColor whiteColor];
    l.font = [UIFont systemFontOfSize:13];
    l.backgroundColor = [UIColor colorWithWhite:0 alpha:0.85];
    l.layer.cornerRadius = 17;
    l.clipsToBounds = YES;
    l.center = CGPointMake(_panel.bounds.size.width / 2, _panel.bounds.size.height - 40);
    [_panel addSubview:l];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [l removeFromSuperview];
    });
}

@end

// 供 Tweak.m 调用
void TSInstallUI(void) {
    [[TSUI shared] install];
}
