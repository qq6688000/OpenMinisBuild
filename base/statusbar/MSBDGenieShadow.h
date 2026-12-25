// SPDX-License-Identifier: GPL-3.0-only
#ifndef MSBD_GENIE_SHADOW_H
#define MSBD_GENIE_SHADOW_H
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>

// One compact penumbra in screen points. Use the same profile for the
// flying texture, held picture and live page, without an opacity transition.
static inline void MSBDGenieShadowApply(CALayer *layer, CGPathRef silhouette) {
    layer.shadowColor = UIColor.blackColor.CGColor;
    layer.shadowOpacity = 0.43f;
    layer.shadowRadius = 19.;
    layer.shadowOffset = CGSizeMake(0., 7.);
    layer.shadowPath = silhouette;
}
static inline void MSBDGenieShadowRest(CALayer *layer) {
    CGPathRef p = CGPathCreateWithRect(layer.bounds, NULL);
    MSBDGenieShadowApply(layer, p);
    CGPathRelease(p);
}
#endif
