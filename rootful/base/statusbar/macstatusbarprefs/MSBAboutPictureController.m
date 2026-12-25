#import <UIKit/UIKit.h>
#import <PhotosUI/PhotosUI.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <ImageIO/ImageIO.h>
#import <Preferences/PSViewController.h>
#import "../../common/MSBDAboutPicture.h"
#import <math.h>
@interface MSBAboutPictureController : PSViewController <PHPickerViewControllerDelegate,UIDocumentPickerDelegate>
@end
@implementation MSBAboutPictureController {
    UIImageView *_preview;
    UILabel *_status;
    UIButton *_photos,*_files,*_reset;
    BOOL _picking;
}
- (void)loadView{
    UIView *root=[UIView new];root.backgroundColor=UIColor.systemGroupedBackgroundColor;self.view=root;
    self.title=@"关于本机图标";
    UIScrollView *scroll=[UIScrollView new];scroll.translatesAutoresizingMaskIntoConstraints=NO;[root addSubview:scroll];
    [NSLayoutConstraint activateConstraints:@[[scroll.topAnchor constraintEqualToAnchor:root.safeAreaLayoutGuide.topAnchor],[scroll.bottomAnchor constraintEqualToAnchor:root.safeAreaLayoutGuide.bottomAnchor],[scroll.leadingAnchor constraintEqualToAnchor:root.leadingAnchor],[scroll.trailingAnchor constraintEqualToAnchor:root.trailingAnchor]]];
    UIStackView *stack=[UIStackView new];stack.axis=UILayoutConstraintAxisVertical;stack.alignment=UIStackViewAlignmentCenter;stack.spacing=18;stack.translatesAutoresizingMaskIntoConstraints=NO;
    [scroll addSubview:stack];
    UILayoutGuide *content=scroll.contentLayoutGuide,*frame=scroll.frameLayoutGuide;
    NSLayoutConstraint *desired=[stack.widthAnchor constraintEqualToAnchor:frame.widthAnchor constant:-32];desired.priority=750;
    [NSLayoutConstraint activateConstraints:@[[content.widthAnchor constraintEqualToAnchor:frame.widthAnchor],[stack.topAnchor constraintEqualToAnchor:content.topAnchor constant:26],[stack.bottomAnchor constraintEqualToAnchor:content.bottomAnchor constant:-28],[stack.centerXAnchor constraintEqualToAnchor:frame.centerXAnchor],[stack.widthAnchor constraintLessThanOrEqualToConstant:380],desired]];
    _preview=[UIImageView new];_preview.translatesAutoresizingMaskIntoConstraints=NO;_preview.contentMode=UIViewContentModeScaleAspectFill;
    _preview.clipsToBounds=YES;_preview.layer.cornerRadius=72;_preview.layer.borderWidth=3;_preview.layer.borderColor=UIColor.whiteColor.CGColor;
    _preview.backgroundColor=UIColor.tertiarySystemFillColor;_preview.tintColor=UIColor.secondaryLabelColor;
    _preview.accessibilityLabel=@"圆形图标预览";[stack addArrangedSubview:_preview];
    [NSLayoutConstraint activateConstraints:@[[_preview.widthAnchor constraintEqualToConstant:144],[_preview.heightAnchor constraintEqualToConstant:144]]];
    _status=[UILabel new];_status.textColor=UIColor.secondaryLabelColor;_status.font=[UIFont systemFontOfSize:14];_status.numberOfLines=0;_status.textAlignment=NSTextAlignmentCenter;[stack addArrangedSubview:_status];[_status.widthAnchor constraintEqualToAnchor:stack.widthAnchor].active=YES;
    _photos=[self pictureButton:@"从相册选择" action:@selector(choosePhotos) filled:YES];[stack addArrangedSubview:_photos];
    _files=[self pictureButton:@"从文件选择" action:@selector(chooseFiles) filled:NO];[stack addArrangedSubview:_files];
    _reset=[self pictureButton:@"恢复默认图标" action:@selector(resetImage) filled:NO];[stack addArrangedSubview:_reset];
    for(UIButton *button in @[_photos,_files,_reset]){[button.widthAnchor constraintEqualToAnchor:stack.widthAnchor].active=YES;[button.heightAnchor constraintEqualToConstant:46].active=YES;}
    UILabel *note=[UILabel new];note.text=@"只影响经典样式「关于本机」的圆形图标。图片会自动从中心裁切，重新打开关于本机即可看到更改，无需注销。";note.textColor=UIColor.secondaryLabelColor;note.font=[UIFont systemFontOfSize:12];note.textAlignment=NSTextAlignmentCenter;note.numberOfLines=0;[stack addArrangedSubview:note];[note.widthAnchor constraintEqualToAnchor:stack.widthAnchor].active=YES;
    [self refreshPicture];
}
- (UIButton*)pictureButton:(NSString*)title action:(SEL)action filled:(BOOL)filled{
    UIButton *b=[UIButton buttonWithType:UIButtonTypeSystem];b.translatesAutoresizingMaskIntoConstraints=NO;
    UIButtonConfiguration *cfg=filled?[UIButtonConfiguration filledButtonConfiguration]:[UIButtonConfiguration tintedButtonConfiguration];cfg.title=title;cfg.cornerStyle=UIButtonConfigurationCornerStyleMedium;b.configuration=cfg;[b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];return b;
}
- (void)viewWillAppear:(BOOL)animated{[super viewWillAppear:animated];[self refreshPicture];}
- (void)refreshPicture{
    UIImage *i=MSBDAboutPictureRead();_preview.image=i?:[UIImage systemImageNamed:@"photo.circle"];
    _preview.contentMode=i?UIViewContentModeScaleAspectFill:UIViewContentModeScaleAspectFit;
    _status.text=i?@"当前使用自定义图片":@"当前使用系统默认绘制的图标";
    _photos.enabled=_files.enabled=!_picking;_reset.enabled=!_picking&&i!=nil;
}
- (void)alert:(NSString*)message{
    UIAlertController *a=[UIAlertController alertControllerWithTitle:@"未能更换图片" message:message preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    if(self.view.window&&!self.presentedViewController)[self presentViewController:a animated:YES completion:nil];
}
- (void)choosePhotos{
    if(_picking)return;_picking=YES;[self refreshPicture];
    PHPickerConfiguration *cfg=[PHPickerConfiguration new];cfg.filter=[PHPickerFilter imagesFilter];cfg.selectionLimit=1;
    PHPickerViewController *p=[[PHPickerViewController alloc]initWithConfiguration:cfg];p.delegate=self;
    [self presentViewController:p animated:YES completion:nil];
}
- (void)chooseFiles{
    if(_picking)return;_picking=YES;[self refreshPicture];
    UIDocumentPickerViewController *p=[[UIDocumentPickerViewController alloc]initForOpeningContentTypes:@[UTTypeImage] asCopy:YES];p.delegate=self;
    [self presentViewController:p animated:YES completion:nil];
}
- (void)resetImage{
    if(_picking)return;
    NSError *error=nil;NSFileManager *fm=NSFileManager.defaultManager;
    if([fm fileExistsAtPath:MSBD_ABOUT_PICTURE_PATH]&&![fm removeItemAtPath:MSBD_ABOUT_PICTURE_PATH error:&error]){
        [self alert:@"无法移除当前图片，请重试。"];return;
    }
    [self refreshPicture];
}
static NSData *MSBDPrepareAboutImage(NSURL *url){
    // Decode a bounded thumbnail, not an unbounded full-size photo.
    CGImageSourceRef src=CGImageSourceCreateWithURL((__bridge CFURLRef)url,(__bridge CFDictionaryRef)@{(__bridge NSString*)kCGImageSourceShouldCache:@NO});
    if(!src)return nil;
    CGImageRef cg=CGImageSourceCreateThumbnailAtIndex(src,0,(__bridge CFDictionaryRef)@{
        (__bridge NSString*)kCGImageSourceCreateThumbnailFromImageAlways:@YES,(__bridge NSString*)kCGImageSourceCreateThumbnailWithTransform:@YES,
        (__bridge NSString*)kCGImageSourceThumbnailMaxPixelSize:@2048,(__bridge NSString*)kCGImageSourceShouldCacheImmediately:@YES});
    CFRelease(src);if(!cg)return nil;
    UIImage *image=[UIImage imageWithCGImage:cg];CGImageRelease(cg);
    CGSize s=image.size;CGFloat side=MSBD_ABOUT_PICTURE_PIXELS;if(!(s.width>0&&s.height>0))return nil;
    CGFloat k=MAX(side/s.width,side/s.height);
    UIGraphicsImageRendererFormat *f=[UIGraphicsImageRendererFormat defaultFormat];f.scale=1;f.opaque=NO;f.preferredRange=UIGraphicsImageRendererFormatRangeStandard;
    UIImage *square=[[[UIGraphicsImageRenderer alloc]initWithSize:CGSizeMake(side,side) format:f]imageWithActions:^(UIGraphicsImageRendererContext *rc){
        [image drawInRect:CGRectMake((side-s.width*k)/2,(side-s.height*k)/2,s.width*k,s.height*k)];
    }];
    NSData *png=UIImagePNGRepresentation(square);return png.length&&png.length<=2*1024*1024?png:nil;
}
- (void)finishData:(NSData*)data{
    dispatch_async(dispatch_get_main_queue(), ^{
        self->_picking=NO;
        BOOL ok=data.length&&[data writeToFile:MSBD_ABOUT_PICTURE_PATH options:NSDataWritingAtomic error:nil];
        [self refreshPicture];if(!ok)[self alert:@"图片无法读取或保存，原图标未改变。"];
    });
}
- (void)picker:(PHPickerViewController*)picker didFinishPicking:(NSArray<PHPickerResult*>*)results{
    [picker dismissViewControllerAnimated:YES completion:nil];NSItemProvider *p=results.firstObject.itemProvider;
    if(!p){_picking=NO;[self refreshPicture];return;}
    NSString *type=nil;
    for(NSString *t in p.registeredTypeIdentifiers)if([[UTType typeWithIdentifier:t] conformsToType:UTTypeImage]){type=t;break;}
    if(!type){[self finishData:nil];return;}
    __weak typeof(self) weak=self;
    [p loadFileRepresentationForTypeIdentifier:type completionHandler:^(NSURL *url,NSError *error){
        NSData *prepared=url?MSBDPrepareAboutImage(url):nil;[weak finishData:prepared];
    }];
}
- (void)documentPickerWasCancelled:(UIDocumentPickerViewController*)controller{_picking=NO;[self refreshPicture];}
- (void)documentPicker:(UIDocumentPickerViewController*)controller didPickDocumentsAtURLs:(NSArray<NSURL*>*)urls{
    NSURL *url=urls.firstObject;if(!url){_picking=NO;[self refreshPicture];return;}
    __weak typeof(self) weak=self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0), ^{
        BOOL scoped=[url startAccessingSecurityScopedResource];NSData *data=MSBDPrepareAboutImage(url);
        if(scoped)[url stopAccessingSecurityScopedResource];[weak finishData:data];
    });
}
@end
