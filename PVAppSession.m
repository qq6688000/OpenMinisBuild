#import "PVAppSession.h"
#import <objc/message.h>
#import <math.h>

FOUNDATION_EXPORT void PVLog(NSString *stage);

// Keep private declarations local. A typed init preserves ARC's init ownership rules.
@protocol PVSceneLayerContainer <NSObject>
- (instancetype)initWithScene:(id)scene debugDescription:(NSString *)description;
@end

static id PVSessionObject(id target, SEL selector) {
    return target && [target respondsToSelector:selector]
        ? ((id (*)(id, SEL))objc_msgSend)(target, selector) : nil;
}

static BOOL PVSessionUsableBounds(CGRect bounds) {
    return isfinite(bounds.origin.x) && isfinite(bounds.origin.y) &&
        isfinite(bounds.size.width) && isfinite(bounds.size.height) &&
        bounds.size.width > 0 && bounds.size.height > 0;
}

static NSString *PVSessionLogIdentifier(NSString *identifier) {
    if (!identifier.length) return @"none";
    NSString *clean = [[identifier componentsSeparatedByCharactersInSet:
        NSCharacterSet.controlCharacterSet] componentsJoinedByString:@"_"];
    return clean.length > 160 ? [[clean substringToIndex:160] stringByAppendingString:@"…"] : clean;
}

// Each operation is isolated so a removal exception cannot skip invalidation.
static void PVSessionDisposeHost(UIView *host) {
    if (!host) return;
    @try {
        [host removeFromSuperview];
    } @catch (NSException *exception) {
        PVLog([@"session-remove-exception:" stringByAppendingString:exception.name]);
    }
    @try {
        SEL invalidate = NSSelectorFromString(@"invalidate");
        if ([host respondsToSelector:invalidate])
            ((void (*)(id, SEL))objc_msgSend)(host, invalidate);
    } @catch (NSException *exception) {
        // Do not log exception.reason: private framework errors can contain user data.
        PVLog([@"session-invalidate-exception:" stringByAppendingString:exception.name]);
    }
}

@interface PVAppSession ()
@property(nonatomic, copy, readwrite) NSString *bundleID;
@property(nonatomic, strong, readwrite, nullable) UIView *hostView;
@property(nonatomic, readwrite, getter=isAttached) BOOL attached;
@property(nonatomic, weak, nullable) UIView *container;
@property(nonatomic, strong, nullable) id scene;
@property(nonatomic, copy, nullable) NSString *sceneIdentifier;
@property(nonatomic, copy) NSArray<UIView *> *hostedViews;
- (NSUInteger)pv_liveHostCount;
- (void)pv_applyViewport;
@end

@implementation PVAppSession

- (instancetype)initWithBundleID:(NSString *)bundleID {
    if ((self = [super init])) {
        _bundleID = [bundleID isKindOfClass:NSString.class] ? [bundleID copy] : @"";
        _hostedViews = @[];
    }
    return self;
}

- (NSUInteger)pv_liveHostCount {
    UIView *host = self.hostView;
    if (!host) return 0;
    NSUInteger count = 0;
    for (UIView *child in self.hostedViews)
        if (child != host && [child isDescendantOfView:host]) count++;
    return count;
}

- (void)pv_applyViewport {
    UIView *container = self.container;
    UIView *host = self.hostView;
    if (!container || !host) return;
    host.frame = container.bounds;
    [host setNeedsLayout];
    [host layoutIfNeeded];
    // Resize only actual factory-returned host views, not UIKit's internal helpers.
    for (UIView *child in self.hostedViews) {
        if (child == host || ![child isDescendantOfView:host]) continue;
        UIView *parent = child.superview;
        if (parent) child.frame = [host convertRect:host.bounds toView:parent];
    }
}

- (void)startInContainer:(UIView *)container completion:(void (^)(BOOL, NSString *))completion {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self startInContainer:container completion:completion];
        });
        return;
    }

    [self stop];
    BOOL success = NO;
    NSString *status = @"未能连接应用场景";
    NSString *phase = @"校验宿主参数";
    @try {
        do {
            if (![container isKindOfClass:UIView.class] || !PVSessionUsableBounds(container.bounds)) {
                status = @"显示区域无效或尺寸为零，请展开面板后重试";
                break;
            }
            if (!self.bundleID.length || [self.bundleID rangeOfCharacterFromSet:
                    NSCharacterSet.whitespaceAndNewlineCharacterSet].location != NSNotFound) {
                status = @"应用 Bundle ID 无效，请重新选择应用";
                break;
            }
            if (![NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.springboard"]) {
                status = @"真实应用场景宿主只能在 SpringBoard 进程中使用";
                break;
            }

            phase = @"枚举现有应用场景";
            Class managerClass = NSClassFromString(@"FBSceneManager");
            id manager = PVSessionObject(managerClass, NSSelectorFromString(@"sharedInstance"));
            SEL enumerate = NSSelectorFromString(@"enumerateScenesWithBlock:");
            if (!manager || ![manager respondsToSelector:enumerate]) {
                status = @"当前系统未提供 FBSceneManager 场景枚举接口";
                break;
            }
            NSMutableArray *matches = [NSMutableArray new];
            __block NSUInteger sceneCount = 0;
            NSString *bundleID = self.bundleID;
            // Never substitute UIApplication.connectedScenes, snapshots, or unrelated scenes.
            void (^visit)(id) = ^(id candidate) {
                sceneCount++;
                id identifier = PVSessionObject(candidate, NSSelectorFromString(@"identifier"));
                if ([identifier isKindOfClass:NSString.class] &&
                    [identifier containsString:bundleID] && ![matches containsObject:candidate])
                    [matches addObject:candidate];
            };
            ((void (*)(id, SEL, id))objc_msgSend)(manager, enumerate, visit);
            PVLog([NSString stringWithFormat:@"session-scenes count=%lu matches=%lu",
                (unsigned long)sceneCount, (unsigned long)matches.count]);
            if (!matches.count) {
                status = @"FBSceneManager 中没有该应用的现有场景；请先点“全屏打开”，待应用显示后返回重试";
                break;
            }
            if (matches.count != 1) {
                status = @"该 Bundle ID 对应多个场景，无法安全确定目标；未连接任何场景";
                break;
            }
            id scene = matches.firstObject;
            NSString *identifier = PVSessionObject(scene, NSSelectorFromString(@"identifier"));
            if (![identifier isKindOfClass:NSString.class] || ![identifier containsString:bundleID]) {
                status = @"应用场景在连接前已改变，请重试";
                break;
            }
            self.scene = scene;
            self.sceneIdentifier = identifier;
            PVLog([NSString stringWithFormat:@"session-scene id=%@", PVSessionLogIdentifier(identifier)]);

            phase = @"创建场景图层容器";
            Class hostClass = NSClassFromString(@"_UISceneLayerHostContainerView");
            SEL initializer = NSSelectorFromString(@"initWithScene:debugDescription:");
            SEL hostScene = NSSelectorFromString(@"scene");
            SEL createHost = NSSelectorFromString(@"_createHostViewForLayer:");
            SEL invalidate = NSSelectorFromString(@"invalidate");
            if (!hostClass || ![hostClass isSubclassOfClass:UIView.class] ||
                ![hostClass instancesRespondToSelector:initializer] ||
                ![hostClass instancesRespondToSelector:hostScene] ||
                ![hostClass instancesRespondToSelector:createHost] ||
                ![hostClass instancesRespondToSelector:invalidate]) {
                status = @"当前系统缺少兼容的真实场景图层宿主接口";
                break;
            }
            UIView *host = (UIView *)[(id<PVSceneLayerContainer>)[hostClass alloc]
                initWithScene:scene debugDescription:@"PVAppSession R4"];
            // Retain immediately so every subsequent failure invalidates the partial host.
            self.hostView = host;
            if (![host isKindOfClass:UIView.class] || ![host respondsToSelector:createHost] ||
                ![host respondsToSelector:invalidate] || PVSessionObject(host, hostScene) != scene) {
                status = @"系统未能为所选应用创建匹配的场景容器";
                break;
            }
            self.container = container;
            host.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            host.translatesAutoresizingMaskIntoConstraints = YES;
            host.clipsToBounds = YES;
            host.frame = container.bounds;

            phase = @"读取场景图层";
            id layerManager = PVSessionObject(scene, NSSelectorFromString(@"layerManager"));
            SEL layersSelector = NSSelectorFromString(@"layers");
            if (!layerManager || ![layerManager respondsToSelector:layersSelector]) {
                status = @"所选场景没有可用的图层管理接口";
                break;
            }
            id layers = PVSessionObject(layerManager, layersSelector);
            if (![layers isKindOfClass:NSOrderedSet.class] &&
                ![layers isKindOfClass:NSArray.class] && ![layers isKindOfClass:NSSet.class]) {
                status = @"系统未返回可枚举的场景图层，应用可能尚未完成显示";
                break;
            }
            // FBSceneLayerManager.layers is an NSOrderedSet on iOS 16.
            id snapshot = [layers copy];
            NSUInteger layerCount = [snapshot count];
            PVLog([NSString stringWithFormat:@"session-layers id=%@ layers=%lu",
                PVSessionLogIdentifier(identifier), (unsigned long)layerCount]);
            if (!layerCount) {
                status = @"应用场景已存在，但尚无可托管图层；请先全屏打开并显示应用后重试";
                break;
            }

            phase = @"创建真实图层宿主视图";
            NSMutableArray<UIView *> *hostedViews = [NSMutableArray new];
            BOOL invalidHost = NO;
            for (id layer in snapshot) {
                id result = ((id (*)(id, SEL, id))objc_msgSend)(host, createHost, layer);
                if (!result) continue; // Some layers are not eligible for presentation.
                if (![result isKindOfClass:UIView.class] || result == host || result == container) {
                    status = @"系统返回了无效的图层宿主视图";
                    invalidHost = YES;
                    break;
                }
                UIView *child = result;
                if ([hostedViews containsObject:child]) continue;
                child.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
                child.frame = host.bounds;
                if (child.superview != host) [host addSubview:child];
                [hostedViews addObject:child];
            }
            self.hostedViews = hostedViews;
            // An unexpected non-view result is a hard failure, even after partial creation.
            if (invalidHost) break;
            NSUInteger createdCount = [self pv_liveHostCount];
            PVLog([NSString stringWithFormat:@"session-hosts id=%@ layers=%lu hosts=%lu",
                PVSessionLogIdentifier(identifier), (unsigned long)layerCount, (unsigned long)createdCount]);
            if (!createdCount) {
                status = @"场景图层未生成任何真实宿主视图；应用可能尚未显示或已挂起，请全屏打开后重试";
                break;
            }

            phase = @"连接并布局图层宿主";
            [container addSubview:host];
            [self pv_applyViewport];
            NSUInteger attachedCount = [self pv_liveHostCount];
            if (host.superview != container || !PVSessionUsableBounds(host.bounds) || !attachedCount) {
                status = @"布局后没有实际连接的图层宿主视图，未建立宿主会话";
                break;
            }
            // Success means real factory-returned host views are in the requested hierarchy.
            // It is not a promise that a suspended app will render or receive all input.
            self.attached = YES;
            success = YES;
            status = @"真实图层宿主已连接（不改变应用前台状态）";
            PVLog([NSString stringWithFormat:@"session-attached id=%@ layers=%lu hosts=%lu",
                PVSessionLogIdentifier(identifier), (unsigned long)layerCount, (unsigned long)attachedCount]);
        } while (NO);
    } @catch (NSException *exception) {
        success = NO;
        status = [NSString stringWithFormat:@"%@时发生系统异常（%@），未建立宿主会话", phase, exception.name];
        PVLog([NSString stringWithFormat:@"session-start-exception phase=%@ name=%@", phase, exception.name]);
    }
    if (!success) {
        [self stop];
        PVLog([@"session-not-attached phase=" stringByAppendingString:phase]);
    }
    // Keep the caller's code outside the framework exception boundary; call exactly once.
    if (completion) completion(success, status);
}

- (void)updateViewport {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self updateViewport]; });
        return;
    }
    if (!self.hostView) return;
    @try {
        UIView *container = self.container;
        if (!container || self.hostView.superview != container || !PVSessionUsableBounds(container.bounds)) {
            PVLog(@"session-viewport-detached-or-empty");
            [self stop];
            return;
        }
        [self pv_applyViewport];
        if (![self pv_liveHostCount]) {
            PVLog(@"session-viewport-no-hosts");
            [self stop];
        }
    } @catch (NSException *exception) {
        PVLog([@"session-viewport-exception:" stringByAppendingString:exception.name]);
        [self stop];
    }
}

- (void)stop {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self stop]; });
        return;
    }
    UIView *host = self.hostView;
    NSString *identifier = self.sceneIdentifier;
    self.attached = NO;
    self.hostView = nil;
    self.hostedViews = @[];
    self.scene = nil;
    self.sceneIdentifier = nil;
    self.container = nil;
    PVSessionDisposeHost(host);
    if (host) PVLog([NSString stringWithFormat:@"session-stopped id=%@", PVSessionLogIdentifier(identifier)]);
}

- (void)dealloc {
    UIView *host = _hostView;
    if (!host) return;
    if (NSThread.isMainThread) {
        PVSessionDisposeHost(host);
    } else {
        // Never capture a deallocating self; retain only the host until main-thread teardown.
        dispatch_async(dispatch_get_main_queue(), ^{ PVSessionDisposeHost(host); });
    }
}

@end
