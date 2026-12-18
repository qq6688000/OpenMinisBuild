#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
// A short-lived, one-shot selection. It never owns/terminates an app process,
// never installs a launcher hook and never swallows the user's icon tap.
@interface PVHomeLaunchCoordinator : NSObject
@property(nonatomic,readonly,getter=isArmed) BOOL armed;
- (void)beginWithSelection:(void (^)(NSString *firstBundleID,NSString *secondBundleID))selection
                   status:(void (^)(NSString *message,BOOL armed))status;
// R5.37: the retained upper/left app is explicit; teardown frontmost is not A.
- (void)beginKeepingBundleID:(NSString *)bundleID
 allowedForegroundBundleIDs:(NSArray<NSString *> *)allowedBundleIDs
                  selection:(void (^)(NSString *firstBundleID,NSString *secondBundleID))selection
                     status:(void (^)(NSString *message,BOOL armed))status;
- (void)cancel;
@end
NS_ASSUME_NONNULL_END
