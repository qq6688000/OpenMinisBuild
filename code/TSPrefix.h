//
//  TSPrefix.h  —  双子分屏 (TwinSplit) 公共声明
//  纯 ObjC runtime 路线，不依赖 Logos / substrate。
//
#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <objc/message.h>

#ifndef TS_VERSION
#define TS_VERSION "0.3.1-1"
#endif

#define TS_LOG_DIR   @"/var/mobile/Library/TwinSplit"
#define TS_LOG_FILE  @"/var/mobile/Library/TwinSplit/stages.log"
#define TS_DISABLED  @"/var/mobile/Library/TwinSplit/disabled"
#define TS_BOOTCOUNT @"/var/mobile/Library/TwinSplit/boot.count"

void TSLog(NSString *fmt, ...);
BOOL TSIsDisabled(void);
BOOL TSBootTick(void);
void TSResetSafeMode(void);
void TSInstallUI(void);
void TSDumpAPISurface(void);

// ---------- 安全取值 ----------
static inline id TSMsg0(id obj, const char *sel) {
    if (!obj) return nil;
    SEL s = sel_registerName(sel);
    if (![obj respondsToSelector:s]) return nil;
    return ((id (*)(id, SEL))objc_msgSend)(obj, s);
}
static inline id TSMsg1(id obj, const char *sel, id a) {
    if (!obj) return nil;
    SEL s = sel_registerName(sel);
    if (![obj respondsToSelector:s]) return nil;
    return ((id (*)(id, SEL, id))objc_msgSend)(obj, s, a);
}
static inline id TSMsg2(id obj, const char *sel, id a, id b) {
    if (!obj) return nil;
    SEL s = sel_registerName(sel);
    if (![obj respondsToSelector:s]) return nil;
    return ((id (*)(id, SEL, id, id))objc_msgSend)(obj, s, a, b);
}
static inline BOOL TSMsgB0(id obj, const char *sel) {
    if (!obj) return NO;
    SEL s = sel_registerName(sel);
    if (![obj respondsToSelector:s]) return NO;
    return ((BOOL (*)(id, SEL))objc_msgSend)(obj, s);
}
static inline BOOL TSResponds(id obj, const char *sel) {
    return obj && [obj respondsToSelector:sel_registerName(sel)];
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
+ (void)pushFrame:(CGRect)frame toScene:(id)scene;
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
@property (nonatomic, copy) NSString *topBundleID;
@property (nonatomic, copy) NSString *bottomBundleID;
@property (nonatomic, assign) CGFloat ratio;   // 0.2 ~ 0.8
- (BOOL)startSplitTop:(NSString *)top bottom:(NSString *)bottom;
- (void)stopSplit;
- (void)swapPanes;
- (void)updateLayoutAnimated:(BOOL)animated;
- (void)refreshSceneForPane:(TSPane *)pane bundleID:(NSString *)bundleID;
@end
