// 全景分屏重制 设置面板控制器
// 只依赖 Preferences/UIKit，负责：读写偏好、转发动作给 SpringBoard、复制诊断。
#import <UIKit/UIKit.h>
#import "include/PSListController.h"
#import <UIKit/UIKit.h>
#include <notify.h>
#include <sys/utsname.h>

static NSString *const PVDomain = @"com.minis.pv.rebuild";
static NSString *const PVLogPath = @"/var/mobile/Library/PVRebuild/stages.log";

static void PVPostAction(const char *name) {
    CFNotificationCenterRef center = CFNotificationCenterGetDarwinNotifyCenter();
    CFStringRef key = CFStringCreateWithCString(NULL, name, kCFStringEncodingUTF8);
    CFNotificationCenterPostNotification(center, key, NULL, NULL, true);
    CFRelease(key);
}

@interface PVRebuildRootListController : PSListController
@end

@implementation PVRebuildRootListController

- (NSArray *)specifiers {
    if (!_specifiers) {
        _specifiers = [self loadSpecifiersFromPlistName:@"Root" target:self];
    }
    return _specifiers;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"全景分屏重制";
}

- (void)openSplitPanel {
    PVPostAction("com.minis.pv.rebuild/openPanel");
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"已发送"
                                                                   message:@"已请求 SpringBoard 打开分屏面板。若 3 秒内没有反应，说明 dylib 未注入，请看下方诊断。"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)stopSplit {
    PVPostAction("com.minis.pv.rebuild/stopPair");
}

- (NSString *)diagnosticReport {
    NSMutableString *report = [NSMutableString string];
    [report appendString:@"== 全景分屏重制诊断 ==\n"];
    NSDictionary *info = [NSBundle mainBundle].infoDictionary;
    [report appendFormat:@"Settings 进程: %@ %@\n", [[UIDevice currentDevice] systemName], [[UIDevice currentDevice] systemVersion]];
    struct utsname u; uname(&u);
    [report appendFormat:@"机型: %s 内核: %s\n", u.machine, u.release];
    [report appendFormat:@"面板 bundle: %@\n", info[@"CFBundleIdentifier"]];
    NSUserDefaults *prefs = [[NSUserDefaults alloc] initWithSuiteName:PVDomain];
    [report appendFormat:@"启用: %@\n", [prefs objectForKey:@"enabled"] ?: @"(默认 1)"];
    [report appendFormat:@"调试日志: %@\n", [prefs objectForKey:@"debugLog"] ?: @"(默认 0)"];
    // RootHide 的根视图因进程而异；/var/jb 是前台 App 的符号视图，在本进程常
    // 不存在。按 libroot 的 jbroot 路径、真实容器路径两处都查。
    NSMutableArray *candidates = [NSMutableArray array];
    [candidates addObjectsFromArray:@[
        @"/Library/MobileSubstrate/DynamicLibraries/PVRebuild.dylib",
        @"/var/jb/Library/MobileSubstrate/DynamicLibraries/PVRebuild.dylib"]];
    NSString *exePath = [NSBundle mainBundle].executablePath; // .../.jbroot-XXXX/... 视图
    NSString *jbPrefix = nil;
    NSRange rng = [exePath rangeOfString:@"/Applications/"];
    if (rng.location != NSNotFound) jbPrefix = [exePath substringToIndex:rng.location];
    if (jbPrefix.length) [candidates addObject:[jbPrefix stringByAppendingString:@"/Library/MobileSubstrate/DynamicLibraries/PVRebuild.dylib"]];
    NSString *dylib = nil;
    for (NSString *candidate in candidates) { if ([[NSFileManager defaultManager] fileExistsAtPath:candidate]) { dylib = candidate; break; } }
    BOOL present = (dylib != nil);
    if (!present) dylib = candidates.firstObject;
    [report appendFormat:@"dylib 候选路径: %@\n", [candidates componentsJoinedByString:@" | "]];
    [report appendFormat:@"dylib 文件: %@ (%@)\n", present ? @"存在" : @"缺失", dylib];
    NSDictionary *attrs = [[NSFileManager defaultManager] attributesOfItemAtPath:dylib error:nil];
    if (attrs) [report appendFormat:@"dylib 大小: %@\n", attrs[NSFileSize]];
    BOOL logReadable = [[NSFileManager defaultManager] isReadableFileAtPath:PVLogPath];
    [report appendFormat:@"SpringBoard 日志可读: %@ (%@)\n", logReadable ? @"是" : @"否", PVLogPath];
    if (logReadable) {
        NSString *log = [NSString stringWithContentsOfFile:PVLogPath encoding:NSUTF8StringEncoding error:nil];
        NSArray *lines = [log componentsSeparatedByString:@"\n"];
        NSUInteger total = lines.count;
        NSUInteger start = total > 40 ? total - 40 : 0;
        [report appendFormat:@"日志尾部 %lu 行:\n", (unsigned long)(total - start)];
        for (NSUInteger i = start; i < total; i++) {
            if ([lines[i] length]) [report appendFormat:@"%@\n", lines[i]];
        }
    } else {
        [report appendString:@"(日志不可读：dylib 可能未加载，或尚未产生日志)\n"];
    }
    return report;
}

- (void)copyDiagnostics {
    NSString *report = [self diagnosticReport];
    [UIPasteboard generalPasteboard].string = report;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"已复制诊断"
                                                                   message:@"可直接粘贴给我。"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)respring {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"重启桌面"
                                                                   message:@"重启 SpringBoard 以重新加载插件。"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"重启" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        PVPostAction("com.minis.pv.rebuild/respring");
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}
@end
