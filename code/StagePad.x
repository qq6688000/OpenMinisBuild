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

static CGRect TPTopBottomHalfFrame(NSInteger role, CGRect bounds, const char *tag, CGRect orig) {
    if (!pref.topBottomSplit) return CGRectZero;
    BOOL rolePrimary = (role == 1);
    BOOL roleSide = (role == 2);
    if (!rolePrimary && !roleSide) return CGRectZero;
    CGFloat W = bounds.size.width > 0 ? bounds.size.width : [UIScreen mainScreen].bounds.size.width;
    CGFloat H = bounds.size.height > 0 ? bounds.size.height : [UIScreen mainScreen].bounds.size.height;
    if (W <= 1.0 || H <= 1.0) return CGRectZero;
    // Learn the native Split View width ratio from the raw horizontal pane frames.
    if (orig.size.width > 1.0 && orig.size.width < W - 1.0 && orig.size.height >= 0.9 * H) {
        if (rolePrimary) gTPLastW1 = orig.size.width;
        else gTPLastW2 = orig.size.width;
    }
    CGFloat ratio = gTPTopBottomRatio;
    if (ratio < 0.20) ratio = 0.20;
    if (ratio > 0.80) ratio = 0.80;
    CGFloat g = 8.0;
    CGFloat topH = floor((H - g) * ratio);
    if (topH < 60.0) topH = 60.0;
    CGFloat outH = rolePrimary ? topH : (H - g - topH);
    if (outH < 60.0) return CGRectZero;
    CGFloat y = rolePrimary ? 0.0 : (topH + g);
    CGRect out = CGRectMake(0.0, y, W, outH);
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
    @try {
        CGRect t = TPTopBottomHalfFrame(role, CGRectZero, "calc", r);
        if (!CGRectIsEmpty(t)) r = t;
    } @catch (__unused NSException *e) {}
    return r;
}
- (CGRect)frameForLayoutRole:(NSInteger)role inAppLayout:(id)appLayout containerBounds:(CGRect)containerBounds containerOrientation:(NSInteger)orientation chamoisLayoutAttributes:(id)attrs floatingDockHeight:(CGFloat)dockHeight screenScale:(CGFloat)screenScale isChamoisWindowingUIEnabled:(BOOL)chamois prefersStripHidden:(BOOL)strip prefersDockHidden:(BOOL)dockHidden {
    CGRect r = %orig;
    if (!TPIsSplitLayout(appLayout)) return r;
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

%group TPTopBottomFrameHooks
%hook SBSwitcherController
- (CGRect)frameForItemWithRole:(NSInteger)role inMainAppLayout:(id)layout interfaceOrientation:(NSInteger)orientation {
    CGRect r = %orig;
    if (!TPIsSplitLayout(layout)) return r;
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

static __weak id gTPLastSwitcherVC = nil;
static __weak UIView *gTPDividerHost = nil;

@class TPTopBottomDividerPanTarget;

@interface TPTopBottomDividerPanTarget : NSObject <UIGestureRecognizerDelegate>
@property(nonatomic, weak) id switcherVC;
@property(nonatomic, assign) CGFloat startRatio;
+ (instancetype)shared;
- (NSArray *)topBottomContainersInHost:(UIView *)host;
- (void)applyContainerFrames:(UIView *)host;
- (void)refreshLayout:(UIView *)host;
- (void)handlePan:(UIPanGestureRecognizer *)pan;
@end

@implementation TPTopBottomDividerPanTarget
+ (instancetype)shared {
    static TPTopBottomDividerPanTarget *target;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ target = [TPTopBottomDividerPanTarget new]; });
    return target;
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer shouldReceiveTouch:(UITouch *)touch {
    if (!pref.topBottomSplit || !gestureRecognizer.view) return NO;
    UIView *host = gestureRecognizer.view;
    CGPoint pt = [touch locationInView:host];
    CGFloat W = host.bounds.size.width, H = host.bounds.size.height;
    if (W < 1.0 || H < 1.0) return NO;
    CGFloat ratio = gTPTopBottomRatio;
    if (ratio < 0.20) ratio = 0.20;
    if (ratio > 0.80) ratio = 0.80;
    CGFloat seam = (H - 8.0) * ratio + 4.0;
    return fabs(pt.y - seam) <= 90.0 && fabs(pt.x - W * 0.5) <= 120.0;
}

- (NSArray *)topBottomContainersInHost:(UIView *)host {
    NSMutableArray *arr = [NSMutableArray array];
    NSMutableArray *stack = [NSMutableArray arrayWithObject:host];
    NSUInteger guard = 0;
    while (stack.count && guard++ < 4000) {
        UIView *v = stack.lastObject;
        [stack removeLastObject];
        for (UIView *sub in v.subviews) {
            NSString *cn = NSStringFromClass([sub class]);
            if ([cn rangeOfString:@"ItemContainer"].location != NSNotFound && !sub.hidden && sub.alpha > 0.01) [arr addObject:sub];
            else [stack addObject:sub];
        }
    }
    return arr;
}

- (void)applyContainerFrames:(UIView *)host {
    if (!host || !pref.topBottomSplit) return;
    CGFloat W = host.bounds.size.width, H = host.bounds.size.height;
    if (W <= 1.0 || H <= 1.0) return;
    NSArray *arr = [self topBottomContainersInHost:host];
    if (arr.count < 2) return;
    NSArray *sorted = [arr sortedArrayUsingComparator:^NSComparisonResult(UIView *a, UIView *b) {
        CGFloat ay = [host convertPoint:a.center fromView:a.superview].y;
        CGFloat by = [host convertPoint:b.center fromView:b.superview].y;
        if (ay < by) return NSOrderedAscending;
        if (ay > by) return NSOrderedDescending;
        return NSOrderedSame;
    }];
    CGFloat g = 8.0, totalH = H - g;
    CGFloat ratio = gTPTopBottomRatio;
    if (ratio < 0.20) ratio = 0.20;
    if (ratio > 0.80) ratio = 0.80;
    CGFloat topH = floor(totalH * ratio);
    if (topH < 60.0) topH = 60.0;
    if (totalH - topH < 60.0) topH = totalH - 60.0;
    for (NSUInteger i = 0; i < 2; i++) {
        UIView *container = sorted[i];
        CGRect target = (i == 0) ? CGRectMake(0, 0, W, topH) : CGRectMake(0, topH + g, W, totalH - topH);
        @try {
            CGRect local = [host convertRect:target toView:container.superview];
            container.frame = local;
            container.transform = CGAffineTransformIdentity;
        } @catch (__unused NSException *e) {}
    }
}

- (void)refreshLayout:(UIView *)host {
    id vc = self.switcherVC ?: gTPLastSwitcherVC;
    if (vc) {
        SEL sel = NSSelectorFromString(@"_updateLayoutWithCompletion:");
        if ([vc respondsToSelector:sel]) {
            @try {
                ((void (*)(id, SEL, id))objc_msgSend)(vc, sel, nil);
            } @catch (__unused NSException *e) {}
        }
    }
    [host setNeedsLayout];
}

- (void)handlePan:(UIPanGestureRecognizer *)pan {
    if (!pref.topBottomSplit || !pan.view) return;
    UIView *host = pan.view;
    CGFloat H = host.bounds.size.height;
    if (H < 1.0) return;
    if (pan.state == UIGestureRecognizerStateBegan) {
        self.startRatio = gTPTopBottomRatio;
        StagePadLog(@"topBottom safePan began ratio=%.3f H=%.1f", self.startRatio, H);
    }
    if (pan.state == UIGestureRecognizerStateBegan || pan.state == UIGestureRecognizerStateChanged) {
        CGFloat r = self.startRatio + [pan translationInView:host].y / H;
        if (r < 0.20) r = 0.20;
        if (r > 0.80) r = 0.80;
        gTPTopBottomRatio = r;
        [self applyContainerFrames:host];
        [self refreshLayout:host];
        static int count = 0;
        if (count++ < 30) StagePadLog(@"topBottom safePan changed ty=%.1f ratio=%.3f", [pan translationInView:host].y, r);
    } else if (pan.state == UIGestureRecognizerStateEnded || pan.state == UIGestureRecognizerStateCancelled || pan.state == UIGestureRecognizerStateFailed) {
        if (pan.state == UIGestureRecognizerStateEnded) {
            CGFloat r = self.startRatio + [pan translationInView:host].y / H;
            if (r < 0.20) r = 0.20;
            if (r > 0.80) r = 0.80;
            gTPTopBottomRatio = r;
            [[NSUserDefaults standardUserDefaults] setDouble:r forKey:@"TPTopBottomRatio"];
        }
        [self applyContainerFrames:host];
        [self refreshLayout:host];
        StagePadLog(@"topBottom safePan end state=%ld ratio=%.3f", (long)pan.state, gTPTopBottomRatio);
    }
}
@end

static const void *TPTopBottomSafePanKey = &TPTopBottomSafePanKey;

static void TPAttachTopBottomPanToVC(id vc) {
    if (!vc || !pref.topBottomSplit) return;
    if (![vc isKindOfClass:[UIViewController class]]) return;
    if (![NSThread isMainThread]) {
        __weak id weakVC = vc;
        dispatch_async(dispatch_get_main_queue(), ^{ TPAttachTopBottomPanToVC(weakVC); });
        return;
    }
    UIView *host = ((UIViewController *)vc).view;
    if (!host) return;
    gTPLastSwitcherVC = vc;
    gTPDividerHost = host;
    if (objc_getAssociatedObject(vc, TPTopBottomSafePanKey)) return;
    TPTopBottomDividerPanTarget *target = [TPTopBottomDividerPanTarget shared];
    target.switcherVC = vc;
    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:target action:@selector(handlePan:)];
    pan.delegate = target;
    pan.minimumNumberOfTouches = 1;
    pan.maximumNumberOfTouches = 1;
    pan.cancelsTouchesInView = NO;
    pan.delaysTouchesBegan = NO;
    pan.delaysTouchesEnded = NO;
    [host addGestureRecognizer:pan];
    objc_setAssociatedObject(vc, TPTopBottomSafePanKey, pan, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    StagePadLog(@"topBottom safePan installed host=%@ bounds=%@", NSStringFromClass([host class]), NSStringFromCGRect(host.bounds));
}

%group TPTopBottomSafePanInstallHook
%hook SBFluidSwitcherViewController
- (void)viewDidLayoutSubviews {
    %orig;
    TPAttachTopBottomPanToVC(self);
}
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    TPAttachTopBottomPanToVC(self);
}
%end
%end

%ctor {
    pref = [TPPrefsObserver new];
    double savedRatio = [[NSUserDefaults standardUserDefaults] doubleForKey:@"TPTopBottomRatio"];
    if (savedRatio >= 0.20 && savedRatio <= 0.80) gTPTopBottomRatio = savedRatio;
    %init;
    StagePadLog(@"ctor topBottomSplit=%d windMode=%ld cc=%d", pref.topBottomSplit, (long)pref.windowingMode, isControlCenterStageManagerEnabled());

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
        %init(TPTopBottomFrameHooks);
    }
    if (objc_getClass("SBFluidSwitcherViewController")) {
        %init(TPTopBottomSafePanInstallHook);
    }
    StagePadLog(@"topBottom safe pan init ratio=%.3f systemResponseHook=disabled directContainer=1", gTPTopBottomRatio);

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
