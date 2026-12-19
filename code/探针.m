// iPhone 状态栏探针：只读探测，不改任何状态栏行为。
// 注入 SpringBoard 后把事实写到 /var/mobile/Library/Preferences/MacStatusBarProbe.txt
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <unistd.h>

static NSString *const 探针路径 = @"/var/mobile/Library/Preferences/MacStatusBarProbe.txt";

static NSArray<NSString *> *按前缀找类(NSString *prefix) {
    unsigned int 数量 = 0;
    Class *清单 = objc_copyClassList(&数量);
    NSMutableArray<NSString *> *结果 = [NSMutableArray array];
    for (unsigned int i = 0; i < 数量; i++) {
        const char *名 = class_getName(清单[i]);
        if (!名) continue;
        NSString *名字 = [NSString stringWithUTF8String:名];
        if ([名字 hasPrefix:prefix]) [结果 addObject:名字];
    }
    if (清单) free(清单);
    [结果 sortUsingSelector:@selector(compare:)];
    return 结果;
}

static void 记录状态栏实例(UIView *视图, int 层, NSMutableString *输出, BOOL *已找到) {
    if (层 > 12 || *已找到) return;
    Class 类 = object_getClass(视图);
    NSString *类名 = NSStringFromClass(类);
    if ([类名 hasPrefix:@"STUIStatusBar"] || [类名 hasPrefix:@"UIStatusBar"] || [类名 containsString:@"StatusBar"]) {
        [输出 appendFormat:@"  view %@ frame=%@ hidden=%d\n", 类名, NSStringFromCGRect(视图.frame), (int)视图.hidden];
        if ([类名 isEqualToString:@"STUIStatusBar"] || [类名 hasSuffix:@"StatusBar"]) {
            *已找到 = YES;
            id 提供者 = nil;
            @try { 提供者 = [视图 valueForKey:@"visualProvider"]; } @catch (__unused NSException *e) {}
            [输出 appendFormat:@"   -> visualProvider = %@\n", 提供者 ? NSStringFromClass(object_getClass(提供者)) : @"(nil)"];
            [输出 appendFormat:@"   -> responds styleOverrides=%d\n", (int)[视图 respondsToSelector:NSSelectorFromString(@"styleOverrides")]];
        }
    }
    for (UIView *子 in 视图.subviews) 记录状态栏实例(子, 层 + 1, 输出, 已找到);
}

static void 采集(void) {
    NSMutableString *输出 = [NSMutableString string];
    [输出 appendFormat:@"=== 探针 %@ ===\n", [NSDate date]];
    [输出 appendFormat:@"pid=%d uid=%d 进程=%@\n", getpid(), getuid(), [[NSProcessInfo processInfo] processName]];
    [输出 appendFormat:@"系统=%@ %@\n", [[UIDevice currentDevice] systemName], [[UIDevice currentDevice] systemVersion]];
    [输出 appendFormat:@"机型=%@ idiom=%ld\n", [[UIDevice currentDevice] model], (long)[[UIDevice currentDevice] userInterfaceIdiom]];

    NSArray<NSString *> *关注 = @[
        @"STUIStatusBar", @"STUIStatusBarForegroundView", @"STUIStatusBar_Wrapper",
        @"SBStatusBarManager", @"UIStatusBarManager", @"UIStatusBar_Modern",
        @"DMDesktop", @"DMStatusBarHover", @"DMDockRecentsRecorder",
    ];
    [输出 appendString:@"--- 类是否存在 ---\n"];
    for (NSString *名 in 关注)
        [输出 appendFormat:@"%@ = %@\n", 名, NSClassFromString(名) ? @"有" : @"无"];

    [输出 appendString:@"--- 视觉提供者类 ---\n"];
    for (NSString *名 in 按前缀找类(@"STUIStatusBarVisualProvider"))
        [输出 appendFormat:@"%@\n", 名];

    [输出 appendString:@"--- 状态栏视图树 ---\n"];
    @try {
        UIApplication *应用 = [UIApplication sharedApplication];
        for (UIWindow *窗口 in 应用.windows) {
            [输出 appendFormat:@"window %@ level=%.1f\n", NSStringFromClass(object_getClass(窗口)), 窗口.windowLevel];
            BOOL 找到 = NO;
            记录状态栏实例(窗口, 0, 输出, &找到);
            if (!找到) [输出 appendString:@"  (本窗口没找到状态栏实例)\n"];
        }
    } @catch (NSException *异常) {
        [输出 appendFormat:@"扫描异常: %@\n", 异常.reason];
    }

    [输出 appendFormat:@"MacStatusBarCore 是否加载: %@\n", NSClassFromString(@"DMDesktop") ? @"是" : @"否"];
    [输出 appendString:@"=== 结束 ===\n"];
    [输出 writeToFile:探针路径 atomically:YES encoding:NSUTF8StringEncoding error:NULL];
}

__attribute__((constructor)) static void 探针入口(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        @try { 采集(); } @catch (NSException *异常) {
            NSString *异常文本 = [NSString stringWithFormat:@"探针异常 %@\n", 异常.reason];
            [异常文本 writeToFile:探针路径 atomically:YES encoding:NSUTF8StringEncoding error:NULL];
        }
    });
}
