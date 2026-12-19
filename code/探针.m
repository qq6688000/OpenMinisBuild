// iPhone 状态栏探针 v2：只读探测，不改状态栏行为。
// 构造时立刻写加载标记；8 秒后写完整采集结果。
// 输出三处，随便哪一处能读到都算成功。
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <unistd.h>

static NSArray<NSString *> *输出路径(void) {
    return @[
        @"/var/jb/探针结果.txt",
        @"/var/mobile/Library/Preferences/MacStatusBarProbe.txt",
        @"/var/mobile/Media/MacStatusBarProbe.txt",
    ];
}

// 第四通道：直接写进 iSH 的 rootfs（Minis 沙盒容器内），这样助手不用挂载也能读到。
static void 写共享副本(NSString *文本) {
    NSFileManager *文件管理器 = [NSFileManager defaultManager];
    NSString *根 = @"/private/var/mobile/Containers/Data/Application";
    NSArray<NSString *> *容器们 = [文件管理器 contentsOfDirectoryAtPath:根 error:NULL];
    for (NSString *容器 in 容器们) {
        NSString *目标目录 = [根 stringByAppendingPathComponent:容器];
        目标目录 = [目标目录 stringByAppendingPathComponent:@"Documents/alpine-rootfs/data/var/minis/attachments"];
        BOOL 是目录 = NO;
        if ([文件管理器 fileExistsAtPath:目标目录 isDirectory:&是目录] && 是目录) {
            [文本 writeToFile:[目标目录 stringByAppendingPathComponent:@"探针结果.txt"]
                   atomically:YES encoding:NSUTF8StringEncoding error:NULL];
        }
    }
}

static void 写出(NSString *文本) {
    for (NSString *路径 in 输出路径()) {
        [文本 writeToFile:路径 atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    }
    写共享副本(文本);
}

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

static void 扫视图(UIView *视图, int 层, NSMutableString *输出) {
    if (层 > 14) return;
    NSString *类名 = NSStringFromClass(object_getClass(视图));
    if ([类名 containsString:@"StatusBar"]) {
        [输出 appendFormat:@"  view %@ frame=%@ hidden=%d\n", 类名,
                            NSStringFromCGRect(视图.frame), (int)视图.hidden];
        id 提供者 = nil;
        @try { 提供者 = [视图 valueForKey:@"visualProvider"]; } @catch (__unused NSException *e) {}
        if (提供者)
            [输出 appendFormat:@"   -> visualProvider = %@\n", NSStringFromClass(object_getClass(提供者))];
    }
    for (UIView *子 in 视图.subviews) 扫视图(子, 层 + 1, 输出);
}

static void 采集(void) {
    NSMutableString *输出 = [NSMutableString string];
    [输出 appendFormat:@"=== 探针 v2 %@ ===\n", [NSDate date]];
    [输出 appendFormat:@"pid=%d uid=%d 进程=%@\n", getpid(), getuid(), [[NSProcessInfo processInfo] processName]];
    [输出 appendFormat:@"系统=%@ %@ 机型=%@ idiom=%ld\n",
        [[UIDevice currentDevice] systemName], [[UIDevice currentDevice] systemVersion],
        [[UIDevice currentDevice] model], (long)[[UIDevice currentDevice] userInterfaceIdiom]];

    [输出 appendString:@"--- 关键类 ---\n"];
    for (NSString *名 in @[@"STUIStatusBar", @"STUIStatusBarForegroundView", @"STUIStatusBar_Wrapper",
                           @"SBStatusBarManager", @"UIStatusBarManager", @"DMDesktop", @"DMStatusBarHover"])
        [输出 appendFormat:@"%@ = %@\n", 名, NSClassFromString(名) ? @"有" : @"无"];

    [输出 appendString:@"--- 视觉提供者 ---\n"];
    for (NSString *名 in 按前缀找类(@"STUIStatusBarVisualProvider"))
        [输出 appendFormat:@"%@\n", 名];

    [输出 appendString:@"--- 状态栏类全集 ---\n"];
    NSArray<NSString *> *状态栏类 = 按前缀找类(@"STUIStatusBar");
    [输出 appendFormat:@"共 %lu 个\n", (unsigned long)状态栏类.count];

    [输出 appendString:@"--- 窗口与状态栏实例 ---\n"];
    @try {
        UIApplication *应用 = [UIApplication sharedApplication];
        for (UIWindow *窗口 in 应用.windows) {
            [输出 appendFormat:@"window %@ level=%.1f\n",
                NSStringFromClass(object_getClass(窗口)), 窗口.windowLevel];
            扫视图(窗口, 0, 输出);
        }
    } @catch (NSException *异常) {
        [输出 appendFormat:@"扫描异常: %@\n", 异常.reason];
    }

    [输出 appendFormat:@"MacStatusBarCore 加载: %@\n", NSClassFromString(@"DMDesktop") ? @"是" : @"否"];
    [输出 appendString:@"=== 结束 ===\n"];
    写出(输出);
}

__attribute__((constructor)) static void 探针入口(void) {
    NSString *标记 = [NSString stringWithFormat:
        @"探针已加载 %@ pid=%d 进程=%@\n", [NSDate date], getpid(),
        [[NSProcessInfo processInfo] processName]];
    写出(标记);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(8 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        @try { 采集(); } @catch (NSException *异常) {
            NSString *文本 = [NSString stringWithFormat:@"探针异常 %@\n", 异常.reason];
            写出(文本);
        }
    });
}
