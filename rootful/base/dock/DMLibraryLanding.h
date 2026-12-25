#pragma once
#include "DMLibrarySideXY.h"
// Undo the side Dock host's actual linear transform on the small relative
// landing vector, not on its absolute screen position. See common/DockSide.h.
// Left host: (-dy,dx); inverse (dy,-dx).
// Right host: (dy,dx); inverse (dy,dx).
// Keep target size, rotation, opacity and native spring parameters unchanged.
static inline DMLibraryXY DMLibrarySideLanding(int side,DMLibraryXY anchor,DMLibraryXY hidden,DMLibraryXY source,double tolerance) {
    DMLibraryXY bad={NAN,NAN};
    if ((side!=1 && side!=2) || !isfinite(anchor.x)||!isfinite(anchor.y)||!isfinite(hidden.x)||!isfinite(hidden.y)||
        !isfinite(source.x)||!isfinite(source.y)||!isfinite(tolerance)||tolerance<=0) return bad;
    double dx=source.x-hidden.x,dy=source.y-hidden.y;
    if (fabs(dx)>tolerance||fabs(dy)>tolerance) return bad;
    return (DMLibraryXY){anchor.x+dy,anchor.y+(side==1?-dx:dx)};
}
