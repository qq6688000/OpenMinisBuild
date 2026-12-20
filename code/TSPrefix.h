//
//  TSPrefix.h  —  双子分屏 (TwinSplit) 公共声明
//  纯 ObjC runtime 路线，不依赖 Logos / substrate。
//
#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#include <string.h>
#include <fcntl.h>
#include <unistd.h>
#include <sys/stat.h>
#include <stdio.h>

#ifndef TS_VERSION
#define TS_VERSION "0.3.3-3"
#endif

#define TS_LOG_DIR   @"/var/mobile/Library/TwinSplit033"
#define TS_LOG_FILE  @"/var/mobile/Library/TwinSplit033/stages.log"
#define TS_DISABLED  @"/var/mobile/Library/TwinSplit033/disabled"
#define TS_BOOTCOUNT @"/var/mobile/Library/TwinSplit033/boot.count"
#define TS_LOG_DIR_C "/var/mobile/Library/TwinSplit033"

void TSLog(NSString *fmt, ...);
BOOL TSIsDisabled(void);
BOOL TSBootTick(void);
void TSResetSafeMode(void);
void TSInstallUI(void);
void TSDumpAPISurface(void);

// ---------- 严格消息门控：不把 void/标量返回值当对象 ----------
static inline const char *TSType(const char *t) {
    while (t && *t && strchr("rnNoORV", *t)) t++;
    return t;
}
static inline BOOL TSSignature(id obj, const char *name, const char *ret, NSUInteger n) {
    if (!obj || ![obj respondsToSelector:sel_registerName(name)]) return NO;
    NSMethodSignature *sig = [obj methodSignatureForSelector:sel_registerName(name)];
    const char *t = TSType(sig.methodReturnType);
    return sig && sig.numberOfArguments == n + 2 && t && strchr(ret, *t) != NULL;
}
static inline BOOL TSObjectArguments(id obj, const char *name, NSUInteger n) {
    NSMethodSignature *sig = [obj methodSignatureForSelector:sel_registerName(name)];
    for (NSUInteger i = 0; i < n; i++) {
        const char *t = TSType([sig getArgumentTypeAtIndex:i + 2]);
        if (!t || (*t != '@' && *t != '#')) return NO;
    }
    return YES;
}
static inline id TSMsg0(id obj, const char *name) {
    if (!TSSignature(obj, name, "@#", 0)) return nil;
    return ((id (*)(id, SEL))objc_msgSend)(obj, sel_registerName(name));
}
static inline id TSMsg1(id obj, const char *name, id a) {
    if (!TSSignature(obj, name, "@#", 1) || !TSObjectArguments(obj, name, 1)) return nil;
    return ((id (*)(id, SEL, id))objc_msgSend)(obj, sel_registerName(name), a);
}
static inline id TSMsg2(id obj, const char *name, id a, id b) {
    if (!TSSignature(obj, name, "@#", 2) || !TSObjectArguments(obj, name, 2)) return nil;
    return ((id (*)(id, SEL, id, id))objc_msgSend)(obj, sel_registerName(name), a, b);
}
static inline void TSMsgV0(id obj, const char *name) {
    if (TSSignature(obj, name, "v", 0))
        ((void (*)(id, SEL))objc_msgSend)(obj, sel_registerName(name));
}
static inline BOOL TSMsgB0(id obj, const char *name) {
    if (!TSSignature(obj, name, "Bc", 0)) return NO;
    return ((BOOL (*)(id, SEL))objc_msgSend)(obj, sel_registerName(name));
}
static inline BOOL TSResponds(id obj, const char *name) {
    return obj && [obj respondsToSelector:sel_registerName(name)];
}

// ---------- FrontBoard 私有类最小声明 ----------
@interface FBScene : NSObject
@property (nonatomic, readonly) NSString *identifier;
@property (nonatomic, readonly) id clientProcess;    // FBProcess
@property (nonatomic, readonly) id settings;         // FBSSceneSettings
@property (nonatomic, readonly) id uiPresentationManager; // UIScenePresentationManager
- (void)updateSettings:(id)settings
  withTransitionContext:(id)ctx
            completion:(void (^)(BOOL ok, NSError *err))completion;
@end

@interface FBSceneManager : NSObject
+ (instancetype)sharedInstance;
- (FBScene *)sceneWithIdentifier:(NSString *)identifier;
@end

// ---------- 分屏核心 ----------
@interface TSPane : NSObject
@property (nonatomic, strong) UIWindow *window;
@property (nonatomic, strong) UIView *content;
@property (nonatomic, strong) id scene;
@property (nonatomic, strong) id presenter;
@property (nonatomic, copy)   NSString *bundleID;
@property (nonatomic, copy)   NSString *lastAttachError;
@property (nonatomic, assign) CGFloat cornerRadius;
- (instancetype)initWithWindowScene:(UIWindowScene *)ws level:(CGFloat)level;
- (BOOL)attachScene:(id)scene bundleID:(NSString *)bundleID;
- (void)detach;
- (void)applyFrame:(CGRect)frame animated:(BOOL)animated;
- (void)setDimmed:(BOOL)dimmed;
- (void)showPlaceholder:(NSString *)text;
@end

@interface TSSceneBridge : NSObject
+ (id)sceneForBundleID:(NSString *)bundleID;
+ (NSString *)bundleIDForScene:(id)scene;
+ (BOOL)launchBundleID:(NSString *)bundleID;
+ (BOOL)pushFrame:(CGRect)frame toScene:(id)scene;
+ (void)keepScene:(id)scene bundleID:(NSString *)bundleID;
+ (void)setFrame:(CGRect)frame forScene:(id)scene;
+ (void)releaseScene:(id)scene;
+ (BOOL)isKeepingScene:(id)scene;
+ (id)gateSettingsForScene:(id)scene proposed:(id)proposed;
+ (NSString *)frontmostBundleID;
+ (id)frontmostScene;
+ (NSArray *)installedApps;      // NSArray<NSDictionary*>: bundleID / name / icon
+ (id)assertionManager;
+ (void)acquireAssertions;
+ (void)releaseAssertions;
@end

@interface TSSplitManager : NSObject
+ (instancetype)shared;
@property (nonatomic, readonly) BOOL active;
@property (nonatomic, readonly) BOOL preparing;
@property (nonatomic, copy) NSString *topBundleID;
@property (nonatomic, copy) NSString *bottomBundleID;
@property (nonatomic, assign) CGFloat ratio;   // 0.2 ~ 0.8
- (BOOL)startSplitTop:(NSString *)top bottom:(NSString *)bottom;
- (BOOL)startSplitTop:(NSString *)top bottom:(NSString *)bottom originScene:(id)scene;
- (void)stopSplit;
- (void)swapPanes;
- (void)updateLayoutAnimated:(BOOL)animated;
- (void)refreshSceneForPane:(TSPane *)pane bundleID:(NSString *)bundleID;
@end
