#import <Foundation/Foundation.h>
#import "MobileGestalt.h"
#import <objc/runtime.h>
#import <objc/message.h>
#import <QuartzCore/QuartzCore.h>
#import "SpringBoard.h"
#import "TPPrefsObserver.h"
#import "UIKitPrivate.h"

#include <assert.h>
#include <dlfcn.h>
#include <stdbool.h>
#include <unistd.h>
#include <dispatch/dispatch.h>
#include <stdarg.h>
#include <string.h>

// #define DEBUG_LOG_IDIOM
#ifdef DEBUG_LOG_IDIOM
@interface NSThread(private)
+ (NSString *)ams_symbolicatedCallStackSymbols;
@end
#endif

static TPPrefsObserver* pref;
static void StagePadLog(NSString *fmt, ...);

typedef NS_ENUM(NSInteger, TPWindowingMode) {
    TPWindowingModeOff = 0,
    TPWindowingModeSplitView = 1,
    TPWindowingModeStageManager = 2,
};

typedef NS_ENUM(NSInteger, TPStageManagerSide) {
    TPStageManagerSideLeft = 0,
    TPStageManagerSideRight = 1,
};

typedef struct {
    double leadingAlpha;
    double trailingAlpha;
} TPSwitcherGradientWallpaperAttributes;

static TPWindowingMode windowingMode() {
    if (pref.topBottomSplit && !pref.snapTopBottomInStageManager) {
        return TPWindowingModeSplitView;
    }
    switch (pref.windowingMode) {
        case TPWindowingModeOff:
        case TPWindowingModeSplitView:
        case TPWindowingModeStageManager:
            return pref.windowingMode;
        default:
            return TPWindowingModeStageManager;
    }
}

static BOOL isControlCenterStageManagerEnabled() {
    id value = [NSUserDefaults.standardUserDefaults objectForKey:@"SBChamoisWindowingEnabled"];
    return value ? [value boolValue] : NO;
}

static BOOL isWindowingModeOff() {
    return windowingMode() == TPWindowingModeOff;
}

static BOOL isWindowingEnabledByControlCenter() {
    return isControlCenterStageManagerEnabled() && !isWindowingModeOff();
}

static BOOL isStageManagerMode() {
    return windowingMode() == TPWindowingModeStageManager;
}

static BOOL isStageManagerActive() {
    return isControlCenterStageManagerEnabled() && isStageManagerMode();
}

static BOOL shouldUseRightStageManagerSide() {
    return isStageManagerMode() && pref.stageManagerSide == TPStageManagerSideRight;
}

static BOOL shouldMirrorStageManagerSwitcher() {
    return shouldUseRightStageManagerSide() && pref.mirrorStageManagerSwitcher;
}

static BOOL isContinuousExposeObject(id object) {
    return [NSStringFromClass(object_getClass(object)) containsString:@"ContinuousExpose"];
}

static BOOL isStageManagerAppSwitcherObject(id object) {
    NSString *className = NSStringFromClass(object_getClass(object));
    return [className isEqualToString:@"SBAppSwitcherContinuousExposeSwitcherModifier"] ||
        [className isEqualToString:@"SBContinuousExposeHomeGestureSwitcherModifier"] ||
        [className isEqualToString:@"SBContinuousExposeSwitcherToAppModifier"] ||
        [className isEqualToString:@"SBContinuousExposeToHomeSwitcherModifier"] ||
        [className isEqualToString:@"SBHomeToGridSwitcherModifier"];
}

static BOOL shouldForceStageManagerRightToLeft(id object) {
    if (isStageManagerAppSwitcherObject(object)) {
        return shouldMirrorStageManagerSwitcher();
    }
    return isContinuousExposeObject(object) && shouldUseRightStageManagerSide();
}

static __thread NSUInteger forceStageManagerRightToLeft = 0;

#define TPBeginStageManagerRightToLeft() \
    BOOL tpShouldForceStageManagerRightToLeft = shouldForceStageManagerRightToLeft(self); \
    if (tpShouldForceStageManagerRightToLeft) { \
        forceStageManagerRightToLeft++; \
    }

#define TPEndStageManagerRightToLeft() \
    if (tpShouldForceStageManagerRightToLeft) { \
        forceStageManagerRightToLeft--; \
    }

static BOOL canInstallStageManagerSwitcherHook() {
    Class switcherControllerClass = objc_getClass("SBSwitcherController");

    return switcherControllerClass &&
        class_getInstanceMethod(switcherControllerClass, @selector(windowManagementStyle));
}

static BOOL canInstallStageManagerCapabilityHooks() {
    Class appSwitcherDefaultsClass = objc_getClass("SBAppSwitcherDefaults");
    Class applicationClass = objc_getClass("SBApplication");

    return appSwitcherDefaultsClass &&
        class_getInstanceMethod(appSwitcherDefaultsClass, @selector(medusaMultitaskingEnabled)) &&
        class_getInstanceMethod(appSwitcherDefaultsClass, @selector(chamoisWindowingEnabled)) &&
        applicationClass &&
        class_getInstanceMethod(applicationClass, @selector(supportsChamoisSceneResizing)) &&
        class_getInstanceMethod(applicationClass, @selector(supportsChamoisViewResizing)) &&
        class_getInstanceMethod(applicationClass, @selector(alwaysMaximizedInChamois));
}

static BOOL canInstallStageManagerSideHooks() {
    Class switcherModifierClass = objc_getClass("SBSwitcherModifier");
    Class stripModifierClass = objc_getClass("SBStripContinuousExposeSwitcherModifier");

    if (switcherModifierClass) {
        (void)[(id)switcherModifierClass class];
    }

    return switcherModifierClass &&
        class_getInstanceMethod(switcherModifierClass, @selector(isRTLEnabled)) &&
        stripModifierClass &&
        class_getInstanceMethod(stripModifierClass, @selector(_appStripOriginX)) &&
        class_getInstanceMethod(UIApplication.class, @selector(userInterfaceLayoutDirection));
}

static BOOL canInstallStageManagerSwitcherTransitionHooks() {
    Class switcherToAppModifierClass = objc_getClass("SBContinuousExposeSwitcherToAppModifier");

    return switcherToAppModifierClass &&
        class_getInstanceMethod(switcherToAppModifierClass, @selector(frameForIndex:)) &&
        class_getInstanceMethod(switcherToAppModifierClass, @selector(contentOffsetForIndex:alignment:));
}

// Since some methods explicitly check for user interface idiom, I have no better way to fool them
// so I just hook them, set iPad idiom when necessary and set back to iPhone after calling original

static uint16_t forcePadIdiom = 0;

%hook UIDevice
- (UIUserInterfaceIdiom)userInterfaceIdiom {
    // Ever wondered how I obtained those random functions to hook? This is my way
#ifdef DEBUG_LOG_IDIOM
    {
        static NSFileHandle *fileHandle;
        static int left = 100;
        static NSString *tmpOut = @"/var/mobile/Documents/stack.txt";
        static NSString *realOut = @"/var/mobile/Documents/stack_out.txt";
        if (!fileHandle) {
            fileHandle = [NSFileHandle fileHandleForWritingAtPath:tmpOut];
            if (!fileHandle) {
                if (forcePadIdiom > 0) {
                    return UIUserInterfaceIdiomPad;
                } else {
                    return %orig;
                }
            }
            [fileHandle seekToEndOfFile];
        }

        // Log every single call stack to file
        NSString *stackTrace = [NSThread ams_symbolicatedCallStackSymbols];
        [fileHandle writeData:[stackTrace dataUsingEncoding:NSUTF8StringEncoding]];
        
        if (left-- == 0) {
            left = 100;
            [fileHandle closeFile];
            fileHandle = nil;
            [NSFileManager.defaultManager removeItemAtPath:realOut error:nil];
            [NSFileManager.defaultManager moveItemAtPath:tmpOut toPath:realOut error:nil];
        }
        return UIUserInterfaceIdiomPad;
    }
#endif

    if (forcePadIdiom > 0) {
        return UIUserInterfaceIdiomPad;
    } else {
        return %orig;
    }
}
%end

/*
%hook SBFloatingDockView
- (CGFloat)contentHeightForBounds:(CGRect)frame {
    if (frame.size.width > frame.size.height) {
        CGFloat width = frame.size.height;
        frame.size.height = frame.size.width;
        frame.size.width = width;
    }
    return %orig;
}
%end
*/

// Fix status bar for the external display
%hook _UIStatusBar
- (void)_prepareVisualProviderIfNeeded {
    UIScreen *screen = self.targetScreen ?: self._effectiveTargetScreen;
    if (screen._isExternal) {
        // For performance reason, we're gonna overwrite userInterfaceIdiom directly
        // userInterfaceIdiom: ldr x0, [x0, #0x8]
        uint64_t *collection = (uint64_t *)(__bridge void *)screen.traitCollection;
        if (collection) {
            collection[1] = UIUserInterfaceIdiomPad;
        }
    }
    %orig;
}
%end
%hook UIStatusBarWindow
- (void)setStatusBar:(UIStatusBar *)statusBar {
    if (self.windowScene.screen._isExternal) {
        statusBar.statusBar.targetScreen = self.windowScene.screen;
    }
    %orig;
}
%end

/*
%hook SBSystemShellExtendedDisplayControllerPolicy
-(void)displayController:(id)arg1 didBeginTransaction:(id)arg2 sceneManager:(id)arg3 displayConfiguration:(id)arg4 deactivationReasons:(unsigned long long)arg5 {
    forcePadIdiom++;
    %orig;
    forcePadIdiom--;
}
%end
*/

// Enable Medusa multitasking (three-dots) button on top
%hook SBFullScreenSwitcherLiveContentOverlayCoordinator
-(void)layoutStateTransitionCoordinator:(id)arg1 transitionDidBeginWithTransitionContext:(id)arg2 {
    forcePadIdiom++;
    %orig;
    forcePadIdiom--;
}
%end
/*
%hook SBShelfLiveContentOverlayCoordinator
-(void)layoutStateTransitionCoordinator:(id)arg1 transitionDidBeginWithTransitionContext:(id)arg2 {
    forcePadIdiom++;
    %orig;
    forcePadIdiom--;
}
%end
*/

// Fix iOS 16 multitasking (split screen, slide over, stage manager)
%hook SBMainSwitcherControllerCoordinator
- (void)_loadContentViewControllerIfNecessaryForWindowScene:(id)scene {
    forcePadIdiom++;
    %orig;
    forcePadIdiom--;
}
%end

// Fix iOS 18 app switcher animation
%hook SBSwitcherController
- (void)_updateContentViewControllerIfNeeded {
    forcePadIdiom++;
    %orig;
    forcePadIdiom--;
}
%end

%group TPStageManagerSwitcherHook
%hook SBSwitcherController
- (NSUInteger)windowManagementStyle {
    if (!isControlCenterStageManagerEnabled()) {
        return %orig;
    }

    switch (windowingMode()) {
        case TPWindowingModeOff:
            return 0;
        case TPWindowingModeSplitView:
            return 1;
        case TPWindowingModeStageManager:
            return 2;
        default:
            return %orig;
    }
}
%end
%end

// Min width and height are 150, smaller may crash the app
%hook SBSwitcherChamoisLayoutAttributes
- (void)setGridWidths:(NSArray<NSNumber *> *)values {
    NSUInteger maxValue = values.lastObject.unsignedIntValue;
    NSMutableArray *array = [NSMutableArray array];
    for (int i = 150; i < maxValue; i += 20) {
        [array addObject:@(i)];
    }
    [array addObject:@(maxValue)];
    %orig(array);
}

- (void)setGridHeights:(NSArray<NSNumber *> *)values {
    NSUInteger maxValue = values.lastObject.unsignedIntValue;
    NSMutableArray *array = [NSMutableArray array];
    for (int i = 150; i < maxValue; i += 20) {
        [array addObject:@(i)];
    }
    [array addObject:@(maxValue)];
    %orig(array);
}
%end

// Override app limit, I don't think this is healthy for battery, so I won't make it unlimited...
%hook SBSwitcherChamoisSettings
- (NSUInteger)maximumNumberOfAppsOnStage {
    return 5;
}
%end

// FIXME: Is this needed?
%hook SBTraitsPipelineManager
-(id)defaultOrientationAnimationSettingsAnimatable:(BOOL)animatable {
    forcePadIdiom++;
    id result = %orig;
    forcePadIdiom--;
    return result;
}
%end

%hook SBTraitsSceneParticipantDelegate
// Allow upside down
- (BOOL)_isAllowedToHavePortraitUpsideDown {
    return YES;
}

// Fix orientation issue for portrait-only apps
- (NSInteger)_orientationMode {
    forcePadIdiom++;
    NSInteger result = %orig;
    forcePadIdiom--;
    return result;
}
%end

// Workaround for iPhones with home button not being able to open Control Center
%hook CCSControlCenterDefaults
- (NSUInteger)_defaultPresentationGesture {
    return 1;
}
%end
%hook SBHomeGestureSettings
- (BOOL)isHomeGestureEnabled {
    return YES;
}
%end
%hook SBControlCenterController
-(NSUInteger)presentingEdge {
    return 1;
}
%end

// Forcibly enable resizable as iOS somehow disabled it in the external display
%hook SBFluidSwitcherItemContainer
- (void)setAllowedTouchResizeCorners:(NSUInteger)cornerMask {
    // !self.isResizingAllowed && 
    if (self._screen != UIScreen.mainScreen || isStageManagerActive()) {
        %orig(0b1111);
        // 1100: enable resizing for bottoms
        // 1111: enable resizing for all corners
    } else {
        %orig;
    }
}
%end

%hook SBAppResizeGrabberView
- (void)setAlpha:(CGFloat)alpha {
    %orig;
    self.hidden = pref.hideStageManagerResizeCorners;
}
%end

%hook SBFluidSwitcherViewController
// Use iPadOS app switching animation instead
- (BOOL)isDevicePad {
    return pref.useiPadAppSwitchingAnimation;
}

// Restore number of grid to 1
/*
- (NSUInteger)numberOfRowsInGridSwitcher {
    return 1;
}
*/
%end

// Fix truncated app name in app switcher
%hook SBAppSwitcherSettings
- (void)setDefaultValues {
    %orig;
    self.spacingBetweenLeadingEdgeAndIcon = 0;
    self.spacingBetweenTrailingEdgeAndLabels = 0;
}
%end

%hook UIApplication
- (UIUserInterfaceLayoutDirection)userInterfaceLayoutDirection {
    return forceStageManagerRightToLeft > 0 ? UIUserInterfaceLayoutDirectionRightToLeft : %orig;
}

- (id)_defaultSupportedInterfaceOrientations {
    forcePadIdiom++;
    id result = %orig;
    forcePadIdiom--;
    return result;
}
%end

// Allow upside down Home Screen
%hook SBHomeScreenViewController
- (UIInterfaceOrientationMask)supportedInterfaceOrientations {
    return %orig | UIInterfaceOrientationMaskPortraitUpsideDown;
}
%end

// Allow upside down Lock Screen
%hook SBCoverSheetPrimarySlidingViewController
- (UIInterfaceOrientationMask)supportedInterfaceOrientations {
    return %orig | UIInterfaceOrientationMaskPortraitUpsideDown;
}
%end

// Pass true to supportAppSceneRequests
%hook UISApplicationInitializationContext
- (id)initWithMainDisplayContext:(id)arg1 launchDisplayContext:(id)arg2 deviceContext:(id)arg3 persistedSceneIdentifiers:(id)arg4 supportAppSceneRequests:(BOOL)arg5 {
    return %orig(arg1, arg2, arg3, arg4, YES);
}
%end

// The following hooks are taken from various sources, please refer to tweaks that enable Slide Over.
%hook SpringBoard
- (NSInteger)homeScreenRotationStyle {
    return pref.allowLandscapeHomeScreen ? 1 : %orig;
}
%end

%hook SBMedusaConfigurationUsageMetric
- (BOOL)_isFloatingActive {
    if (!isControlCenterStageManagerEnabled()) {
        return %orig;
    }
    return isWindowingModeOff() ? NO : YES;
}
%end

%hook SBPlatformController
- (BOOL)isHomeGestureEnabled {
    return YES;
}

- (NSInteger)medusaCapabilities {
    return isWindowingModeOff() ? %orig : 2;
}
%end

%group TPStageManagerCapabilityHooks
%hook SBAppSwitcherDefaults
- (BOOL)medusaMultitaskingEnabled {
    if (!isControlCenterStageManagerEnabled()) {
        return %orig;
    }

    switch (windowingMode()) {
        case TPWindowingModeOff:
            return NO;
        case TPWindowingModeSplitView:
        case TPWindowingModeStageManager:
            return YES;
        default:
            return %orig;
    }
}

- (BOOL)chamoisWindowingEnabled {
    if (!isControlCenterStageManagerEnabled()) {
        return %orig;
    }

    switch (windowingMode()) {
        case TPWindowingModeOff:
        case TPWindowingModeSplitView:
            return NO;
        case TPWindowingModeStageManager:
            return YES;
        default:
            return %orig;
    }
}
%end

%hook SBApplication
- (BOOL)supportsChamoisSceneResizing {
    return isStageManagerActive() ? YES : %orig;
}

- (BOOL)supportsChamoisViewResizing {
    return isStageManagerActive() ? YES : %orig;
}

- (BOOL)alwaysMaximizedInChamois {
    return isStageManagerActive() ? NO : %orig;
}
%end
%end

%group TPStageManagerAppSwitcherDefaultsHooks
%hook SBAppSwitcherDefaults
- (BOOL)medusaMultitaskingEnabled {
    if (!isControlCenterStageManagerEnabled()) return %orig;
    switch (windowingMode()) {
        case TPWindowingModeOff: return NO;
        case TPWindowingModeSplitView:
        case TPWindowingModeStageManager: return YES;
        default: return %orig;
    }
}
- (BOOL)chamoisWindowingEnabled {
    if (!isControlCenterStageManagerEnabled()) return %orig;
    switch (windowingMode()) {
        case TPWindowingModeOff:
        case TPWindowingModeSplitView: return NO;
        case TPWindowingModeStageManager: return YES;
        default: return %orig;
    }
}
%end
%end

%group TPStageManagerAppMedusaHooks
%hook SBApplication
- (BOOL)isMedusaCapable {
    return isWindowingModeOff() ? %orig :
        (pref.forceEnableMedusaForLandscapeOnlyApps ||
        (self.info.supportedInterfaceOrientations & UIInterfaceOrientationMaskPortrait) != 0);
}
%end
%end

%group TPStageManagerSplitViewModeHooks
%hook SBSwitcherController
- (BOOL)isChamoisWindowingUIEnabled {
    // 双模式：不碰这个开关，台前调度开不开全听系统的，
    // 否则强制 YES 会把「···」里选的分屏布局压成浮动窗，永远分不出来。
    if (pref.topBottomSplit && pref.snapTopBottomInStageManager) {
        static int chamoisLog = 0;
        BOOL orig = %orig;
        if (chamoisLog < 12) { chamoisLog++; StagePadLog(@"topBottom dualmenu chamois passthrough=%d", (int)orig); }
        return orig;
    }
    if (pref.topBottomSplit) return NO;
    return %orig;
}
- (void)setChamoisWindowingUIEnabled:(BOOL)enabled {
    if (pref.topBottomSplit && !pref.snapTopBottomInStageManager) enabled = NO;
    %orig(enabled);
}
%end

// 台前调度里“···”菜单的“添加另一个窗口/分屏”项，真正的闸门在这两个能力判定上。
@interface SBApplication (StagePadDualMenu)
- (BOOL)supportsMultiWindowLayoutsForSwitcherWindowManagementStyle:(long long)style displayIdentity:(id)identity;
@end
@interface SBWindowScene (StagePadDualMenu)
- (BOOL)supportsMultitasking;
@end

%hook SBApplication
- (BOOL)supportsMultiWindowLayoutsForSwitcherWindowManagementStyle:(long long)style displayIdentity:(id)identity {
    if (pref.topBottomSplit && pref.snapTopBottomInStageManager && isControlCenterStageManagerEnabled()) {
        static int mwlLog = 0;
        if (mwlLog < 12) { mwlLog++; StagePadLog(@"topBottom dualmenu app multiwindow style=%lld -> YES", (long long)style); }
        return YES;
    }
    return %orig;
}
%end

%hook SBWindowScene
- (BOOL)supportsMultitasking {
    if (pref.topBottomSplit && pref.snapTopBottomInStageManager && isControlCenterStageManagerEnabled()) {
        static int mtLog = 0;
        if (mtLog < 12) { mtLog++; StagePadLog(@"topBottom dualmenu windowScene supportsMultitasking -> YES"); }
        return YES;
    }
    return %orig;
}
%end

%hook SBFluidSwitcherViewController
- (BOOL)isSplitViewSupported {
    if (pref.topBottomSplit && pref.snapTopBottomInStageManager && isControlCenterStageManagerEnabled()) {
        static int splitMenuSupportLog = 0;
        if (splitMenuSupportLog < 12) { splitMenuSupportLog++; StagePadLog(@"topBottom ellipsis split-view supported=YES mode=%ld", (long)windowingMode()); }
        return YES;
    }
    return %orig;
}
%end
%end

%group TPStageManagerSideHooks
%hook SBSwitcherModifier
- (BOOL)isRTLEnabled {
    if (shouldForceStageManagerRightToLeft(self)) {
        return YES;
    }
    return %orig;
}

- (CGRect)scaledFrameForLayoutRole:(NSInteger)layoutRole inAppLayout:(id)appLayout atIndex:(NSUInteger)index {
    TPBeginStageManagerRightToLeft();
    CGRect result = %orig;
    TPEndStageManagerRightToLeft();
    return result;
}
%end

%hook SBFluidSwitcherGestureManager
- (NSUInteger)_continuousExposeStripEdge {
    return shouldUseRightStageManagerSide() ? UIRectEdgeRight : %orig;
}
%end

%hook SBContinuousExposeAutoLayoutController
- (id)spaceByPerformingAutoLayoutWithSpace:(id)space previousSpace:(id)previousSpace configuration:(id)configuration options:(NSUInteger)options {
    TPBeginStageManagerRightToLeft();
    id result = %orig;
    TPEndStageManagerRightToLeft();
    return result;
}
%end

%hook SBContinuousExposeAppToInlineAppExposeSwitcherModifier
- (CGRect)frameForIndex:(NSUInteger)index {
    TPBeginStageManagerRightToLeft();
    CGRect result = %orig;
    TPEndStageManagerRightToLeft();
    return result;
}
%end

%hook SBContinuousExposeFullScreenCrossblurTransitionSwitcherModifier
- (CGPoint)anchorPointForIndex:(NSUInteger)index {
    TPBeginStageManagerRightToLeft();
    CGPoint result = %orig;
    TPEndStageManagerRightToLeft();
    return result;
}

- (double)perspectiveAngleForAppLayout:(id)appLayout {
    TPBeginStageManagerRightToLeft();
    double result = %orig;
    TPEndStageManagerRightToLeft();
    return result;
}
%end

%hook SBContinuousExposeHomeGestureSwitcherModifier
- (void)_updateTranslationAdjustmentForGestureFromHomeScreenIfNeededWithEvent:(id)event {
    TPBeginStageManagerRightToLeft();
    %orig;
    TPEndStageManagerRightToLeft();
}

- (CGRect)frameForIndex:(NSUInteger)index {
    TPBeginStageManagerRightToLeft();
    CGRect result = %orig;
    TPEndStageManagerRightToLeft();
    return result;
}

- (double)perspectiveAngleForAppLayout:(id)appLayout {
    TPBeginStageManagerRightToLeft();
    double result = %orig;
    TPEndStageManagerRightToLeft();
    return result;
}

- (double)_rangeForPerspectiveAngleProgressOfAppLayout:(id)appLayout outMin:(double)minimum outMax:(double)maximum {
    TPBeginStageManagerRightToLeft();
    double result = %orig;
    TPEndStageManagerRightToLeft();
    return result;
}

- (double)_maxPerspectiveAngleForSelectedAppLayout {
    TPBeginStageManagerRightToLeft();
    double result = %orig;
    TPEndStageManagerRightToLeft();
    return result;
}
%end

%hook SBFullScreenContinuousExposeSwitcherModifier
- (unsigned int)_continuousExposeStripEdge {
    TPBeginStageManagerRightToLeft();
    unsigned int result = %orig;
    TPEndStageManagerRightToLeft();
    return result;
}
%end

%hook SBInlineAppExposeContinuousExposeSwitcherModifier
- (CGRect)frameForIndex:(NSUInteger)index {
    TPBeginStageManagerRightToLeft();
    CGRect result = %orig;
    TPEndStageManagerRightToLeft();
    return result;
}

- (CGRect)frameForLayoutRole:(NSInteger)layoutRole inAppLayout:(id)appLayout withBounds:(CGRect)bounds {
    TPBeginStageManagerRightToLeft();
    CGRect result = %orig;
    TPEndStageManagerRightToLeft();
    return result;
}

- (CGRect)_inlineAppExposeSwitcherFrame {
    TPBeginStageManagerRightToLeft();
    CGRect result = %orig;
    TPEndStageManagerRightToLeft();
    return result;
}
%end

%hook SBRevealContinuousExposeStripOverflowGestureModifier
- (CGRect)frameForIndex:(NSUInteger)index {
    TPBeginStageManagerRightToLeft();
    CGRect result = %orig;
    TPEndStageManagerRightToLeft();
    return result;
}
%end

%hook SBStripContinuousExposeSwitcherModifier
- (CGPoint)anchorPointForIndex:(NSUInteger)index {
    TPBeginStageManagerRightToLeft();
    CGPoint result = %orig;
    TPEndStageManagerRightToLeft();
    return result;
}

- (CGPoint)adjustedSpaceAccessoryViewAnchorPoint:(CGPoint)anchorPoint forAppLayout:(id)appLayout {
    TPBeginStageManagerRightToLeft();
    CGPoint result = %orig;
    TPEndStageManagerRightToLeft();
    return result;
}

- (TPSwitcherGradientWallpaperAttributes)wallpaperGradientAttributesForIndex:(NSUInteger)index {
    TPBeginStageManagerRightToLeft();
    TPSwitcherGradientWallpaperAttributes result = %orig;
    TPEndStageManagerRightToLeft();
    return result;
}

- (double)perspectiveAngleForAppLayout:(id)appLayout {
    TPBeginStageManagerRightToLeft();
    double result = %orig;
    TPEndStageManagerRightToLeft();
    return result;
}

- (double)_appStripOriginX {
    TPBeginStageManagerRightToLeft();
    double result = %orig;
    TPEndStageManagerRightToLeft();
    return result;
}

- (CGRect)_stripFrame {
    TPBeginStageManagerRightToLeft();
    CGRect result = %orig;
    TPEndStageManagerRightToLeft();
    return result;
}

- (CGRect)_cachedOrFallbackFrameForIndex:(NSUInteger)index cacheValidityToken:(id)token {
    TPBeginStageManagerRightToLeft();
    CGRect result = %orig;
    TPEndStageManagerRightToLeft();
    return result;
}
%end
%end

%group TPStageManagerSwitcherTransitionHooks
%hook SBContinuousExposeSwitcherToAppModifier
- (CGRect)frameForIndex:(NSUInteger)index {
    TPBeginStageManagerRightToLeft();
    CGRect result = %orig;
    TPEndStageManagerRightToLeft();
    return result;
}

- (CGPoint)contentOffsetForIndex:(NSUInteger)index alignment:(NSInteger)alignment {
    TPBeginStageManagerRightToLeft();
    CGPoint result = %orig;
    TPEndStageManagerRightToLeft();
    return result;
}
%end
%end

%hook SBApplication
- (BOOL)isMedusaCapable {
    return isWindowingModeOff() ? %orig :
        pref.forceEnableMedusaForLandscapeOnlyApps ||
        (self.info.supportedInterfaceOrientations & UIInterfaceOrientationMaskPortrait) != 0;
}

- (BOOL)_supportsApplicationType:(int)arg1 {
	return YES;
}
%end

%hook SBMainWorkspace
- (BOOL)isMedusaEnabled {
    if (!isControlCenterStageManagerEnabled()) {
        return %orig;
    }
    return isWindowingEnabledByControlCenter();
}
- (BOOL)isMedusaCapable {
    if (isWindowingModeOff()) return %orig;
    return YES;
}
%end

%hook SBFloatingDockController
+ (BOOL)isFloatingDockSupported {
    return pref.isFloatingDockSupported ? YES : %orig;
}
%end

// Force iPad app switcher, otherwise it will be broken
%hook SBAppSwitcherSettings
- (NSInteger)effectiveSwitcherStyle {
    return 2;
}

// Scales the grid switcher
- (void)setGridSwitcherPageScale:(CGFloat)arg1 {
    return pref.scaleGridSwitcher ? %orig(0.38) : %orig;
}

- (void)setGridSwitcherVerticalNaturalSpacingPortrait:(CGFloat)arg1 {
    return pref.scaleGridSwitcher ? %orig(65) : %orig;
}

- (void)setGridSwitcherVerticalNaturalSpacingLandscape:(CGFloat)arg1 {
    return pref.scaleGridSwitcher ? %orig(40) : %orig;
}

- (void)setGridSwitcherHorizontalInterpageSpacingPortrait:(CGFloat)arg1 {
    return pref.scaleGridSwitcher ? %orig(30) : %orig;
}

- (void)setGridSwitcherHorizontalInterpageSpacingLandscape:(CGFloat)arg1 {
    return pref.scaleGridSwitcher ? %orig(10) : %orig;
}
%end

// Unlock external display support for MDC versions
int hookedExtDisplayEnabledFunc() {
    // clang forgets to PAC this function, so we need this ugly line
    int hack = 0; if (hack) { printf(""); }

    return 1;
}

// Bypass Keyboard & Mouse requirement
%hook SBExternalDisplayRuntimeAvailabilitySettings
- (void)setDefaultValues {
    self.requireHardwareKeyboard = NO;
    self.requirePointer = NO;
}
%end

static BOOL isEnhancedMultitaskingProperty(CFStringRef property) {
    if (!property) {
        return NO;
    }

    return CFEqual(property, CFSTR("DeviceSupportsEnhancedMultitasking")) ||
        CFEqual(property, CFSTR("qeaj75wk3HF4DwQ8qbIi7g")) ||
        CFEqual(property, CFSTR("DeviceSupportsSingleDisplayEnhancedMultitasking")) ||
        CFEqual(property, CFSTR("fbpzGGoBNcvDLt4LlZGnfA"));
}

static BOOL isMedusaCapabilityProperty(CFStringRef property) {
    if (!property) {
        return NO;
    }

    // These are the four MobileGestalt capabilities required for iPadOS
    // windowing. Do not spoof the iPad bit or DeviceClassNumber here: those also
    // change unrelated phone UI such as the status bar and keyboard.
    return CFEqual(property, CFSTR("MedusaFloatingLiveAppCapability")) ||
        CFEqual(property, CFSTR("mG0AnH/Vy1veoqoLRAIgTA")) ||
        CFEqual(property, CFSTR("MedusaOverlayAppCapability")) ||
        CFEqual(property, CFSTR("UCG5MkVahJxG1YULbbd5Bg")) ||
        CFEqual(property, CFSTR("MedusaPinnedAppCapability")) ||
        CFEqual(property, CFSTR("ZYqko/XM5zD3XBfN5RmaXA")) ||
        CFEqual(property, CFSTR("MedusaPIPCapability")) ||
        CFEqual(property, CFSTR("nVh/gwNpy7Jv1NOk00CMrw"));
}

static BOOL shouldForceMultitaskingProperty(CFStringRef property) {
    return (isEnhancedMultitaskingProperty(property) && !isWindowingModeOff()) ||
        (isMedusaCapabilityProperty(property) && !isWindowingModeOff());
}

%hookf(bool, MGGetBoolAnswer, CFStringRef property) {
    if (shouldForceMultitaskingProperty(property)) {
        return true;
    }
    return %orig;
}

%group TPMobileGestaltCopyAnswerHooks
%hookf(CFTypeRef, MGCopyAnswer, CFStringRef property, CFDictionaryRef options) {
    if (shouldForceMultitaskingProperty(property)) {
        return CFRetain(kCFBooleanTrue);
    }
    return %orig;
}

%hookf(CFTypeRef, MGCopyAnswerWithError, CFStringRef property, CFDictionaryRef options, int *error) {
    if (shouldForceMultitaskingProperty(property)) {
        if (error) {
            *error = 0;
        }
        return CFRetain(kCFBooleanTrue);
    }
    return %orig;
}
%end



static void StagePadLog(NSString *fmt, ...) {
    static dispatch_queue_t q;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ q = dispatch_queue_create("com.minis.stagepad.log", DISPATCH_QUEUE_SERIAL); });
    va_list ap; va_start(ap, fmt);
    NSString *msg = [[NSString alloc] initWithFormat:fmt arguments:ap];
    va_end(ap);
    NSString *line = [NSString stringWithFormat:@"[%@] %@\n", [NSDate date], msg];
    dispatch_async(q, ^{
        NSString *dir = @"/var/mobile/Library/StagePad";
        [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
        NSString *path = [dir stringByAppendingPathComponent:@"stages.log"];
        NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:path];
        if (!fh) { [[NSFileManager defaultManager] createFileAtPath:path contents:nil attributes:nil]; fh = [NSFileHandle fileHandleForWritingAtPath:path]; }
        if (fh) { [fh seekToEndOfFile]; [fh writeData:[line dataUsingEncoding:NSUTF8StringEncoding]]; [fh closeFile]; }
    });
}

// ===================== Top/Bottom Split View (0.4.0, based on 0.2.0) =====================
static BOOL TPIsSplitLayout(id layout) {
    if (!layout) return NO;
    SEL sel = NSSelectorFromString(@"isSplitConfiguration");
    if (![layout respondsToSelector:sel]) return NO;
    return ((BOOL (*)(id, SEL))objc_msgSend)(layout, sel);
}

static int gTPTopBottomLogCount = 0;
static CGFloat gTPTopBottomRatio = 0.5;
static CGFloat gTPLastW1 = 0.0, gTPLastW2 = 0.0;
static CGFloat gTPDragStartRatio = 0.5;
static CFTimeInterval gTPTopBottomActiveUntil = 0.0;
static BOOL gTPKeyboardFullScreen = NO;
static BOOL gTPKeyboardOwnerConfirmed = NO;
static CFTimeInterval gTPKeyboardLastVisibleEventAt = 0.0;
static CFTimeInterval gTPKeyboardLastHideEventAt = 0.0;
static NSInteger gTPKeyboardPane = 0;          // 0 = top pane, 1 = bottom pane
static CGFloat gTPRatioBeforeKeyboard = 0.5;
static NSInteger gTPLastTouchedPane = 0;
static CFTimeInterval gTPLastTouchedAt = 0.0;
static NSInteger gTPFocusedRole = 0;   // 1 = 上窗（role 1），2 = 下窗（role 2），0 = 未知
static NSInteger gTPFocusedRolePending = 0;
static CFTimeInterval gTPFocusedRolePendingAt = 0.0;
static NSString *gTPRoleBundleID1 = nil;
static NSString *gTPRoleBundleID2 = nil;
static __weak UIView *gTPPaneTop = nil;
static __weak UIView *gTPPaneBottom = nil;
static __weak UIView *gTPPaneHost = nil;
static __weak id gTPKeyboardSwitcherVC = nil;

static void TPNoteLayoutFocus(id layout) {
    if (!layout) return;
    @try {
        SEL zSel = NSSelectorFromString(@"zOrderedItems");
        SEL rSel = NSSelectorFromString(@"layoutRoleForItem:");
        if (![layout respondsToSelector:zSel] || ![layout respondsToSelector:rSel]) return;
        id items = ((id (*)(id, SEL))objc_msgSend)(layout, zSel);
        if (![items isKindOfClass:[NSArray class]] || [(NSArray *)items count] == 0) return;
        id first = [(NSArray *)items firstObject];
        if (!first) return;
        NSInteger role = ((NSInteger (*)(id, SEL, id))objc_msgSend)(layout, rSel, first);
        if (role != 1 && role != 2) return;
        SEL itemSel = NSSelectorFromString(@"itemForLayoutRole:");
        SEL bidSel = NSSelectorFromString(@"bundleIdentifier");
        if ([layout respondsToSelector:itemSel]) {
            for (NSInteger r = 1; r <= 2; r++) {
                id item = ((id (*)(id, SEL, NSInteger))objc_msgSend)(layout, itemSel, r);
                if (!item || ![item respondsToSelector:bidSel]) continue;
                id bid = ((id (*)(id, SEL))objc_msgSend)(item, bidSel);
                if (![bid isKindOfClass:[NSString class]] || ![(NSString *)bid length]) continue;
                if (r == 1) { if (![gTPRoleBundleID1 isEqualToString:bid]) gTPRoleBundleID1 = [bid copy]; }
                else { if (![gTPRoleBundleID2 isEqualToString:bid]) gTPRoleBundleID2 = [bid copy]; }
            }
        }
        if (role == gTPFocusedRole) { gTPFocusedRolePending = 0; return; }
        CFTimeInterval now = CACurrentMediaTime();
        if (role != gTPFocusedRolePending) { gTPFocusedRolePending = role; gTPFocusedRolePendingAt = now; return; }
        if (now - gTPFocusedRolePendingAt < 0.20) return;
        StagePadLog(@"topBottom focus role %ld -> %ld", (long)gTPFocusedRole, (long)role);
        gTPFocusedRole = role;
        gTPFocusedRolePending = 0;
    } @catch (__unused NSException *e) {}
}

// 状态栏归位：台前调度给每个窗口各自一条状态栏，我们把它翻成上下以后，
// 下窗那条没有被重新贴到自己窗的顶边，被摆到了屏幕底部，看上去就是图标错位。
// 这里扫两个窗的子树，凡是状态栏类视图、位置又明显不在自己窗顶部 120pt 内的，
// 先挪回窗顶；挪不动就直接藏掉，保证屏幕上只剩贴在自己窗顶的那一条。
static NSMutableArray *gTPStatusBarHidden = nil;
static BOOL gTPStatusBarFixPending = NO;
static NSInteger gTPStatusBarRetry = 0;
static NSInteger gTPStatusBarLogCount = 0;

static void TPFixPaneStatusBars(void) {
    if (!pref.topBottomSplit) return;
    if (!gTPPaneTop || !gTPPaneBottom) return;
    if (!gTPPaneTop.superview || !gTPPaneBottom.superview) return;
    if (!gTPStatusBarHidden) gTPStatusBarHidden = [NSMutableArray array];
    NSArray *panes = @[gTPPaneTop, gTPPaneBottom];
    for (NSUInteger idx = 0; idx < panes.count; idx++) {
        UIView *pane = panes[idx];
        CGRect paneScreen = [pane.superview convertRect:pane.frame toView:nil];
        CGFloat paneTopY = paneScreen.origin.y;
        NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:pane];
        NSUInteger budget = 2600;
        while (queue.count && budget--) {
            UIView *v = queue.firstObject;
            [queue removeObjectAtIndex:0];
            NSString *cn = NSStringFromClass([v class]);
            if ([cn rangeOfString:@"StatusBar" options:NSCaseInsensitiveSearch].location != NSNotFound) {
                UIView *sup = v.superview;
                if (!sup) continue;
                CGRect f = [sup convertRect:v.frame toView:nil];
                CGFloat dy = f.origin.y - paneTopY;
                if (gTPStatusBarLogCount < 24) {
                    gTPStatusBarLogCount++;
                    StagePadLog(@"topBottom sb pane=%lu class=%@ frame=%@ dy=%.1f hidden=%d", (unsigned long)idx, cn, NSStringFromCGRect(f), dy, (int)v.hidden);
                }
                if (idx == 1) {
                    // 下窗：iPhone 原生分屏只有一条状态栏，下窗那条一律藏掉，
                    // 否则它会被压在下窗顶边，看上去就是图标跑到屏幕底部。
                    if (!v.hidden) {
                        v.hidden = YES;
                        if (![gTPStatusBarHidden containsObject:v]) [gTPStatusBarHidden addObject:v];
                    }
                } else if (dy < -6.0 || dy > 120.0) {
                    CGRect target = CGRectMake(f.origin.x, paneTopY, f.size.width, f.size.height);
                    CGRect local = [sup convertRect:target fromView:nil];
                    if ([gTPStatusBarHidden containsObject:v]) { v.hidden = NO; [gTPStatusBarHidden removeObject:v]; }
                    [v setFrame:local];
                    CGRect after = [sup convertRect:v.frame toView:nil];
                    CGFloat ady = after.origin.y - paneTopY;
                    StagePadLog(@"topBottom sb pane=%lu moved dy=%.1f -> %.1f", (unsigned long)idx, dy, ady);
                    if (ady < -6.0 || ady > 120.0) {
                        v.hidden = YES;
                        if (![gTPStatusBarHidden containsObject:v]) [gTPStatusBarHidden addObject:v];
                        StagePadLog(@"topBottom sb pane=%lu hidden fallback class=%@", (unsigned long)idx, cn);
                    }
                } else if (v.hidden && [gTPStatusBarHidden containsObject:v]) {
                    v.hidden = NO;
                    [gTPStatusBarHidden removeObject:v];
                }
            }
            for (UIView *c in v.subviews) [queue addObject:c];
        }
    }
    // 系统下一次布局可能把状态栏重新摆回来，藏过东西就自己再复核几轮
    if (gTPStatusBarHidden.count && gTPStatusBarRetry < 10) {
        gTPStatusBarRetry++;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            @try { TPFixPaneStatusBars(); } @catch (__unused NSException *e) {}
        });
    }
}

static void TPSchedulePaneStatusBarFix(void) {
    if (!pref.topBottomSplit) return;
    if (gTPStatusBarFixPending) return;
    gTPStatusBarFixPending = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.22 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        gTPStatusBarFixPending = NO;
        gTPStatusBarRetry = 0;
        @try { TPFixPaneStatusBars(); } @catch (__unused NSException *e) {}
    });
}

static CGRect TPTopBottomHalfFrame(NSInteger role, CGRect bounds, const char *tag, CGRect orig) {
    if (!pref.topBottomSplit) return CGRectZero;
    BOOL rolePrimary = (role == 1);
    BOOL roleSide = (role == 2);
    if (!rolePrimary && !roleSide) return CGRectZero;
    CGFloat W = bounds.size.width > 0 ? bounds.size.width : [UIScreen mainScreen].bounds.size.width;
    CGFloat H = bounds.size.height > 0 ? bounds.size.height : [UIScreen mainScreen].bounds.size.height;
    if (W <= 1.0 || H <= 1.0) return CGRectZero;
    // R586-style promotion must survive SpringBoard's next layout pass.
    // Expanding the container once is not enough: the calculator will otherwise
    // immediately write the half-screen frame back over it.
    if (gTPKeyboardFullScreen) {
        // 不再改容器帧：台前调度一旦发现容器尺寸和布局模型对不上，就把窗口
        // 缩成 72x72 丢进调度器、再挪到 x=-478，看到的就是另一个窗。
        // 改成只撑内容页 + 关掉父视图裁切，让 app 画面自己溢出到全屏。
        static int keyboardFrameLog = 0;
        if (keyboardFrameLog < 12) { keyboardFrameLog++; StagePadLog(@"topBottom keyboard keep split frame role=%ld pane=%ld", (long)role, (long)gTPKeyboardPane); }
    }
    // Learn the native Split View width ratio from the raw horizontal pane frames.
    if (orig.size.width > 1.0 && orig.size.width < W - 1.0 && orig.size.height >= 0.9 * H) {
        if (rolePrimary) gTPLastW1 = orig.size.width;
        else gTPLastW2 = orig.size.width;
    }
    CGFloat ratio = gTPTopBottomRatio;
    if (ratio < 0.05) ratio = 0.05;
    if (ratio > 0.95) ratio = 0.95;
    CGFloat g = 8.0;
    CGFloat topH = floor((H - g) * ratio);
    if (topH < 40.0) topH = 40.0;
    CGFloat outH = rolePrimary ? topH : (H - g - topH);
    if (outH < 40.0) return CGRectZero;
    CGFloat y = rolePrimary ? 0.0 : (topH + g);
    CGRect out = CGRectMake(0.0, y, W, outH);
    gTPTopBottomActiveUntil = CACurrentMediaTime() + 2.0;
    // 窗几何真的变了才去归位状态栏，避免每次布局都全树扫
    {
        static CGRect lastTop; static BOOL haveTop = NO;
        static CGRect lastBottom; static BOOL haveBottom = NO;
        if (rolePrimary) {
            if (!haveTop || !CGRectEqualToRect(lastTop, out)) { haveTop = YES; lastTop = out; TPSchedulePaneStatusBarFix(); }
        } else {
            if (!haveBottom || !CGRectEqualToRect(lastBottom, out)) { haveBottom = YES; lastBottom = out; TPSchedulePaneStatusBarFix(); }
        }
    }
    if (gTPTopBottomLogCount < 12) {
        gTPTopBottomLogCount++;
        StagePadLog(@"topBottom %s role=%ld -> %@", tag, (long)role, NSStringFromCGRect(out));
    }
    return out;
}

%group TPTopBottomCalcHooks
%hook SBDisplayItemLayoutAttributesCalculator
- (CGRect)frameForLayoutRole:(NSInteger)role inAppLayout:(id)appLayout containerOrientation:(NSInteger)orientation windowScene:(id)windowScene {
    CGRect r = %orig;
    if (!TPIsSplitLayout(appLayout)) return r;
    TPNoteLayoutFocus(appLayout);
    @try {
        CGRect t = TPTopBottomHalfFrame(role, CGRectZero, "calc", r);
        if (!CGRectIsEmpty(t)) r = t;
    } @catch (__unused NSException *e) {}
    return r;
}
- (CGRect)frameForLayoutRole:(NSInteger)role inAppLayout:(id)appLayout containerBounds:(CGRect)containerBounds containerOrientation:(NSInteger)orientation chamoisLayoutAttributes:(id)attrs floatingDockHeight:(CGFloat)dockHeight screenScale:(CGFloat)screenScale isChamoisWindowingUIEnabled:(BOOL)chamois prefersStripHidden:(BOOL)strip prefersDockHidden:(BOOL)dockHidden {
    CGRect r = %orig;
    if (!TPIsSplitLayout(appLayout)) return r;
    TPNoteLayoutFocus(appLayout);
    @try {
        CGRect t = TPTopBottomHalfFrame(role, containerBounds, "calc2", r);
        if (!CGRectIsEmpty(t)) r = t;
    } @catch (__unused NSException *e) {}
    return r;
}
%end
%end

%group TPTopBottomVCFrameHooks
%hook SBFluidSwitcherViewController
- (CGRect)_frameForItemWithRole:(NSInteger)role inMainAppLayout:(id)layout interfaceOrientation:(NSInteger)orientation {
    CGRect r = %orig;
    if (!TPIsSplitLayout(layout)) return r;
    @try {
        CGRect t = TPTopBottomHalfFrame(role, CGRectZero, "vc", r);
        if (!CGRectIsEmpty(t)) r = t;
    } @catch (__unused NSException *e) {}
    return r;
}
- (CGRect)preferredFrameForLayoutRole:(NSInteger)role inAppLayout:(id)layout bounds:(CGRect)bounds interfaceOrientation:(NSInteger)orientation {
    CGRect r = %orig;
    if (!TPIsSplitLayout(layout)) return r;
    @try {
        CGRect t = TPTopBottomHalfFrame(role, bounds, "vc", r);
        if (!CGRectIsEmpty(t)) r = t;
    } @catch (__unused NSException *e) {}
    return r;
}
- (CGRect)layoutFrameForItemWithRole:(NSInteger)role inAppLayout:(id)layout interfaceOrientation:(NSInteger)orientation forSnapshotView:(id)snapshot {
    CGRect r = %orig;
    if (!TPIsSplitLayout(layout)) return r;
    @try {
        CGRect t = TPTopBottomHalfFrame(role, CGRectZero, "vc", r);
        if (!CGRectIsEmpty(t)) r = t;
    } @catch (__unused NSException *e) {}
    return r;
}
%end
%end

// 台前调度（chamois）下窗口尺寸来自 center item 帧，而不是上下分屏的 role 帧；
// 只改 role 帧会被网格吸附回原来的舞台尺寸，这正是“键盘弹出还是半屏”的原因。
%group TPTopBottomCenterFrameHooks
%hook SBDisplayItemLayoutAttributesCalculator
- (CGRect)frameForCenterItemWithConfiguration:(long long)config interfaceOrientation:(long long)orientation bounds:(CGRect)bounds {
    CGRect r = %orig;
    if (!pref.topBottomSplit || !gTPKeyboardFullScreen) return r;
    if (bounds.size.width <= 1.0 || bounds.size.height <= 1.0) return r;
    CGRect full = CGRectMake(0.0, 0.0, bounds.size.width, bounds.size.height);
    static int centerCalcLog = 0;
    if (centerCalcLog < 24) { centerCalcLog++; StagePadLog(@"topBottom keyboard center-calc config=%lld orig=%@ -> %@", (long long)config, NSStringFromCGRect(r), NSStringFromCGRect(full)); }
    return full;
}
%end
%end

%group TPTopBottomCenterVCHooks
%hook SBFluidSwitcherViewController
- (CGRect)_frameForCenterItemInInterfaceOrientation:(long long)orientation centerConfiguration:(long long)config {
    CGRect r = %orig;
    if (!pref.topBottomSplit || !gTPKeyboardFullScreen) return r;
    CGRect b = UIScreen.mainScreen.bounds;
    if (b.size.width <= 1.0 || b.size.height <= 1.0) return r;
    static int centerVCLog = 0;
    if (centerVCLog < 24) { centerVCLog++; StagePadLog(@"topBottom keyboard center-vc config=%lld orig=%@ -> %@", (long long)config, NSStringFromCGRect(r), NSStringFromCGRect(b)); }
    return CGRectMake(0.0, 0.0, b.size.width, b.size.height);
}
%end
%end

%group TPTopBottomFrameHooks
%hook SBSwitcherController
- (CGRect)frameForItemWithRole:(NSInteger)role inMainAppLayout:(id)layout interfaceOrientation:(NSInteger)orientation {
    CGRect r = %orig;
    if (!TPIsSplitLayout(layout)) return r;
    TPNoteLayoutFocus(layout);
    @try {
        CGRect t = TPTopBottomHalfFrame(role, CGRectZero, "sc", r);
        if (!CGRectIsEmpty(t)) r = t;
    } @catch (__unused NSException *e) {}
    return r;
}
%end
%end

// Rename the native Split View menu entries: 左侧分屏/右侧分屏 -> 上分屏/下分屏
static NSString *TPMappedSplitMenuString(NSString *s) {
    if (!s.length) return s;
    if ([s isEqualToString:@"左侧分屏"] || [s isEqualToString:@"Left Split"] || [s isEqualToString:@"Split Left"]) return @"上分屏";
    if ([s isEqualToString:@"右侧分屏"] || [s isEqualToString:@"Right Split"] || [s isEqualToString:@"Split Right"]) return @"下分屏";
    return s;
}

%hook NSBundle
- (NSString *)localizedStringForKey:(NSString *)key value:(NSString *)value table:(NSString *)tableName {
    NSString *r = %orig;
    return TPMappedSplitMenuString(r);
}
%end

static BOOL canInstallStageManagerSplitViewModeHook(void) {
    Class c = objc_getClass("SBSwitcherController");
    return c && class_getInstanceMethod(c, @selector(isChamoisWindowingUIEnabled)) != NULL;
}

static void TPGestureNoteEvent(id selfObj, id event, const char *where) {
    if (!event || !pref.topBottomSplit) return;
    @try {
        SEL phSel = NSSelectorFromString(@"phase");
        if (![(id)event respondsToSelector:phSel]) return;
        NSInteger phase = (NSInteger)((NSInteger (*)(id, SEL))objc_msgSend)(event, phSel);
        CGPoint tr = CGPointZero;
        SEL trSel = NSSelectorFromString(@"translationInContainerView");
        if ([(id)event respondsToSelector:trSel]) tr = ((CGPoint (*)(id, SEL))objc_msgSend)(event, trSel);
        CGFloat H = 0.0;
        SEL boundsSel = NSSelectorFromString(@"switcherViewBounds");
        if ([(id)selfObj respondsToSelector:boundsSel]) {
            CGRect sb = ((CGRect (*)(id, SEL))objc_msgSend)(selfObj, boundsSel);
            H = sb.size.height;
        }
        if (H < 1.0) H = [UIScreen mainScreen].bounds.size.height;
        if (phase == 1) gTPDragStartRatio = gTPTopBottomRatio;
        CGFloat r = gTPDragStartRatio + tr.y / H;
        if (r < 0.05) r = 0.05;
        if (r > 0.95) r = 0.95;
        gTPTopBottomRatio = r;
        if (phase == 3 || phase == 4) {
            [[NSUserDefaults standardUserDefaults] setDouble:r forKey:@"TPTopBottomRatio"];
        }
        static int glog = 0;
        if (glog < 60) { glog++; StagePadLog(@"topBottom gesture(%s) phase=%ld ty=%.1f H=%.1f ratio=%.3f", where, (long)phase, tr.y, H, r); }
    } @catch (__unused NSException *e) {}
}

%group TPTopBottomResizeGestureHooks
%hook SBSceneResizeGestureSwitcherModifier
- (id)handleGestureEvent:(id)event {
    TPGestureNoteEvent(self, event, "hge");
    return %orig;
}
- (id)_handleGestureEventChangedWithEvent:(id)event {
    TPGestureNoteEvent(self, event, "changed");
    return %orig;
}
- (id)_handleGestureEventEndedWithEvent:(id)event {
    TPGestureNoteEvent(self, event, "ended");
    return %orig;
}
- (CGRect)frameForLayoutRole:(NSInteger)role inAppLayout:(id)layout withBounds:(CGRect)bounds {
    CGRect r = %orig;
    if (!pref.topBottomSplit) return r;
    TPNoteLayoutFocus(layout);
    @try {
        CGRect t = TPTopBottomHalfFrame(role, bounds, "gesture", r);
        if (!CGRectIsEmpty(t)) r = t;
    } @catch (__unused NSException *e) {}
    return r;
}
%end
%end

static BOOL TPIsSceneResizeRecognizer(id mgr, id rec) {
    if (!mgr || !rec) return NO;
    @try {
        SEL s = NSSelectorFromString(@"sceneResizePanGestureRecognizer");
        if ([(id)mgr respondsToSelector:s]) {
            id r = ((id (*)(id, SEL))objc_msgSend)(mgr, s);
            if (r) return r == rec;
        }
    } @catch (__unused NSException *e) {}
    return NO;
}

%group TPTopBottomGestureReceiveHook
%hook SBFluidSwitcherGestureManager
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)recognizer shouldReceiveTouch:(UITouch *)touch {
    BOOL orig = %orig;
    if (orig) return YES;
    if (!pref.topBottomSplit || gTPKeyboardFullScreen) return NO;
    if (CACurrentMediaTime() > gTPTopBottomActiveUntil) return NO;
    @try {
        if (TPIsSceneResizeRecognizer(self, recognizer)) {
            UIView *v = recognizer.view;
            if (!v) return NO;
            CGFloat H = v.bounds.size.height;
            if (H < 1.0) return NO;
            CGPoint pt = [touch locationInView:v];
            CGFloat ratio = gTPTopBottomRatio;
            if (ratio < 0.05) ratio = 0.05;
            if (ratio > 0.95) ratio = 0.95;
            CGFloat seam = (H - 8.0) * ratio + 4.0;
            if (fabs(pt.y - seam) <= 65.0) {
                static int glog2 = 0;
                if (glog2 < 20) { glog2++; StagePadLog(@"topBottom sceneResize receiveTouch forced at y=%.1f seam=%.1f H=%.1f", pt.y, seam, H); }
                return YES;
            }
        }
    } @catch (__unused NSException *e) {}
    return NO;
}
%end
%end

typedef struct {
    CGFloat topLeft;
    CGFloat bottomLeft;
    CGFloat bottomRight;
    CGFloat topRight;
} TPRectCornerRadii;

static CGFloat TPTopBottomCornerRadius(void) {
    CGFloat r = 39.0;
    @try {
        UIScreen *screen = [UIScreen mainScreen];
        UITraitCollection *tc = screen.traitCollection;
        SEL sel = NSSelectorFromString(@"displayCornerRadius");
        if (tc && [tc respondsToSelector:sel]) {
            CGFloat dc = ((CGFloat (*)(id, SEL))objc_msgSend)(tc, sel);
            if (dc > 12.0) r = dc;
        }
    } @catch (__unused NSException *e) {}
    return r;
}

%group TPTopBottomKeyboardPageHooks
%hook SBFluidSwitcherItemContainer
- (CGRect)_frameForPageView {
    CGRect r = %orig;
    if (pref.topBottomSplit && gTPKeyboardFullScreen) {
        UIView *selfView = (UIView *)self;
        CGRect b = selfView.bounds;
        if (b.size.width > 1.0 && b.size.height > 1.0) {
            static int pageLog = 0;
            if (pageLog < 12) { pageLog++; StagePadLog(@"topBottom page frame -> %@ (was %@)", NSStringFromCGRect(b), NSStringFromCGRect(r)); }
            return b;
        }
    }
    return r;
}
- (CGRect)_frameForPageViewWithFullPresentedSize:(CGSize)size {
    CGRect r = %orig(size);
    if (pref.topBottomSplit && gTPKeyboardFullScreen) {
        UIView *selfView = (UIView *)self;
        CGRect b = selfView.bounds;
        if (b.size.width > 1.0 && b.size.height > 1.0) return b;
    }
    return r;
}
- (CGRect)_frameForScrollView {
    CGRect r = %orig;
    if (pref.topBottomSplit && gTPKeyboardFullScreen) {
        UIView *selfView = (UIView *)self;
        CGRect b = selfView.bounds;
        if (b.size.width > 1.0 && b.size.height > 1.0) return b;
    }
    return r;
}
%end
%end

%group TPTopBottomRoundedCornerContentHooks
%hook SBFluidSwitcherItemContainer
- (void)setContentCornerRadii:(TPRectCornerRadii)radii {
    if (pref.topBottomSplit) {
        CGFloat r = TPTopBottomCornerRadius();
        radii.topLeft = r; radii.bottomLeft = r; radii.bottomRight = r; radii.topRight = r;
    }
    %orig(radii);
}
- (void)setMaskedCorners:(NSUInteger)mask {
    if (pref.topBottomSplit) mask = 15;
    %orig(mask);
}
%end
%end

static void TPCacheKeyboardPanesFromHost(UIView *host) {
    if (!host) return;
    if (gTPKeyboardFullScreen && gTPPaneTop && gTPPaneBottom &&
        gTPPaneTop.window == host.window && gTPPaneBottom.window == host.window) {
        gTPPaneHost = host;
        return;
    }
    NSMutableArray *arr = [NSMutableArray array];
    id vc = gTPKeyboardSwitcherVC;
    if (vc) {
        SEL sel = NSSelectorFromString(@"visibleItemContainers");
        if ([vc respondsToSelector:sel]) {
            id dict = ((id (*)(id, SEL))objc_msgSend)(vc, sel);
            if ([dict isKindOfClass:[NSDictionary class]]) {
                for (id value in [dict allValues]) {
                    if (![value isKindOfClass:[UIView class]]) continue;
                    UIView *vv = (UIView *)value;
                    if (!vv.superview || vv.window != host.window) continue;
                    [arr addObject:vv];
                }
            }
        }
    }
    if (arr.count < 2) {
        [arr removeAllObjects];
        NSMutableArray *stack = [NSMutableArray arrayWithObject:host];
        NSUInteger guard = 0;
        while (stack.count && guard++ < 4000) {
            UIView *v = stack.lastObject; [stack removeLastObject];
            for (UIView *sub in v.subviews) {
                NSString *cn = NSStringFromClass([sub class]);
                if ([cn rangeOfString:@"ItemContainer"].location != NSNotFound) {
                    if (sub.window == host.window && sub.superview) [arr addObject:sub];
                } else [stack addObject:sub];
            }
        }
    }
    if (arr.count < 2) return;
    [arr sortUsingComparator:^NSComparisonResult(UIView *a, UIView *b) {
        CGRect ar = [host convertRect:a.frame fromView:a.superview];
        CGRect br = [host convertRect:b.frame fromView:b.superview];
        if (ar.origin.y < br.origin.y) return NSOrderedAscending;
        if (ar.origin.y > br.origin.y) return NSOrderedDescending;
        return NSOrderedSame;
    }];
    gTPPaneTop = arr[0]; gTPPaneBottom = arr[arr.count - 1]; gTPPaneHost = host;
}

static BOOL TPViewContainsKeyboardHost(UIView *root) {
    if (!root || root.hidden) return NO;
    Class hostClass = NSClassFromString(@"_UIKeyboardLayerHostView");
    if (!hostClass) return NO;
    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:root];
    NSUInteger budget = 1024;
    while (queue.count && budget--) {
        UIView *view = queue.firstObject;
        [queue removeObjectAtIndex:0];
        if (view != root && !view.hidden && [view isKindOfClass:hostClass]) return YES;
        if (view.hidden) continue;
        for (UIView *child in view.subviews) [queue addObject:child];
    }
    return NO;
}

// SpringBoard 自己知道哪个 appLayout 拿到了键盘焦点，比自己猜靠谱。
static id TPKeyboardSceneForPane(NSInteger pane);
static NSString *TPMsgStr(id obj, NSString *selName);

// 前台 app 才是拿到键盘的那个 —— 比“猜哪个窗”靠谱得多
static NSString *TPFrontmostBundleID(void) {
    @try {
        id app = [UIApplication sharedApplication];
        SEL sel = NSSelectorFromString(@"_accessibilityFrontMostApplication");
        if ([app respondsToSelector:sel]) {
            id front = ((id (*)(id, SEL))objc_msgSend)(app, sel);
            if (front) {
                NSString *bid = TPMsgStr(front, @"bundleIdentifier") ?: TPMsgStr(front, @"applicationBundleIdentifier");
                if (bid.length) return bid;
            }
        }
    } @catch (__unused NSException *e) {}
    return nil;
}

static NSString *TPBundleIDForScene(id scene) {
    if (!scene) return nil;
    id proc = [scene respondsToSelector:NSSelectorFromString(@"clientProcess")]
        ? ((id (*)(id, SEL))objc_msgSend)(scene, NSSelectorFromString(@"clientProcess")) : nil;
    NSString *bid = TPMsgStr(proc, @"bundleIdentifier");
    if (bid.length) return bid;
    NSString *sid = TPMsgStr(scene, @"identifier");
    if (!sid.length) return nil;
    NSRange r = [sid rangeOfString:@"-default"];
    if (r.location != NSNotFound) return [sid substringToIndex:r.location];
    r = [sid rangeOfString:@":"];
    if (r.location != NSNotFound) return [sid substringToIndex:r.location];
    return sid;
}

static NSInteger TPKeyboardPaneForFrontmostApp(void) {
    NSString *front = TPFrontmostBundleID();
    if (!front.length) return -1;
    for (NSInteger pane = 0; pane <= 1; pane++) {
        NSString *bid = TPBundleIDForScene(TPKeyboardSceneForPane(pane));
        if (bid.length && [bid isEqualToString:front]) {
            StagePadLog(@"topBottom keyboard pane from front app=%ld bundle=%@", (long)pane, front);
            return pane;
        }
    }
    StagePadLog(@"topBottom keyboard front app %@ not found in panes", front);
    return -1;
}

static NSInteger TPKeyboardResolvePane(void) {
    // 用户刚点过的窗最可信：键盘就是由那次点击带出来的。
    if (gTPLastTouchedAt > 0.0 && (CACurrentMediaTime() - gTPLastTouchedAt) <= 10.0) {
        StagePadLog(@"topBottom keyboard pane from touch=%ld age=%.1f", (long)gTPLastTouchedPane, CACurrentMediaTime() - gTPLastTouchedAt);
        return gTPLastTouchedPane;
    }
    id vc = gTPKeyboardSwitcherVC;
    SEL kbSel = NSSelectorFromString(@"keyboardFocusedAppLayout");
    if (vc && [vc respondsToSelector:kbSel]) {
        @try {
            id kbLayout = ((id (*)(id, SEL))objc_msgSend)(vc, kbSel);
            if (kbLayout) {
                id kbItem = nil;
                SEL itemsSel = NSSelectorFromString(@"allItems");
                if ([kbLayout respondsToSelector:itemsSel]) {
                    id arr = ((id (*)(id, SEL))objc_msgSend)(kbLayout, itemsSel);
                    if ([arr isKindOfClass:[NSArray class]] && [(NSArray *)arr count]) kbItem = [(NSArray *)arr firstObject];
                }
                SEL bidSel = NSSelectorFromString(@"bundleIdentifier");
                NSString *kbBundle = (kbItem && [kbItem respondsToSelector:bidSel])
                    ? ((id (*)(id, SEL))objc_msgSend)(kbItem, bidSel) : nil;
                if (![kbBundle isKindOfClass:[NSString class]]) kbBundle = nil;
                StagePadLog(@"topBottom kbFocusedAppLayout class=%@ bundle=%@ r1=%@ r2=%@",
                    NSStringFromClass([kbLayout class]), kbBundle ?: @"nil",
                    gTPRoleBundleID1 ?: @"nil", gTPRoleBundleID2 ?: @"nil");
                if (kbBundle.length) {
                    if ([kbBundle isEqualToString:gTPRoleBundleID1]) { StagePadLog(@"topBottom keyboard pane from kbFocus=0"); return 0; }
                    if ([kbBundle isEqualToString:gTPRoleBundleID2]) { StagePadLog(@"topBottom keyboard pane from kbFocus=1"); return 1; }
                }
            }
        } @catch (__unused NSException *e) {}
    }
    if (gTPFocusedRole == 1) return 0;
    if (gTPFocusedRole == 2) return 1;
    return gTPLastTouchedPane;
}

static NSInteger TPKeyboardOwningPane(void) {
    BOOL topOwns = TPViewContainsKeyboardHost(gTPPaneTop);
    BOOL bottomOwns = TPViewContainsKeyboardHost(gTPPaneBottom);
    if (topOwns != bottomOwns) return topOwns ? 0 : 1;
    return -1;
}

static void TPFitContainerContent(UIView *container) {
    if (!container) return;
    @try {
        SEL pvSel = NSSelectorFromString(@"_pageView");
        SEL pfSel = NSSelectorFromString(@"_frameForPageView");
        if (![container respondsToSelector:pvSel]) return;
        id pageView = ((id (*)(id, SEL))objc_msgSend)(container, pvSel);
        if (![pageView isKindOfClass:[UIView class]]) return;
        CGRect target = container.bounds;
        if ([container respondsToSelector:pfSel]) {
            CGRect pf = ((CGRect (*)(id, SEL))objc_msgSend)(container, pfSel);
            if (pf.size.width > 1.0 && pf.size.height > 1.0) target = pf;
        }
        UIView *page = (UIView *)pageView;
        if (!CGRectEqualToRect(page.frame, target)) [page setFrame:target];
        SEL cvSel = NSSelectorFromString(@"contentView");
        if ([page respondsToSelector:cvSel]) {
            id cv = ((id (*)(id, SEL))objc_msgSend)(page, cvSel);
            if ([cv isKindOfClass:[UIView class]]) {
                UIView *content = (UIView *)cv;
                if (!CGRectEqualToRect(content.frame, page.bounds)) [content setFrame:page.bounds];
            }
        }
        StagePadLog(@"topBottom fit content container=%@ page=%@", NSStringFromCGRect(container.bounds), NSStringFromCGRect(page.frame));
        TPSchedulePaneStatusBarFix();
    } @catch (__unused NSException *e) {}
}

static NSMutableDictionary *gTPKeyboardSceneFrames = nil;   // bundleID -> NSValue(original frame)

static NSString *TPMsgStr(id obj, NSString *selName) {
    if (!obj) return nil;
    SEL sel = NSSelectorFromString(selName);
    if (![obj respondsToSelector:sel]) return nil;
    id v = ((id (*)(id, SEL))objc_msgSend)(obj, sel);
    return [v isKindOfClass:[NSString class]] ? (NSString *)v : nil;
}


static id TPKeyboardSceneInView(UIView *root, NSString *bundleID) {
    if (!root) return nil;
    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:root];
    NSUInteger budget = 800;
    while (queue.count && budget--) {
        UIView *v = queue.firstObject;
        [queue removeObjectAtIndex:0];
        id handle = nil;
        for (NSString *selName in @[@"sceneHandle", @"_sceneHandle", @"sceneHandleIfExists"]) {
            if ([v respondsToSelector:NSSelectorFromString(selName)]) {
                handle = ((id (*)(id, SEL))objc_msgSend)(v, NSSelectorFromString(selName));
                if (handle) break;
            }
        }
        if (handle) {
            for (NSString *selName in @[@"scene", @"_scene", @"sceneIfExists"]) {
                if ([handle respondsToSelector:NSSelectorFromString(selName)]) {
                    id sc = ((id (*)(id, SEL))objc_msgSend)(handle, NSSelectorFromString(selName));
                    if (sc) {
                        id proc = [sc respondsToSelector:NSSelectorFromString(@"clientProcess")]
                            ? ((id (*)(id, SEL))objc_msgSend)(sc, NSSelectorFromString(@"clientProcess")) : nil;
                        if (!bundleID.length) return sc;
                        NSString *cb = TPMsgStr(proc, @"bundleIdentifier") ?: TPMsgStr(sc, @"identifier");
                        if (cb.length && ([cb isEqualToString:bundleID] || [cb hasPrefix:bundleID])) return sc;
                    }
                }
            }
        }
        for (UIView *child in v.subviews) [queue addObject:child];
    }
    return nil;
}


static BOOL TPKeyboardPushFrameToScene(id scene, CGRect frame) {
    if (!scene) return NO;
    @try {
        SEL settingsSel = NSSelectorFromString(@"settings");
        SEL updateSel = NSSelectorFromString(@"updateSettings:withTransitionContext:completion:");
        if (![scene respondsToSelector:settingsSel] || ![scene respondsToSelector:updateSel]) return NO;
        id settings = [((id (*)(id, SEL))objc_msgSend)(scene, settingsSel) mutableCopy];
        if (!settings) return NO;
        ((void (*)(id, SEL, CGRect))objc_msgSend)(settings, NSSelectorFromString(@"setFrame:"), frame);
        ((void (*)(id, SEL, id, id, id))objc_msgSend)(scene, updateSel, settings, nil, nil);
        return YES;
    } @catch (__unused NSException *e) { return NO; }
}




static id TPKeyboardSceneForPane(NSInteger pane) {
    UIView *v = (pane == 0) ? gTPPaneTop : gTPPaneBottom;
    return TPKeyboardSceneInView(v, nil);
}

static void TPKeyboardApplySceneFrames(BOOL full) {
    if (!gTPKeyboardSceneFrames) gTPKeyboardSceneFrames = [NSMutableDictionary dictionary];
    CGRect screen = UIScreen.mainScreen.bounds;
    CGRect target = CGRectMake(0.0, 0.0, screen.size.width, screen.size.height);
    SEL settingsSel = NSSelectorFromString(@"settings");
    SEL frameSel = NSSelectorFromString(@"frame");
    for (NSInteger pane = 0; pane <= 1; pane++) {
        id scene = TPKeyboardSceneForPane(pane);
        if (!scene) continue;
        NSString *key = TPMsgStr(scene, @"identifier");
        if (!key.length) key = [NSString stringWithFormat:@"pane%ld", (long)pane];
        CGRect current = CGRectZero;
        BOOL haveCurrent = NO;
        @try {
            id settings = [scene respondsToSelector:settingsSel] ? ((id (*)(id, SEL))objc_msgSend)(scene, settingsSel) : nil;
            if (settings && [settings respondsToSelector:frameSel]) {
                current = ((CGRect (*)(id, SEL))objc_msgSend)(settings, frameSel);
                haveCurrent = current.size.width > 1.0 && current.size.height > 1.0;
            }
        } @catch (__unused NSException *e) {}
        BOOL focused = (pane == gTPKeyboardPane);
        if (full && focused) {
            if (haveCurrent && !gTPKeyboardSceneFrames[key]) gTPKeyboardSceneFrames[key] = [NSValue valueWithCGRect:current];
            if (!haveCurrent || !CGRectEqualToRect(current, target)) {
                BOOL ok = TPKeyboardPushFrameToScene(scene, target);
                StagePadLog(@"topBottom scene %@ pane=%ld push full ok=%d from=%@", key, (long)pane, ok, NSStringFromCGRect(current));
            }
        } else {
            // 非焦点窗（或键盘已收起）：把它之前被撑大的场景还原回去
            NSValue *saved = gTPKeyboardSceneFrames[key];
            if (saved) {
                if (haveCurrent && !CGRectEqualToRect(current, saved.CGRectValue)) {
                    BOOL ok = TPKeyboardPushFrameToScene(scene, saved.CGRectValue);
                    StagePadLog(@"topBottom scene %@ pane=%ld restore ok=%d to=%@", key, (long)pane, ok, NSStringFromCGRect(saved.CGRectValue));
                }
                if (!full) [gTPKeyboardSceneFrames removeObjectForKey:key];
            }
        }
    }
}

static CGRect gTPKeyboardSavedFocusedFrame = {0};
static BOOL gTPKeyboardSavedFrameValid = NO;

static NSMutableArray *gTPClipViews = nil;
static NSMutableDictionary *gTPClipOrig = nil;

static void TPKeyboardClipWalk(UIView *start, BOOL disable) {
    if (!gTPClipViews) { gTPClipViews = [NSMutableArray array]; gTPClipOrig = [NSMutableDictionary dictionary]; }
    if (disable) {
        [gTPClipViews removeAllObjects];
        [gTPClipOrig removeAllObjects];
        for (UIView *v = start; v; v = v.superview) {
            NSString *key = [NSString stringWithFormat:@"%p", v];
            gTPClipOrig[key] = @(v.clipsToBounds);
            [gTPClipViews addObject:v];
            v.clipsToBounds = NO;
            v.layer.masksToBounds = NO;
        }
        StagePadLog(@"topBottom keyboard clip off depth=%lu", (unsigned long)gTPClipViews.count);
    } else {
        for (UIView *v in gTPClipViews) {
            NSNumber *orig = gTPClipOrig[[NSString stringWithFormat:@"%p", v]];
            if (orig) v.clipsToBounds = orig.boolValue;
        }
        if (gTPClipViews.count) StagePadLog(@"topBottom keyboard clip restored depth=%lu", (unsigned long)gTPClipViews.count);
        [gTPClipViews removeAllObjects];
        [gTPClipOrig removeAllObjects];
    }
}

static void TPKeyboardApplyFullScreen(BOOL full) {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ TPKeyboardApplyFullScreen(full); });
        return;
    }
    UIView *host = gTPPaneHost;
    if (!host) return;
    if (!gTPPaneTop || !gTPPaneBottom) TPCacheKeyboardPanesFromHost(host);
    if (!gTPPaneTop || !gTPPaneBottom) return;
    UIView *focused = (gTPKeyboardPane == 0) ? gTPPaneTop : gTPPaneBottom;
    UIView *other = (gTPKeyboardPane == 0) ? gTPPaneBottom : gTPPaneTop;
    if (!focused || !other || !focused.superview) return;
    gTPTopBottomActiveUntil = 0.0;
    @try {
        gTPPaneTop.hidden = NO;
        gTPPaneBottom.hidden = NO;
        // 绝不能隐藏另一窗：台前调度会把被隐藏的窗口挪到屏幕外（日志里 x=-478），
        // 键盘收起后它不会自己回来，用户看到的就是一块黑屏。只靠层级压住它。
        other.hidden = NO;
        focused.hidden = NO;
        if (full) {
            if (!gTPKeyboardSavedFrameValid) {
                gTPKeyboardSavedFocusedFrame = focused.frame;
                gTPKeyboardSavedFrameValid = YES;
            }
            [focused.superview bringSubviewToFront:focused];
            TPKeyboardClipWalk(focused, YES);
            TPFitContainerContent(focused);
            [focused setNeedsLayout];
        } else {
            TPKeyboardClipWalk(nil, NO);
            gTPKeyboardSavedFrameValid = NO;
            [focused setNeedsLayout];
        }
        [focused setNeedsLayout];
        [focused.superview setNeedsLayout];
        [host setNeedsLayout];
    } @catch (__unused NSException *e) {}
    NSInteger focusedZ = (focused.superview) ? (NSInteger)[focused.superview.subviews indexOfObject:focused] : -1;
    NSInteger otherZ = (other.superview) ? (NSInteger)[other.superview.subviews indexOfObject:other] : -1;
    StagePadLog(@"topBottom keyboard fullscreen=%d pane=%ld ratio=%.3f hiddenOther=%d zFocused=%ld zOther=%ld", full, (long)gTPKeyboardPane, gTPTopBottomRatio, other.hidden, (long)focusedZ, (long)otherZ);
}

// R586 keyboard evidence: notifications are hints; SCREENServer is the
// source of truth. Never promote on WillShow alone or restore on WillHide alone.
typedef void *(*TPKeyboardScreenServerPortFunction)(void);
static id gTPKeyboardScreenServer = nil;
static BOOL gTPKeyboardScreenServerResolved = NO;
static NSTimer *gTPKeyboardProbeTimer = nil;
static NSUInteger gTPKeyboardShowSamples = 0;
static NSUInteger gTPKeyboardAbsentSamples = 0;
static BOOL gTPKeyboardPendingShow = NO;
static BOOL gTPKeyboardTerminalShowSeen = NO;
static BOOL gTPKeyboardTerminalHideSeen = NO;
static CGFloat gTPKeyboardLastFrameVisibleHeight = 0.0;

static BOOL TPKeyboardReadCGRect(id object, SEL selector, CGRect *outRect) {
    if (!object || ![object respondsToSelector:selector]) return NO;
    NSMethodSignature *sig = [object methodSignatureForSelector:selector];
    if (!sig || sig.numberOfArguments != 2) return NO;
    const char *type = sig.methodReturnType;
    while (*type && strchr("rnNoORV", *type)) type++;
    NSInvocation *inv = [NSInvocation invocationWithMethodSignature:sig];
    inv.target = object; inv.selector = selector; [inv invoke];
    if (strcmp(type, @encode(CGRect)) == 0 && sig.methodReturnLength == sizeof(CGRect)) {
        [inv getReturnValue:outRect];
    } else if (*type == '@' && sig.methodReturnLength == sizeof(id)) {
        __unsafe_unretained id value = nil; [inv getReturnValue:&value];
        if (![value isKindOfClass:NSValue.class] || strcmp([value objCType], @encode(CGRect)) != 0) return NO;
        *outRect = [value CGRectValue];
    } else return NO;
    return isfinite(outRect->origin.x) && isfinite(outRect->origin.y) && isfinite(outRect->size.width) && isfinite(outRect->size.height);
}

static BOOL TPKeyboardReadNumber(id object, SEL selector, CGFloat *outValue) {
    if (!object || ![object respondsToSelector:selector]) return NO;
    NSMethodSignature *sig = [object methodSignatureForSelector:selector];
    if (!sig || sig.numberOfArguments != 2 || sig.methodReturnLength > sizeof(double)) return NO;
    const char *type = sig.methodReturnType;
    while (*type && strchr("rnNoORV", *type)) type++;
    union { signed char c; unsigned char C; short s; unsigned short S; int i; unsigned int I; long l; unsigned long L; long long q; unsigned long long Q; float f; double d; BOOL B; } val = {0};
    if (!*type || !strchr("cCsSiIlLqQfdB", *type)) return NO;
    NSInvocation *inv = [NSInvocation invocationWithMethodSignature:sig];
    inv.target = object; inv.selector = selector; [inv invoke]; [inv getReturnValue:&val];
    switch (*type) {
        case 'c': *outValue = val.c; break; case 'C': *outValue = val.C; break;
        case 's': *outValue = val.s; break; case 'S': *outValue = val.S; break;
        case 'i': *outValue = val.i; break; case 'I': *outValue = val.I; break;
        case 'l': *outValue = val.l; break; case 'L': *outValue = val.L; break;
        case 'q': *outValue = val.q; break; case 'Q': *outValue = val.Q; break;
        case 'f': *outValue = val.f; break; case 'd': *outValue = val.d; break;
        case 'B': *outValue = val.B; break; default: return NO;
    }
    return isfinite(*outValue);
}

static BOOL TPKeyboardReturnTypeMatches(NSMethodSignature *sig, const char *expected) {
    if (!sig || sig.numberOfArguments != 2) return NO;
    const char *type = sig.methodReturnType;
    while (*type && strchr("rnNoORV", *type)) type++;
    return strcmp(type, expected) == 0;
}

// UIKit's remote-keyboard arbiter reports keyboards belonging to other scenes
// too. This is the primary visibility signal; SCREENServer remains a fallback.
static CGFloat TPKeyboardRemoteHeight(void) {
    static int availability = -1;
    static Class remoteClass = Nil;
    static Class stateClass = Nil;
    static SEL sharedSel, currentSel, onScreenSel, positionSel;
    if (availability < 0) {
        remoteClass = NSClassFromString(@"_UIRemoteKeyboards");
        stateClass = NSClassFromString(@"_UIKeyboardChangedInformation");
        sharedSel = NSSelectorFromString(@"sharedRemoteKeyboards");
        currentSel = NSSelectorFromString(@"currentState");
        onScreenSel = NSSelectorFromString(@"keyboardOnScreen");
        positionSel = NSSelectorFromString(@"keyboardPosition");
        NSMethodSignature *sharedSig = remoteClass ? [remoteClass methodSignatureForSelector:sharedSel] : nil;
        NSMethodSignature *currentSig = remoteClass ? [remoteClass instanceMethodSignatureForSelector:currentSel] : nil;
        NSMethodSignature *onSig = stateClass ? [stateClass instanceMethodSignatureForSelector:onScreenSel] : nil;
        NSMethodSignature *positionSig = stateClass ? [stateClass instanceMethodSignatureForSelector:positionSel] : nil;
        availability = remoteClass && stateClass &&
            TPKeyboardReturnTypeMatches(sharedSig, @encode(id)) &&
            TPKeyboardReturnTypeMatches(currentSig, @encode(id)) &&
            TPKeyboardReturnTypeMatches(onSig, @encode(BOOL)) &&
            TPKeyboardReturnTypeMatches(positionSig, @encode(CGRect));
        StagePadLog(@"topBottom keyboard remoteState available=%d", availability);
    }
    if (!availability) return -1.0;
    @try {
        id shared = ((id (*)(id, SEL))objc_msgSend)((id)remoteClass, sharedSel);
        id state = shared ? ((id (*)(id, SEL))objc_msgSend)(shared, currentSel) : nil;
        if (!state || ![state isKindOfClass:stateClass]) return -1.0;
        CGFloat onScreen = 0.0;
        if (!TPKeyboardReadNumber(state, onScreenSel, &onScreen)) return -1.0;
        if (onScreen < 0.5) return 0.0;
        CGRect frame = CGRectZero;
        if (!TPKeyboardReadCGRect(state, positionSel, &frame)) return -1.0;
        UIScreen *screen = UIScreen.mainScreen;
        CGRect converted = [screen.fixedCoordinateSpace convertRect:frame toCoordinateSpace:screen.coordinateSpace];
        CGRect visible = CGRectIntersection(converted, screen.bounds);
        return CGRectIsNull(visible) ? 0.0 : CGRectGetHeight(visible);
    } @catch (__unused NSException *e) { return -1.0; }
}

static CGFloat TPKeyboardWindowServerHeight(void) {
    CGFloat remoteHeight = TPKeyboardRemoteHeight();
    if (remoteHeight >= 0.0) return remoteHeight;
    if (!gTPKeyboardScreenServerResolved) {
        gTPKeyboardScreenServerResolved = YES;
        @try {
            void *symbol = dlsym(RTLD_DEFAULT, "SCREENServerPort");
            if (!symbol) symbol = dlsym(RTLD_DEFAULT, "_SCREENServerPort");
            Class cls = NSClassFromString(@"SCREENServer");
            if (symbol && cls) {
                TPKeyboardScreenServerPortFunction portFn = (TPKeyboardScreenServerPortFunction)symbol;
                void *port = portFn();
                SEL initSel = NSSelectorFromString(@"initWithPort:");
                if (port && [cls instancesRespondToSelector:initSel]) {
                    NSMethodSignature *sig = [cls instanceMethodSignatureForSelector:initSel];
                    NSInvocation *inv = [NSInvocation invocationWithMethodSignature:sig];
                    id target = [cls alloc];
                    inv.target = target; inv.selector = initSel; [inv setArgument:&port atIndex:2]; [inv invoke];
                    __unsafe_unretained id result = nil; [inv getReturnValue:&result];
                    if (result) gTPKeyboardScreenServer = result;
                }
            }
        } @catch (__unused NSException *e) { gTPKeyboardScreenServer = nil; }
        StagePadLog(@"topBottom keyboard ScreenServer probe=%d", gTPKeyboardScreenServer != nil);
    }
    id server = gTPKeyboardScreenServer;
    SEL allSel = NSSelectorFromString(@"allWindows");
    if (!server || ![server respondsToSelector:allSel]) return -1.0;
    NSArray *windows = nil;
    @try { windows = ((id (*)(id, SEL))objc_msgSend)(server, allSel); }
    @catch (__unused NSException *e) { return -1.0; }
    if (![windows isKindOfClass:NSArray.class]) return -1.0;
    CGFloat maxHeight = 0, screenH = UIScreen.mainScreen.bounds.size.height;
    SEL boundsSel = NSSelectorFromString(@"bounds");
    SEL layerSel = NSSelectorFromString(@"layer");
    SEL ownerSel = NSSelectorFromString(@"windowOwnerName");
    NSUInteger readable = 0, unreadable = 0;
    @try {
        for (id window in windows) {
            CGRect b = CGRectZero;
            if (!TPKeyboardReadCGRect(window, boundsSel, &b)) { unreadable++; continue; }
            readable++;
            CGFloat w = CGRectGetWidth(b), h = CGRectGetHeight(b);
            if (w < 200 || h < 60 || h > screenH * 0.60) continue;
            CGFloat layer = 0;
            if (!TPKeyboardReadNumber(window, layerSel, &layer)) { unreadable++; continue; }
            BOOL keyboardOwner = NO;
            if ([window respondsToSelector:ownerSel]) {
                id owner = ((id (*)(id, SEL))objc_msgSend)(window, ownerSel);
                if ([owner isKindOfClass:NSString.class]) keyboardOwner = [(NSString *)owner rangeOfString:@"Keyboard" options:NSCaseInsensitiveSearch].location != NSNotFound;
            }
            if ((keyboardOwner && layer >= 100) || (layer >= 2000 && h >= 150)) maxHeight = MAX(maxHeight, h);
        }
    } @catch (__unused NSException *e) { return -1.0; }
    if (maxHeight <= 0 && windows.count > 0 && (readable == 0 || unreadable > 0)) return -1.0;
    return maxHeight;
}

static CGFloat TPKeyboardVisibleFrameHeight(CGRect frame) {
    if (!isfinite(frame.origin.x) || !isfinite(frame.origin.y) || !isfinite(frame.size.width) || !isfinite(frame.size.height) || frame.size.width <= 0 || frame.size.height <= 0) return 0;
    CGRect visible = CGRectIntersection(frame, UIScreen.mainScreen.bounds);
    return CGRectIsNull(visible) ? 0 : CGRectGetHeight(visible);
}

static void TPKeyboardProbeTick(void);
static void TPKeyboardEnsureProbe(void) {
    if (gTPKeyboardProbeTimer) return;
    gTPKeyboardProbeTimer = [NSTimer timerWithTimeInterval:0.25 repeats:YES block:^(__unused NSTimer *timer) { TPKeyboardProbeTick(); }];
    [[NSRunLoop mainRunLoop] addTimer:gTPKeyboardProbeTimer forMode:NSRunLoopCommonModes];
}
static void TPKeyboardStopProbe(void) {
    [gTPKeyboardProbeTimer invalidate]; gTPKeyboardProbeTimer = nil;
}

static void TPKeyboardRestoreNow(void) {
    if (!gTPKeyboardFullScreen) return;
    gTPKeyboardFullScreen = NO;
    if (gTPRatioBeforeKeyboard >= 0.05 && gTPRatioBeforeKeyboard <= 0.95) gTPTopBottomRatio = gTPRatioBeforeKeyboard;
    TPKeyboardApplyFullScreen(NO);
    TPKeyboardApplySceneFrames(NO);
    StagePadLog(@"topBottom keyboard R586 confirmed-absent restore ratio=%.3f", gTPTopBottomRatio);
    gTPKeyboardPendingShow = NO; gTPKeyboardTerminalShowSeen = NO; gTPKeyboardTerminalHideSeen = NO;
    gTPKeyboardOwnerConfirmed = NO; gTPKeyboardShowSamples = 0; gTPKeyboardAbsentSamples = 0;
    TPKeyboardStopProbe();
}

static void TPKeyboardPromoteIfConfirmed(void) {
    if (gTPKeyboardFullScreen || !pref.topBottomSplit) return;
    if (gTPPaneHost) TPCacheKeyboardPanesFromHost(gTPPaneHost);
    NSInteger actualOwner = TPKeyboardOwningPane();
    gTPKeyboardOwnerConfirmed = (actualOwner >= 0);
    NSInteger selected = actualOwner;
    if (selected < 0) selected = TPKeyboardPaneForFrontmostApp();
    if (selected < 0) selected = TPKeyboardResolvePane();
    gTPKeyboardPane = selected;
    StagePadLog(@"topBottom keyboard owner top=%d bottom=%d confirmed=%d focusedRole=%ld selected=%ld touched=%ld",
        TPViewContainsKeyboardHost(gTPPaneTop), TPViewContainsKeyboardHost(gTPPaneBottom), gTPKeyboardOwnerConfirmed,
        (long)gTPFocusedRole, (long)gTPKeyboardPane, (long)gTPLastTouchedPane);
    gTPRatioBeforeKeyboard = gTPTopBottomRatio;
    gTPKeyboardFullScreen = YES;
    gTPKeyboardAbsentSamples = 0;
    TPKeyboardApplyFullScreen(YES);
    TPKeyboardApplySceneFrames(YES);
    StagePadLog(@"topBottom keyboard R586 confirmed-visible pane=%ld ratio=%.3f", (long)gTPKeyboardPane, gTPTopBottomRatio);
}

static void TPKeyboardProbeTick(void) {
    if (!pref.topBottomSplit) { TPKeyboardStopProbe(); return; }
    CGFloat height = TPKeyboardWindowServerHeight();
    if (height >= 0) {
        if (height > 60) {
            if (gTPKeyboardFullScreen && gTPKeyboardSceneFrames.count) {
                static CFTimeInterval lastScenePush = 0.0;
                if (CACurrentMediaTime() - lastScenePush >= 1.0) { lastScenePush = CACurrentMediaTime(); TPKeyboardApplySceneFrames(YES); }
            }
            gTPKeyboardTerminalHideSeen = NO;
            gTPKeyboardLastHideEventAt = 0.0;
            gTPKeyboardShowSamples = MIN((NSUInteger)2, gTPKeyboardShowSamples + 1);
            gTPKeyboardAbsentSamples = 0;
            if (gTPKeyboardPendingShow && gTPKeyboardShowSamples >= 2) TPKeyboardPromoteIfConfirmed();
        } else {
            gTPKeyboardShowSamples = 0;
            if (gTPKeyboardFullScreen) {
                BOOL terminalHide = gTPKeyboardTerminalHideSeen && gTPKeyboardLastFrameVisibleHeight <= 1.0;
                BOOL quietAfterHide = (CACurrentMediaTime() - gTPKeyboardLastHideEventAt) >= 1.2;
                if (terminalHide && quietAfterHide) {
                    gTPKeyboardAbsentSamples = MIN((NSUInteger)3, gTPKeyboardAbsentSamples + 1);
                    if (gTPKeyboardAbsentSamples >= 3) TPKeyboardRestoreNow();
                } else {
                    gTPKeyboardAbsentSamples = 0;
                }
            } else if (!gTPKeyboardPendingShow) {
                TPKeyboardStopProbe();
            }
        }
        static int probeLog = 0;
        if (probeLog < 60) { probeLog++; StagePadLog(@"topBottom keyboard R586 screenHeight=%.0f showSamples=%lu absentSamples=%lu full=%d terminalHide=%d hideAge=%.2f", height, (unsigned long)gTPKeyboardShowSamples, (unsigned long)gTPKeyboardAbsentSamples, gTPKeyboardFullScreen, gTPKeyboardTerminalHideSeen, gTPKeyboardLastHideEventAt ? CACurrentMediaTime()-gTPKeyboardLastHideEventAt : -1.0); }
        return;
    }
    // R586 fallback when WindowServer is unreadable: use stable terminal frame evidence,
    // never a WillHide or WillShow notification by itself.
    if (gTPKeyboardPendingShow && gTPKeyboardTerminalShowSeen && gTPKeyboardLastFrameVisibleHeight > 40) {
        gTPKeyboardShowSamples = MIN((NSUInteger)2, gTPKeyboardShowSamples + 1);
        if (!gTPKeyboardFullScreen && gTPKeyboardShowSamples >= 2) TPKeyboardPromoteIfConfirmed();
    }
    if (gTPKeyboardFullScreen && gTPKeyboardTerminalHideSeen && gTPKeyboardLastFrameVisibleHeight <= 1 &&
        (CACurrentMediaTime() - gTPKeyboardLastHideEventAt) >= 1.2) {
        gTPKeyboardAbsentSamples = MIN((NSUInteger)3, gTPKeyboardAbsentSamples + 1);
        if (gTPKeyboardAbsentSamples >= 3) TPKeyboardRestoreNow();
    }
}

static void TPKeyboardNotification(NSNotification *note) {
    if (!pref.topBottomSplit) return;
    NSString *name = note.name;
    CGRect frame = CGRectZero; NSValue *v = note.userInfo[UIKeyboardFrameEndUserInfoKey];
    if ([v isKindOfClass:NSValue.class]) frame = v.CGRectValue;
    CGFloat visibleHeight = TPKeyboardVisibleFrameHeight(frame);
    BOOL willHide = [name isEqualToString:UIKeyboardWillHideNotification];
    BOOL didHide = [name isEqualToString:UIKeyboardDidHideNotification];
    BOOL didShow = [name isEqualToString:UIKeyboardDidShowNotification];
    BOOL didChange = [name isEqualToString:UIKeyboardDidChangeFrameNotification];
    BOOL showEvent = [name isEqualToString:UIKeyboardWillShowNotification] || [name isEqualToString:UIKeyboardWillChangeFrameNotification] || didShow || didChange;
    if (showEvent && visibleHeight > 40 && !willHide && !didHide) {
        gTPKeyboardPendingShow = YES;
        gTPKeyboardTerminalShowSeen |= didShow || didChange;
        gTPKeyboardTerminalHideSeen = NO;
        gTPKeyboardLastFrameVisibleHeight = visibleHeight;
        gTPKeyboardLastVisibleEventAt = CACurrentMediaTime();
        gTPKeyboardLastHideEventAt = 0.0;
        gTPKeyboardAbsentSamples = 0;
        if (didShow || didChange) gTPKeyboardShowSamples = MAX((NSUInteger)1, gTPKeyboardShowSamples);
    } else if (didHide || (didChange && visibleHeight <= 1)) {
        gTPKeyboardTerminalHideSeen = YES;
        gTPKeyboardLastFrameVisibleHeight = visibleHeight;
        gTPKeyboardLastHideEventAt = CACurrentMediaTime();
        gTPKeyboardPendingShow = NO;
        gTPKeyboardShowSamples = 0;
    } else if (willHide) {
        // Candidate only. A hide notice can carry stale visible frame; WindowServer decides.
        gTPKeyboardLastFrameVisibleHeight = visibleHeight;
    }
    static int klog = 0;
    if (klog < 120) { klog++; StagePadLog(@"topBottom keyboard event %@ frame=%@ visible=%.0f full=%d", name, NSStringFromCGRect(frame), visibleHeight, gTPKeyboardFullScreen); }
    TPKeyboardEnsureProbe();
    // Poll once immediately for low latency; actual promotion is still evidence-gated.
    TPKeyboardProbeTick();
}

static void TPKeyboardInstall(void) {
    static BOOL installed = NO; if (installed) return; installed = YES;
    NSArray *names = @[UIKeyboardWillShowNotification,UIKeyboardDidShowNotification,UIKeyboardWillChangeFrameNotification,UIKeyboardWillHideNotification,UIKeyboardDidHideNotification,UIKeyboardDidChangeFrameNotification];
    for (NSString *name in names) {
        [[NSNotificationCenter defaultCenter] addObserverForName:name object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification *note) {
            @try { TPKeyboardNotification(note); } @catch (__unused NSException *e) {}
        }];
    }
    StagePadLog(@"topBottom keyboard observer installed");
}

@interface TPTopBottomKeyboardTap : NSObject <UIGestureRecognizerDelegate>
+ (instancetype)shared;
- (void)handleTap:(UITapGestureRecognizer *)g;
@end
@implementation TPTopBottomKeyboardTap
+ (instancetype)shared { static TPTopBottomKeyboardTap *t; static dispatch_once_t once; dispatch_once(&once, ^{ t=[TPTopBottomKeyboardTap new]; }); return t; }
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)g shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)o { return YES; }
- (void)handleTap:(UITapGestureRecognizer *)g {
    UIView *v=g.view; if (!v) return; CGPoint p=[g locationInView:v];
    NSInteger best = -1, bestZ = -1;
    if (gTPPaneTop && gTPPaneTop.superview) {
        CGPoint q=[v convertPoint:p toView:gTPPaneTop.superview];
        if (CGRectContainsPoint(gTPPaneTop.frame,q)) { best=0; bestZ=(NSInteger)[gTPPaneTop.superview.subviews indexOfObject:gTPPaneTop]; }
    }
    if (gTPPaneBottom && gTPPaneBottom.superview) {
        CGPoint q=[v convertPoint:p toView:gTPPaneBottom.superview];
        NSInteger z=(NSInteger)[gTPPaneBottom.superview.subviews indexOfObject:gTPPaneBottom];
        if (CGRectContainsPoint(gTPPaneBottom.frame,q) && z > bestZ) { best=1; }
    }
    if (best >= 0) { gTPLastTouchedPane=best; gTPLastTouchedAt=CACurrentMediaTime(); }
}
@end

static void TPTopBottomLayoutProbe(UIView *host) {
    if (!pref.topBottomSplit || !gTPKeyboardFullScreen || !host) return;
    static CFTimeInterval lastProbe = 0.0;
    CFTimeInterval now = CACurrentMediaTime();
    if (now - lastProbe < 0.5) return;
    lastProbe = now;
    @try {
        TPCacheKeyboardPanesFromHost(host);
        CGRect top = (gTPPaneTop && gTPPaneTop.superview) ? [host convertRect:gTPPaneTop.frame fromView:gTPPaneTop.superview] : CGRectZero;
        CGRect bottom = (gTPPaneBottom && gTPPaneBottom.superview) ? [host convertRect:gTPPaneBottom.frame fromView:gTPPaneBottom.superview] : CGRectZero;
        NSInteger topIndex = (gTPPaneTop && gTPPaneTop.superview) ? (NSInteger)[gTPPaneTop.superview.subviews indexOfObject:gTPPaneTop] : -1;
        NSInteger bottomIndex = (gTPPaneBottom && gTPPaneBottom.superview) ? (NSInteger)[gTPPaneBottom.superview.subviews indexOfObject:gTPPaneBottom] : -1;
        StagePadLog(@"topBottom keyboard probe host=%@ top=%@ bottom=%@ pane=%ld zTop=%ld zBottom=%ld role=%ld",
            NSStringFromCGRect(host.bounds), NSStringFromCGRect(top), NSStringFromCGRect(bottom), (long)gTPKeyboardPane,
            (long)topIndex, (long)bottomIndex, (long)gTPFocusedRole);
    } @catch (__unused NSException *e) {}
}

static void TPAttachKeyboardHost(id vc) {
    if (!vc || ![vc isKindOfClass:[UIViewController class]] || !pref.topBottomSplit) return;
    if (![NSThread isMainThread]) { __weak id w=vc; dispatch_async(dispatch_get_main_queue(), ^{ TPAttachKeyboardHost(w); }); return; }
    UIView *host=((UIViewController *)vc).view; if (!host) return;
    gTPPaneHost=host; gTPKeyboardSwitcherVC=vc; TPCacheKeyboardPanesFromHost(host);
    static void *kTPKBKey=&kTPKBKey;
    if (!objc_getAssociatedObject(vc,kTPKBKey)) {
        UITapGestureRecognizer *tap=[[UITapGestureRecognizer alloc] initWithTarget:[TPTopBottomKeyboardTap shared] action:@selector(handleTap:)];
        tap.delegate=[TPTopBottomKeyboardTap shared]; tap.cancelsTouchesInView=NO;
        [host addGestureRecognizer:tap]; objc_setAssociatedObject(vc,kTPKBKey,tap,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

%group TPTopBottomKeyboardHostHooks
%hook SBFluidSwitcherViewController
- (void)viewDidLayoutSubviews { %orig; TPAttachKeyboardHost(self); TPTopBottomLayoutProbe((UIView *)((id (*)(id, SEL))objc_msgSend)(self, @selector(view))); }
- (void)viewDidAppear:(BOOL)animated { %orig(animated); TPAttachKeyboardHost(self); }
%end
%end

%ctor {
    pref = [TPPrefsObserver new];
    double savedRatio = [[NSUserDefaults standardUserDefaults] doubleForKey:@"TPTopBottomRatio"];
    if (savedRatio >= 0.05 && savedRatio <= 0.95) gTPTopBottomRatio = savedRatio;
    %init;
    StagePadLog(@"ctor topBottomSplit=%d dualMenu=%d windMode=%ld resolved=%ld cc=%d", pref.topBottomSplit, pref.snapTopBottomInStageManager, (long)pref.windowingMode, (long)windowingMode(), isControlCenterStageManagerEnabled());

    if (@available(iOS 18.0, *)) {
        // These private MobileGestalt functions are unsafe to hook on iOS 18.
    } else {
        %init(TPMobileGestaltCopyAnswerHooks);
    }

    if (canInstallStageManagerSwitcherHook()) {
        %init(TPStageManagerSwitcherHook);
    }
    if (canInstallStageManagerCapabilityHooks()) {
        %init(TPStageManagerCapabilityHooks);
    } else {
        Class defaultsCls = objc_getClass("SBAppSwitcherDefaults");
        if (defaultsCls && class_getInstanceMethod(defaultsCls, @selector(medusaMultitaskingEnabled)) && class_getInstanceMethod(defaultsCls, @selector(chamoisWindowingEnabled))) {
            %init(TPStageManagerAppSwitcherDefaultsHooks);
        }
        Class appCls = objc_getClass("SBApplication");
        if (appCls && class_getInstanceMethod(appCls, @selector(isMedusaCapable))) {
            %init(TPStageManagerAppMedusaHooks);
        }
    }
    if (canInstallStageManagerSplitViewModeHook()) {
        %init(TPStageManagerSplitViewModeHooks);
    }
    if (canInstallStageManagerSideHooks()) {
        %init(TPStageManagerSideHooks);
    }
    if (canInstallStageManagerSwitcherTransitionHooks()) {
        %init(TPStageManagerSwitcherTransitionHooks);
    }

    if (objc_getClass("SBDisplayItemLayoutAttributesCalculator")) {
        %init(TPTopBottomCalcHooks);
    }
    if (objc_getClass("SBFluidSwitcherViewController")) {
        %init(TPTopBottomVCFrameHooks);
    }
    if (canInstallStageManagerSwitcherHook()) {
        %init(TPTopBottomCenterFrameHooks);
        %init(TPTopBottomCenterVCHooks);
        %init(TPTopBottomFrameHooks);
    }
    if (objc_getClass("SBSceneResizeGestureSwitcherModifier")) {
        %init(TPTopBottomResizeGestureHooks);
    }
    if (objc_getClass("SBFluidSwitcherGestureManager")) {
        %init(TPTopBottomGestureReceiveHook);
    }
    if (objc_getClass("SBFluidSwitcherItemContainer")) {
        %init(TPTopBottomKeyboardPageHooks);
        %init(TPTopBottomRoundedCornerContentHooks);
    }
    if (objc_getClass("SBFluidSwitcherViewController")) {
        %init(TPTopBottomKeyboardHostHooks);
    }
    TPKeyboardInstall();
    StagePadLog(@"topBottom native resize init ratio=%.3f gestureCls=%d corners=1 keyboard=1", gTPTopBottomRatio, objc_getClass("SBSceneResizeGestureSwitcherModifier") != Nil);

    // Unlock external display support for MDC versions
    void *sbFoundationHandle = dlopen("/System/Library/PrivateFrameworks/SpringBoardFoundation.framework/SpringBoardFoundation", RTLD_GLOBAL);
    // iOS 16.0
    void *extDisplayEnabledFunc = dlsym(sbFoundationHandle, "SBChamoisExternalDisplayControllerIsEnabled");
    if (!extDisplayEnabledFunc) {
        // iOS 16.1.x
        extDisplayEnabledFunc = dlsym(sbFoundationHandle, "SBFIsChamoisExternalDisplayControllerAvailable");
    }
    if (extDisplayEnabledFunc) {
        MSHookFunction((void *)extDisplayEnabledFunc, (void *)hookedExtDisplayEnabledFunc, NULL);
    }

}
