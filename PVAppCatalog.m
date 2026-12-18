#import "PVAppCatalog.h"
#import "PVSplitController.h"
#import <objc/message.h>

@implementation PVAppRecord
@end
static id PVCatalogObject(id target, NSString *name) {
 SEL method=NSSelectorFromString(name);
 return target && [target respondsToSelector:method] ? ((id(*)(id,SEL))objc_msgSend)(target,method) : nil;
}
@implementation PVAppCatalog
+ (NSArray<PVAppRecord *> *)installedApplications {
 NSMutableDictionary<NSString *,PVAppRecord *> *records=[NSMutableDictionary new];
 @try {
  id workspace=PVCatalogObject(NSClassFromString(@"LSApplicationWorkspace"),@"defaultWorkspace");
  id apps=PVCatalogObject(workspace,@"allInstalledApplications");
  if(![apps isKindOfClass:NSArray.class])return @[];
  NSSet *excluded=[NSSet setWithArray:@[@"com.apple.springboard",@"com.apple.PreBoard",@"com.apple.backboardd",@"com.apple.purplebuddy",@"com.apple.SplashBoard"]];
  for(id proxy in apps){
   NSString *bundle=PVCatalogObject(proxy,@"applicationIdentifier");
   NSString *name=PVCatalogObject(proxy,@"localizedName");
   id tags=PVCatalogObject(proxy,@"appTags");
   NSString *type=PVCatalogObject(proxy,@"applicationType");
   if(![bundle isKindOfClass:NSString.class]||!bundle.length||[excluded containsObject:bundle])continue;
   if([tags respondsToSelector:@selector(containsObject:)]&&[tags containsObject:@"hidden"])continue;
   if([type isKindOfClass:NSString.class]&&![type isEqualToString:@"System"]&&![type isEqualToString:@"User"])continue;
   if(![name isKindOfClass:NSString.class]||!name.length)name=bundle;
   PVAppRecord *record=[PVAppRecord new];record.bundleID=bundle;record.name=name;records[bundle]=record;
  }
 } @catch(NSException *exception){PVLog([@"catalog-error:" stringByAppendingString:exception.name]);}
 NSArray *result=[records.allValues sortedArrayUsingComparator:^NSComparisonResult(PVAppRecord *a,PVAppRecord *b){return [a.name localizedStandardCompare:b.name];}];
 PVLog([NSString stringWithFormat:@"installed-app-catalog count=%lu",(unsigned long)result.count]);
 return result;
}
+ (void)launchBundleID:(NSString *)bundleID completion:(void (^)(BOOL,NSString *))completion {
 NSAssert(NSThread.isMainThread,@"Launch requests must run on main thread");
 BOOL launched=NO;NSString *message=@"系统未提供应用启动接口";
 @try {
  id workspace=PVCatalogObject(NSClassFromString(@"LSApplicationWorkspace"),@"defaultWorkspace");
  SEL selector=NSSelectorFromString(@"openApplicationWithBundleID:");
  if([workspace respondsToSelector:selector]){
   launched=((BOOL(*)(id,SEL,id))objc_msgSend)(workspace,selector,bundleID);
   message=launched?@"已提交系统全屏启动请求":@"系统拒绝启动，应用可能已卸载或被限制";
  }
 } @catch(NSException *exception){message=[@"启动异常：" stringByAppendingString:exception.name];}
 PVLog([NSString stringWithFormat:@"launch-request bundle=%@ accepted=%d",bundleID,launched]);
 if(completion)completion(launched,message);
}
@end

@interface PVAppPickerController ()
@property(nonatomic,copy) NSArray<PVAppRecord *> *allApps;
@property(nonatomic,copy) NSArray<PVAppRecord *> *filteredApps;
@property(nonatomic,copy) void (^selection)(PVAppRecord *record);
@property(nonatomic,strong) UISearchController *search;
@end
@implementation PVAppPickerController
- (instancetype)initWithSelection:(void (^)(PVAppRecord *))selection {
 if((self=[super initWithStyle:UITableViewStyleInsetGrouped])){self.selection=selection;self.allApps=[PVAppCatalog installedApplications];self.filteredApps=self.allApps;}
 return self;
}
- (void)viewDidLoad {
 [super viewDidLoad];self.title=@"已安装应用";
 self.navigationItem.leftBarButtonItem=[[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemCancel target:self action:@selector(cancel)];
 self.search=[[UISearchController alloc] initWithSearchResultsController:nil];
 self.search.searchResultsUpdater=self;self.search.obscuresBackgroundDuringPresentation=NO;
 self.search.searchBar.placeholder=@"搜索名称或 Bundle ID";
 self.navigationItem.searchController=self.search;self.navigationItem.hidesSearchBarWhenScrolling=NO;
 self.definesPresentationContext=YES;
 if(!self.allApps.count){UILabel *empty=[UILabel new];empty.text=@"未读取到可启动应用\n请查看 stages.log 中的 catalog 记录";empty.numberOfLines=0;empty.textAlignment=NSTextAlignmentCenter;self.tableView.backgroundView=empty;}
}
- (void)cancel {[self dismissViewControllerAnimated:YES completion:^{PVSetOverlayKeyFocus(NO);}];}
- (void)updateSearchResultsForSearchController:(UISearchController *)controller {
 NSString *query=controller.searchBar.text?:@"";
 self.filteredApps=query.length?[self.allApps filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(PVAppRecord *app,NSDictionary *bindings){return [app.name localizedCaseInsensitiveContainsString:query]||[app.bundleID localizedCaseInsensitiveContainsString:query];}]]:self.allApps;
 [self.tableView reloadData];
}
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {return self.filteredApps.count;}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
 UITableViewCell *cell=[tableView dequeueReusableCellWithIdentifier:@"PVInstalledApp"];
 if(!cell)cell=[[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"PVInstalledApp"];
 PVAppRecord *record=self.filteredApps[indexPath.row];cell.textLabel.text=record.name;cell.detailTextLabel.text=record.bundleID;cell.detailTextLabel.font=[UIFont systemFontOfSize:10];cell.accessoryType=UITableViewCellAccessoryDisclosureIndicator;
 return cell;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
 PVAppRecord *record=self.filteredApps[indexPath.row];void (^selection)(PVAppRecord *)=self.selection;
 [self dismissViewControllerAnimated:YES completion:^{PVSetOverlayKeyFocus(NO);if(selection)selection(record);}];
}
- (void)viewDidDisappear:(BOOL)animated {
 [super viewDidDisappear:animated];if(!self.navigationController.presentingViewController)PVSetOverlayKeyFocus(NO);
}
@end
