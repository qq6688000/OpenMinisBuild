#pragma once
#import <UIKit/UIKit.h>
NS_ASSUME_NONNULL_BEGIN
@interface PVAppRecord : NSObject
@property(nonatomic,copy) NSString *bundleID;
@property(nonatomic,copy) NSString *name;
@end
@interface PVAppCatalog : NSObject
+ (NSArray<PVAppRecord *> *)installedApplications;
+ (void)launchBundleID:(NSString *)bundleID completion:(void (^)(BOOL success, NSString *message))completion;
@end
@interface PVAppPickerController : UITableViewController <UISearchResultsUpdating>
- (instancetype)initWithSelection:(void (^)(PVAppRecord *record))selection;
@end
NS_ASSUME_NONNULL_END
