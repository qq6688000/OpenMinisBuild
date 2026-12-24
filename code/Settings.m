#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>

// FrostBoost 0.5.0 — 温控降频解除面板
// 这一版的面板不再给用户看"热状态"当交付。它展示的是解除是否真的生效：
//   nominal 模式已设置（CommonProduct 建实例后把设备切进标称热模拟模式）
//   hook 命中位（哪些降频接口被吃住了）
//   拦截计数（CPU/GPU/包功率上限被顶回的次数、被吞掉的降频动作数）
// 同时提供 enabled / forceNominal / blockSensor 三个开关（写 com.minis.frostboost.plist，
// tweak 每 5 秒热加载）。

// PreferenceLoader supplies the parent class inside Settings.
@interface PSViewController : UIViewController @end

#define FB_CONF "/var/mobile/Library/Preferences/com.minis.frostboost.plist"
#define FB_STAT "/var/mobile/Library/Preferences/com.minis.frostboost.status.plist"

// hook 位（与 FrostBoost.m 保持一致）
enum {
    FB_H_INIT      = 0x0001,
    FB_H_NOMINAL   = 0x0002,
    FB_H_TRYACT    = 0x0004,
    FB_H_SIMLIGHT  = 0x0008,
    FB_H_POWERZONE = 0x0010,
    FB_H_MCS      = 0x0020,
    FB_H_PRESSURE = 0x0040,
    FB_H_TSTATE   = 0x0080,
    FB_H_SENSOR   = 0x0100,
    FB_H_CPUCeil  = 0x0200,
    FB_H_GPUCeil  = 0x0400,
    FB_H_PKGCeil  = 0x0800,
    FB_H_MAXPKG   = 0x1000,
    FB_H_CPMS     = 0x2000,
    FB_H_CLASSPROD = 0x4000,
    FB_H_CLASSMIT  = 0x8000,
    FB_H_CLASSHID  = 0x10000
};

@interface FBSettings : PSViewController {
    UILabel *_fbHero, *_fbTime, *_fbEvidence, *_fbHooks, *_fbCounts, *_fbNotice;
    UIStackView *_fbRows[3];
    UISwitch *_fbEnabled, *_fbNominal, *_fbSensor;
    NSDateFormatter *_fbClock;
    NSMutableArray<id> *_fbObservers;
    BOOL _fbVisible;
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
static UIStackView *FBRow(NSString *title, UIView *value) {
    UILabel *name = FBText(title, UIFontTextStyleBody, UIColor.secondaryLabelColor);
    UIStackView *s = FBStack(@[name, value], 6);
    [value setContentHuggingPriority:UILayoutPriorityDefaultHigh forAxis:UILayoutConstraintAxisHorizontal];
    return s;
}
static UISwitch *FBSwitch(id target, SEL task) {
    UISwitch *sw = [UISwitch new];
    [sw addTarget:target action:task forControlEvents:UIControlEventValueChanged];
    return sw;
}
static NSString *FBMaskText(unsigned m) {
    NSMutableArray *parts = [NSMutableArray array];
    struct { unsigned bit; NSString *name; } tbl[] = {
        {FB_H_INIT, @"initProduct"}, {FB_H_NOMINAL, @"nominal"},
        {FB_H_TRYACT, @"tryTakeAction"}, {FB_H_SIMLIGHT, @"simLight"},
        {FB_H_POWERZONE, @"powerzone"}, {FB_H_MCS, @"mcs"},
        {FB_H_PRESSURE, @"pressure"}, {FB_H_TSTATE, @"setThermalState"},
        {FB_H_SENSOR, @"sensor"}, {FB_H_CPUCeil, @"cpuCeil"},
        {FB_H_GPUCeil, @"gpuCeil"}, {FB_H_PKGCeil, @"pkgCeil"},
        {FB_H_MAXPKG, @"maxPkg"}, {FB_H_CPMS, @"cpms"},
        {FB_H_CLASSPROD, @"CommonProduct"}, {FB_H_CLASSMIT, @"Mitigation"},
        {FB_H_CLASSHID, @"HidSensors"},
    };
    for (unsigned i = 0; i < sizeof tbl / sizeof tbl[0]; ++i) {
        if (m & tbl[i].bit) [parts addObject:tbl[i].name];
    }
    if (!parts.count) return @"无 —— 尚未注入或接口不符";
    return [parts componentsJoinedByString:@" · "];
}

@implementation FBSettings
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"FrostBoost";
    self.view.backgroundColor = UIColor.systemGroupedBackgroundColor;
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemRefresh target:self action:@selector(fb050Refresh)];
    _fbClock = [NSDateFormatter new];
    _fbClock.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    _fbClock.dateFormat = @"HH:mm:ss";
    _fbObservers = [NSMutableArray array];
    UIColor *label = UIColor.labelColor, *dim = UIColor.secondaryLabelColor;
    UIScrollView *scroll = [UIScrollView new];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:scroll];

    _fbHero = FBText(@"读取中…", UIFontTextStyleLargeTitle, label);
    _fbHero.accessibilityTraits |= UIAccessibilityTraitHeader;
    _fbTime = FBText(nil, UIFontTextStyleFootnote, dim);
    _fbEvidence = FBText(nil, UIFontTextStyleSubheadline, label);
    _fbHooks = FBText(nil, UIFontTextStyleFootnote, dim);
    UIStackView *hero = FBCard(@[_fbTime, _fbHero, _fbEvidence, _fbHooks]);

    _fbEnabled = FBSwitch(self, @selector(fb050ConfChanged));
    _fbNominal = FBSwitch(self, @selector(fb050ConfChanged));
    _fbSensor = FBSwitch(self, @selector(fb050ConfChanged));
    _fbRows[0] = FBRow(@"解除温控（总开关）", _fbEnabled);
    _fbRows[1] = FBRow(@"强制 nominal 模拟模式", _fbNominal);
    _fbRows[2] = FBRow(@"屏蔽温度传感器", _fbSensor);
    UIStackView *confCard = FBCard(@[_fbRows[0], _fbRows[1], _fbRows[2]]);

    _fbCounts = FBText(nil, UIFontTextStyleBody, label);
    UILabel *countHead = FBText(@"拦截证据", UIFontTextStyleHeadline, label);
    countHead.accessibilityTraits |= UIAccessibilityTraitHeader;
    UIStackView *countCard = FBCard(@[countHead, _fbCounts]);

    _fbNotice = FBText(nil, UIFontTextStyleFootnote, dim);
    UIButton *copy = FBAction(@"复制诊断摘要", @"doc.on.doc", self, @selector(fb050Copy), NO);
    UILabel *footer = FBText(@"FrostBoost 0.5.0 · 温控降频解除\n面板仅作证据展示，不读热状态冒充交付。", UIFontTextStyleFootnote, dim);

    UIStackView *body = FBStack(@[hero, confCard, countCard, copy, _fbNotice, footer], 16);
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
    [self fb050Layout];
}
- (void)fb050Layout {
    BOOL large = UIContentSizeCategoryIsAccessibilityCategory(self.traitCollection.preferredContentSizeCategory);
    for (int i = 0; i < 3; ++i) {
        _fbRows[i].axis = large ? UILayoutConstraintAxisVertical : UILayoutConstraintAxisHorizontal;
        id v = _fbRows[i].arrangedSubviews.lastObject;
        if ([v isKindOfClass:UILabel.class]) [(UILabel *)v setTextAlignment:large ? NSTextAlignmentNatural : NSTextAlignmentRight];
    }
}
- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    if (_fbRows[0]) [self fb050Layout];
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (_fbVisible) return;
    _fbVisible = YES;
    [self fb050Refresh];
    __weak FBSettings *owner = self;
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    for (NSString *key in @[UIApplicationDidBecomeActiveNotification,
            NSProcessInfoThermalStateDidChangeNotification]) {
        id token = [center addObserverForName:key object:nil queue:NSOperationQueue.mainQueue
            usingBlock:^(NSNotification *note) { [owner fb050IfActive]; }];
        [_fbObservers addObject:token];
    }
}
- (void)fb050IfActive {
    if (_fbVisible && UIApplication.sharedApplication.applicationState == UIApplicationStateActive) [self fb050Refresh];
}
- (void)fb050Stop {
    _fbVisible = NO;
    for (id token in _fbObservers) [NSNotificationCenter.defaultCenter removeObserver:token];
    [_fbObservers removeAllObjects];
}
- (void)viewDidDisappear:(BOOL)animated { [super viewDidDisappear:animated]; [self fb050Stop]; }
- (void)dealloc { [self fb050Stop]; }

- (NSDictionary *)fb050Conf {
    NSDictionary *d = [NSDictionary dictionaryWithContentsOfFile:@FB_CONF];
    return [d isKindOfClass:NSDictionary.class] ? d : @{};
}
- (NSDictionary *)fb050Stat {
    NSDictionary *d = [NSDictionary dictionaryWithContentsOfFile:@FB_STAT];
    return [d isKindOfClass:NSDictionary.class] ? d : @{};
}
- (void)fb050SaveConf {
    NSDictionary *d = @{
        @"enabled": @(_fbEnabled.on),
        @"forceNominal": @(_fbNominal.on),
        @"blockSensor": @(_fbSensor.on),
    };
    [d writeToFile:@FB_CONF atomically:YES];
}
- (void)fb050ConfChanged { [self fb050SaveConf]; [self fb050Refresh]; }

- (void)fb050Refresh {
    NSDictionary *c = [self fb050Conf];
    BOOL enabled = c[@"enabled"] ? [c[@"enabled"] boolValue] : YES;
    BOOL nominal = c[@"forceNominal"] ? [c[@"forceNominal"] boolValue] : YES;
    BOOL sensor = c[@"blockSensor"] ? [c[@"blockSensor"] boolValue] : YES;
    _fbEnabled.on = enabled;
    _fbNominal.on = nominal;
    _fbSensor.on = sensor;

    NSDictionary *s = [self fb050Stat];
    unsigned mask = s[@"mask"] ? [s[@"mask"] unsignedIntValue] : 0;
    BOOL nomOK = s[@"nominal"] ? [s[@"nominal"] boolValue] : NO;
    uint32_t sw = s[@"swallows"] ? [s[@"swallows"] unsignedIntValue] : 0;
    uint32_t fcpu = s[@"fixedCPU"] ? [s[@"fixedCPU"] unsignedIntValue] : 0;
    uint32_t fgpu = s[@"fixedGPU"] ? [s[@"fixedGPU"] unsignedIntValue] : 0;
    uint32_t fpkg = s[@"fixedPKG"] ? [s[@"fixedPKG"] unsignedIntValue] : 0;
    int maxCPU = s[@"maxCPU"] ? [s[@"maxCPU"] intValue] : 0;
    int maxGPU = s[@"maxGPU"] ? [s[@"maxGPU"] intValue] : 0;
    int maxPKG = s[@"maxPKG"] ? [s[@"maxPKG"] intValue] : 0;

    BOOL classOK = (mask & FB_H_CLASSPROD) || (mask & FB_H_CLASSMIT);
    if (!classOK) {
        _fbHero.text = @"未注入";
        _fbHero.textColor = UIColor.secondaryLabelColor;
        _fbEvidence.text = @"没有找到温控类。tweak 可能没进 thermalmonitord，检查安装后是否已重启该进程。";
    } else if (!enabled) {
        _fbHero.text = @"已关闭";
        _fbHero.textColor = UIColor.secondaryLabelColor;
        _fbEvidence.text = @"总开关关闭，系统温控按原样运行。";
    } else if (nomOK) {
        _fbHero.text = @"解除中";
        _fbHero.textColor = UIColor.systemTealColor;
        _fbEvidence.text = [NSString stringWithFormat:@"nominal 模拟模式已生效 · 已吞 %u 次降频动作", sw];
    } else {
        _fbHero.text = @"未解除";
        _fbHero.textColor = UIColor.systemOrangeColor;
        _fbEvidence.text = @"已注入但 nominal 还没设置。等 thermalmonitord 重建实例（约 1 分钟内）或确认 forceNominal 开启。";
    }
    _fbTime.text = [NSString stringWithFormat:@"%@ 更新", [_fbClock stringFromDate:[NSDate date]]];
    _fbHooks.text = [@"hook: " stringByAppendingString:FBMaskText(mask)];
    _fbCounts.text = [NSString stringWithFormat:
        @"CPU 上限顶回 %u 次（见过最大 %d）\nGPU 上限顶回 %u 次（见过最大 %d）\n包功率顶回 %u 次（见过最大 %d）\n降频动作吞掉 %u 次",
        fcpu, maxCPU, fgpu, maxGPU, fpkg, maxPKG, sw];
}
- (void)fb050Copy {
    [self fb050Refresh];
    NSDictionary *s = [self fb050Stat];
    unsigned mask = s[@"mask"] ? [s[@"mask"] unsignedIntValue] : 0;
    BOOL nomOK = s[@"nominal"] ? [s[@"nominal"] boolValue] : NO;
    NSString *report = [NSString stringWithFormat:
        @"FrostBoost 0.5.0 · iOS %@\n状态：%@\nnominal：%@\nhook mask：%@\n%@\n@ %@",
        UIDevice.currentDevice.systemVersion, _fbHero.text, nomOK ? @"已设置" : @"未设置",
        FBMaskText(mask), _fbCounts.text,
        [_fbClock stringFromDate:[NSDate date]]];
    [UIPasteboard.generalPasteboard setItems:@[@{@"public.utf8-plain-text": report}]
        options:@{UIPasteboardOptionLocalOnly:@YES, UIPasteboardOptionExpirationDate:[NSDate dateWithTimeIntervalSinceNow:600]}];
    UIAlertController *popup = [UIAlertController alertControllerWithTitle:@"已复制到本机" message:report preferredStyle:UIAlertControllerStyleAlert];
    [popup addAction:[UIAlertAction actionWithTitle:@"完成" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:popup animated:YES completion:nil];
}
@end