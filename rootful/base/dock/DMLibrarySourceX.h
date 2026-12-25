#pragma once
#include <math.h>
// Screen-space translation only; preserve each mini-pod offset and native Y.
static inline double DMLibrarySourceDelta(double width, double model, double presented,
                                           double source, double tolerance) {
    if (!isfinite(width) || !isfinite(model) || !isfinite(presented) || !isfinite(source) ||
        !isfinite(tolerance) || width<=0 || tolerance<=0 ||
        model<=0 || model>=width*0.5 || presented<=0 || presented>width*1.1 ||
        presented-model<=width*.05 || fabs(source-presented)>tolerance) return 0;
    return model-presented;
}

// A corrected close source is already at the real left slot. The native
// wrapper may still apply its old presentation-X offset; cancel only that
// measured horizontal offset, not Y or visual progress.
static inline double DMLibraryWrapperUndo(double width,double model,double live,int owned) {
    if (!isfinite(width)||!isfinite(model)||!isfinite(live)||width<=0) return 0;
    double delta=live-model;
    if (fabs(delta)>width*1.25 || (!owned && delta>=-width*.05)) return 0;
    return -delta;
}
