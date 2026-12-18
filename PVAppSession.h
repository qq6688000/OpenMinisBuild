#pragma once
#import <UIKit/UIKit.h>
NS_ASSUME_NONNULL_BEGIN
@interface PVAppSession : NSObject
@property(nonatomic,copy,readonly) NSString *bundleID;
@property(nonatomic,strong,readonly,nullable) UIView *hostView;
@property(nonatomic,readonly,getter=isAttached) BOOL attached;
- (instancetype)initWithBundleID:(NSString *)bundleID;
- (void)startInContainer:(UIView *)container completion:(void (^)(BOOL success,NSString *status))completion;
- (void)updateViewport;
- (void)stop;
@end
NS_ASSUME_NONNULL_END
