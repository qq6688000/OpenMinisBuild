#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#include <stdlib.h>

#define FB_CONF @"/var/mobile/Library/Preferences/com.minis.frostboost.plist"
#define FB_STAT @"/var/mobile/Library/Preferences/com.minis.frostboost.status.plist"

@interface PSViewController : UIViewController @end

@interface FBSettings : PSViewController {
    NSTimer *timer;
    UILabel *head, *detail, *counter;
    UISwitch *power;
    UISegmentedControl *span;
    UIButton *reset;
}
@end

@implementation FBSettings

static UILabel *fbLabel(NSString *text, UIFontTextStyle style, UIColor *color) {
    UILabel *l = [UILabel new];
    l.text = text;
    l.font = [UIFont preferredFontForTextStyle:style];
    l.textColor = color;
    l.numberOfLines = 0;
    l.adjustsFontForContentSizeCategory = YES;
    return l;
}

static NSMutableDictionary *fbConfig(void) {
    NSDictionary *d = [NSDictionary dictionaryWithContentsOfFile:FB_CONF];
    return [d isKindOfClass:NSDictionary.class] ? [d mutableCopy] : [NSMutableDictionary dictionary];
}

static void fbSave(NSDictionary *d) {
    [d writeToFile:FB_CONF atomically:YES];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"FrostBoost";
    UIColor *dim = UIColor.secondaryLabelColor;
    self.view.backgroundColor = UIColor.systemGroupedBackgroundColor;

    UIScrollView *scroll = [UIScrollView new];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:scroll];

    head = fbLabel(@"", UIFontTextStyleTitle1, UIColor.labelColor);
    detail = fbLabel(@"", UIFontTextStyleBody, dim);
    counter = fbLabel(@"", UIFontTextStyleHeadline, UIColor.labelColor);

    power = [UISwitch new];
    [power addTarget:self action:@selector(togglePower) forControlEvents:UIControlEventValueChanged];

    span = [[UISegmentedControl alloc] initWithItems:@[@"15 分钟", @"1 小时", @"常驻"]];
    span.selectedSegmentIndex = 0;
    [span addTarget:self action:@selector(changeSpan) forControlEvents:UIControlEventValueChanged];

    reset = [UIButton buttonWithType:UIButtonTypeSystem];
    [reset setTitle:@"关闭并恢复系统限频" forState:UIControlStateNormal];
    [reset addTarget:self action:@selector(forceOff) forControlEvents:UIControlEventTouchUpInside];

    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[fbLabel(@"启用", UIFontTextStyleBody, UIColor.labelColor), power]];
    row.axis = UILayoutConstraintAxisHorizontal;
    row.alignment = UIStackViewAlignmentCenter;
    [row addArrangedSubview:[UIView new]];

    UIStackView *box = [[UIStackView alloc] initWithArrangedSubviews:@[
        fbLabel(@"FROSTBOOST  /  0.3.5", UIFontTextStyleCaption1, UIColor.systemTealColor),
        head, detail, counter,
        fbLabel(@"计数是「改写次数 / 收到上限请求次数」，不代表实际频率或帧率。", UIFontTextStyleFootnote, dim),
        row, fbLabel(@"生效时长", UIFontTextStyleHeadline, UIColor.labelColor), span, reset,
        fbLabel(@"只放宽轻度限频", UIFontTextStyleHeadline, UIColor.labelColor),
        fbLabel(@"CPU、GPU 分开记录近期正常上限，只在降幅不超过正常上限一半时恢复。", UIFontTextStyleSubheadline, dim),
        fbLabel(@"严重过热、临界温度或低电量模式时按系统原值放行，系统继续限频。", UIFontTextStyleSubheadline, dim),
        fbLabel(@"改完 5 秒内生效，不需要重启 thermalmonitord。", UIFontTextStyleFootnote, dim)]];
    box.axis = UILayoutConstraintAxisVertical;
    box.spacing = 14;
    box.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:box];

    UILayoutGuide *g = scroll.contentLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [scroll.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [box.topAnchor constraintEqualToAnchor:g.topAnchor constant:22],
        [box.bottomAnchor constraintEqualToAnchor:g.bottomAnchor constant:-34],
        [box.leadingAnchor constraintEqualToAnchor:g.leadingAnchor constant:22],
        [box.trailingAnchor constraintEqualToAnchor:g.trailingAnchor constant:-22],
        [box.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-44],
        [row.heightAnchor constraintGreaterThanOrEqualToConstant:36]]];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self refresh];
    timer = [NSTimer scheduledTimerWithTimeInterval:1.0 target:self selector:@selector(refresh) userInfo:nil repeats:YES];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [timer invalidate];
    timer = nil;
}

- (void)togglePower {
    NSMutableDictionary *c = fbConfig();
    BOOL on = power.isOn;
    c[@"enabled"] = @(on);
    if (on) {
        NSTimeInterval t = [@[@900, @3600, @0][span.selectedSegmentIndex] doubleValue];
        c[@"expiresAt"] = @(t > 0 ? [[NSDate date] timeIntervalSince1970] + t : 0);
    }
    fbSave(c);
    [self refresh];
}

- (void)changeSpan {
    NSMutableDictionary *c = fbConfig();
    if (![c[@"enabled"] boolValue]) return;
    NSTimeInterval t = [@[@900, @3600, @0][span.selectedSegmentIndex] doubleValue];
    c[@"expiresAt"] = @(t > 0 ? [[NSDate date] timeIntervalSince1970] + t : 0);
    fbSave(c);
    [self refresh];
}

- (void)forceOff {
    NSMutableDictionary *c = fbConfig();
    c[@"enabled"] = @NO;
    fbSave(c);
    [self refresh];
}

- (void)refresh {
    NSDictionary *c = [NSDictionary dictionaryWithContentsOfFile:FB_CONF];
    NSDictionary *s = [NSDictionary dictionaryWithContentsOfFile:FB_STAT];
    BOOL enabled = [c[@"enabled"] boolValue];
    double expires = [c[@"expiresAt"] doubleValue];
    double now = [[NSDate date] timeIntervalSince1970];
    BOOL expired = enabled && expires > 0 && now >= expires;
    BOOL running = enabled && !expired;

    power.on = enabled;
    if (expires > 0) span.selectedSegmentIndex = (expires - now) > 1800 ? 1 : 0;
    else if (enabled) span.selectedSegmentIndex = 2;

    if (![s isKindOfClass:NSDictionary.class]) {
        NSString *log = [NSString stringWithContentsOfFile:@"/var/mobile/Library/Preferences/com.minis.frostboost.load.log"
                                                  encoding:NSUTF8StringEncoding error:NULL];
        NSArray *lines = [log componentsSeparatedByString:@"\n"];
        NSMutableArray *hits = [NSMutableArray array];
        for (NSString *l in lines) if ([l containsString:@"ctor"]) [hits addObject:l];
        if (hits.count) {
            head.text = @"已加载，没进温控";
            head.textColor = UIColor.systemOrangeColor;
            detail.text = [NSString stringWithFormat:@"插件被加载过（%@），但 thermalmonitord 里没有状态。多为守护进程还没重启。", hits.lastObject];
        } else {
            head.text = @"未加载";
            head.textColor = UIColor.systemOrangeColor;
            detail.text = @"没有加载记录：thermalmonitord 与 SpringBoard 都没读到插件。装完必须重启手机或 ldrestart。";
        }
        counter.text = @"";
        reset.enabled = NO;
        return;
    }
    reset.enabled = YES;
    unsigned hooks = [s[@"hooks"] unsignedIntValue];
    int thermal = [s[@"thermal"] intValue];
    BOOL low = [s[@"lowPower"] boolValue];
    unsigned seenC = [s[@"seenCPU"] unsignedIntValue], fixC = [s[@"fixedCPU"] unsignedIntValue];
    unsigned seenG = [s[@"seenGPU"] unsignedIntValue], fixG = [s[@"fixedGPU"] unsignedIntValue];
    counter.text = [NSString stringWithFormat:@"CPU  %u / %u      GPU  %u / %u", fixC, seenC, fixG, seenG];

    NSArray *names = @[@"正常", @"偏热", @"严重", @"临界"];
    NSString *hot = names[(NSUInteger)MAX(0, MIN(thermal, 3))];

    if (!hooks) {
        head.text = @"接口未识别";
        head.textColor = UIColor.systemOrangeColor;
        detail.text = @"这个进程里没找到预期的功率上限方法签名，没有改动系统限频。";
        return;
    }
    if (!enabled) {
        head.text = @"已关闭";
        head.textColor = UIColor.labelColor;
        detail.text = @"系统限频按原值执行。打开开关即可重新生效。";
    } else if (expired) {
        head.text = @"已到期";
        head.textColor = UIColor.systemOrangeColor;
        detail.text = @"时长用完，系统已恢复限频。重新打开开关续上。";
    } else {
        head.text = @"已开启";
        head.textColor = UIColor.systemGreenColor;
        detail.text = expires > 0
            ? [NSString stringWithFormat:@"剩余 %d:%02d。当前热状态：%@。", (int)((expires - now) / 60), (int)((long)(expires - now) % 60), hot]
            : [NSString stringWithFormat:@"常驻开启。当前热状态：%@。", hot];
    }
    if (low) detail.text = [detail.text stringByAppendingString:@" 低电量模式中，正在按原值放行。"];
    else if (thermal >= 2) detail.text = [detail.text stringByAppendingString:@" 高温保护生效，正在按原值放行。"];
    else if (!seenC && !seenG && running) detail.text = [detail.text stringByAppendingString:@" 还没收到功率请求，挂个游戏跑两分钟再看。"];
}

@end
