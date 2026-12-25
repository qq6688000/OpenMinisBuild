#import <roothide.h>
#pragma once
// One user-selected, bounded local image, shared by Settings and About This iPad.
// Nothing is read until the classic About screen is actually being drawn.
#import <UIKit/UIKit.h>
#import <ImageIO/ImageIO.h>
#import <sys/stat.h>
#define MSBD_ABOUT_PICTURE_PATH JBROOT_PATH_NSSTRING(@"/var/mobile/Library/Preferences/MacStatusBarAndDock-AboutPicture.png")
#define MSBD_ABOUT_PICTURE_PIXELS 512
static inline UIImage *MSBDAboutPictureRead(void){
    struct stat s;
    const char *p=MSBD_ABOUT_PICTURE_PATH.fileSystemRepresentation;
    if(lstat(p,&s)!=0||!S_ISREG(s.st_mode)||s.st_size<=0||s.st_size>2*1024*1024)return nil;
    NSData *data=[NSData dataWithContentsOfFile:MSBD_ABOUT_PICTURE_PATH options:NSDataReadingMappedIfSafe error:nil];
    if(!data.length||data.length>2*1024*1024)return nil;
    CGImageSourceRef src=CGImageSourceCreateWithData((__bridge CFDataRef)data,NULL);
    if(!src)return nil;
    UIImage *image=nil;
    if(CGImageSourceGetCount(src)==1){
        NSDictionary *p=CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(src,0,NULL));
        if([p[(__bridge NSString*)kCGImagePropertyPixelWidth] intValue]==MSBD_ABOUT_PICTURE_PIXELS&&
           [p[(__bridge NSString*)kCGImagePropertyPixelHeight] intValue]==MSBD_ABOUT_PICTURE_PIXELS){
            CGImageRef cg=CGImageSourceCreateImageAtIndex(src,0,(__bridge CFDictionaryRef)@{(__bridge NSString*)kCGImageSourceShouldCache:@YES});
            if(cg){image=[UIImage imageWithCGImage:cg];CGImageRelease(cg);}
        }
    }
    CFRelease(src);return image;
}
