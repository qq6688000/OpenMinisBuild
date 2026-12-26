// iPadOS 17.1.1: Trace2 observed the exact SpringBoardHome preview callback,
// original preview view SBIconImageView, its target SBIconView, positive
// uniform target scale and both rotated/reflected host coordinate bases.
// Preserve native view, clipping parameters, scale and interaction. Change
// only target coordinate space to the same Dock window's upright root.
static UITargetedPreview *DMSideContextUpright(UIView *icon, UITargetedPreview *original, BOOL highlighted) {
    int side=gDockSideApplied;
    if ((side!=MSBDDockLeft && side!=MSBDDockRight) || ![NSThread isMainThread] || !icon.window ||
        !DMIsDockIcon(icon) || !DMDockSideInHost(icon) || icon.window.screen!=UIScreen.mainScreen ||
        ![original isKindOfClass:UITargetedPreview.class]) return original;
    UIPreviewTarget *native=original.target;
    UIView *pic=original.view;
    // Only the exact app-icon preview shape measured on device.
    if(native.container!=icon || !pic || ![pic isDescendantOfView:icon] ||
       ![NSStringFromClass(pic.class) containsString:@"IconImageView"]) return original;
    if(![DMObj(DMObj(icon,@"icon"),@"applicationBundleID") isKindOfClass:NSString.class])return original;
    UIView *root=gDockSideRoot.viewIfLoaded;
    if(!root || root.window!=icon.window || DMDockSideInHost(root))return original;
    CGAffineTransform t=native.transform;
    if(!isfinite(t.a+t.b+t.c+t.d+t.tx+t.ty) || t.a<0.05 || t.a>3 ||
       fabs(t.a-t.d)>0.001 || fabs(t.b)+fabs(t.c)+fabs(t.tx)+fabs(t.ty)>0.001)return original;
    // No approximate screen coordinates: convert the native target center.
    CGPoint center=[icon convertPoint:native.center toView:root];
    if(!isfinite(center.x+center.y) || !CGRectContainsPoint(CGRectInset(root.bounds,-4,-4),center))return original;
    UIPreviewTarget *target=[[UIPreviewTarget alloc] initWithContainer:root center:center transform:t];
    UITargetedPreview *result=[original retargetedPreviewWithTarget:target];
    if(!result)return original;
    if(!highlighted) { @try { DMHOArm(icon,root); } @catch(NSException *e) {} }
    @try { DMECArm(icon,root,pic,highlighted); } @catch(NSException *e) {}
    return result;
}
#include "DMSideFolderContext.h"
// Observed ABI @36@0:8@16Q24B32. Hook exactly this real implementation,
// not optional UIKit callbacks absent on this OS version.
static UITargetedPreview *(*o_DMSideNativePreview)(id,SEL,id,unsigned long long,BOOL);
static UITargetedPreview *DMSideNativePreview(id self,SEL cmd,id interaction,unsigned long long options,BOOL highlighted) {
    UITargetedPreview *original=o_DMSideNativePreview(self,cmd,interaction,options,highlighted);
    if((gDockSideApplied==MSBDDockLeft||gDockSideApplied==MSBDDockRight)&&[NSThread isMainThread]&&
       ((UIView*)self).window&&DMDockSideInHost(self)&&DMIsDockIcon(self)&&DMFCIsFolder(self)) {
        @try { return DMFCFolderPreview(self,original,highlighted); } @catch(NSException *e) { return original; }
    }
    return DMSideContextUpright(self,original,highlighted);
}
static void DMSideContextInstall(void) {
    Class c=objc_getClass("SBIconView");
    SEL sel=sel_registerName("_contextMenuInteraction:previewForIconWithConfigurationOptions:highlighted:");
    Method m=c ? class_getInstanceMethod(c,sel):NULL;
    if(!m || strcmp(method_getTypeEncoding(m) ?: "", "@36@0:8@16Q24B32"))return;
    MSHookMessageEx(c,sel,(IMP)DMSideNativePreview,(IMP *)&o_DMSideNativePreview);
}
