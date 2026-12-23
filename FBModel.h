#ifndef FB_MODEL_H
#define FB_MODEL_H
#include <math.h>
#include <stdbool.h>

// All state is in the Settings process. Nothing is persisted or scheduled.
enum { FBNormal, FBFair, FBSerious, FBCritical, FBUnknown };
typedef struct {
    int heat, pct, power;
    bool low;
    double light, at;
} FBSample;
typedef struct { double from, to; } FBAdjustment;
#define FB_TARGET 0.45
static inline int FBHeat(long raw) { return raw >= 0 && raw <= 3 ? (int)raw : FBUnknown; }
static inline bool FBLightOK(double n) { return isfinite(n) && n >= 0 && n <= 1; }
static inline int FBPercent(double n) { return FBLightOK(n) ? (int)(n * 100 + 0.5) : -1; }
static inline bool FBCanDim(double n) { return FBPercent(n) > 45; }
static inline bool FBCanUndo(FBAdjustment a, double now) {
    return FBCanDim(a.from) && FBLightOK(a.to) && FBLightOK(now) && a.from > a.to &&
           fabs(a.to - FB_TARGET) < 0.005 && fabs(now - a.to) < 0.005;
}
static inline bool FBValidMark(FBSample s, double now) {
    return isfinite(now) && s.at > 0 && now >= s.at && now - s.at < 12 * 3600 &&
           s.heat >= FBNormal && s.heat < FBUnknown;
}
static inline int FBTrend(int base, int current) {
    if (FBHeat(base) == FBUnknown || FBHeat(current) == FBUnknown) return 2;
    return (current > base) - (current < base);
}
#endif
