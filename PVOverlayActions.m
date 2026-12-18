#import "PVOverlay.h"
#import "PVAppCatalog.h"
#import "PVAppSession.h"
@implementation PVPairDemoController (Actions)
- (void)viewDidLayoutSubviews {
 [super viewDidLayoutSubviews]; CGRect bounds=self.view.bounds; self.shade.frame=bounds;
 CGFloat top=self.view.safeAreaInsets.top, bottom=self.view.safeAreaInsets.bottom;
 self.launcher.frame=CGRectMake(CGRectGetWidth(bounds)-64,MAX(top+18,CGRectGetHeight(bounds)*0.58),52,52);
 CGFloat w=MIN(CGRectGetWidth(bounds)-24,430), maxH=MAX(390,CGRectGetHeight(bounds)-top-bottom-24);
 CGFloat h=self.isImmersive?maxH:MIN(520,maxH);
 self.panel.frame=CGRectMake((CGRectGetWidth(bounds)-w)*0.5,(CGRectGetHeight(bounds)-h)*0.5,w,h);
 CGFloat pad=16,width=w-2*pad;
 [self.panel viewWithTag:200].frame=CGRectMake(pad,15,width-48,17);
 [self.panel viewWithTag:201].frame=CGRectMake(w-47,8,34,34);
 [self.panel viewWithTag:202].frame=CGRectMake(pad,42,width,30);
 [self.panel viewWithTag:203].frame=CGRectMake(pad,73,width,21);
 CGFloat stageLimit=self.isImmersive?MAX(142,h-292):236;
 CGFloat stageH=MIN(stageLimit,MAX(142,h-292)); UIView *stage=[self.panel viewWithTag:204];
 stage.frame=CGRectMake(pad,102,width,stageH);
 CGFloat gap=22,usable=MAX(1,width-gap),aw=self.isSingle?usable:usable*self.ratio,bw=self.isSingle?0:usable-aw;
 self.paneA.frame=CGRectMake(0,0,aw,stageH); self.paneB.hidden=self.isSingle;
 self.paneB.frame=CGRectMake(aw+gap,0,bw,stageH); self.divider.hidden=self.isSingle;
 self.divider.frame=CGRectMake(aw,0,gap,stageH);
 [self layoutPane:self.paneA content:self.contentA name:self.nameA detail:self.detailA status:self.statusA pick:self.pickA launch:self.launchA width:aw height:stageH];
 [self layoutPane:self.paneB content:self.contentB name:self.nameB detail:self.detailB status:self.statusB pick:self.pickB launch:self.launchB width:bw height:stageH];
 if(self.sessionA&&CGRectGetWidth(self.contentA.bounds)>0&&CGRectGetHeight(self.contentA.bounds)>0&&!CGSizeEqualToSize(self.viewportA,self.contentA.bounds.size)) {
  self.viewportA=self.contentA.bounds.size; [self.sessionA updateViewport];
 }
 if(self.sessionB&&CGRectGetWidth(self.contentB.bounds)>0&&CGRectGetHeight(self.contentB.bounds)>0&&!CGSizeEqualToSize(self.viewportB,self.contentB.bounds.size)) {
  self.viewportB=self.contentB.bounds.size; [self.sessionB updateViewport];
 }
 CGFloat y=CGRectGetMaxY(stage.frame)+12;
 self.startPairButton.frame=CGRectMake(pad,y,width,40);
 CGFloat rowY=y+48,rowGap=6,rowW=(width-2*rowGap)/3;
 self.swapButton.frame=CGRectMake(pad,rowY,rowW,38);
 self.collapseButton.frame=CGRectMake(pad+rowW+rowGap,rowY,rowW,38);
 self.immersiveButton.frame=CGRectMake(pad+2*(rowW+rowGap),rowY,rowW,38);
 [self.panel viewWithTag:208].frame=CGRectMake(pad,h-25,width,16);
}
- (void)layoutPane:(UIView *)pane content:(UIView *)content name:(UILabel *)name detail:(UILabel *)detail status:(UILabel *)status pick:(UIButton *)pick launch:(UIButton *)launch width:(CGFloat)width height:(CGFloat)height {
 if(width<=0||height<=0)return;
 CGFloat inset=7,inner=MAX(0,width-2*inset),buttonGap=5,buttonW=MAX(0,(inner-buttonGap)/2);
 name.frame=CGRectMake(inset,6,inner,18);
 detail.frame=CGRectMake(inset,24,inner,13);
 status.frame=CGRectMake(inset,38,inner,14);
 CGFloat contentY=54,buttonY=MAX(contentY,height-34),contentH=MAX(0,buttonY-contentY-4);
 content.frame=CGRectMake(inset,contentY,inner,contentH);
 pick.frame=CGRectMake(inset,MAX(0,height-30),buttonW,26);
 launch.frame=CGRectMake(inset+buttonW+buttonGap,MAX(0,height-30),buttonW,26);
}
- (void)openPanel {
 [self loadViewIfNeeded]; self.shade.hidden=NO; self.panel.hidden=NO;
 [self.view setNeedsLayout]; [self.view layoutIfNeeded];
 [UIView animateWithDuration:0.22 animations:^{self.shade.alpha=1;self.panel.alpha=1;}];
 PVLog(@"panel-open-r4");
}
- (void)closePanel {
 [self stopPair];
 [UIView animateWithDuration:0.18 animations:^{self.shade.alpha=0;self.panel.alpha=0;} completion:^(BOOL done){self.shade.hidden=YES;self.panel.hidden=YES;}];
}
- (void)chooseA {[self choosePane:0];}
- (void)chooseB {[self choosePane:1];}
- (void)choosePane:(NSInteger)pane {
 self.pickerPane=pane; PVSetOverlayKeyFocus(YES);
 __weak typeof(self) weakSelf=self;
 PVAppPickerController *picker=[[PVAppPickerController alloc] initWithSelection:^(PVAppRecord *record){
  __strong typeof(weakSelf) strongSelf=weakSelf; if(!strongSelf||!record)return;
  NSString *otherBundle=pane==0?strongSelf.appB:strongSelf.appA;
  if([record.bundleID isEqualToString:otherBundle]) {
   UIAlertController *alert=[UIAlertController alertControllerWithTitle:@"不能重复选择同一应用" message:@"两个槽位必须使用不同的 Bundle ID。" preferredStyle:UIAlertControllerStyleAlert];
   [alert addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleDefault handler:nil]];
   [strongSelf presentViewController:alert animated:YES completion:nil]; return;
  }
  [strongSelf setApp:record.bundleID name:record.name pane:pane];
 }];
 UINavigationController *navigation=[[UINavigationController alloc] initWithRootViewController:picker];
 navigation.modalPresentationStyle=UIModalPresentationPageSheet;
 [self presentViewController:navigation animated:YES completion:nil];
}
- (void)setApp:(NSString *)bundleID name:(NSString *)name pane:(NSInteger)pane {
 if(self.pairStarting)[self stopPair];
 if(pane==0) {
  [self.sessionA stop]; self.sessionA=nil; self.viewportA=CGSizeZero;
  self.appA=[bundleID copy]; self.appNameA=[name copy]; self.statusA.text=@"等待启动配对";
 } else {
  [self.sessionB stop]; self.sessionB=nil; self.viewportB=CGSizeZero;
  self.appB=[bundleID copy]; self.appNameB=[name copy]; self.statusB.text=@"等待启动配对";
 }
 self.isSingle=NO; [self.collapseButton setTitle:@"收起配对" forState:UIControlStateNormal];
 [self updatePaneLabels]; [self.view setNeedsLayout];
}
- (void)updatePaneLabels {
 self.nameA.text=self.appNameA?:@"未选择应用"; self.nameB.text=self.appNameB?:@"未选择应用";
 self.detailA.text=self.appA?:@"—"; self.detailB.text=self.appB?:@"—";
}
- (void)startPair {
 if(self.pairStarting)return;
 if(!self.appA.length||!self.appB.length||[self.appA isEqualToString:self.appB]) {
  self.statusA.text=@"应用无效或重复"; self.statusB.text=@"应用无效或重复"; return;
 }
 if(self.isSingle) {self.isSingle=NO; [self.collapseButton setTitle:@"收起配对" forState:UIControlStateNormal]; [self.view setNeedsLayout]; [self.view layoutIfNeeded];}
 [self stopPair]; self.pairStarting=YES; self.pendingStartCount=2;
 NSUInteger generation=++self.pairGeneration;
 self.statusA.text=@"正在启动宿主…"; self.statusB.text=@"正在启动宿主…";
 self.startPairButton.enabled=NO; [self.startPairButton setTitle:@"启动中…" forState:UIControlStateNormal];
 self.sessionA=[[PVAppSession alloc] initWithBundleID:self.appA];
 self.sessionB=[[PVAppSession alloc] initWithBundleID:self.appB];
 PVAppSession *sessionA=self.sessionA,*sessionB=self.sessionB;
 __weak typeof(self) weakSelf=self;
 void (^finished)(NSInteger,PVAppSession *,BOOL,NSString *)=^(NSInteger pane,PVAppSession *session,BOOL success,NSString *message){
  dispatch_async(dispatch_get_main_queue(),^{
   __strong typeof(weakSelf) strongSelf=weakSelf;
   if(!strongSelf||strongSelf.pairGeneration!=generation)return;
   if(pane==0) {if(strongSelf.sessionA!=session)return;strongSelf.statusA.text=success?@"宿主已连接":(message.length?[NSString stringWithFormat:@"启动失败：%@",message]:@"启动失败");}
   else {if(strongSelf.sessionB!=session)return;strongSelf.statusB.text=success?@"宿主已连接":(message.length?[NSString stringWithFormat:@"启动失败：%@",message]:@"启动失败");}
   strongSelf.pendingStartCount=MAX(0,strongSelf.pendingStartCount-1);
   if(strongSelf.pendingStartCount==0) {strongSelf.pairStarting=NO;strongSelf.startPairButton.enabled=YES;[strongSelf.startPairButton setTitle:@"重新启动配对" forState:UIControlStateNormal];}
  });
 };
 [sessionA startInContainer:self.contentA completion:^(BOOL success,NSString *message){finished(0,sessionA,success,message);}];
 [sessionB startInContainer:self.contentB completion:^(BOOL success,NSString *message){finished(1,sessionB,success,message);}];
}
- (void)stopPair {
 self.pairGeneration++; self.pairStarting=NO; self.pendingStartCount=0;
 [self.sessionA stop]; [self.sessionB stop]; self.sessionA=nil; self.sessionB=nil;
 self.viewportA=CGSizeZero; self.viewportB=CGSizeZero;
 self.statusA.text=@"等待启动配对"; self.statusB.text=@"等待启动配对";
 self.startPairButton.enabled=YES; [self.startPairButton setTitle:@"启动配对" forState:UIControlStateNormal];
}
- (void)launchAFullScreen {[self launchFullScreenForPane:0];}
- (void)launchBFullScreen {[self launchFullScreenForPane:1];}
- (void)launchFullScreenForPane:(NSInteger)pane {
 NSString *bundleID=pane==0?self.appA:self.appB;
 if(!bundleID.length)return;
 [self stopPair]; [self closePanel];
 [PVAppCatalog launchBundleID:bundleID completion:^(BOOL success,NSString *message){
  PVLog([NSString stringWithFormat:@"fullscreen-launch-%@:%@",success?@"submitted":@"failed",message?:@""]);
 }];
}
- (void)swapPanes {
 [self stopPair];
 NSString *bundle=self.appA,*name=self.appNameA;
 self.appA=self.appB; self.appNameA=self.appNameB; self.appB=bundle; self.appNameB=name;
 self.ratio=1-self.ratio; self.focusedPane=1-self.focusedPane;
 [self updatePaneLabels]; [self.view setNeedsLayout];
}
- (void)toggleSingle {
 self.isSingle=!self.isSingle;
 [self.collapseButton setTitle:self.isSingle?@"恢复配对":@"收起配对" forState:UIControlStateNormal]; [self.view setNeedsLayout];
}
- (void)toggleImmersive {
 self.isImmersive=!self.isImmersive;
 [self.immersiveButton setTitle:self.isImmersive?@"退出沉浸":@"沉浸模式" forState:UIControlStateNormal];
 [UIView animateWithDuration:0.22 animations:^{[self.view setNeedsLayout];[self.view layoutIfNeeded];}];
}
- (void)dragDivider:(UIPanGestureRecognizer *)g {
 if(self.isSingle)return; UIView *stage=[self.panel viewWithTag:204];
 CGFloat gap=22,usable=MAX(1,CGRectGetWidth(stage.bounds)-gap);
 self.ratio=MIN(0.70,MAX(0.30,([g locationInView:stage].x-gap*0.5)/usable)); [self.view setNeedsLayout];
}
- (BOOL)prefersStatusBarHidden {return NO;}
- (UIStatusBarStyle)preferredStatusBarStyle {return UIStatusBarStyleLightContent;}
- (BOOL)shouldAutorotate {return YES;}
@end
