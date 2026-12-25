// SPDX-License-Identifier: GPL-3.0-only
#ifndef MSBD_GENIE_ATOMIC_CLIP_H
#define MSBD_GENIE_ATOMIC_CLIP_H
// Positive distance is on the visible side of the Dock entrance.
// The orientation follows MSBDGenieMeshVertexAt's Y inversion.
typedef struct { float nx, ny, bias, active; } MSBDGenieAtomicClip;
static inline MSBDGenieAtomicClip MSBDGenieAtomicClipFor(
        int active, int hasEntry, int horizontal, int towardLow,
        double entry, double origin, double extent) {
    if (!active) return (MSBDGenieAtomicClip){0.f,0.f,2.f,0.f};
    if (!hasEntry) return (MSBDGenieAtomicClip){0.f,0.f,2.f,1.f};
    double z=2.*(entry-origin)/extent-1., s=towardLow ? 1. : -1.;
    return (MSBDGenieAtomicClip){horizontal ? s : 0.,
                                horizontal ? 0. : -s, -s*z, 1.f};
}
#endif
