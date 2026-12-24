#import <UIKit/UIKit.h>
#import "SPWDepth.h"

@interface SPWLayer : NSObject
@property(nonatomic) CGImageRef image;
@property(nonatomic) CGFloat depth;
@end

// 按深度阈值羽化分层，返回由远到近三层
NSArray<SPWLayer *> *SPWBuildLayers(UIImage *image, SPWDepthMap *depth, CGSize size);
