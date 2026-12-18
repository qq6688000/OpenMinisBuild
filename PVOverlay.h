#pragma once
#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#if !defined(__arm64e__) || !__has_feature(ptrauth_calls)
#error This target requires genuine Apple arm64e pointer-authentication support.
#endif
@class PVAppSession;
FOUNDATION_EXPORT void PVLog(NSString *stage);
FOUNDATION_EXPORT void PVSetOverlayKeyFocus(BOOL focus);
@interface PVPairDemoController : UIViewController
@property(nonatomic,strong) UIView *shade;
@property(nonatomic,strong) UIView *panel;
@property(nonatomic,strong) UIView *paneA;
@property(nonatomic,strong) UIView *paneB;
@property(nonatomic,strong) UIView *contentA;
@property(nonatomic,strong) UIView *contentB;
@property(nonatomic,strong) UIView *divider;
@property(nonatomic,strong) UIButton *launcher;
@property(nonatomic,strong) UIButton *pickA;
@property(nonatomic,strong) UIButton *pickB;
@property(nonatomic,strong) UIButton *launchA;
@property(nonatomic,strong) UIButton *launchB;
@property(nonatomic,strong) UIButton *startPairButton;
@property(nonatomic,strong) UIButton *swapButton;
@property(nonatomic,strong) UIButton *collapseButton;
@property(nonatomic,strong) UIButton *immersiveButton;
@property(nonatomic,strong) UILabel *nameA;
@property(nonatomic,strong) UILabel *nameB;
@property(nonatomic,strong) UILabel *detailA;
@property(nonatomic,strong) UILabel *detailB;
@property(nonatomic,strong) UILabel *statusA;
@property(nonatomic,strong) UILabel *statusB;
@property(nonatomic,copy) NSString *appA;
@property(nonatomic,copy) NSString *appB;
@property(nonatomic,copy) NSString *appNameA;
@property(nonatomic,copy) NSString *appNameB;
@property(nonatomic,strong) PVAppSession *sessionA;
@property(nonatomic,strong) PVAppSession *sessionB;
@property(nonatomic) CGSize viewportA;
@property(nonatomic) CGSize viewportB;
@property(nonatomic) CGFloat ratio;
@property(nonatomic) BOOL isSingle;
@property(nonatomic) BOOL isImmersive;
@property(nonatomic) BOOL pairStarting;
@property(nonatomic) NSInteger pendingStartCount;
@property(nonatomic) NSUInteger pairGeneration;
@property(nonatomic) NSInteger focusedPane;
@property(nonatomic) NSInteger pickerPane;
- (UILabel *)label:(NSString *)text size:(CGFloat)size weight:(UIFontWeight)weight color:(UIColor *)color;
- (UIButton *)button:(NSString *)title background:(UIColor *)background;
- (UIView *)makePaneWithColor:(UIColor *)background;
@end
@interface PVPairDemoController (Actions)
- (void)openPanel;
- (void)closePanel;
- (void)chooseA;
- (void)chooseB;
- (void)choosePane:(NSInteger)pane;
- (void)setApp:(NSString *)bundleID name:(NSString *)name pane:(NSInteger)pane;
- (void)updatePaneLabels;
- (void)startPair;
- (void)stopPair;
- (void)launchAFullScreen;
- (void)launchBFullScreen;
- (void)launchFullScreenForPane:(NSInteger)pane;
- (void)swapPanes;
- (void)toggleSingle;
- (void)toggleImmersive;
- (void)dragDivider:(UIPanGestureRecognizer *)gesture;
- (void)layoutPane:(UIView *)pane content:(UIView *)content name:(UILabel *)name detail:(UILabel *)detail status:(UILabel *)status pick:(UIButton *)pick launch:(UIButton *)launch width:(CGFloat)width height:(CGFloat)height;
@end
NS_INLINE UIColor *PVColor(CGFloat r,CGFloat g,CGFloat b) {
 return [UIColor colorWithRed:r/255.0 green:g/255.0 blue:b/255.0 alpha:1];
}
