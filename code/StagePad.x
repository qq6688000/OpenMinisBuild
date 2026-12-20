#import <Foundation/Foundation.h>
#import "MobileGestalt.h"
#import <objc/runtime.h>
#import <objc/message.h>
#import "SpringBoard.h"
#import "TPPrefsObserver.h"
#import "UIKitPrivate.h"

#include <assert.h>
#include <dlfcn.h>
#include <stdbool.h>
#include <unistd.h>
#include <dispatch/dispatch.h>
#include <stdarg.h>

// #define DEBUG_LOG_IDIOM
#ifdef DEBUG_LOG_IDIOM
@interface NSThread(private)
+ (NSString *)ams_symbolicatedCallStackSymbols;
@end
#endif

static TPPrefsObserver* pref;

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
    if (pref.topBottomSplit) {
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

static BOOL preferTopBottomSplit(void) {
    return pref && pref.topBottomSplit;
}

// Top/bottom two-window stage: when exactly two windows share a stage,
// stack them vertically and give each one half the stage height.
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
    static int wmsLog = 0;
    if (wmsLog < 12) { wmsLog++; StagePadLog(@"windowManagementStyle pref.mode=%ld topBottom=%d", (long)pref.windowingMode, pref.topBottomSplit); }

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
    if (pref.topBottomSplit) return NO;
    return %orig;
}
- (void)setChamoisWindowingUIEnabled:(BOOL)enabled {
    if (pref.topBottomSplit) enabled = NO;
    %orig(enabled);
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

static BOOL TPIsSplitLayout(id layout) {
    if (!layout) return NO;
    SEL sel = NSSelectorFromString(@"isSplitConfiguration");
    if (![layout respondsToSelector:sel]) return NO;
    return ((BOOL (*)(id, SEL))objc_msgSend)(layout, sel);
}

static int gTPTopBottomLogCount = 0;

// Idempotent: always returns the top (role 1) or bottom (role 2) half of the container,
// regardless of how many hook layers call it in a chain.
static CGFloat gTPTopBottomRatio = 0.5;
static BOOL gTPKeyboardFullScreen = NO;
static NSInteger gTPKeyboardPane = 0;          // 0 = top pane, 1 = bottom pane
static CGFloat gTPRatioBeforeKeyboard = 0.5;
static NSInteger gTPLastTouchedPane = 0;

static CGRect TPTopBottomHalfFrame(NSInteger role, CGRect bounds, const char *tag) {
    if (!preferTopBottomSplit()) return CGRectZero;
    BOOL rolePrimary = (role == 1);
    BOOL roleSide = (role == 2);
    if (!rolePrimary && !roleSide) return CGRectZero;
    CGFloat W = bounds.size.width > 0 ? bounds.size.width : [UIScreen mainScreen].bounds.size.width;
    CGFloat H = bounds.size.height > 0 ? bounds.size.height : [UIScreen mainScreen].bounds.size.height;
    if (W <= 1.0 || H <= 1.0) return CGRectZero;
    if (gTPKeyboardFullScreen) {
        BOOL focusedIsPrimary = (gTPKeyboardPane == 0);
        if (focusedIsPrimary == rolePrimary) return CGRectMake(0.0, 0.0, W, H);
        return CGRectMake(0.0, H + 12.0, W, 44.0);
    }
    CGFloat g = 8.0;
    CGFloat totalH = H - g;
    CGFloat ratio = gTPTopBottomRatio;
    if (ratio < 0.20) ratio = 0.20;
    if (ratio > 0.80) ratio = 0.80;
    CGFloat topH = floor(totalH * ratio);
    if (topH < 60.0) topH = 60.0;
    if (totalH - topH < 60.0) topH = totalH - 60.0;
    CGFloat outH = rolePrimary ? topH : (totalH - topH);
    CGFloat y = rolePrimary ? 0.0 : (topH + g);
    CGRect out = CGRectMake(0.0, y, W, outH);
    if (gTPTopBottomLogCount < 24) {
        gTPTopBottomLogCount++;
        StagePadLog(@"topBottom %s role=%ld ratio=%.3f -> %@", tag, (long)role, ratio, NSStringFromCGRect(out));
    }
    return out;
}

// ---- Top/bottom divider (draggable handle) ----
static __weak id gTPLastSwitcherVC = nil;
static UIView *gTPDividerView = nil;
static BOOL gTPDividerDragging = NO;
static NSTimeInterval gTPLastSplitStamp = 0;
static int gTPDividerRelayoutLogCount = 0;

static id TPSwitcherVCFor(id owner) {
    id vc = owner;
    if (![vc isKindOfClass:[UIViewController class]]) {
        @try {
            if ([vc respondsToSelector:NSSelectorFromString(@"switcherViewController")]) {
                vc = ((id (*)(id, SEL))objc_msgSend)(vc, NSSelectorFromString(@"switcherViewController"));
            }
            if (![vc isKindOfClass:[UIViewController class]] && [vc respondsToSelector:NSSelectorFromString(@"contentViewController")]) {
                vc = ((id (*)(id, SEL))objc_msgSend)(vc, NSSelectorFromString(@"contentViewController"));
            }
        } @catch (__unused NSException *e) {}
    }
    return [vc isKindOfClass:[UIViewController class]] ? vc : nil;
}

@class TPDividerTarget;

static __weak UIView *gTPPaneTop = nil;
static __weak UIView *gTPPaneBottom = nil;
static __weak UIView *gTPPaneHost = nil;

static void TPCollectContainers(UIView *host, NSMutableArray *out, NSUInteger depth) {
    if (!host || depth > 12 || out.count > 24) return;
    for (UIView *sub in host.subviews) {
        NSString *cn = NSStringFromClass([sub class]);
        if ([cn rangeOfString:@"ItemContainer"].location != NSNotFound) {
            [out addObject:sub];
        } else {
            TPCollectContainers(sub, out, depth + 1);
        }
    }
}

static void TPCachePaneContainers(UIView *host) {
    if (!host) return;
    NSMutableArray *arr = [NSMutableArray array];
    TPCollectContainers(host, arr, 0);
    if (arr.count < 2) { gTPPaneTop = nil; gTPPaneBottom = nil; gTPPaneHost = nil; return; }
    [arr sortUsingComparator:^NSComparisonResult(UIView *a, UIView *b) {
        if (a.center.y < b.center.y) return NSOrderedAscending;
        if (a.center.y > b.center.y) return NSOrderedDescending;
        return NSOrderedSame;
    }];
    gTPPaneTop = arr[0];
    gTPPaneBottom = arr[1];
    gTPPaneHost = host;
}

static void TPApplyCachedPaneFrames(UIView *host) {
    if (!host || !preferTopBottomSplit()) return;
    if (!gTPPaneTop || !gTPPaneBottom || gTPPaneHost != host || gTPPaneTop.superview == nil || gTPPaneBottom.superview == nil) {
        TPCachePaneContainers(host);
    }
    if (!gTPPaneTop || !gTPPaneBottom) return;
    CGFloat W = host.bounds.size.width, H = host.bounds.size.height;
    if (W <= 1.0 || H <= 1.0) return;
    CGFloat g = 8.0;
    CGFloat totalH = H - g;
    CGFloat ratio = gTPTopBottomRatio;
    if (ratio < 0.20) ratio = 0.20;
    if (ratio > 0.80) ratio = 0.80;
    CGFloat topH = floor(totalH * ratio);
    if (topH < 60.0) topH = 60.0;
    if (totalH - topH < 60.0) topH = totalH - 60.0;
    @try {
        CGRect t1 = [host convertRect:CGRectMake(0, 0, W, topH) toView:gTPPaneTop.superview];
        CGRect t2 = [host convertRect:CGRectMake(0, topH + g, W, totalH - topH) toView:gTPPaneBottom.superview];
        gTPPaneTop.frame = t1;
        gTPPaneBottom.frame = t2;
    } @catch (__unused NSException *e) {}
}

static void TPDividerPlaceInHost(UIView *host);
static void TPDividerTriggerRelayout(void);

@interface TPTapTarget : NSObject <UIGestureRecognizerDelegate>
+ (instancetype)shared;
- (void)handleTap:(UITapGestureRecognizer *)g;
@end
@implementation TPTapTarget
+ (instancetype)shared {
    static TPTapTarget *t;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ t = [TPTapTarget new]; });
    return t;
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)g shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other {
    return YES;
}
- (void)handleTap:(UITapGestureRecognizer *)g {
    UIView *v = g.view;
    if (!v) return;
    CGPoint p = [g locationInView:v];
    if (gTPPaneTop && gTPPaneTop.superview) {
        CGPoint p0 = [v convertPoint:p toView:gTPPaneTop.superview];
        if (CGRectContainsPoint(gTPPaneTop.frame, p0)) { gTPLastTouchedPane = 0; return; }
    }
    if (gTPPaneBottom && gTPPaneBottom.superview) {
        CGPoint p1 = [v convertPoint:p toView:gTPPaneBottom.superview];
        if (CGRectContainsPoint(gTPPaneBottom.frame, p1)) { gTPLastTouchedPane = 1; return; }
    }
}
@end

static void TPKeyboardApplyFullScreen(BOOL full) {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ TPKeyboardApplyFullScreen(full); });
        return;
    }
    UIView *host = gTPPaneHost;
    if (!host) host = gTPDividerView ? gTPDividerView.superview : nil;
    if (!host) return;
    if (!gTPPaneTop || !gTPPaneBottom) TPCachePaneContainers(host);
    if (!gTPPaneTop || !gTPPaneBottom) return;
    UIView *focused = (gTPKeyboardPane == 0) ? gTPPaneTop : gTPPaneBottom;
    UIView *other = (gTPKeyboardPane == 0) ? gTPPaneBottom : gTPPaneTop;
    @try {
        if (full) {
            other.hidden = YES;
            focused.hidden = NO;
            if (focused.superview) focused.frame = [host convertRect:host.bounds toView:focused.superview];
            if (gTPDividerView) gTPDividerView.hidden = YES;
        } else {
            gTPPaneTop.hidden = NO;
            gTPPaneBottom.hidden = NO;
            if (gTPDividerView) gTPDividerView.hidden = NO;
            TPApplyCachedPaneFrames(host);
            if (gTPDividerView && gTPDividerView.superview == host) TPDividerPlaceInHost(host);
        }
    } @catch (__unused NSException *e) {}
    StagePadLog(@"topBottom keyboard fullscreen=%d pane=%ld ratio=%.3f", full, (long)gTPKeyboardPane, gTPTopBottomRatio);
}

static void TPKeyboardNotification(NSNotification *note) {
    if (!preferTopBottomSplit()) return;
    NSString *name = note.name;
    CGRect kf = CGRectZero;
    NSValue *v = note.userInfo[UIKeyboardFrameEndUserInfoKey];
    if ([v isKindOfClass:NSValue.class]) kf = v.CGRectValue;
    BOOL visible = kf.size.height > 40.0;
    BOOL isHide = [name isEqualToString:UIKeyboardWillHideNotification] || [name isEqualToString:UIKeyboardDidHideNotification];
    if (isHide || !visible) {
        if (gTPKeyboardFullScreen) {
            gTPKeyboardFullScreen = NO;
            if (gTPRatioBeforeKeyboard >= 0.20 && gTPRatioBeforeKeyboard <= 0.80) gTPTopBottomRatio = gTPRatioBeforeKeyboard;
            TPKeyboardApplyFullScreen(NO);
            TPDividerTriggerRelayout();
        }
        return;
    }
    if (visible) {
        if (!gTPKeyboardFullScreen) {
            gTPKeyboardPane = gTPLastTouchedPane;
            gTPRatioBeforeKeyboard = gTPTopBottomRatio;
            gTPKeyboardFullScreen = YES;
            TPKeyboardApplyFullScreen(YES);
        }
    }
}

static void TPKeyboardInstall(void) {
    static BOOL installed = NO;
    if (installed) return;
    installed = YES;
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    for (NSString *name in @[UIKeyboardWillShowNotification, UIKeyboardDidShowNotification, UIKeyboardWillChangeFrameNotification, UIKeyboardWillHideNotification, UIKeyboardDidHideNotification, UIKeyboardDidChangeFrameNotification]) {
        [nc addObserverForName:name object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification *note) {
            @try { TPKeyboardNotification(note); } @catch (__unused NSException *e) {}
        }];
    }
    StagePadLog(@"topBottom keyboard observer installed");
}


@interface TPDividerTarget : NSObject
+ (instancetype)shared;
- (void)handlePan:(UIPanGestureRecognizer *)g;
@end
@implementation TPDividerTarget
+ (instancetype)shared {
    static TPDividerTarget *t;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ t = [TPDividerTarget new]; });
    return t;
}
static void TPDividerPlaceInHost(UIView *host) {
    if (!host || !gTPDividerView) return;
    CGFloat W = host.bounds.size.width;
    CGFloat H = host.bounds.size.height;
    if (W <= 1.0 || H <= 1.0) return;
    CGFloat gap = 8.0;
    CGFloat totalH = H - gap;
    CGFloat ratio = gTPTopBottomRatio;
    if (ratio < 0.20) ratio = 0.20;
    if (ratio > 0.80) ratio = 0.80;
    gTPDividerView.center = CGPointMake(W / 2.0, totalH * ratio + gap / 2.0);
}
static void TPDividerTriggerRelayout(void) {
    id vc = gTPLastSwitcherVC;
    if (!vc) {
        UIResponder *r = [gTPDividerView isKindOfClass:[UIResponder class]] ? (UIResponder *)gTPDividerView : nil;
        while (r && ![r isKindOfClass:[UIViewController class]]) r = r.nextResponder;
        if ([r isKindOfClass:[UIViewController class]]) vc = r;
    }
    BOOL fired = NO;
    if (vc) {
        SEL sel = NSSelectorFromString(@"_updateLayoutWithCompletion:");
        if ([vc respondsToSelector:sel]) {
            @try { ((void (*)(id, SEL, id))objc_msgSend)(vc, sel, nil); fired = YES; } @catch (__unused NSException *e) {}
        }
        if ([vc isKindOfClass:[UIViewController class]]) {
            UIView *vv = ((UIViewController *)vc).view;
            @try { [vv setNeedsLayout]; } @catch (__unused NSException *e) {}
            @try { [vv layoutIfNeeded]; } @catch (__unused NSException *e) {}
        }
    }
    if (gTPDividerRelayoutLogCount < 12) {
        gTPDividerRelayoutLogCount++;
        StagePadLog(@"topBottom divider relayout fired=%d vc=%@ ratio=%.3f", fired, vc ? NSStringFromClass([vc class]) : @"nil", gTPTopBottomRatio);
    }
}
- (void)handlePan:(UIPanGestureRecognizer *)g {
    UIView *v = g.view;
    UIView *host = v.superview;
    if (!host) return;
    CGFloat H = host.bounds.size.height;
    if (H <= 1.0) return;
    CGFloat gap = 8.0;
    CGFloat totalH = H - gap;
    if (totalH < 120.0) return;
    static CGFloat startRatio = 0.5;
    if (g.state == UIGestureRecognizerStateBegan) {
        startRatio = gTPTopBottomRatio;
        gTPDividerDragging = YES;
    }
    CGPoint t = [g translationInView:host];
    CGFloat r = startRatio + t.y / totalH;
    if (r < 0.20) r = 0.20;
    if (r > 0.80) r = 0.80;
    gTPTopBottomRatio = r;
    TPDividerPlaceInHost(host);
    if (g.state == UIGestureRecognizerStateBegan) {
        TPCachePaneContainers(host);
    }
    TPApplyCachedPaneFrames(host);
    if (g.state == UIGestureRecognizerStateEnded || g.state == UIGestureRecognizerStateCancelled) {
        gTPDividerDragging = NO;
        [[NSUserDefaults standardUserDefaults] setDouble:r forKey:@"TPTopBottomRatio"];
        StagePadLog(@"topBottom divider drag end ratio=%.3f", r);
        TPApplyCachedPaneFrames(host);
        __weak UIView *weakHost = host;
        for (NSNumber *delay in @[@0.05, @0.25, @0.6]) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay.doubleValue * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                UIView *h = weakHost;
                if (h && !gTPKeyboardFullScreen && !gTPDividerDragging) {
                    TPApplyCachedPaneFrames(h);
                    TPDividerPlaceInHost(h);
                }
            });
        }
    }
}
@end

static UIView *TPDividerHostFor(id owner) {
    if (!owner) return nil;
    @try {
        id svc = TPSwitcherVCFor(owner);
        if (svc) {
            UIView *v = ((UIViewController *)svc).view;
            if (v) return v;
        }
    } @catch (__unused NSException *e) {}
    @try {
        if ([owner respondsToSelector:NSSelectorFromString(@"contentView")]) {
            id cv = ((id (*)(id, SEL))objc_msgSend)(owner, NSSelectorFromString(@"contentView"));
            if ([cv isKindOfClass:[UIView class]]) return (UIView *)cv;
        }
    } @catch (__unused NSException *e) {}
    @try {
        if ([owner respondsToSelector:NSSelectorFromString(@"switcherWindow")]) {
            id w = ((id (*)(id, SEL))objc_msgSend)(owner, NSSelectorFromString(@"switcherWindow"));
            if ([w isKindOfClass:[UIWindow class]]) {
                UIWindow *win = (UIWindow *)w;
                if (win.rootViewController.view) return win.rootViewController.view;
                return win;
            }
        }
    } @catch (__unused NSException *e) {}
    if ([owner isKindOfClass:[UIViewController class]]) return ((UIViewController *)owner).view;
    if ([owner isKindOfClass:[UIView class]]) return (UIView *)owner;
    if ([owner isKindOfClass:[UIWindow class]]) return (UIWindow *)owner;
    return nil;
}

static void TPUpdateDivider(id vc, CGRect bounds) {
    if (!preferTopBottomSplit()) return;
    if (![NSThread isMainThread]) {
        __weak id wvc = vc;
        dispatch_async(dispatch_get_main_queue(), ^{ TPUpdateDivider(wvc, bounds); });
        return;
    }
    id svc = TPSwitcherVCFor(vc);
    if (svc) gTPLastSwitcherVC = svc;
    UIView *host = TPDividerHostFor(vc);
    if (!host) {
        static int hostFailLogs = 0;
        if (hostFailLogs < 6) { hostFailLogs++; StagePadLog(@"topBottom divider host missing owner=%@", NSStringFromClass([vc class])); }
        return;
    }
    gTPLastSplitStamp = [NSProcessInfo processInfo].systemUptime;
    if (!gTPDividerDragging && !gTPKeyboardFullScreen) {
        if (!gTPPaneTop || !gTPPaneBottom || gTPPaneHost != host) TPCachePaneContainers(host);
        if (gTPPaneTop && gTPPaneBottom) TPApplyCachedPaneFrames(host);
    }
    if (gTPKeyboardFullScreen && gTPPaneTop && gTPPaneBottom) {
        UIView *focused = (gTPKeyboardPane == 0) ? gTPPaneTop : gTPPaneBottom;
        CGRect fb = focused ? focused.frame : CGRectZero;
        if (!focused || focused.hidden || fb.size.height < host.bounds.size.height * 0.80) {
            gTPKeyboardFullScreen = NO;
            if (gTPRatioBeforeKeyboard >= 0.20 && gTPRatioBeforeKeyboard <= 0.80) gTPTopBottomRatio = gTPRatioBeforeKeyboard;
            TPKeyboardApplyFullScreen(NO);
        }
    }
    CGFloat W = host.bounds.size.width > 0 ? host.bounds.size.width : bounds.size.width;
    CGFloat H = host.bounds.size.height > 0 ? host.bounds.size.height : bounds.size.height;
    if (W <= 1.0 || H <= 1.0) return;
    if (!gTPDividerView) {
        UIView *d = [[UIView alloc] initWithFrame:CGRectZero];
        d.backgroundColor = [UIColor clearColor];
        d.userInteractionEnabled = YES;
        UIView *bar = [[UIView alloc] initWithFrame:CGRectZero];
        bar.tag = 0x54504242;
        bar.backgroundColor = [UIColor clearColor];
        bar.layer.cornerRadius = 0.0;
        bar.layer.borderWidth = 0.0;
        bar.userInteractionEnabled = NO;
        [d addSubview:bar];
        UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:[TPDividerTarget shared] action:@selector(handlePan:)];
        [d addGestureRecognizer:pan];
        gTPDividerView = d;
    }
    CGFloat dw = W * 0.42;
    if (dw < 80.0) dw = 80.0;
    gTPDividerView.bounds = CGRectMake(0, 0, W, 26.0);
    UIView *bar = [gTPDividerView viewWithTag:0x54504242];
    if (bar) bar.frame = CGRectMake((W - dw) / 2.0, 8.0, dw, 10.0);
    TPDividerPlaceInHost(host);
    if (gTPDividerView.superview != host) {
        [gTPDividerView removeFromSuperview];
        [host addSubview:gTPDividerView];
        static int attachLogs = 0;
        if (attachLogs < 6) { attachLogs++; StagePadLog(@"topBottom divider attached host=%@ %@ center=%@", NSStringFromClass([host class]), NSStringFromCGRect(host.bounds), NSStringFromCGPoint(gTPDividerView.center)); }
    }
    [host bringSubviewToFront:gTPDividerView];
    static __weak UITapGestureRecognizer *gTPTapGR = nil;
    if (!gTPTapGR || gTPTapGR.view != host) {
        UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:[TPTapTarget shared] action:@selector(handleTap:)];
        tap.cancelsTouchesInView = NO;
        tap.delaysTouchesBegan = NO;
        tap.delegate = [TPTapTarget shared];
        [host addGestureRecognizer:tap];
        gTPTapGR = tap;
    }
}

static BOOL gTPInTopBottomCalc = NO;

%group TPTopBottomCalcHooks
%hook SBDisplayItemLayoutAttributesCalculator
- (CGRect)frameForLayoutRole:(NSInteger)role inAppLayout:(id)appLayout containerOrientation:(NSInteger)orientation windowScene:(id)windowScene {
    CGRect r = %orig;
    if (!TPIsSplitLayout(appLayout)) return r;
    @try {
        gTPInTopBottomCalc = YES;
        CGRect t = TPTopBottomHalfFrame(role, CGRectZero, "calc");
        if (!CGRectIsEmpty(t)) r = t;
    } @catch (__unused NSException *e) {} @finally { gTPInTopBottomCalc = NO; }
    return r;
}
- (CGRect)frameForLayoutRole:(NSInteger)role inAppLayout:(id)appLayout containerBounds:(CGRect)containerBounds containerOrientation:(NSInteger)orientation chamoisLayoutAttributes:(id)attrs floatingDockHeight:(CGFloat)dockHeight screenScale:(CGFloat)screenScale isChamoisWindowingUIEnabled:(BOOL)chamois prefersStripHidden:(BOOL)strip prefersDockHidden:(BOOL)dockHidden {
    CGRect r = %orig;
    if (!TPIsSplitLayout(appLayout)) return r;
    @try {
        gTPInTopBottomCalc = YES;
        CGRect t = TPTopBottomHalfFrame(role, containerBounds, "calc2");
        if (!CGRectIsEmpty(t)) r = t;
    } @catch (__unused NSException *e) {} @finally { gTPInTopBottomCalc = NO; }
    return r;
}
%end
%end

static BOOL canInstallTopBottomCalcHooks(void) {
    Class c = objc_getClass("SBDisplayItemLayoutAttributesCalculator");
    return c != Nil;
}

static BOOL gTPInViewControllerFrameHook = NO;

%group TPTopBottomVCFrameHooks
%hook SBFluidSwitcherViewController
- (CGRect)_frameForItemWithRole:(NSInteger)role inMainAppLayout:(id)layout interfaceOrientation:(NSInteger)orientation {
    CGRect r = %orig;
    if (!TPIsSplitLayout(layout)) return r;
    @try {
        gTPInViewControllerFrameHook = YES;
        CGRect t = TPTopBottomHalfFrame(role, CGRectZero, "vc");
        if (!CGRectIsEmpty(t)) { r = t; TPUpdateDivider(self, CGRectZero); }
    } @catch (__unused NSException *e) {} @finally { gTPInViewControllerFrameHook = NO; }
    return r;
}
- (CGRect)preferredFrameForLayoutRole:(NSInteger)role inAppLayout:(id)layout bounds:(CGRect)bounds interfaceOrientation:(NSInteger)orientation {
    CGRect r = %orig;
    if (!TPIsSplitLayout(layout)) return r;
    @try {
        gTPInViewControllerFrameHook = YES;
        CGRect t = TPTopBottomHalfFrame(role, bounds, "vc");
        if (!CGRectIsEmpty(t)) { r = t; TPUpdateDivider(self, bounds); }
    } @catch (__unused NSException *e) {} @finally { gTPInViewControllerFrameHook = NO; }
    return r;
}
- (CGRect)layoutFrameForItemWithRole:(NSInteger)role inAppLayout:(id)layout interfaceOrientation:(NSInteger)orientation forSnapshotView:(id)snapshotView {
    CGRect r = %orig;
    if (!TPIsSplitLayout(layout)) return r;
    @try {
        gTPInViewControllerFrameHook = YES;
        CGRect t = TPTopBottomHalfFrame(role, CGRectZero, "vc");
        if (!CGRectIsEmpty(t)) { r = t; TPUpdateDivider(self, CGRectZero); }
    } @catch (__unused NSException *e) {} @finally { gTPInViewControllerFrameHook = NO; }
    return r;
}
- (void)viewWillDisappear:(BOOL)animated {
    @try { [gTPDividerView removeFromSuperview]; } @catch (__unused NSException *e) {}
    %orig(animated);
}
%end
%end

static BOOL canInstallTopBottomVCFrameHooks(void) {
    Class c = objc_getClass("SBFluidSwitcherViewController");
    return c != Nil;
}

static BOOL canInstallTopBottomFrameHook(void) {
    Class c = objc_getClass("SBSwitcherController");
    return c && class_getInstanceMethod(c, @selector(frameForItemWithRole:inMainAppLayout:interfaceOrientation:)) != NULL;
}

%group TPTopBottomFrameHooks
%hook SBSwitcherController
- (CGRect)frameForItemWithRole:(NSInteger)role inMainAppLayout:(id)layout interfaceOrientation:(NSInteger)orientation {
    CGRect r = %orig;
    if (!TPIsSplitLayout(layout)) return r;
    @try {
        CGRect t = TPTopBottomHalfFrame(role, CGRectZero, "sc");
        if (!CGRectIsEmpty(t)) { r = t; TPUpdateDivider(self, CGRectZero); }
    } @catch (__unused NSException *e) {}
    return r;
}
%end
%end

static BOOL canInstallStageManagerSplitViewModeHook(void) {
    Class c = objc_getClass("SBSwitcherController");
    return c && class_getInstanceMethod(c, @selector(isChamoisWindowingUIEnabled)) != NULL;
}

%ctor {
    pref = [TPPrefsObserver new];
    double savedRatio = [[NSUserDefaults standardUserDefaults] doubleForKey:@"TPTopBottomRatio"];
    if (savedRatio >= 0.20 && savedRatio <= 0.80 && fabs(savedRatio - 0.5) > 0.0001) gTPTopBottomRatio = savedRatio;
    dispatch_source_t hideTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
    dispatch_source_set_timer(hideTimer, dispatch_time(DISPATCH_TIME_NOW, 1 * NSEC_PER_SEC), 1 * NSEC_PER_SEC, 200 * NSEC_PER_MSEC);
    dispatch_source_set_event_handler(hideTimer, ^{
        if (!gTPDividerDragging && gTPDividerView && gTPDividerView.superview) {
            NSTimeInterval now = [NSProcessInfo processInfo].systemUptime;
            if (now - gTPLastSplitStamp > 1.5) [gTPDividerView removeFromSuperview];
        }
    });
    dispatch_resume(hideTimer);
    %init;
    TPKeyboardInstall();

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
        StagePadLog(@"capability hooks installed (full gate)");
    } else {
        Class defaultsCls = objc_getClass("SBAppSwitcherDefaults");
        if (defaultsCls && class_getInstanceMethod(defaultsCls, @selector(medusaMultitaskingEnabled)) && class_getInstanceMethod(defaultsCls, @selector(chamoisWindowingEnabled))) {
            %init(TPStageManagerAppSwitcherDefaultsHooks);
            StagePadLog(@"AppSwitcherDefaults hooks installed (fallback gate)");
        } else {
            StagePadLog(@"AppSwitcherDefaults hooks NOT installed defaultsCls=%d", defaultsCls != Nil);
        }
        Class appCls = objc_getClass("SBApplication");
        if (appCls && class_getInstanceMethod(appCls, @selector(isMedusaCapable))) {
            %init(TPStageManagerAppMedusaHooks);
            StagePadLog(@"SBApplication medusa hooks installed (fallback gate)");
        }
    }
    if (pref) StagePadLog(@"ctor pref topBottomSplit=%d windowingMode=%ld cc=%d", pref.topBottomSplit, (long)pref.windowingMode, isControlCenterStageManagerEnabled());
    if (canInstallStageManagerSplitViewModeHook()) {
        %init(TPStageManagerSplitViewModeHooks);
        StagePadLog(@"SplitView mode hooks installed");
    } else {
        StagePadLog(@"SplitView mode hooks NOT installed");
    }
    StagePadLog(@"topBottom model-based layout hooks disabled in 0.2.4");
    if (canInstallTopBottomFrameHook()) {
        %init(TPTopBottomFrameHooks);
        StagePadLog(@"topBottom frame hooks installed");
    } else {
        StagePadLog(@"topBottom frame hooks NOT installed");
    }
    if (canInstallTopBottomCalcHooks()) {
        %init(TPTopBottomCalcHooks);
        StagePadLog(@"topBottom calc hooks installed");
    } else {
        StagePadLog(@"topBottom calc hooks NOT installed");
    }
    if (canInstallTopBottomVCFrameHooks()) {
        %init(TPTopBottomVCFrameHooks);
        StagePadLog(@"topBottom vc frame hooks installed");
    } else {
        StagePadLog(@"topBottom vc frame hooks NOT installed");
    }
    if (canInstallStageManagerSideHooks()) {
        %init(TPStageManagerSideHooks);
    }
    if (canInstallStageManagerSwitcherTransitionHooks()) {
        %init(TPStageManagerSwitcherTransitionHooks);
    }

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
