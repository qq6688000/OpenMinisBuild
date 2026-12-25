// SPDX-License-Identifier: GPL-3.0-only
#ifndef MSBD_GENIE_MINIMIZE_H
#define MSBD_GENIE_MINIMIZE_H
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import "MSBDGenieGeometry.h"
#import "MSBDGenieShadow.h"
#import "../common/DockSide.h"

static inline int MSBDGenieDockEdge(int dockSide) {
    return dockSide == MSBDDockLeft ? MSBDGenieLeft :
           dockSide == MSBDDockRight ? MSBDGenieRight : MSBDGenieBottom;
}

static inline UIImage *MSBDGenieCapture(CGSize size, CGFloat screenScale, BOOL (^draw)(void)) {
    if (size.width < 2 || size.height < 2 || !isfinite(size.width) || !isfinite(size.height)) return nil;
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.opaque = NO;
    format.scale = MIN(MIN(2., MAX(1., screenScale)), 1800. / MAX(size.width, size.height));
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size format:format];
    __block BOOL drew = NO;
    UIImage *image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) { drew = draw(); }];
    return drew && image.CGImage ? image : nil;
}

static inline UIImage *MSBDGenieCaptureView(UIView *source) {
    CGRect area = (CGRect){CGPointZero, source.bounds.size};
    return MSBDGenieCapture(area.size, source.window.screen.scale, ^BOOL{
        return [source drawViewHierarchyInRect:area afterScreenUpdates:NO];
    });
}

static const char kMSBDGenieProxy;

// Stop only the in-flight picture; the original window's restore still runs normally.
static inline void MSBDGenieCancel(UIView *source) {
    UIView *proxy = objc_getAssociatedObject(source, &kMSBDGenieProxy);
    if (!proxy) return;
    objc_setAssociatedObject(source, &kMSBDGenieProxy, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [proxy removeFromSuperview];
    [proxy.layer removeAllAnimations];
    [proxy.layer.mask removeAllAnimations];
    for (CALayer *s in proxy.layer.sublayers) {
        [s removeAllAnimations];
        if (s.mask) { [s.mask removeAllAnimations]; for (CALayer *t in s.sublayers) [t removeAllAnimations]; }
    }
}

static inline void MSBDGenieTrack(CALayer *layer, NSString *key, NSArray *values,
                                  NSArray *times, CFTimeInterval start, CFTimeInterval duration) {
    CAKeyframeAnimation *animation = [CAKeyframeAnimation animationWithKeyPath:key];
    animation.keyTimes = times;
    animation.values = values;
    animation.beginTime = start;
    animation.duration = duration;
    animation.fillMode = kCAFillModeBackwards;
    animation.calculationMode = kCAAnimationLinear;
    [layer addAnimation:animation forKey:key];
}

typedef struct { double left, right; } MSBDGenieEdgePair;

static inline MSBDGenieEdgePair MSBDGenieEdges(double t, double along,
                                               double mouth, double direction,
                                               double cross, double targetCross, double aperture,
                                               double extraTaper) {
    double depth = MSBDGenieProfileDepth(t, along, mouth, direction, extraTaper);
    double width = MSBDGenieSlimWidth(t, depth, aperture);
    double center = MSBDGenieRefCenter(cross * 0.5, targetCross, MSBDGenieRefWidth(t, depth));
    return (MSBDGenieEdgePair){center - cross * width * 0.5, center + cross * width * 0.5};
}

static inline MSBDGenieEdgePair MSBDGenieFlowEdges(MSBDGenieDockFlow flow, double t, double along,
                                                  double mouth, double direction, double cross,
                                                  double targetCross, double aperture, double taper) {
    if (!flow.enabled) return MSBDGenieEdges(t,along,mouth,direction,cross,targetCross,aperture,taper);
    double open = MSBDGenieFlowOpen(flow,t,along);
    return (MSBDGenieEdgePair){
        (targetCross-cross*flow.aperture*.5)*(1.-open),
        (targetCross+cross*flow.aperture*.5)*(1.-open)+cross*open
    };
}

#if MSBD_GENIE_STAGE_MESH
#import "MSBDGenieContinuousMesh.h"
#endif

static inline CATransform3D MSBDGeniePatchTransform(BOOL horizontal, double a, double b,
                                                  MSBDGenieEdgePair first, MSBDGenieEdgePair last) {
    double w0 = first.right - first.left, w1 = last.right - last.left;
    double q = w0 / w1;
    // Perspective map of a unit texture tile to a trapezoid. Adjacent tiles
    // use the same cross-section at their joint; there are no rectangular steps.
    CATransform3D m = CATransform3DIdentity;
    if (horizontal) {
        m.m11 = b * q - a; m.m12 = last.left * q - first.left; m.m14 = q - 1.;
        m.m22 = w0; m.m41 = a; m.m42 = first.left;
    } else {
        m.m11 = w0;
        m.m21 = last.left * q - first.left; m.m22 = b * q - a; m.m24 = q - 1.;
        m.m41 = first.left; m.m42 = a;
    }
    return m;
}

static inline NSArray *MSBDGenieOutline(NSArray<NSNumber *> *times, BOOL horizontal,
                                       double cross, double near, double far,
                                       double targetAlong, double targetCross, double aperture,
                                       double extraTaper, MSBDGenieDockFlow flow) {
    const int count = 96;
    NSMutableArray *paths = [NSMutableArray arrayWithCapacity:times.count];
    for (NSNumber *sample in times) {
        double t = sample.doubleValue;
        MSBDGenieFlowFrame frame = MSBDGenieFlowAt(flow,t,near,far,targetAlong);
        double mouth = frame.mouth, end = frame.end;
        CGMutablePathRef path = CGPathCreateMutable();
        for (int side = 0; side < 2; ++side) {
            for (int i = 0; i <= count; ++i) {
                double u = (side == 0 ? i : count - i) / (double)count;
                // Resample the visible interval. This keeps path topology identical
                // and its terminal cross section exactly on the entry plane.
                double a = MSBDGenieFlowClip(flow, mouth), b = MSBDGenieFlowClip(flow, end);
                double along = a + (b - a) * u;
                MSBDGenieEdgePair e = MSBDGenieFlowEdges(flow,t,along,mouth,far-near,cross,targetCross,aperture,extraTaper);
                double c = side == 0 ? e.left : e.right;
                CGPoint pt = horizontal ? CGPointMake(along, c) : CGPointMake(c, along);
                if (!side && !i) CGPathMoveToPoint(path, NULL, pt.x, pt.y);
                else CGPathAddLineToPoint(path, NULL, pt.x, pt.y);
            }
        }
        CGPathCloseSubpath(path);
        [paths addObject:(__bridge id)path];
        CGPathRelease(path);
    }
    return paths;
}

// Deform an in-memory image only. Both clients retain their original completion/state changes.
static inline BOOL MSBDGeniePlayTimed(UIView *source, UIImage *image, CGPoint destination,
                                     NSTimeInterval delay, BOOL lastWindow, CGSize iconSize, int dockEdge, BOOL reverse, BOOL carriesShadow,
                                     void (^onStart)(void), void (^onEnd)(void)) {
    UIView *host = source.superview;
    CGFloat w = source.bounds.size.width, h = source.bounds.size.height;
    if (!host || !source.window || !image.CGImage || w < 2 || h < 2 ||
        !isfinite(destination.x) || !isfinite(destination.y) || !CGAffineTransformIsIdentity(source.transform))
        return NO;
    MSBDGenieRoute route = MSBDGenieRouteFor(dockEdge, w, h, destination.x, destination.y);
    const BOOL horizontal = route.horizontal;
    CGFloat length = horizontal ? w : h;
    CGFloat cross = horizontal ? h : w;
    CGFloat targetAlong = horizontal ? destination.x : destination.y;
    CGFloat targetCross = horizontal ? destination.y : destination.x;
    BOOL towardLow = route.towardLow;
    // If an off-screen window is entirely past its Dock icon, do not invert
    // the mesh; hand that exceptional case to the existing fallback.
    if (towardLow ? targetAlong > length : targetAlong < 0.) return NO;
    double near = towardLow ? 0. : length, far = towardLow ? length : 0.;
    double extraTaper = route.extraTaper;
    MSBDGenieCancel(source);
    CGRect extent = CGRectInset(CGRectUnion((CGRect){CGPointZero, source.bounds.size},
                                             (CGRect){destination, CGSizeMake(1., 1.)}), -3., -3.);
    const NSUInteger strips = 60, samples = 57;
    MSBDGenieDockFlow flow = MSBDGenieDockFlowFor(dockEdge,near,far,targetAlong,cross,
        horizontal ? iconSize.width : iconSize.height, horizontal ? iconSize.height : iconSize.width);
    const CFTimeInterval duration = flow.enabled ? (horizontal ? 0.45 : 0.46) : 0.43;
    MSBDGenieFlowFrame frames[57];
    const double aperture = MSBDGenieMouth(cross, horizontal ? iconSize.height : iconSize.width);
    NSMutableArray<NSNumber *> *times = [NSMutableArray arrayWithCapacity:samples];
    NSMutableArray<NSNumber *> *shapeTimes = [NSMutableArray arrayWithCapacity:samples];
    NSMutableArray<NSNumber *> *opacities = [NSMutableArray arrayWithCapacity:samples];
    for (NSUInteger j = 0; j < samples; ++j) {
        double t = MSBDGenieSampleTime((unsigned)j,(unsigned)samples,reverse);
        [times addObject:@(MSBDGenieSampleTime((unsigned)j,(unsigned)samples,NO))];
        [shapeTimes addObject:@(t)];
        frames[j] = MSBDGenieFlowAt(flow,t,near,far,targetAlong);
        [opacities addObject:@(flow.enabled ? 1. - MSBDGenieSettle((t - .966) / .034)
                                          : MSBDGenieRefOpacity(t))];
    }

    NSArray *paths = MSBDGenieOutline(shapeTimes, horizontal, cross, near, far, targetAlong, targetCross, aperture, extraTaper, flow);
#if MSBD_GENIE_STAGE_MESH
    if (dockEdge==MSBDGenieLeft || dockEdge==MSBDGenieRight || dockEdge==MSBDGenieBottom) {
        // A CAMetalLayer really clips at its drawable edges. The union of the
        // source and the icon centre is insufficient: the mouth spans both
        // sides of an off-axis icon. Use the already-clipped visible contour
        // (not the raw mesh overshoot behind the Dock) at every keyframe.
        // Zero-area terminal paths still have finite min/max coordinates.
        for (id path in paths) {
            CGRect b=CGPathGetPathBoundingBox((__bridge CGPathRef)path);
            if (CGRectIsNull(b)||CGRectIsInfinite(b)||!isfinite(b.origin.x)||!isfinite(b.origin.y)||
                !isfinite(b.size.width)||!isfinite(b.size.height)) continue;
            extent=CGRectUnion(extent,CGRectInset(b,-2.,-2.));
        }
    }
#endif
    UIView *proxy = [[UIView alloc] initWithFrame:CGRectOffset(extent, CGRectGetMinX(source.frame),
                                                              CGRectGetMinY(source.frame))];
    proxy.bounds = extent;
    proxy.userInteractionEnabled = NO;
    proxy.accessibilityElementsHidden = YES;
    proxy.clipsToBounds = NO;

    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [host insertSubview:proxy aboveSubview:source];
    objc_setAssociatedObject(source, &kMSBDGenieProxy, proxy, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __weak UIView *weakSource = source;
    [CATransaction setCompletionBlock:^{
        [proxy removeFromSuperview];
        UIView *live = weakSource;
        if (!live || objc_getAssociatedObject(live, &kMSBDGenieProxy) != proxy) return;
        objc_setAssociatedObject(live, &kMSBDGenieProxy, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (onEnd) onEnd();
    }];
    CALayer *surface = proxy.layer;
    if (carriesShadow) {
        // The single AA content mask must not clip the shadow outside it.
        surface = [CALayer layer];
        surface.bounds = extent;
        surface.position = CGPointMake(CGRectGetMidX(extent), CGRectGetMidY(extent));
        [proxy.layer addSublayer:surface];
    }
    BOOL continuous = NO;
#if MSBD_GENIE_STAGE_MESH
    MSBDGenieContinuousView *mesh = nil;
    if (dockEdge == MSBDGenieLeft || dockEdge == MSBDGenieRight || dockEdge == MSBDGenieBottom) {
        mesh = MSBDGenieCreateContinuous(image, extent, shapeTimes, frames, flow, horizontal, towardLow, cross,
                                         far-near, targetCross, aperture, extraTaper, source.window.screen.scale, !reverse);
        if (mesh) { [surface addSublayer:mesh.layer]; continuous=YES; }
    }
#endif
    NSMutableArray<NSArray *> *stripTransforms = continuous ? nil : [NSMutableArray arrayWithCapacity:strips];
    NSMutableArray<CALayer *> *stripLayers = continuous ? nil : [NSMutableArray arrayWithCapacity:strips];
    for (NSUInteger r = 0; !continuous && r < strips; ++r) {
        // Subpixel overlap only where tiles meet; the one AA silhouette clips
        // the outside rather than antialiasing each edge and showing its seams.
        double a = MAX(0., r * length / strips - 0.45);
        double b = MIN(length, (r + 1) * length / strips + 0.45);
        double da = towardLow ? a / length : 1. - a / length, db = towardLow ? b / length : 1. - b / length;
        CALayer *layer = [CALayer layer];
        layer.anchorPoint = CGPointZero;
        layer.bounds = CGRectMake(0., 0., 1., 1.);
        layer.contents = (__bridge id)image.CGImage;
        layer.contentsGravity = kCAGravityResize;
        layer.contentsScale = image.scale;
        layer.minificationFilter = kCAFilterTrilinear;
        layer.magnificationFilter = kCAFilterLinear;
        layer.allowsEdgeAntialiasing = NO;
        layer.contentsRect = horizontal ? CGRectMake(a / length, 0, (b - a) / length, 1)
                                        : CGRectMake(0, a / length, 1, (b - a) / length);
        NSMutableArray<NSValue *> *matrices = [NSMutableArray arrayWithCapacity:samples];
        for (NSUInteger j = 0; j < samples; ++j) {
            double t = shapeTimes[j].doubleValue;
            MSBDGenieFlowFrame frame = frames[j];
            double mouth=frame.mouth, delta=frame.end-mouth;
            double x0=mouth+delta*da, x1=mouth+delta*db;
            MSBDGenieEdgePair e0 = MSBDGenieFlowEdges(flow,t,x0,mouth,far-near,cross,targetCross,aperture,extraTaper);
            MSBDGenieEdgePair e1 = MSBDGenieFlowEdges(flow,t,x1,mouth,far-near,cross,targetCross,aperture,extraTaper);
            // Extend texture by less than a point to cover the small difference
            // between polygon edges and the curved, antialiased silhouette.
            double pad = 0.7 * MSBDGenieEase(t / 0.15);
            e0.left -= pad; e0.right += pad;
            e1.left -= pad; e1.right += pad;
            CATransform3D m = MSBDGeniePatchTransform(horizontal, x0, x1, e0, e1);
            [matrices addObject:[NSValue valueWithCATransform3D:m]];
        }
        layer.transform = matrices.lastObject.CATransform3DValue;
        [surface addSublayer:layer];
        [stripLayers addObject:layer];
        [stripTransforms addObject:matrices];
    }
    // On mesh close the rendered image and its crop share one drawable. A
    // late drawable can no longer be intersected by a newer CA mask. Keep the
    // CA mask for reverse animation and the original strip fallback.
    const BOOL needsCAMask=!continuous || reverse;
    CAShapeLayer *mask = nil;
    if (needsCAMask) {
        mask = [CAShapeLayer layer];
        mask.bounds = extent;
        mask.position = CGPointMake(CGRectGetMidX(extent), CGRectGetMidY(extent));
        mask.contentsScale = source.window.screen.scale;
        mask.fillColor = UIColor.blackColor.CGColor;
        mask.allowsEdgeAntialiasing = YES;
        mask.path = (__bridge CGPathRef)paths.lastObject;
        surface.mask = mask;
    }

    CFTimeInterval start = CACurrentMediaTime() + MAX(0., delay) + (lastWindow ? 0.02 : 0.);
#if MSBD_GENIE_STAGE_MESH
    if (mesh && !reverse) [mesh startAt:start duration:duration holder:proxy];
#endif
    for (NSUInteger i = 0; i < stripLayers.count; ++i) {
        CALayer *layer = stripLayers[i];
        MSBDGenieTrack(layer, @"transform", stripTransforms[i], times, [layer convertTime:start fromLayer:nil], duration);
    }
    if (needsCAMask) MSBDGenieTrack(mask, @"path", paths, times, [mask convertTime:start fromLayer:nil], duration);
    proxy.layer.opacity = reverse ? 1. : 0.;
    MSBDGenieTrack(proxy.layer, @"opacity", opacities, times, [proxy.layer convertTime:start fromLayer:nil], duration);
    if (carriesShadow) {
        MSBDGenieShadowApply(proxy.layer, (__bridge CGPathRef)paths.lastObject);
        // Radius, offset and strength remain fixed. Only the shared output
        // silhouette moves; the existing window alpha applies to both.
        MSBDGenieTrack(proxy.layer, @"shadowPath", paths, times, [proxy.layer convertTime:start fromLayer:nil], duration);
    }
#if MSBD_GENIE_STAGE_MESH
    if (mesh && reverse && carriesShadow) {
        // Gate only the opening contour's opacity, never the mesh, the
        // original window, the existing animation clock, or its completion.
        NSUInteger visible=0;
        while (visible+1<samples && (opacities[visible].doubleValue<0.1 ||
               fabs(frames[visible].end-frames[visible].mouth)<1.)) ++visible;
        mesh.shadowEligibleAt=start+duration*times[visible].doubleValue;
        const float strength=proxy.layer.shadowOpacity;
        const double frame=1./MAX(60,source.window.screen.maximumFramesPerSecond);
        proxy.layer.shadowOpacity=0.;
        __weak UIView *weakProxy=proxy;
        mesh.firstWindowPresentation=^{
            UIView *held=weakProxy;
            CFTimeInterval left=start+duration-CACurrentMediaTime();
            if (!held.superview || left<frame) return;
            [CATransaction begin];
            [CATransaction setDisableActions:YES];
            held.layer.shadowOpacity=strength;
            CABasicAnimation *fade=[CABasicAnimation animationWithKeyPath:@"shadowOpacity"];
            fade.fromValue=@0.;
            fade.toValue=@(strength);
            fade.duration=MIN(left,2.*frame);
            [held.layer addAnimation:fade forKey:@"msbdGenieOpeningShadow"];
            [CATransaction commit];
        };
    }
    if (mesh && reverse) [mesh startAt:start duration:duration holder:proxy];
#endif
    if (onStart) onStart();
    [CATransaction commit];
    return YES;
}
static inline BOOL MSBDGenieFlyTimed(UIView *source, UIImage *image, CGPoint destination,
                                     NSTimeInterval delay, BOOL lastWindow, CGSize iconSize, int dockEdge,
                                     void (^onStart)(void), void (^onEnd)(void)) {
    return MSBDGeniePlayTimed(source,image,destination,delay,lastWindow,iconSize,dockEdge,NO,YES,onStart,onEnd);
}
static inline BOOL MSBDGenieUnfly(UIView *source, UIImage *image, CGPoint from,
                                  CGSize iconSize, int dockEdge, void (^onEnd)(void)) {
    return MSBDGeniePlayTimed(source,image,from,0.,NO,iconSize,dockEdge,YES,YES,nil,onEnd);
}
static inline BOOL MSBDGenieFly(UIView *source, UIImage *image, CGPoint destination,
                                NSTimeInterval delay, int dockEdge, void (^onStart)(void), void (^onEnd)(void)) {
    // Do not change shadow ownership for the legacy window engines.
    return MSBDGeniePlayTimed(source,image,destination,delay,NO,CGSizeZero,dockEdge,NO,NO,onStart,onEnd);
}
#endif
