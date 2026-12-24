#ifndef FB_POLICY_H
#define FB_POLICY_H
#include <stdint.h>
#include <stdbool.h>

// FrostBoost 0.5.0 共享策略层。纯 C，tweak 与本地检查都包含它，
// 保证真机跑的是和被断言验证过的那一份决策逻辑。

// hook 位。诊断要看这一版到底吃住了哪几个方法。
enum {
    FB_H_INIT      = 0x0001,
    FB_H_NOMINAL   = 0x0002,
    FB_H_TRYACT    = 0x0004,
    FB_H_SIMLIGHT  = 0x0008,
    FB_H_POWERZONE = 0x0010,
    FB_H_MCS      = 0x0020,
    FB_H_PRESSURE = 0x0040,
    FB_H_TSTATE   = 0x0080,
    FB_H_SENSOR   = 0x0100,
    FB_H_CPUCeil  = 0x0200,
    FB_H_GPUCeil  = 0x0400,
    FB_H_PKGCeil  = 0x0800,
    FB_H_MAXPKG   = 0x1000,
    FB_H_CPMS     = 0x2000,
    FB_H_CLASSPROD = 0x4000,
    FB_H_CLASSMIT  = 0x8000,
    FB_H_CLASSHID  = 0x10000,
    FB_H_CLASSDICT = 0x20000,
    FB_H_DICT      = 0x40000
};

#define FB_H_CLASSES (FB_H_CLASSPROD | FB_H_CLASSMIT)
#define FB_H_ALL_HOOKS 0x3FFF

// 状态快照。tweak 里带锁读写，测试里直接构造。
typedef struct {
    unsigned mask;
    int enabled;
    int maxCPU, maxGPU, maxPKG;
} FBLiftState;

// ceiling 顶满：用运行期见过的最大值当基准，换机型不用重填绝对功率值。
// 关键边界：
//   enabled=0        原样放行（开关真的能关）
//   *maxSeen<=0      没见过任何值时原样放行，绝不凭空编功率数
//   requested<=0     负值/零值不当基准，原样放行
//   requested<max    顶回 max（这就是解除降频的实际动作）
//   requested==max   幂等，不变
//   requested>max    刷新基准
static inline int FBLift(FBLiftState *s, int requested, int *maxSeen) {
    if (!s || !maxSeen) return requested;
    if (!s->enabled) return requested;
    if (requested > *maxSeen) *maxSeen = requested;
    if (*maxSeen <= 0 || requested <= 0) return requested;
    return *maxSeen;
}

// 是否已吃到至少一个温控类。
static inline bool FBSawThermalClass(unsigned mask) {
    return (mask & FB_H_CLASSES) != 0;
}

// nominal 是 0.5.0 的总开关。没设置 = 没解除。
static inline bool FBNominalActive(unsigned mask) {
    return (mask & FB_H_NOMINAL) != 0;
}

// 解除是否达成：注入了温控类 + nominal 已设置。
static inline bool FBUnthrottled(unsigned mask) {
    return FBSawThermalClass(mask) && FBNominalActive(mask);
}

#endif