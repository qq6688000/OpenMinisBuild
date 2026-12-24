#import "SPWLayerRenderer.h"
#import <CoreGraphics/CoreGraphics.h>

@implementation SPWLayer
- (void)dealloc { if (_image) { CGImageRelease(_image); _image = NULL; } }
@end

static float SPWSmoothStep(float e0, float e1, float x) {
    float t = (x - e0) / (e1 - e0);
    if (t < 0) t = 0; if (t > 1) t = 1;
    return t * t * (3.0f - 2.0f * t);
}

NSArray<SPWLayer *> *SPWBuildLayers(UIImage *image, SPWDepthMap *depth, CGSize size) {
    if (!image || !depth || !depth->d) return @[];
    int w = (int)size.width, h = (int)size.height;
    if (w < 2 || h < 2) return @[];
    size_t count = (size_t)w * (size_t)h;
    uint8_t *src = calloc(count * 4, 1);
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(src, (size_t)w, (size_t)h, 8, (size_t)w * 4, cs,
                                             kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    if (!ctx) { CGColorSpaceRelease(cs); free(src); return @[]; }
    CGContextSetInterpolationQuality(ctx, kCGInterpolationHigh);
    CGContextDrawImage(ctx, CGRectMake(0, 0, w, h), image.CGImage);
    CGContextRelease(ctx);

    const float centers[3] = { 0.16f, 0.50f, 0.84f };
    NSMutableArray<SPWLayer *> *layers = [NSMutableArray arrayWithCapacity:3];
    for (int i = 0; i < 3; i++) {
        uint8_t *dst = calloc(count * 4, 1);
        if (!dst) break;
        double wsum = 0.0, dsum = 0.0;
        for (int y = 0; y < h; y++) {
            float v = ((float)y + 0.5f) / (float)h;
            for (int x = 0; x < w; x++) {
                float u = ((float)x + 0.5f) / (float)w;
                float d = SPWSampleDepth(depth, u, v);
                float band = 1.0f - SPWSmoothStep(0.06f, 0.30f, fabsf(d - centers[i]));
                size_t p = ((size_t)y * (size_t)w + (size_t)x) * 4;
                uint8_t a = (uint8_t)(band * 255.0f);
                dst[p + 0] = (uint8_t)((src[p + 0] * a) / 255);
                dst[p + 1] = (uint8_t)((src[p + 1] * a) / 255);
                dst[p + 2] = (uint8_t)((src[p + 2] * a) / 255);
                dst[p + 3] = a;
                wsum += band; dsum += band * d;
            }
        }
        CGContextRef lctx = CGBitmapContextCreate(dst, (size_t)w, (size_t)h, 8, (size_t)w * 4, cs,
                                                  kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
        CGImageRef cg = lctx ? CGBitmapContextCreateImage(lctx) : NULL;
        if (lctx) CGContextRelease(lctx);
        free(dst);
        if (!cg) continue;
        SPWLayer *layer = [SPWLayer new];
        layer.image = cg;
        layer.depth = wsum > 1.0 ? (CGFloat)(dsum / wsum) : (CGFloat)centers[i];
        [layers addObject:layer];
    }
    free(src);
    CGColorSpaceRelease(cs);
    return layers;
}
