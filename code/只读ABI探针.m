#import "TSPrefix.h"

void NSLogMsg(NSString *fmt, ...) {
    @autoreleasepool {
        va_list ap; va_start(ap, fmt);
        NSString *body = [[NSString alloc] initWithFormat:fmt arguments:ap];
        va_end(ap);
        NSString *line = [NSString stringWithFormat:@"[NewSplit %@] %@\n", @NS_VERSION, body];
        int fd = open(NS_LOG, O_WRONLY | O_CREAT | O_APPEND, 0644);
        if (fd >= 0) {
            const char *bytes = line.UTF8String;
            if (bytes) (void)write(fd, bytes, strlen(bytes));
            close(fd);
        }
    }
}

BOOL NSIsDisabled(void) {
    return access(NS_DISABLED, F_OK) == 0;
}

static BOOL NSTypeMatches(const char *actual, const char *wanted) {
    if (!actual || !wanted) return NO;
    while (*actual == 'r' || *actual == 'n' || *actual == 'N' || *actual == 'o' || *actual == 'O' || *actual == 'R' || *actual == 'V') actual++;
    while (*wanted == 'r' || *wanted == 'n' || *wanted == 'N' || *wanted == 'o' || *wanted == 'O' || *wanted == 'R' || *wanted == 'V') wanted++;
    return strcmp(actual, wanted) == 0;
}

static void NSProbeMethod(Class cls, NSString *selectorName, const char *wantedReturn, NSArray<NSString *> *wantedArgs) {
    SEL selector = NSSelectorFromString(selectorName);
    Method method = cls ? class_getInstanceMethod(cls, selector) : NULL;
    const char *actual = method ? method_getTypeEncoding(method) : NULL;
    NSMethodSignature *sig = method ? [NSMethodSignature signatureWithObjCTypes:actual] : nil;
    BOOL match = sig && wantedArgs && sig.numberOfArguments == wantedArgs.count + 2 &&
                 NSTypeMatches(sig.methodReturnType, wantedReturn);
    if (match) {
        for (NSUInteger i = 0; i < wantedArgs.count; i++) {
            if (!NSTypeMatches([sig getArgumentTypeAtIndex:i + 2], wantedArgs[i].UTF8String)) { match = NO; break; }
        }
    }
    NSLogMsg(@"abi class=%@ selector=%@ present=%d argc=%lu actual=%s return-wanted=%s arg-types-match=%d",
             cls ? NSStringFromClass(cls) : @"<missing>", selectorName, method != NULL,
             (unsigned long)(sig ? sig.numberOfArguments : 0), actual ?: "<none>", wantedReturn ?: "<none>", match);
}

static void NSProbeClass(NSString *className) {
    Class cls = NSClassFromString(className);
    NSLogMsg(@"class name=%@ present=%d superclass=%@",
             className, cls != Nil, cls ? NSStringFromClass(class_getSuperclass(cls)) : @"<none>");
}

static void NSRunReadOnlyProbe(void) {
    if (NSIsDisabled()) {
        NSLogMsg(@"probe disabled-by-file");
        return;
    }
    NSLogMsg(@"probe begin version=%@", @NS_VERSION);

    NSArray<NSString *> *classes = @[
        @"SBFluidSwitcherGestureWorkspaceTransaction",
        @"SBFluidSwitcherGestureManager",
        @"PVEntrySession", @"PVTaskSession", @"PVPairSession",
        @"PVScenePlacement", @"PVSavedSplit", @"SBAppLayout"
    ];
    for (NSString *name in classes) NSProbeClass(name);

    Class transaction = NSClassFromString(@"SBFluidSwitcherGestureWorkspaceTransaction");
    NSProbeMethod(transaction, @"_didComplete", "v", @[]);
    NSProbeMethod(transaction, @"handleTransitionRequestForGestureComplete:fromGestureManager:", "v", @[@"@", @"@"]);

    Class entry = NSClassFromString(@"PVEntrySession");
    NSProbeMethod(entry, @"requestForCompletingTransaction:request:manager:", "@", @[@"@", @"@", @"@"]);
    NSProbeMethod(entry, @"finish", "v", @[]);

    Class task = NSClassFromString(@"PVTaskSession");
    NSProbeMethod(task, @"beginPairWithLayout:transition:drawn:", "v", @[@"@", @"@", @"B"]);
    NSProbeMethod(task, @"retainLayout:window:card:controller:guided:carrier:carrierTarget:",
                  "B", @[@"@", @"@", @"@", @"@", @"B", @"@", @"{CGRect={CGPoint=dd}{CGSize=dd}}"]);

    Class saved = NSClassFromString(@"PVSavedSplit");
    NSProbeMethod(saved, @"splitWithScenes:focusedIndex:fullscreenBaseIndex:", "@", @[@"@", @"q", @"q"]);

    Class placement = NSClassFromString(@"PVScenePlacement");
    NSProbeMethod(placement, @"initWithController:frame:cornerRadius:", "@", @[@"@", @"{CGRect={CGPoint=dd}{CGSize=dd}}", @"d"]);
    NSProbeMethod(placement, @"takeScene:", "v", @[@"@"]);
    NSProbeMethod(placement, @"takeSceneIfStarted:", "v", @[@"@"]);
    NSProbeMethod(placement, @"valid", "B", @[]);
    NSProbeMethod(placement, @"applyToController:", "v", @[@"@"]);

    NSLogMsg(@"probe end no-hooks-installed");
}

__attribute__((constructor)) static void NSLoad(void) {
    dispatch_async(dispatch_get_main_queue(), ^{ NSRunReadOnlyProbe(); });
}
