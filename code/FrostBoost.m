#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#include <os/lock.h>
#include <fcntl.h>
#include <string.h>
#include <unistd.h>

extern void MSHookMessageEx(Class cls, SEL sel, IMP imp, IMP *oldImp);
static const char *kProc = "thermalmonitord";
static NSString *const kCfg = @"/var/mobile/Library/Preferences/com.minis.frostboost.plist";
static os_unfair_lock gLock = OS_UNFAIR_LOCK_INIT;
static BOOL gEnabled = NO;
static IMP origInit, origAction, origNominal;
static unsigned gHooks = 0;

static BOOL FBEnabled(void) {
    int fd=open([kCfg fileSystemRepresentation],O_RDONLY); if(fd<0) return NO; char b[4096]={0}; ssize_t n=read(fd,b,sizeof(b)-1); close(fd); if(n<=0) return NO; NSString *s=[[NSString alloc] initWithBytes:b length:(NSUInteger)n encoding:NSUTF8StringEncoding]; return [s containsString:@"<key>enabled</key>"] && ([s containsString:@"<true/>"] || [s containsString:@"<integer>1</integer>"]);
}
static void FBStatus(void) {
    NSDictionary *s = @{ @"enabled": @(gEnabled), @"hooks": @(gHooks), @"pid": @(getpid()) };
    [s writeToFile:@"/var/mobile/Library/Preferences/com.minis.frostboost.status.plist" atomically:YES];
}
static id FBInit(id self, SEL cmd, id arg) {
    id r = origInit ? ((id(*)(id,SEL,id))origInit)(self,cmd,arg) : self;
    if (gEnabled) { SEL s = @selector(putDeviceInThermalSimulationMode:); if ([self respondsToSelector:s]) ((void(*)(id,SEL,id))objc_msgSend)(self,s,@"nominal"); }
    return r;
}
static void FBAction(id self, SEL cmd, id arg) { if (origAction) ((void(*)(id,SEL,id))origAction)(self,cmd,arg); }
static void FBNominal(id self, SEL cmd) { if (origNominal) ((void(*)(id,SEL))origNominal)(self,cmd); }
static void FBHook(Class c, SEL s, IMP imp, IMP *orig) { if (!c || !class_getInstanceMethod(c,s)) return; MSHookMessageEx(c,s,imp,orig); gHooks++; }
__attribute__((constructor)) static void FBStart(void) {
    const char *p = getprogname(); if (!p || strcmp(p,kProc)) return;
    gEnabled = FBEnabled(); if (!gEnabled) { FBStatus(); return; }
    Class c = objc_lookUpClass("CommonProduct");
    FBHook(c,@selector(initProduct:),(IMP)FBInit,&origInit);
    FBStatus();
}
