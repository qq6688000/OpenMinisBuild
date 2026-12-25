// SPDX-License-Identifier: GPL-3.0-only
#ifndef MSBD_LIVE_NOW_ARTWORK_H
#define MSBD_LIVE_NOW_ARTWORK_H
#include <math.h>

#define MSBD_LA_ART_CONFIRM_SECONDS 1.45
enum { MSBDLAArtStable=0, MSBDLAArtNewPicture=1, MSBDLAArtConfirmEmpty=2 };

static inline int MSBDLAArtTrackRestart(int appChanged,int identityChanged,
        double priorLength,double length,double priorPosition,double position) {
    if (appChanged) return 1;
    // Never treat a changed identifier, duration correction, or omitted time
    // as a track transition by itself. A real transport restart corroborates it.
    if (!isfinite(priorPosition)||!isfinite(position)||priorPosition<8. ||
            position<0. || position>2.6) return 0;
    int durationChanged=isfinite(length)&&isfinite(priorLength)&&length>0. && priorLength>0. &&
        fabs(priorLength-length)>2.;
    int reachedEnd=isfinite(priorLength)&&priorLength>12. && priorPosition>=priorLength-2.;
    return identityChanged || durationChanged || reachedEnd;
}

static inline int MSBDLAArtConfirm(int sameObservation,double observedFor) {
    return sameObservation && isfinite(observedFor) && observedFor>=MSBD_LA_ART_CONFIRM_SECONDS;
}
#endif
