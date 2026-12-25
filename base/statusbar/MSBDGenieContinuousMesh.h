// SPDX-License-Identifier: GPL-3.0-only
#ifndef MSBD_GENIE_CONTINUOUS_MESH_H
#define MSBD_GENIE_CONTINUOUS_MESH_H
#import <Metal/Metal.h>
#import <QuartzCore/CAMetalLayer.h>
#include <dlfcn.h>

enum { MSBDMeshSections=96, MSBDMeshVertices=(MSBDMeshSections+1)*2 };
#include "MSBDGenieMeshMapping.h"
#include "MSBDGenieAtomicClip.h"

__attribute__((visibility("hidden")))
@interface MSBDGenieContinuousView : UIView
@property(nonatomic,strong) id<MTLCommandQueue> queue;
@property(nonatomic,strong) id<MTLRenderPipelineState> pipeline;
@property(nonatomic,strong) id<MTLTexture> texture;
@property(nonatomic,strong) NSData *poses;
@property(nonatomic) MSBDGenieAtomicClip atomicClip;
@property(nonatomic,strong) CADisplayLink *clock;
@property(nonatomic,strong) dispatch_semaphore_t gate;
@property(nonatomic,weak) UIView *holder;
@property(nonatomic) CFTimeInterval start, duration, shadowEligibleAt;
@property(nonatomic,copy) void (^firstWindowPresentation)(void);
- (void)startAt:(CFTimeInterval)start duration:(CFTimeInterval)duration holder:(UIView *)holder;
@end

@implementation MSBDGenieContinuousView
+ (Class)layerClass { return CAMetalLayer.class; }
- (void)stop {
    [self.clock invalidate];
    self.clock=nil;
}
- (void)drawAtTime:(CFTimeInterval)now {
    CAMetalLayer *layer=(CAMetalLayer *)self.layer;
    if (dispatch_semaphore_wait(self.gate,DISPATCH_TIME_NOW)) return;
    @autoreleasepool {
        id<CAMetalDrawable> drawable=[layer nextDrawable];
        id<MTLCommandBuffer> command=drawable ? [self.queue commandBuffer] : nil;
        if (!command) { dispatch_semaphore_signal(self.gate); return; }
        const MSBDMeshVertex *poses=self.poses.bytes;
        const NSUInteger keys=self.poses.length/(sizeof(MSBDMeshVertex)*MSBDMeshVertices);
        double k=(keys-1)*fmin(1.,fmax(0.,(now-self.start)/self.duration));
        NSUInteger a=(NSUInteger)k,b=MIN(a+1,keys-1);
        float t=(float)(k-a);
        MSBDMeshVertex verts[MSBDMeshVertices];
        const MSBDMeshVertex *lo=poses+a*MSBDMeshVertices,*hi=poses+b*MSBDMeshVertices;
        for(NSUInteger i=0;i<MSBDMeshVertices;++i) {
            verts[i]=(MSBDMeshVertex){lo[i].x+(hi[i].x-lo[i].x)*t,lo[i].y+(hi[i].y-lo[i].y)*t,lo[i].u,lo[i].v};
        }
        MTLRenderPassDescriptor *pass=[MTLRenderPassDescriptor renderPassDescriptor];
        pass.colorAttachments[0].texture=drawable.texture;
        pass.colorAttachments[0].loadAction=MTLLoadActionClear;
        pass.colorAttachments[0].storeAction=MTLStoreActionStore;
        pass.colorAttachments[0].clearColor=MTLClearColorMake(0,0,0,0);
        id<MTLRenderCommandEncoder> enc=[command renderCommandEncoderWithDescriptor:pass];
        if (!enc) { dispatch_semaphore_signal(self.gate); return; }
        [enc setRenderPipelineState:self.pipeline];
        [enc setVertexBytes:verts length:sizeof(verts) atIndex:0];
        MSBDGenieAtomicClip clip=self.atomicClip;
        [enc setVertexBytes:&clip length:sizeof(clip) atIndex:1];
        [enc setFragmentBytes:&clip length:sizeof(clip) atIndex:0];
        [enc setFragmentTexture:self.texture atIndex:0];
        [enc drawPrimitives:MTLPrimitiveTypeTriangleStrip vertexStart:0 vertexCount:MSBDMeshVertices];
        [enc endEncoding];
        dispatch_semaphore_t gate=self.gate;
        [command addCompletedHandler:^(__unused id<MTLCommandBuffer> c) { dispatch_semaphore_signal(gate); }];
        // Commit is not presentation: the compositor can show the independent
        // Core Animation shadow before the first non-mouth Metal frame arrives.
        if (self.firstWindowPresentation && now>=self.shadowEligibleAt) {
            __weak MSBDGenieContinuousView *weakMesh=self;
            [drawable addPresentedHandler:^(id<MTLDrawable> shown) {
                const BOOL presented=shown.presentedTime>0.;
                dispatch_async(dispatch_get_main_queue(), ^{
                    MSBDGenieContinuousView *mesh=weakMesh;
                    if (!presented || !mesh.holder.window || !mesh.layer.superlayer) return;
                    void (^ready)(void)=mesh.firstWindowPresentation;
                    mesh.firstWindowPresentation=nil;
                    if (ready) ready();
                });
            }];
        }
        [command presentDrawable:drawable];
        [command commit];
    }
}
- (void)tick:(CADisplayLink *)link {
    if (!self.holder.window || !self.layer.superlayer) { [self stop]; return; }
    CFTimeInterval next=link.targetTimestamp ?: CACurrentMediaTime();
    [self drawAtTime:next];
    if (next>=self.start+self.duration) [self stop];
}
- (void)startAt:(CFTimeInterval)start duration:(CFTimeInterval)duration holder:(UIView *)holder {
    self.start=start; self.duration=duration; self.holder=holder;
    self.clock=[CADisplayLink displayLinkWithTarget:self selector:@selector(tick:)];
    [self drawAtTime:start];
    [self.clock addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
}
@end

// Use Metal for explicit Stage Manager Dock edges. If it is unavailable,
// the existing strip renderer remains the fallback and the normal handoff runs.
static inline id<MTLRenderPipelineState> MSBDGenieMeshPipeline(void) {
    static id<MTLRenderPipelineState> pipeline;
    static dispatch_once_t once;
    dispatch_once(&once,^{
        void *metal=dlopen("/System/Library/Frameworks/Metal.framework/Metal",RTLD_LAZY|RTLD_LOCAL);
        if (!metal) return;
        id<MTLDevice>(*create)(void)=dlsym(metal,"MTLCreateSystemDefaultDevice");
        id<MTLDevice> device=create ? create() : nil;
        if (!device) return;
        // A strip cell is a trapezoid with parallel cross-sections. The
        // homogeneous UV weight is proportional to the section width; both
        // vertices of that section (and both adjacent cells) share it.
        // Keep clip geometry unchanged; divide the interpolated UV numerator
        // by its weight to reproduce the old whole-trapezoid mapping without
        // a derivative discontinuity on the internal triangle diagonal.
        NSString *shader=@"#include <metal_stdlib>\n"
          "using namespace metal; struct V{ float4 p [[position]]; float3 uvw; float cut; };\n"
          "vertex V gvert(uint i [[vertex_id]], constant float4 *a [[buffer(0)]], constant float4 &clip [[buffer(1)]]) {"
          "  float2 span=fabs(a[i].xy-a[i ^ 1u].xy);"
          "  float w=max(max(span.x,span.y),1.0e-6f);"
          "  return V{float4(a[i].xy,0,1),float3(a[i].zw*w,w),dot(a[i].xy,clip.xy)+clip.z}; }\n"
          "fragment half4 gfrag(V in [[stage_in]], texture2d<half> src [[texture(0)]], constant float4 &clip [[buffer(0)]]) {"
          "  constexpr sampler s(coord::normalized,address::clamp_to_edge,filter::linear,mip_filter::linear);"
          "  float2 uv=in.uvw.xy/in.uvw.z;"
          "  half4 color=src.sample(s,uv);"
          "  if (clip.w>0.5f) {"
          "    float2 edge=min(uv,1.0f-uv);"
          "    float2 aa=clamp(edge/max(fwidth(uv),float2(1.0e-6f)),float2(0.0f),float2(1.0f));"
          "    float door=clamp(0.5f+in.cut/max(fwidth(in.cut),1.0e-6f),0.0f,1.0f);"
          "    color *= half(min(min(aa.x,aa.y),door));"
          "  }"
          "  return color; }\n";
        id<MTLLibrary> lib=[device newLibraryWithSource:shader options:nil error:NULL];
        if (!lib) return;
        MTLRenderPipelineDescriptor *desc=[MTLRenderPipelineDescriptor new];
        desc.vertexFunction=[lib newFunctionWithName:@"gvert"];
        desc.fragmentFunction=[lib newFunctionWithName:@"gfrag"];
        desc.colorAttachments[0].pixelFormat=MTLPixelFormatBGRA8Unorm;
        pipeline=[device newRenderPipelineStateWithDescriptor:desc error:NULL];
    });
    return pipeline;
}

static inline MSBDGenieContinuousView *MSBDGenieCreateContinuous(UIImage *img, CGRect extent,
        NSArray<NSNumber *> *times, const MSBDGenieFlowFrame *frames, MSBDGenieDockFlow flow,
        BOOL horizontal,BOOL towardLow,double cross,double direction,double targetCross,double aperture,double taper,CGFloat scale,BOOL clipWithMesh) {
    id<MTLRenderPipelineState> pipeline=MSBDGenieMeshPipeline();
    if (!pipeline) return nil;
    id<MTLDevice> device=pipeline.device;
    id<MTLCommandQueue> queue=[device newCommandQueue];
    size_t w=CGImageGetWidth(img.CGImage),h=CGImageGetHeight(img.CGImage);
    if (!queue || !w || !h || w>2048 || h>2048 || extent.size.width<=0 || extent.size.height<=0) return nil;
    MTLTextureDescriptor *td=[MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
                                                        width:w height:h mipmapped:YES];
    td.storageMode=MTLStorageModeShared;
    td.usage=MTLTextureUsageShaderRead;
    id<MTLTexture> texture=[device newTextureWithDescriptor:td];
    if (!texture) return nil;
    CGColorSpaceRef srgb=CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef ctx=CGBitmapContextCreate(NULL,w,h,8,w*4,srgb,kCGBitmapByteOrder32Little|kCGImageAlphaPremultipliedFirst);
    if (srgb) CGColorSpaceRelease(srgb);
    if (!ctx) return nil;
    CGContextSetBlendMode(ctx,kCGBlendModeCopy);
    CGContextDrawImage(ctx,CGRectMake(0,0,w,h),img.CGImage);
    [texture replaceRegion:MTLRegionMake2D(0,0,w,h) mipmapLevel:0 withBytes:CGBitmapContextGetData(ctx) bytesPerRow:w*4];
    CGContextRelease(ctx);
    id<MTLCommandBuffer> prep=[queue commandBuffer];
    id<MTLBlitCommandEncoder> blit=[prep blitCommandEncoder];
    if (!blit) return nil;
    [blit generateMipmapsForTexture:texture];
    [blit endEncoding];
    [prep commit];

    NSMutableData *data=[NSMutableData dataWithLength:times.count * sizeof(MSBDMeshVertex)*MSBDMeshVertices];
    MSBDMeshVertex *v=data.mutableBytes;
    // Horizontal strips advance source u; vertical strips advance source v.
    // Every pair of neighbouring triangles uses the same exact vertices/UVs.
    for (NSUInteger key=0;key<times.count;++key) {
        double t=times[key].doubleValue, a=frames[key].mouth,b=frames[key].end;
        for (NSUInteger j=0;j<=MSBDMeshSections;++j) {
            double u=j/(double)MSBDMeshSections, x=MSBDGenieMeshAlong(a,b,u,towardLow);
            MSBDGenieEdgePair e=MSBDGenieFlowEdges(flow,t,x,a,direction,cross,targetCross,aperture,taper);
            double pad=clipWithMesh ? 0. : 0.7*MSBDGenieEase(t/0.15);
            // Same outer antialiased mask as R21; a subpoint margin simply
            // makes sure the mesh fills the mask throughout the bend.
            *v++=MSBDGenieMeshVertexAt(horizontal,x,e.left-pad,u,0.,extent.origin.x,extent.origin.y,
                                        extent.size.width,extent.size.height);
            *v++=MSBDGenieMeshVertexAt(horizontal,x,e.right+pad,u,1.,extent.origin.x,extent.origin.y,
                                        extent.size.width,extent.size.height);
        }
    }
    MSBDGenieContinuousView *view=[[MSBDGenieContinuousView alloc] initWithFrame:extent];
    view.opaque=NO;
    view.queue=queue; view.pipeline=pipeline; view.texture=texture; view.poses=data;
    view.gate=dispatch_semaphore_create(2);
    view.atomicClip=MSBDGenieAtomicClipFor(clipWithMesh,flow.enabled,horizontal,towardLow,
        flow.far+flow.sign*flow.entry,
        horizontal ? extent.origin.x : extent.origin.y,
        horizontal ? extent.size.width : extent.size.height);
    CAMetalLayer *layer=(CAMetalLayer *)view.layer;
    layer.device=device;
    layer.opaque=NO;
    layer.pixelFormat=MTLPixelFormatBGRA8Unorm;
    layer.framebufferOnly=YES;
    CGColorSpaceRef display=CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    layer.colorspace=display;
    if (display) CGColorSpaceRelease(display);
    CGFloat s=MIN(MIN(2.,MAX(1.,scale)),1800./MAX(extent.size.width,extent.size.height));
    layer.contentsScale=s;
    layer.drawableSize=CGSizeMake(ceil(extent.size.width*s),ceil(extent.size.height*s));
    return view;
}
#endif
