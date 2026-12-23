#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import "FBModel.h"

// PreferenceLoader supplies the parent class inside Settings.
@interface PSViewController : UIViewController @end

// Only touched on the main thread, only while the Settings process exists.
static FBSample fb040Start;
static FBAdjustment fb040Change;

@interface FBSettings : PSViewController {
    UILabel *_fbState, *_fbTime, *_fbHint, *_fbPower, *_fbLow, *_fbLight, *_fbCompare, *_fbNotice;
    UIView *_fbBars[4];
    UIStackView *_fbRows[3];
    UIButton *_fbDim, *_fbMark;
    NSDateFormatter *_fbClock;
    NSMutableArray<id> *_fbObservers;
    BOOL _fbStartedBattery, _fbVisible;
}
@end

static UILabel *FBText(NSString *content, UIFontTextStyle style, UIColor *color) {
    UILabel *label = [UILabel new];
    label.text = content;
    label.font = [UIFont preferredFontForTextStyle:style];
    label.textColor = color;
    label.numberOfLines = 0;
    label.adjustsFontForContentSizeCategory = YES;
    return label;
}
static UIStackView *FBStack(NSArray<UIView *> *parts, CGFloat spacing) {
    UIStackView *s = [[UIStackView alloc] initWithArrangedSubviews:parts];
    s.axis = UILayoutConstraintAxisVertical;
    s.spacing = spacing;
    return s;
}
static UIStackView *FBCard(NSArray<UIView *> *parts) {
    UIStackView *s = FBStack(parts, 12);
    s.backgroundColor = UIColor.secondarySystemGroupedBackgroundColor;
    s.layer.cornerRadius = 18;
    s.layer.cornerCurve = kCACornerCurveContinuous;
    s.layoutMarginsRelativeArrangement = YES;
    s.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(18, 18, 18, 18);
    return s;
}
static UIButton *FBAction(NSString *title, NSString *icon, id target, SEL task, BOOL filled) {
    UIButtonConfiguration *c = filled ? UIButtonConfiguration.filledButtonConfiguration : UIButtonConfiguration.tintedButtonConfiguration;
    c.title = title;
    c.cornerStyle = UIButtonConfigurationCornerStyleMedium;
    c.image = [UIImage systemImageNamed:icon];
    c.imagePadding = 8;
    c.titleLineBreakMode = NSLineBreakByWordWrapping;
    UIButton *b = [UIButton buttonWithConfiguration:c primaryAction:nil];
    [b addTarget:target action:task forControlEvents:UIControlEventTouchUpInside];
    [b.heightAnchor constraintGreaterThanOrEqualToConstant:46].active = YES;
    return b;
}
static void FBTitle(UIButton *b, NSString *title, NSString *icon) {
    UIButtonConfiguration *c = b.configuration;
    if ([c.title isEqualToString:title]) return;
    c.title = title;
    c.image = [UIImage systemImageNamed:icon];
    b.configuration = c;
}
static UIStackView *FBRow(NSString *title, UILabel *value) {
    UILabel *name = FBText(title, UIFontTextStyleBody, UIColor.secondaryLabelColor);
    UIStackView *s = FBStack(@[name, value], 6);
    [value setContentHuggingPriority:UILayoutPriorityDefaultHigh forAxis:UILayoutConstraintAxisHorizontal];
    return s;
}
static NSString *FBName(int h) {
    return @[@"正常", @"偏热", @"严重", @"临界", @"未知"][FBHeat(h)];
}
static NSString *FBPercentText(int v) {
    return v < 0 ? @"未知" : [NSString stringWithFormat:@"%d%%", v];
}
static NSString *FBPowerText(FBSample s) {
    NSString *power;
    switch (s.power) {
        case UIDeviceBatteryStateUnplugged: power = @"未接电源"; break;
        case UIDeviceBatteryStateCharging: power = @"充电中"; break;
        case UIDeviceBatteryStateFull: power = @"已充满"; break;
        default: power = @"供电未知";
    }
    return [NSString stringWithFormat:@"%@ · %@", FBPercentText(s.pct), power];
}
static NSString *FBAdvice(FBSample s) {
    switch (s.heat) {
        case FBCritical: return @"暂停使用，断开充电。移到阴凉处，等设备自然冷却。";
        case FBSerious: return @"先暂停高负载应用，等设备冷却后再继续。";
        case FBFair:
            if (s.power == UIDeviceBatteryStateCharging) return @"正在充电。可以先拔下充电线，再对比相同场景下的热状态。";
            if (FBCanDim(s.light)) return @"屏幕较亮，可以先调低亮度，再观察热状态。";
            return @"可适当调低游戏画质，减少持续发热。";
        case FBNormal: return s.low ? @"低电量模式已开启，可能影响刷新率和性能。" : @"系统报告热状态正常。可记录这一刻，稍后回来对比。";
        default: return @"系统返回了未知的热等级，请稍后刷新。";
    }
}

@implementation FBSettings
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"FrostBoost";
    self.view.backgroundColor = UIColor.systemGroupedBackgroundColor;
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemRefresh target:self action:@selector(fb040Manual)];
    _fbClock = [NSDateFormatter new];
    _fbClock.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    _fbClock.dateFormat = @"HH:mm:ss";
    _fbObservers = [NSMutableArray array];
    UIColor *label = UIColor.labelColor, *dim = UIColor.secondaryLabelColor;
    UIScrollView *scroll = [UIScrollView new];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:scroll];
    _fbState = FBText(@"读取中…", UIFontTextStyleLargeTitle, label);
    _fbState.accessibilityTraits |= UIAccessibilityTraitHeader;
    _fbTime = FBText(nil, UIFontTextStyleFootnote, dim);
    _fbHint = FBText(nil, UIFontTextStyleSubheadline, label);
    UIStackView *bars = FBStack(@[], 5);
    bars.axis = UILayoutConstraintAxisHorizontal;
    bars.distribution = UIStackViewDistributionFillEqually;
    bars.accessibilityElementsHidden = YES;
    for (int i=0; i<4; ++i) {
        UIView *v = [UIView new];
        v.layer.cornerRadius = 3;
        [v.heightAnchor constraintEqualToConstant:6].active = YES;
        [bars addArrangedSubview:v];
        _fbBars[i] = v;
    }
    UIStackView *hero = FBCard(@[_fbTime, _fbState, bars, _fbHint]);
    _fbPower = FBText(nil, UIFontTextStyleBody, label);
    _fbLow = FBText(nil, UIFontTextStyleBody, label);
    _fbLight = FBText(nil, UIFontTextStyleBody, label);
    _fbRows[0] = FBRow(@"电池", _fbPower);
    _fbRows[1] = FBRow(@"低电量模式", _fbLow);
    _fbRows[2] = FBRow(@"屏幕亮度", _fbLight);
    _fbDim = FBAction(@"调暗到 45%", @"sun.min", self, @selector(fb040Adjust), YES);
    _fbNotice = FBText(nil, UIFontTextStyleFootnote, dim);
    UIStackView *powerCard = FBCard(@[_fbRows[0], _fbRows[1], _fbRows[2], _fbDim, _fbNotice]);
    _fbCompare = FBText(nil, UIFontTextStyleSubheadline, dim);
    _fbMark = FBAction(@"记录当前状态", @"bookmark", self, @selector(fb040Mark), NO);
    UILabel *heading = FBText(@"前后对比", UIFontTextStyleHeadline, label);
    heading.accessibilityTraits |= UIAccessibilityTraitHeader;
    UIStackView *compareCard = FBCard(@[heading, _fbCompare, _fbMark]);
    UIButton *copy = FBAction(@"复制诊断摘要", @"doc.on.doc", self, @selector(fb040Copy), NO);
    UILabel *footer = FBText(@"FrostBoost 0.4.0 · 系统热状态\n数据来自 iOS，热等级不等于温度、频率或帧率。此版本不改系统温控。", UIFontTextStyleFootnote, dim);
    UIStackView *body = FBStack(@[hero, powerCard, compareCard, copy, footer], 16);
    body.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:body];
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide, *content = scroll.contentLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [scroll.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [scroll.topAnchor constraintEqualToAnchor:safe.topAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor],
        [body.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:16],
        [body.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-16],
        [body.topAnchor constraintEqualToAnchor:content.topAnchor constant:12],
        [body.bottomAnchor constraintEqualToAnchor:content.bottomAnchor constant:-26],
        [body.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-32]
    ]];
    [self fb040Layout];
}
- (void)fb040Layout {
    BOOL large = UIContentSizeCategoryIsAccessibilityCategory(self.traitCollection.preferredContentSizeCategory);
    for (int i=0; i<3; ++i) {
        _fbRows[i].axis = large ? UILayoutConstraintAxisVertical : UILayoutConstraintAxisHorizontal;
        UILabel *v = (UILabel *)_fbRows[i].arrangedSubviews.lastObject;
        v.textAlignment = large ? NSTextAlignmentNatural : NSTextAlignmentRight;
    }
}
- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    if (_fbRows[0]) [self fb040Layout];
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (_fbVisible) return;
    _fbVisible = YES;
    UIDevice *d = UIDevice.currentDevice;
    _fbStartedBattery = !d.batteryMonitoringEnabled;
    if (_fbStartedBattery) d.batteryMonitoringEnabled = YES;
    [self fb040Refresh];
    __weak FBSettings *owner = self;
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    for (NSString *key in @[NSProcessInfoThermalStateDidChangeNotification,
            NSProcessInfoPowerStateDidChangeNotification, UIDeviceBatteryLevelDidChangeNotification,
            UIDeviceBatteryStateDidChangeNotification, UIScreenBrightnessDidChangeNotification,
            UIApplicationDidBecomeActiveNotification]) {
        id token = [center addObserverForName:key object:nil queue:NSOperationQueue.mainQueue
            usingBlock:^(NSNotification *note) { [owner fb040IfActive]; }];
        [_fbObservers addObject:token];
    }
}
- (void)fb040IfActive {
    if (_fbVisible && UIApplication.sharedApplication.applicationState == UIApplicationStateActive) [self fb040Refresh];
}
- (void)fb040Stop {
    _fbVisible = NO;
    for (id token in _fbObservers) [NSNotificationCenter.defaultCenter removeObserver:token];
    [_fbObservers removeAllObjects];
    if (_fbStartedBattery) UIDevice.currentDevice.batteryMonitoringEnabled = NO;
    _fbStartedBattery = NO;
}
- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    [self fb040Stop];
}
- (void)dealloc { [self fb040Stop]; }
- (UIScreen *)fb040Screen {
    UIWindow *window = self.view.window;
    // Legacy UIKit containers may not use a UIWindowScene.
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    UIScreen *screen = window.windowScene.screen ?: window.screen;
#pragma clang diagnostic pop
    return screen;
}
- (FBSample)fb040Read {
    NSProcessInfo *p = NSProcessInfo.processInfo;
    UIDevice *d = UIDevice.currentDevice;
    UIScreen *screen = self.fb040Screen;
    return (FBSample){ .heat=FBHeat(p.thermalState), .low=p.lowPowerModeEnabled,
        .power=(int)d.batteryState, .pct=FBPercent(d.batteryLevel),
        .light=screen ? screen.brightness : -1, .at=NSDate.date.timeIntervalSince1970 };
}
- (NSString *)fb040When:(FBSample)s {
    return [_fbClock stringFromDate:[NSDate dateWithTimeIntervalSince1970:s.at]];
}
- (NSString *)fb040Comparison:(FBSample)s {
    if (!FBValidMark(fb040Start, s.at)) return @"记录使用前的状态，结束后回到这里看变化。仅保留在设置进程内，最多 12 小时。";
    int trend = FBTrend(fb040Start.heat, s.heat);
    NSString *text = @[@"降低", @"不变", @"升高", @"无法比较"][trend+1];
    return [NSString stringWithFormat:@"%@  %@ → 现在 %@ · %@\n电量 %@ → %@　亮度 %@ → %@",
        [self fb040When:fb040Start], FBName(fb040Start.heat), FBName(s.heat), text,
        FBPercentText(fb040Start.pct), FBPercentText(s.pct), FBPercentText(FBPercent(fb040Start.light)), FBPercentText(FBPercent(s.light))];
}
- (void)fb040Render:(FBSample)s {
    UIColor *color = @[UIColor.systemTealColor, UIColor.systemOrangeColor, UIColor.systemRedColor,
                    UIColor.systemRedColor, UIColor.secondaryLabelColor][s.heat];
    _fbTime.text = [NSString stringWithFormat:@"系统热状态  ·  %@ 更新", [self fb040When:s]];
    _fbState.text = FBName(s.heat);
    _fbState.accessibilityLabel = [@"系统热状态：" stringByAppendingString:_fbState.text];
    for (int i=0; i<4; i++) _fbBars[i].backgroundColor = (s.heat != FBUnknown && i <= s.heat) ? color : UIColor.tertiarySystemFillColor;
    _fbHint.text = FBAdvice(s);
    _fbPower.text = FBPowerText(s);
    _fbLow.text = s.low ? @"已开启" : @"已关闭";
    _fbLight.text = FBPercentText(FBPercent(s.light));
    BOOL undo = FBCanUndo(fb040Change, s.light);
    if (!undo && FBLightOK(s.light)) fb040Change = (FBAdjustment){0};
    _fbDim.enabled = undo || FBCanDim(s.light);
    if (undo) {
        NSString *title = [@"恢复到 " stringByAppendingString:FBPercentText(FBPercent(fb040Change.from))];
        FBTitle(_fbDim, title, @"arrow.uturn.backward");
        _fbNotice.text = @"亮度再次变化后不再提供恢复，以免覆盖你的新设置。";
    } else {
        FBTitle(_fbDim, @"调暗到 45%", @"sun.min");
        _fbNotice.text = !FBLightOK(s.light) ? @"当前屏幕亮度不可用。" :
            _fbDim.enabled ? @"仅在点击后调低亮度，不会自动改动。" : @"亮度已不高于 45%，不会调亮。";
    }
    if (!FBValidMark(fb040Start, s.at)) fb040Start = (FBSample){0};
    _fbCompare.text = [self fb040Comparison:s];
    BOOL marked = fb040Start.at > 0;
    _fbMark.enabled = marked || s.heat != FBUnknown;
    FBTitle(_fbMark, marked ? @"清除记录" : @"记录当前状态", marked ? @"xmark.circle" : @"bookmark");
}
- (void)fb040Refresh { [self fb040Render:[self fb040Read]]; }
- (void)fb040Manual {
    [self fb040Refresh];
    UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, _fbState.accessibilityLabel);
}
- (void)fb040Adjust {
    UIScreen *screen = self.fb040Screen;
    if (!screen) { [self fb040Refresh]; return; }
    double before = screen.brightness;
    FBAdjustment last = fb040Change;
    BOOL restore = FBCanUndo(last, before);
    if (last.from > 0 && !restore) { [self fb040Refresh]; return; }
    double target = restore ? last.from : FB_TARGET;
    if (!restore && !FBCanDim(before)) { [self fb040Refresh]; return; }
    fb040Change = (FBAdjustment){0};
    screen.brightness = target;
    double actual = screen.brightness;
    if (!restore) fb040Change = (FBAdjustment){ before, actual };
    [self fb040Refresh];
    if (!FBLightOK(actual) || fabs(actual - target) >= .005) _fbNotice.text = @"系统未确认目标亮度，请以控制中心为准。";
}
- (void)fb040Mark {
    FBSample s = [self fb040Read];
    if (fb040Start.at > 0) fb040Start = (FBSample){0};
    else if (s.heat != FBUnknown) fb040Start = s;
    [self fb040Render:s];
}
- (void)fb040Copy {
    FBSample s = [self fb040Read];
    [self fb040Render:s];
    NSString *detail = fb040Start.at > 0 ? _fbCompare.text : @"未记录对比起点";
    NSString *report = [NSString stringWithFormat:@"FrostBoost 0.4.0 · iOS %@ · %@\n系统热状态：%@\n电池：%@\n低电量模式：%@\n亮度：%@\n%@",
        UIDevice.currentDevice.systemVersion, [self fb040When:s], _fbState.text,
        _fbPower.text, _fbLow.text, _fbLight.text, detail];
    [UIPasteboard.generalPasteboard setItems:@[@{@"public.utf8-plain-text":report}]
        options:@{UIPasteboardOptionLocalOnly:@YES, UIPasteboardOptionExpirationDate:[NSDate dateWithTimeIntervalSinceNow:600]}];
    UIAlertController *popup = [UIAlertController alertControllerWithTitle:@"已复制到本机" message:report preferredStyle:UIAlertControllerStyleAlert];
    [popup addAction:[UIAlertAction actionWithTitle:@"完成" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:popup animated:YES completion:nil];
}
@end
