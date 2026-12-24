#import <UIKit/UIKit.h>

typedef struct {
    int w, h;
    float *d;
} SPWDepthMap;

// 伪深度：亮度 + 边缘梯度 + 中心偏置，边缘保持平滑后归一化到 0..1
BOOL SPWComputeDepth(CGImageRef image, int maxDim, SPWDepthMap *out);
void SPWFreeDepth(SPWDepthMap *map);
float SPWSampleDepth(SPWDepthMap *map, float u, float v);
