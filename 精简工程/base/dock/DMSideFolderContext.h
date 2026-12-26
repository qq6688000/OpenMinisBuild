// FolderPreview1: explicitly match SpringBoard's actual SBFolderIcon.
// Reuse the validated native target conversion, never rasterize a folder,
// and let Handoff2 / EdgeCenter1 act only if their own exact structure matches.
// No additional UIKit/gesture hooks; app branch remains byte-for-byte intact.
#pragma once
#include "DMSideFolderContextRule.h"
static BOOL DMFCIsFolder(UIView *icon){
    Class c=objc_getClass("SBFolderIcon");
    return c && [DMObj(icon,@"icon") isKindOfClass:c];
}
static UITargetedPreview *DMFCFolderPreview(UIView *icon,UITargetedPreview *original,BOOL highlighted){
    int side=gDockSideApplied;
    if(!NSThread.isMainThread||!icon.window||!DMFCIsFolder(icon)||
       (side!=MSBDDockLeft&&side!=MSBDDockRight)||!DMIsDockIcon(icon)||!DMDockSideInHost(icon))return original;
    if(![original isKindOfClass:UITargetedPreview.class]){
        return original;
    }
    UIPreviewTarget *native=original.target; UIView *pic=original.view,*container=native.container;
    UIView *root=gDockSideRoot.viewIfLoaded;
    CGAffineTransform t=native.transform;
    Class imageClass=objc_getClass("SBIconImageView"),folderImageClass=objc_getClass("SBFolderIconImageView");
    BOOL knownPic=(imageClass&&[pic isKindOfClass:imageClass])||(folderImageClass&&[pic isKindOfClass:folderImageClass]);
    BOOL sameWindow=root&&root.window==icon.window&&icon.window.screen==UIScreen.mainScreen;
    BOOL valid=DMFCEligible(side,1,1,1,sameWindow,container==icon,knownPic,pic&&[pic isDescendantOfView:icon],t.a,t.b,t.c,t.d,t.tx,t.ty)&&!DMDockSideInHost(root);
    CGPoint center=CGPointZero;
    if(valid)center=[icon convertPoint:native.center toView:root];
    if(!valid||!isfinite(center.x+center.y)||!CGRectContainsPoint(CGRectInset(root.bounds,-4,-4),center)){
        return original;
    }
    UIPreviewTarget *target=[[UIPreviewTarget alloc]initWithContainer:root center:center transform:t];
    UITargetedPreview *result=[original retargetedPreviewWithTarget:target];
    if(!result)return original;
    if(!highlighted){@try{DMHOArm(icon,root);}@catch(NSException *e){}}
    // Same P/T/C/M topology is verified at runtime by the original EdgeCenter1
    // guards. Unknown folder image topology stays entirely native.
    @try{DMECArmFolder(icon,root,pic,highlighted);}@catch(NSException *e){}
    return result;
}
