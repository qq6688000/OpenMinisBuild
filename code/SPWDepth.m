#import "SPWDepth.h"
#import <CoreGraphics/CoreGraphics.h>
#include <math.h>
#include <stdlib.h>
#include <stdint.h>

static float SPWClamp01(float v) { return v < 0.0f ? 0.0f : (v > 1.0f ? 1.0f : v); }

static void SPWBoxBlur(const float *src, float *dst, int w, int h, int r) {
    float *tmp = calloc((size_t)w * (size_t)h, sizeof(float));
    if (!tmp) return;
    int denom = 2 * r + 1;
    for (int y = 0; y < h; y++) {
        const float *row = src + (size_t)y * w;
        float *orow = tmp + (size_t)y * w;
        float sum = 0.0f;
        for (int x = -r; x <= r; x++) sum += row[x < 0 ? 0 : (x >= w ? w - 1 : x)];
        for (int x = 0; x < w; x++) {
            orow[x] = sum / denom;
            int add = x + r + 1, sub = x - r;
            sum += row[add >= w ? w - 1 : add];
            sum -= row[sub < 0 ? 0 : sub];
        }
    }
    for (int x = 0; x < w; x++) {
        float sum = 0.0f;
        for (int y = -r; y <= r; y++) sum += tmp[(size_t)(y < 0 ? 0 : (y >= h ? h - 1 : y)) * w + x];
        for (int y = 0; y < h; y++) {
            dst[(size_t)y * w + x] = sum / denom;
            int add = y + r + 1, sub = y - r;
            sum += tmp[(size_t)(add >= h ? h - 1 : add) * w + x];
            sum -= tmp[(size_t)(sub < 0 ? 0 : sub) * w + x];
        }
    }
    free(tmp);
}

BOOL SPWComputeDepth(CGImageRef image, int maxDim, SPWDepthMap *out) {
    if (!image || !out) return NO;
    size_t sw = CGImageGetWidth(image), sh = CGImageGetHeight(image);
    if (sw == 0 || sh == 0) return NO;
    float scale = (float)maxDim / (float)(sw > sh ? sw : sh);
    if (scale > 1.0f) scale = 1.0f;
    int w = (int)(sw * scale), h = (int)(sh * scale);
    if (w < 4 || h < 4) return NO;

    float *gray = calloc((size_t)w * (size_t)h, sizeof(float));
    if (!gray) return NO;
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    uint8_t *px = calloc((size_t)w * (size_t)h * 4, 1);
    if (!cs || !px) { if (cs) CGColorSpaceRelease(cs); free(px); free(gray); return NO; }
    CGContextRef ctx = CGBitmapContextCreate(px, (size_t)w, (size_t)h, 8, (size_t)w * 4, cs,
                                             kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    if (!ctx) { CGColorSpaceRelease(cs); free(px); free(gray); return NO; }
    CGContextSetInterpolationQuality(ctx, kCGInterpolationMedium);
    CGContextDrawImage(ctx, CGRectMake(0, 0, w, h), image);
    CGContextRelease(ctx);
    for (size_t i = 0; i < (size_t)w * (size_t)h; i++) {
        gray[i] = (0.299f * px[i * 4] + 0.587f * px[i * 4 + 1] + 0.114f * px[i * 4 + 2]) / 255.0f;
    }
    free(px);
    CGColorSpaceRelease(cs);

    float *blur = calloc((size_t)w * (size_t)h, sizeof(float));
    float *grad = calloc((size_t)w * (size_t)h, sizeof(float));
    float *edge = calloc((size_t)w * (size_t)h, sizeof(float));
    float *depth = calloc((size_t)w * (size_t)h, sizeof(float));
    if (!blur || !grad || !edge || !depth) {
        free(blur); free(grad); free(edge); free(depth); free(gray); return NO;
    }
    int r = (int)(((float)(w < h ? w : h)) * 0.02f) + 1;
    SPWBoxBlur(gray, blur, w, h, r);
    for (int y = 0; y < h; y++) {
        for (int x = 0; x < w; x++) {
            int x0 = x > 0 ? x - 1 : 0, x1 = x < w - 1 ? x + 1 : w - 1;
            int y0 = y > 0 ? y - 1 : 0, y1 = y < h - 1 ? y + 1 : h - 1;
            float gx = gray[(size_t)y * w + x1] - gray[(size_t)y * w + x0];
            float gy = gray[(size_t)y1 * w + x] - gray[(size_t)y0 * w + x];
            grad[(size_t)y * w + x] = sqrtf(gx * gx + gy * gy);
        }
    }
    SPWBoxBlur(grad, edge, w, h, r * 2 + 1);
    for (int y = 0; y < h; y++) {
        float ny = ((float)y / (float)(h - 1)) * 2.0f - 1.0f;
        for (int x = 0; x < w; x++) {
            float nx = ((float)x / (float)(w - 1)) * 2.0f - 1.0f;
            float radial = SPWClamp01(1.0f - sqrtf(nx * nx + ny * ny) * 0.75f);
            float v = 0.50f * blur[(size_t)y * w + x]
                    + 0.38f * SPWClamp01(edge[(size_t)y * w + x] * 3.0f)
                    + 0.12f * radial;
            depth[(size_t)y * w + x] = v;
        }
    }
    float mn = 1.0f, mx = 0.0f;
    for (size_t i = 0; i < (size_t)w * (size_t)h; i++) {
        if (depth[i] < mn) mn = depth[i];
        if (depth[i] > mx) mx = depth[i];
    }
    float span = (mx - mn) > 0.0001f ? (mx - mn) : 1.0f;
    for (size_t i = 0; i < (size_t)w * (size_t)h; i++) depth[i] = (depth[i] - mn) / span;
    free(blur); free(grad); free(edge); free(gray);
    out->w = w; out->h = h; out->d = depth;
    return YES;
}

void SPWFreeDepth(SPWDepthMap *map) {
    if (!map) return;
    free(map->d); map->d = NULL; map->w = 0; map->h = 0;
}

float SPWSampleDepth(SPWDepthMap *map, float u, float v) {
    if (!map || !map->d || map->w < 2 || map->h < 2) return 0.5f;
    float fx = SPWClamp01(u) * (float)(map->w - 1);
    float fy = SPWClamp01(v) * (float)(map->h - 1);
    int x0 = (int)fx, y0 = (int)fy;
    int x1 = x0 + 1 < map->w ? x0 + 1 : x0;
    int y1 = y0 + 1 < map->h ? y0 + 1 : y0;
    float tx = fx - (float)x0, ty = fy - (float)y0;
    float a = map->d[(size_t)y0 * map->w + x0], b = map->d[(size_t)y0 * map->w + x1];
    float c = map->d[(size_t)y1 * map->w + x0], e = map->d[(size_t)y1 * map->w + x1];
    return (a * (1 - tx) + b * tx) * (1 - ty) + (c * (1 - tx) + e * tx) * ty;
}
