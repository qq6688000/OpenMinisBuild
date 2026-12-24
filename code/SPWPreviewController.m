#import <UIKit/UIKit.h>
#import <CoreMotion/CoreMotion.h>
#import "SPWDepth.h"
#import "SPWLayerRenderer.h"

@interface SPWParallaxView : UIView
@property(nonatomic,strong) UIImage *base;
@property(nonatomic,strong) NSArray<SPWLayer *> *layers;
@property(nonatomic) CGFloat roll, pitch;
@end

@implementation SPWParallaxView
- (void)drawRect:(CGRect)r {
    CGContextRef c = UIGraphicsGetCurrentContext();
    if (!c || !_base) return;
    CGRect b = self.bounds;
    CGFloat pad = MIN(CGRectGetWidth(b), CGRectGetHeight(b)) * 0.045;
    CGRect full = CGRectInset(b, -pad, -pad);
    CGContextSetInterpolationQuality(c, kCGInterpolationHigh);
    CGContextDrawImage(c, full, _base.CGImage);
    for (SPWLayer *layer in _layers) {
        CGFloat z = layer.depth - 0.5;
        CGFloat dx = MAX(-pad, MIN(pad, _roll * z * 52.0));
        CGFloat dy = MAX(-pad, MIN(pad, _pitch * z * -38.0));
        CGContextSaveGState(c);
        CGContextTranslateCTM(c, dx, dy);
        CGContextDrawImage(c, full, layer.image);
        CGContextRestoreGState(c);
    }
}
@end

@interface SPWPreviewController : UIViewController
@property(nonatomic,strong) UIImage *photo;
@property(nonatomic,strong) CMMotionManager *motion;
@property(nonatomic,strong) SPWParallaxView *parallax;
@property(nonatomic,strong) UILabel *hint;
@property(nonatomic,strong) UISlider *slider;
- (instancetype)initWithImage:(UIImage *)image;
@end

@implementation SPWPreviewController
- (instancetype)initWithImage:(UIImage *)image {
    if ((self = [super init])) _photo = image;
    return self;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.blackColor;

    _parallax = [SPWParallaxView new];
    _parallax.translatesAutoresizingMaskIntoConstraints = NO;
    _parallax.base = _photo;
    [self.view addSubview:_parallax];

    _hint = [UILabel new];
    _hint.translatesAutoresizingMaskIntoConstraints = NO;
    _hint.text = @"伪深度分层 · 拖动滑块或倾斜手机看视差";
    _hint.font = [UIFont systemFontOfSize:12];
    _hint.textColor = UIColor.whiteColor;
    _hint.textAlignment = NSTextAlignmentCenter;
    _hint.backgroundColor = [UIColor colorWithWhite:0 alpha:0.55];
    _hint.numberOfLines = 2;
    [self.view addSubview:_hint];

    _slider = [UISlider new];
    _slider.translatesAutoresizingMaskIntoConstraints = NO;
    _slider.minimumValue = -0.6f;
    _slider.maximumValue = 0.6f;
    _slider.value = 0;
    [_slider addTarget:self action:@selector(sliderChanged) forControlEvents:UIControlEventValueChanged];
    [self.view addSubview:_slider];

    UIButton *close = [UIButton buttonWithType:UIButtonTypeSystem];
    close.translatesAutoresizingMaskIntoConstraints = NO;
    [close setTitle:@"关闭" forState:UIControlStateNormal];
    [close addTarget:self action:@selector(closeTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:close];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [_parallax.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [_parallax.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [_parallax.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [_parallax.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [_hint.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [_hint.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [_hint.bottomAnchor constraintEqualToAnchor:_slider.topAnchor constant:-8],
        [_hint.heightAnchor constraintEqualToConstant:34],
        [_slider.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:20],
        [_slider.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-20],
        [_slider.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-8],
        [close.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-16],
        [close.topAnchor constraintEqualToAnchor:safe.topAnchor constant:8],
        [close.widthAnchor constraintEqualToConstant:56],
        [close.heightAnchor constraintEqualToConstant:36],
    ]];

    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        __strong typeof(weakSelf) self2 = weakSelf;
        if (!self2) return;
        NSArray<SPWLayer *> *layers = [self2 buildLayers];
        dispatch_async(dispatch_get_main_queue(), ^{
            weakSelf.parallax.layers = layers;
            [weakSelf.parallax setNeedsDisplay];
        });
    });
    [self startMotion];
}
- (NSArray<SPWLayer *> *)buildLayers {
    SPWDepthMap d = { 0, 0, NULL };
    if (!SPWComputeDepth(_photo.CGImage, 320, &d)) return @[];
    CGFloat longest = MAX(_photo.size.width, _photo.size.height);
    CGFloat scale = longest > 1200.0 ? 1200.0 / longest : 1.0;
    CGSize sz = CGSizeMake(MAX(2.0, _photo.size.width * scale), MAX(2.0, _photo.size.height * scale));
    NSArray<SPWLayer *> *layers = SPWBuildLayers(_photo, &d, sz);
    SPWFreeDepth(&d);
    return layers;
}
- (void)startMotion {
    _motion = [CMMotionManager new];
    if (!_motion.deviceMotionAvailable) { _motion = nil; return; }
    _motion.deviceMotionUpdateInterval = 1.0 / 30.0;
    __weak typeof(self) weakSelf = self;
    [_motion startDeviceMotionUpdatesToQueue:[NSOperationQueue mainQueue] withHandler:^(CMDeviceMotion *m, NSError *e) {
        if (!m || !weakSelf) return;
        weakSelf.parallax.roll = (CGFloat)m.attitude.roll + (CGFloat)weakSelf.slider.value;
        weakSelf.parallax.pitch = (CGFloat)m.attitude.pitch;
        [weakSelf.parallax setNeedsDisplay];
    }];
}
- (void)sliderChanged {
    _parallax.roll = (CGFloat)_slider.value;
    [_parallax setNeedsDisplay];
}
- (void)closeTapped {
    [_motion stopDeviceMotionUpdates];
    [self dismissViewControllerAnimated:YES completion:nil];
}
- (void)dealloc {
    [_motion stopDeviceMotionUpdates];
}
@end
