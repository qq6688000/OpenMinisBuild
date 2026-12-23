#pragma once
#include <stdint.h>
#include <stdbool.h>
#include <string.h>
// Per controller/component/source: remember the recent nominal ceiling and
// only lift moderate reductions. Never touch package power or sentinels.
typedef struct { uintptr_t owner; uint64_t at; int reference; } FBSample;
typedef struct { FBSample samples[2][32]; uint32_t seen[2], changed[2]; } FBState;
static inline void fbReset(FBState *s) { memset(s->samples, 0, sizeof s->samples); }
static inline int fbApply(FBState *s, int channel, uintptr_t owner, int source, int requested,
                          uint64_t now, int heat, bool low) {
    if ((unsigned)channel >= 2) return requested;
    if (s->seen[channel] < 65535) ++s->seen[channel];
    // serious or critical thermal state, low power mode, bad clock: pass through untouched
    if (!now || low || (heat != 0 && heat != 1) || !owner || (unsigned)source >= 32) return requested;
    FBSample *r = &s->samples[channel][source];
    if (requested < 100 || requested > 20000) { *r = (FBSample){0}; return requested; }
    if (r->owner != owner || now < r->at || now - r->at > 180) *r = (FBSample){0};
    if (requested >= r->reference) { *r = (FBSample){owner, now, requested}; return requested; }
    // Only reductions where nominal is at most 50% above the request.
    if (r->reference > requested + requested / 2) { *r = (FBSample){0}; return requested; }
    if (s->changed[channel] < 65535) ++s->changed[channel];
    return r->reference;
}
