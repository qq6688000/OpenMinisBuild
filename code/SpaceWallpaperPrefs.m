#import <UIKit/UIKit.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

@interface PSListController : UITableViewController
- (NSArray *)loadSpecifiersFromPlistName:(NSString *)name target:(id)target;
@end
@interface SPWPreviewController : UIViewController
- (instancetype)initWithImage:(UIImage *)image;
@end

@interface SpaceWallpaperPrefsController : PSListController <UIDocumentPickerDelegate>
@property(nonatomic, retain) NSArray *specifiers;
@end

@implementation SpaceWallpaperPrefsController
- (NSArray *)specifiers {
    if (!_specifiers) _specifiers = [self loadSpecifiersFromPlistName:@"Root" target:self];
    return _specifiers;
}
- (void)choosePhoto {
    UIDocumentPickerViewController *p = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[ UTTypeImage ]];
    p.delegate = self;
    p.allowsMultipleSelection = NO;
    [self presentViewController:p animated:YES completion:nil];
}
- (void)documentPicker:(UIDocumentPickerViewController *)p didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSURL *u = urls.firstObject;
    if (!u) return;
    BOOL scoped = [u startAccessingSecurityScopedResource];
    NSData *d = [NSData dataWithContentsOfURL:u];
    if (scoped) [u stopAccessingSecurityScopedResource];
    UIImage *im = d ? [UIImage imageWithData:d] : nil;
    [p dismissViewControllerAnimated:YES completion:^{
        if (!im) return;
        SPWPreviewController *v = [[SPWPreviewController alloc] initWithImage:im];
        v.modalPresentationStyle = UIModalPresentationFullScreen;
        [self presentViewController:v animated:YES completion:nil];
    }];
}
- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)p {
    [p dismissViewControllerAnimated:YES completion:nil];
}
@end
