#import "PVOverlay.h"
#import "PVAppCatalog.h"
#import "PVAppSession.h"
@implementation PVPairDemoController
- (void)viewDidLoad {
 [super viewDidLoad];
 self.appA=@"com.apple.mobilesafari"; self.appNameA=@"Safari";
 self.appB=@"com.apple.mobilenotes"; self.appNameB=@"备忘录";
 self.ratio=0.5; self.view.backgroundColor=UIColor.clearColor;
 self.shade=[UIView new]; self.shade.backgroundColor=[UIColor colorWithWhite:0 alpha:0.48];
 self.shade.alpha=0; self.shade.hidden=YES; [self.view addSubview:self.shade];
 [self.shade addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(closePanel)]];
 self.launcher=[UIButton buttonWithType:UIButtonTypeSystem]; self.launcher.backgroundColor=PVColor(24,34,52);
 self.launcher.layer.cornerRadius=26; self.launcher.layer.borderWidth=1;
 self.launcher.layer.borderColor=[PVColor(146,242,205) colorWithAlphaComponent:0.8].CGColor;
 [self.launcher setTitle:@"PV" forState:UIControlStateNormal];
 [self.launcher setTitleColor:PVColor(146,242,205) forState:UIControlStateNormal];
 self.launcher.titleLabel.font=[UIFont systemFontOfSize:14 weight:UIFontWeightBold];
 self.launcher.accessibilityLabel=@"打开 R4 实时场景测试面板";
 [self.launcher addTarget:self action:@selector(openPanel) forControlEvents:UIControlEventTouchUpInside];
 [self.view addSubview:self.launcher];
 self.panel=[UIView new]; self.panel.backgroundColor=PVColor(13,18,31);
 self.panel.layer.cornerRadius=25; self.panel.layer.borderWidth=1;
 self.panel.layer.borderColor=[UIColor colorWithWhite:1 alpha:0.14].CGColor;
 self.panel.layer.shadowColor=UIColor.blackColor.CGColor; self.panel.layer.shadowOpacity=0.42;
 self.panel.layer.shadowRadius=24; self.panel.layer.shadowOffset=CGSizeMake(0,12);
 self.panel.hidden=YES; self.panel.alpha=0; [self.view addSubview:self.panel];
 UILabel *brand=[self label:@"PANORAMICVIEW · R4" size:10 weight:UIFontWeightSemibold color:PVColor(146,242,205)];
 brand.tag=200; [self.panel addSubview:brand];
 UIButton *close=[self button:@"×" background:PVColor(29,38,56)];
 close.titleLabel.font=[UIFont systemFontOfSize:25]; close.tag=201;
 [close addTarget:self action:@selector(closePanel) forControlEvents:UIControlEventTouchUpInside]; [self.panel addSubview:close];
 UILabel *title=[self label:@"R4 实时场景测试" size:22 weight:UIFontWeightBold color:UIColor.whiteColor];
 title.tag=202; [self.panel addSubview:title];
 UILabel *subtitle=[self label:@"仅显示真实宿主内容；启动前与失败状态不会伪装实时" size:11 weight:UIFontWeightRegular color:PVColor(154,165,188)];
 subtitle.tag=203; [self.panel addSubview:subtitle];
 UIView *stage=[UIView new]; stage.backgroundColor=PVColor(25,31,45); stage.layer.cornerRadius=17;
 stage.clipsToBounds=YES; stage.tag=204; [self.panel addSubview:stage];
 self.paneA=[self makePaneWithColor:PVColor(213,239,248)];
 self.paneB=[self makePaneWithColor:PVColor(250,243,222)];
 [stage addSubview:self.paneA]; [stage addSubview:self.paneB];
 self.nameA=[self label:self.appNameA size:13 weight:UIFontWeightBold color:PVColor(29,51,69)];
 self.nameB=[self label:self.appNameB size:13 weight:UIFontWeightBold color:PVColor(61,51,32)];
 self.detailA=[self label:self.appA size:8 weight:UIFontWeightRegular color:PVColor(67,88,105)];
 self.detailB=[self label:self.appB size:8 weight:UIFontWeightRegular color:PVColor(100,85,56)];
 self.statusA=[self label:@"等待启动配对" size:9 weight:UIFontWeightSemibold color:PVColor(67,88,105)];
 self.statusB=[self label:@"等待启动配对" size:9 weight:UIFontWeightSemibold color:PVColor(100,85,56)];
 self.contentA=[UIView new]; self.contentB=[UIView new];
 for(UIView *content in @[self.contentA,self.contentB]) {
  content.backgroundColor=[UIColor colorWithWhite:1 alpha:0.72];
  content.layer.cornerRadius=8; content.clipsToBounds=YES;
 }
 self.pickA=[self button:@"选择应用" background:[UIColor colorWithWhite:1 alpha:0.84]];
 self.pickB=[self button:@"选择应用" background:[UIColor colorWithWhite:1 alpha:0.84]];
 self.launchA=[self button:@"全屏打开" background:PVColor(33,42,61)];
 self.launchB=[self button:@"全屏打开" background:PVColor(33,42,61)];
 for(UIButton *b in @[self.pickA,self.pickB,self.launchA,self.launchB]) {
  b.titleLabel.font=[UIFont systemFontOfSize:9 weight:UIFontWeightSemibold];
  b.titleLabel.adjustsFontSizeToFitWidth=YES; b.titleLabel.minimumScaleFactor=0.75;
 }
 [self.pickA setTitleColor:PVColor(29,51,69) forState:UIControlStateNormal];
 [self.pickB setTitleColor:PVColor(61,51,32) forState:UIControlStateNormal];
 for(UIView *v in @[self.nameA,self.detailA,self.statusA,self.contentA,self.pickA,self.launchA]) [self.paneA addSubview:v];
 for(UIView *v in @[self.nameB,self.detailB,self.statusB,self.contentB,self.pickB,self.launchB]) [self.paneB addSubview:v];
 [self.pickA addTarget:self action:@selector(chooseA) forControlEvents:UIControlEventTouchUpInside];
 [self.pickB addTarget:self action:@selector(chooseB) forControlEvents:UIControlEventTouchUpInside];
 [self.launchA addTarget:self action:@selector(launchAFullScreen) forControlEvents:UIControlEventTouchUpInside];
 [self.launchB addTarget:self action:@selector(launchBFullScreen) forControlEvents:UIControlEventTouchUpInside];
 self.paneA.tag=210; self.paneB.tag=211;
 self.divider=[UIView new]; self.divider.backgroundColor=PVColor(43,51,68);
 self.divider.layer.borderWidth=1; self.divider.layer.borderColor=[UIColor colorWithWhite:1 alpha:0.72].CGColor;
 [stage addSubview:self.divider];
 [self.divider addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(dragDivider:)]];
 self.divider.userInteractionEnabled=YES;
 self.startPairButton=[self button:@"启动配对" background:PVColor(146,242,205)];
 [self.startPairButton setTitleColor:PVColor(15,35,29) forState:UIControlStateNormal];
 self.startPairButton.titleLabel.font=[UIFont systemFontOfSize:14 weight:UIFontWeightBold];
 [self.startPairButton addTarget:self action:@selector(startPair) forControlEvents:UIControlEventTouchUpInside];
 self.swapButton=[self button:@"⇄ 交换" background:PVColor(33,42,61)];
 self.collapseButton=[self button:@"收起配对" background:PVColor(33,42,61)];
 self.immersiveButton=[self button:@"沉浸模式" background:PVColor(33,42,61)];
 self.swapButton.titleLabel.font=[UIFont systemFontOfSize:11 weight:UIFontWeightSemibold];
 self.collapseButton.titleLabel.font=[UIFont systemFontOfSize:11 weight:UIFontWeightSemibold];
 self.immersiveButton.titleLabel.font=[UIFont systemFontOfSize:11 weight:UIFontWeightSemibold];
 [self.swapButton addTarget:self action:@selector(swapPanes) forControlEvents:UIControlEventTouchUpInside];
 [self.collapseButton addTarget:self action:@selector(toggleSingle) forControlEvents:UIControlEventTouchUpInside];
 [self.immersiveButton addTarget:self action:@selector(toggleImmersive) forControlEvents:UIControlEventTouchUpInside];
 for(UIView *v in @[self.startPairButton,self.swapButton,self.collapseButton,self.immersiveButton]) [self.panel addSubview:v];
 UILabel *foot=[self label:@"全屏打开与宿主附加是不同操作；状态按每路结果显示" size:9 weight:UIFontWeightRegular color:PVColor(123,135,157)];
 foot.tag=208; foot.textAlignment=NSTextAlignmentCenter; [self.panel addSubview:foot];
 [self updatePaneLabels]; PVLog(@"controller-viewDidLoad-r4");
}
- (UILabel *)label:(NSString *)text size:(CGFloat)size weight:(UIFontWeight)weight color:(UIColor *)color {
 UILabel *v=[UILabel new]; v.text=text; v.font=[UIFont systemFontOfSize:size weight:weight]; v.textColor=color;
 v.numberOfLines=1; v.lineBreakMode=NSLineBreakByTruncatingMiddle; return v;
}
- (UIButton *)button:(NSString *)title background:(UIColor *)background {
 UIButton *b=[UIButton buttonWithType:UIButtonTypeSystem]; b.backgroundColor=background; b.layer.cornerRadius=10;
 [b setTitle:title forState:UIControlStateNormal]; [b setTitleColor:UIColor.whiteColor forState:UIControlStateNormal]; return b;
}
- (UIView *)makePaneWithColor:(UIColor *)background {
 UIView *pane=[UIView new]; pane.backgroundColor=background; pane.layer.cornerRadius=13; pane.clipsToBounds=YES; return pane;
}
@end
