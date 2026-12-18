#pragma once
#import <UIKit/UIKit.h>
NS_ASSUME_NONNULL_BEGIN
typedef NS_ENUM(NSInteger, PVSplitNativeActivity) {
 PVSplitNativeActivityUnknown=0,
 PVSplitNativeActivityForegroundActive,
 PVSplitNativeActivityForegroundInactive,
 PVSplitNativeActivityBackground
};
// Value-only ownership of one pending geometry generation; claiming never calls UIKit/FrontBoard.
typedef struct {
 NSUInteger epoch;
 NSUInteger serial;
 BOOL pending;
 BOOL owned;
} PVViewportGeometryTicket;
@interface PVSplitSession : NSObject
@property(nonatomic,copy,readonly) NSString *bundleID;
@property(nonatomic,readonly,getter=isAttached) BOOL attached;
@property(nonatomic,copy,nullable) void (^failureHandler)(NSString *message);
@property(nonatomic,copy,nullable) void (^interruptionHandler)(NSString *message);
- (instancetype)initWithBundleID:(NSString *)bundleID;
- (void)startInContainer:(UIView *)container orientation:(UIInterfaceOrientation)orientation safeAreaInsets:(UIEdgeInsets)insets completion:(void (^)(BOOL success,NSString *message))completion;
// Initial success is provisional; Controller joins both readbacks before arming leases.
- (BOOL)initialPairHostReady;
- (BOOL)finishInitialPairStart;
- (void)updateViewportWithOrientation:(UIInterfaceOrientation)orientation safeAreaInsets:(UIEdgeInsets)insets;
// One guarded submission after menu dismissal, before the local swap display commit.
- (BOOL)flushPendingViewportGeometry;
// Claim BOTH panes before the first scene call; stale tickets never cancel newer queued work.
- (PVViewportGeometryTicket)claimPendingInteractiveViewportGeometry;
- (PVViewportGeometryTicket)claimPendingInteractiveViewportGeometryForScope:(id)scope;
- (BOOL)commitClaimedInteractiveViewportGeometry:(PVViewportGeometryTicket)ticket final:(BOOL)final;
- (BOOL)isInteractiveViewportEligible;
// Dynamically scoped queue guard for layout reentry; ordinary noninteractive updates are unchanged.
- (id)beginInteractiveViewportGeometryScope:(BOOL (^)(void))guard;
- (void)endInteractiveViewportGeometryScope:(id)scope;
// Snapshot cover used only while an unequal-size swap settles; it is not a pixel-ready signal.
- (nullable UIView *)newSwapCoverView;
- (BOOL)viewportGeometryReadyForSwap;
// Token-scoped UIKit rotation fence; never requests scene foreground.
- (NSUInteger)beginViewportTransition;
- (void)endViewportTransition:(NSUInteger)serial;
- (void)setFocused:(BOOL)focused;
- (void)setKeyboardOppositeTarget:(UIView *)targetRegion overlay:(UIView *)overlay active:(BOOL)active;
- (void)logKeyboardState:(NSString *)reason;
- (void)pauseForSystemInterruption;
- (BOOL)requiresExplicitResumeAfterSystemInterruption;
- (PVSplitNativeActivity)nativeSystemActivity;
// True only for the bounded async scene-geometry readback initiated by a viewport change.
- (BOOL)isTransientViewportGeometryReadbackPending;
- (void)resumeForegroundAfterSystemInterruption:(void (^)(BOOL success,NSString *message))completion;
- (void)resumeAfterSystemInterruption:(void (^)(BOOL success,NSString *message))completion;
- (void)stop;
@end
NS_ASSUME_NONNULL_END
