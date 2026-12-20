#import "TSPrefix.h"
#import <objc/runtime.h>
#import <math.h>

static const void *kCMCardBundleIDKey = &kCMCardBundleIDKey;
static IMP gCMOrigLayoutSubviews = NULL;

static BOOL CMIsCardContainer(UIView *view) {
    if (![view isKindOfClass:[UIView class]]) return NO;
    for (NSString *name in @[@"SBFluidSwitcherItemContainerView", @"SBMainSwitcherItemContainerView"]) {
        Class cls = NSClassFromString(name);
        if (cls && [view isKindOfClass:cls]) return YES;
    }
    return NO;
}

static NSString *CMNormalizeBundleID(NSString *candidate) {
    if (![candidate isKindOfClass:[NSString class]] || candidate.length == 0 || candidate.length > 255) return nil;
    NSString *value = [candidate stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSRange slash = [value rangeOfString:@"/"];
    if (slash.location != NSNotFound) value = [value substringToIndex:slash.location];
    if ([value hasPrefix:@"application:"]) value = [value substringFromIndex:12];
    NSArray<NSString *> *parts = [value componentsSeparatedByString:@"."];
    if (parts.count < 2) return nil;
    NSCharacterSet *allowed = [NSCharacterSet characterSetWithCharactersInString:@"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-"];
    for (NSString *part in parts) {
        if (part.length == 0 || [part rangeOfCharacterFromSet:allowed.invertedSet].location != NSNotFound) return nil;
    }
    return value;
}

static NSString *CMFindBundleID(id object, NSUInteger depth, NSMutableSet<NSValue *> *visited) {
    if (!object || object == NSNull.null || depth > 3) return nil;
    if ([object isKindOfClass:[NSString class]]) return CMNormalizeBundleID(object);
    if ([object isKindOfClass:[NSArray class]]) {
        for (id item in (NSArray *)object) {
            NSString *found = CMFindBundleID(item, depth + 1, visited);
            if (found.length) return found;
        }
        return nil;
    }
    if ([object isKindOfClass:[NSDictionary class]]) {
        NSDictionary *dict = (NSDictionary *)object;
        for (NSString *key in @[@"bundleIdentifier", @"applicationBundleIdentifier", @"displayIdentifier", @"identifier", @"bundleID"]) {
            NSString *found = CMFindBundleID(dict[key], depth + 1, visited);
            if (found.length) return found;
        }
        for (id value in dict.allValues) {
            NSString *found = CMFindBundleID(value, depth + 1, visited);
            if (found.length) return found;
        }
        return nil;
    }
    if (![object isKindOfClass:[NSObject class]]) return nil;
    NSValue *identity = [NSValue valueWithNonretainedObject:object];
    if ([visited containsObject:identity]) return nil;
    [visited addObject:identity];

    NSArray<NSString *> *selectors = @[@"bundleIdentifier", @"applicationBundleIdentifier", @"displayIdentifier",
        @"identifier", @"bundleID", @"displayItem", @"displayItems", @"primaryDisplayItem",
        @"mainDisplayItem", @"appLayout", @"rolesToLayoutItemsMap", @"representedItem", @"item",
        @"application", @"app"];
    for (NSString *name in selectors) {
        id value = TSMsg0(object, name.UTF8String);
        if (!value || value == object) continue;
        NSString *found = CMFindBundleID(value, depth + 1, visited);
        if (found.length) return found;
    }
    return nil;
}

static NSString *CMBundleIDForCard(UIView *card) {
    if (!card) return nil;
    NSString *cached = objc_getAssociatedObject(card, kCMCardBundleIDKey);
    if (cached.length) return cached;
    NSString *found = CMFindBundleID(card, 0, [NSMutableSet set]);
    if (found.length) objc_setAssociatedObject(card, kCMCardBundleIDKey, found, OBJC_ASSOCIATION_COPY_NONATOMIC);
    return found;
}

static UIView *CMCardAtWindowPoint(UIWindow *window, CGPoint point) {
    if (!window) return nil;
    UIView *hit = [window hitTest:point withEvent:nil];
    for (UIView *view = hit; view; view = view.superview) {
        if (CMIsCardContainer(view)) return view;
    }
    return nil;
}

@interface CMCardPairGestureTarget : NSObject <UIGestureRecognizerDelegate>
+ (instancetype)shared;
- (void)handlePan:(UIPanGestureRecognizer *)gesture;
@end

@implementation CMCardPairGestureTarget

+ (instancetype)shared {
    static CMCardPairGestureTarget *target;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ target = [[CMCardPairGestureTarget alloc] init]; });
    return target;
}

- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gesture {
    if (![gesture isKindOfClass:[UIPanGestureRecognizer class]]) return NO;
    if ([TSSplitManager shared].active || [TSSplitManager shared].preparing) return NO;
    UIPanGestureRecognizer *pan = (UIPanGestureRecognizer *)gesture;
    CGPoint velocity = [pan velocityInView:pan.view];
    return hypot(velocity.x, velocity.y) > 70.0;
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture
 shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other {
    return YES;
}

- (void)handlePan:(UIPanGestureRecognizer *)gesture {
    @try {
        UIView *sourceCard = gesture.view;
        if (gesture.state == UIGestureRecognizerStateBegan) {
            NSString *source = CMBundleIDForCard(sourceCard);
            id scene = source.length ? [TSSceneBridge sceneForBundleID:source] : nil;
            objc_setAssociatedObject(gesture, @selector(handlePan:), source, OBJC_ASSOCIATION_COPY_NONATOMIC);
            objc_setAssociatedObject(gesture, @selector(gestureRecognizerShouldBegin:), scene, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            TSLog(@"switcher drag begin source=%@ scene=%@", source ?: @"<unresolved>", scene ? @"yes" : @"no");
            return;
        }
        if (gesture.state == UIGestureRecognizerStateCancelled || gesture.state == UIGestureRecognizerStateFailed) {
            objc_setAssociatedObject(gesture, @selector(handlePan:), nil, OBJC_ASSOCIATION_ASSIGN);
            objc_setAssociatedObject(gesture, @selector(gestureRecognizerShouldBegin:), nil, OBJC_ASSOCIATION_ASSIGN);
            return;
        }
        if (gesture.state != UIGestureRecognizerStateEnded) return;

        NSString *source = objc_getAssociatedObject(gesture, @selector(handlePan:));
        id sourceScene = objc_getAssociatedObject(gesture, @selector(gestureRecognizerShouldBegin:));
        UIWindow *window = sourceCard.window;
        CGPoint point = [gesture locationInView:window];
        UIView *targetCard = CMCardAtWindowPoint(window, point);
        NSString *target = targetCard && targetCard != sourceCard ? CMBundleIDForCard(targetCard) : nil;
        objc_setAssociatedObject(gesture, @selector(handlePan:), nil, OBJC_ASSOCIATION_ASSIGN);
        objc_setAssociatedObject(gesture, @selector(gestureRecognizerShouldBegin:), nil, OBJC_ASSOCIATION_ASSIGN);

        if (!source.length || !target.length || [source isEqualToString:target] || !sourceScene) {
            TSLog(@"switcher pair cancelled source=%@ target=%@ scene=%d", source ?: @"<none>", target ?: @"<none>", sourceScene != nil);
            return;
        }
        NSString *top = source;
        NSString *bottom = target;
        id pinnedScene = sourceScene;
        TSLog(@"switcher pair drop source=%@ target=%@; commit deferred", top, bottom);
        dispatch_async(dispatch_get_main_queue(), ^{
            @try {
                if (![[TSSplitManager shared] startSplitTop:top bottom:bottom originScene:pinnedScene])
                    TSLog(@"switcher pair request rejected");
            } @catch (NSException *exception) {
                TSLog(@"switcher pair request exception %@", exception.name);
            }
        });
    } @catch (NSException *exception) {
        TSLog(@"switcher drag callback rejected %@", exception.name);
    }
}

@end

static void CMInstallPanOnCard(UIView *card) {
    if (!CMIsCardContainer(card) || objc_getAssociatedObject(card, @selector(handlePan:))) return;
    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:[CMCardPairGestureTarget shared]
                                                                          action:@selector(handlePan:)];
    pan.minimumNumberOfTouches = 1;
    pan.maximumNumberOfTouches = 1;
    pan.cancelsTouchesInView = NO;
    pan.delaysTouchesBegan = NO;
    pan.delegate = [CMCardPairGestureTarget shared];
    [card addGestureRecognizer:pan];
    objc_setAssociatedObject(card, @selector(handlePan:), pan, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void CMLayoutSubviews(id self, SEL command) {
    if (gCMOrigLayoutSubviews) ((void (*)(id, SEL))gCMOrigLayoutSubviews)(self, command);
    @try {
        if ([NSThread isMainThread] && [self isKindOfClass:[UIView class]]) CMInstallPanOnCard((UIView *)self);
    } @catch (NSException *exception) {
        TSLog(@"card recognizer attach rejected %@", exception.name);
    }
}

static BOOL gCMHookInstalled = NO;
static NSInteger gCMInstallAttempts = 0;

void TSInstallCardMerge(void) {
    if (gCMHookInstalled) return;
    Class cls = NSClassFromString(@"SBFluidSwitcherItemContainerView");
    if (!cls) cls = NSClassFromString(@"SBMainSwitcherItemContainerView");
    if (!cls) {
        if (gCMInstallAttempts++ < 120) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                @try { TSInstallCardMerge(); } @catch (__unused NSException *e) {}
            });
            if (gCMInstallAttempts == 1) TSLog(@"switcher card class not loaded yet; retrying");
        } else {
            TSLog(@"no supported switcher card class on this OS");
        }
        return;
    }
    SEL selector = sel_registerName("layoutSubviews");
    Method method = class_getInstanceMethod(cls, selector);
    if (!method) {
        TSLog(@"switcher card has no layoutSubviews");
        return;
    }
    const char *encoding = method_getTypeEncoding(method);
    NSMethodSignature *signature = [NSMethodSignature signatureWithObjCTypes:encoding];
    if (!signature || signature.numberOfArguments != 2 || *TSType(signature.methodReturnType) != 'v') {
        TSLog(@"switcher layout ABI rejected");
        return;
    }
    IMP original = method_getImplementation(method);
    if (class_addMethod(cls, selector, (IMP)CMLayoutSubviews, encoding)) {
        gCMOrigLayoutSubviews = original;
    } else {
        gCMOrigLayoutSubviews = class_replaceMethod(cls, selector, (IMP)CMLayoutSubviews, encoding);
    }
    gCMHookInstalled = gCMOrigLayoutSubviews != NULL;
    TSLog(@"native switcher card hook installed class=%@ ready=%d", NSStringFromClass(cls), gCMHookInstalled);
}
