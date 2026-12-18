#import <Foundation/Foundation.h>

FOUNDATION_EXPORT NSNotificationName const PVNativeEntryDidConsumeNotification;
FOUNDATION_EXPORT void PVNativeEntryInstallHooks(void);
FOUNDATION_EXPORT BOOL PVNativeEntryArm(void);
FOUNDATION_EXPORT void PVNativeEntryDisarm(void);
FOUNDATION_EXPORT BOOL PVNativeEntryIsArmed(void);
FOUNDATION_EXPORT BOOL PVNativeEntryHooksReady(void);
