// SPDX-License-Identifier: GPL-3.0-only
#ifndef MSBD_GENIE_GEOMETRY_H
#define MSBD_GENIE_GEOMETRY_H
#include <math.h>

static inline double MSBDGenieEase(double x) {
    x = fmin(1.0, fmax(0.0, x));
    return x * x * (3.0 - 2.0 * x);
}

static inline double MSBDGenieSettle(double x) {
    x = fmin(1.0, fmax(0.0, x));
    return x * x * x * (x * (6.0 * x - 15.0) + 10.0);
}

static inline double MSBDGenieWidth(double t, double depth) {
    double form = MSBDGenieEase((t - 0.015) / 0.48);
    double draw = MSBDGenieEase((t - 0.29) / 0.71);
    double profile = MSBDGenieEase(depth * (1.0 - 0.75 * draw));
    double aperture = 1.0 - 0.90 * form * (1.0 - profile);
    double tuck = MSBDGenieSettle((t - 0.75) / 0.23);
    return aperture * (1.0 - tuck) + 0.012 * tuck;
}

static inline double MSBDGenieCenter(double t, double x, double target, double scale) {
    double align = MSBDGenieSettle((t - 0.60) / 0.27);
    return target + (x - target) * scale * (1.0 - align);
}

static inline double MSBDGenieAxis(double t, double depth, double near, double far, double destination) {
    double pullNear = 0.988 * MSBDGenieEase((t - 0.02) / 0.76);
    double pullFar = 0.988 * MSBDGenieEase((t - 0.30) / 0.70);
    double a = near + (destination - near) * pullNear;
    double b = far + (destination - far) * pullFar;
    return a + (b - a) * depth;
}

static inline double MSBDGenieOpacity(double t) {
    return 1.0 - MSBDGenieSettle((t - 0.86) / 0.14);
}

// Fit to a 30 fps macOS reference: the mouth gathers for about five
// frames; then the far edge follows for about eight. In the second phase
// the profile belongs to the funnel on screen, not to the deformed strip.
static inline double MSBDGenieRefPull(double t) {
    double u = (t - 0.39) / 0.61;
    return 0.78 * MSBDGenieEase(u) + 0.22 * MSBDGenieSettle(u);
}

static inline double MSBDGenieRefAxis(double t, double depth, double near,
                                      double far, double destination) {
    double a = near + (destination - near) * (0.997 * MSBDGenieSettle(t / 0.79));
    double b = far + (destination - far) * (0.997 * MSBDGenieRefPull(t));
    return a + (b - a) * depth;
}

static inline double MSBDGenieRefWidth(double t, double spatialDepth) {
    double form = MSBDGenieEase(t / 0.39);
    double d = fmin(1.0, fmax(0.0, spatialDepth));
    double funnel = 0.077 + 0.923 * MSBDGenieEase(pow(d, 0.83));
    return 1.0 - form * (1.0 - funnel);
}

static inline double MSBDGenieRefCenter(double x, double destination, double width) {
    return x + (destination - x) * fmin(1.0, fmax(0.0, (1.0 - width) / 0.923));
}

// The Mac comparison called for a slimmer lower contour, not a different
// centre line or a faster pull. When the actual icon can be located, the
// last aperture also obeys that icon's cross-axis size on screen.
static inline double MSBDGenieMouth(double cross, double iconCross) {
    if (iconCross <= 0. || cross <= 0. || !isfinite(iconCross)) return 0.052;
    return fmax(0.022, fmin(0.052, 0.76 * iconCross / cross));
}

static inline double MSBDGenieSlimWidth(double t, double spatialDepth, double mouth) {
    double d = fmin(1., fmax(0., spatialDepth));
    double form = MSBDGenieEase(t / 0.39);
    // No change from the prior silhouette above 55% of the funnel depth.
    double blend = 1. - MSBDGenieEase((d - 0.11) / 0.44);
    if (blend <= 0.) return MSBDGenieRefWidth(t, d);
    double shape = MSBDGenieEase(pow(d, 0.83));
    double regular = 0.077 + 0.923 * shape;
    double narrow = mouth + 0.76 * (1. - mouth) * shape;
    return 1. - form * (1. - (regular + blend * (narrow - regular)));
}

static inline double MSBDGenieRefOpacity(double t) {
    return 1.0 - MSBDGenieSettle((t - 0.89) / 0.11);
}

// Distance outside the window, in window units. This permits side as well as bottom Docks.
static inline int MSBDGenieFollowsHorizontalDock(double w, double h, double x, double y) {
    double dx = fabs(x / w - 0.5), dy = fabs(y / h - 0.5);
    if (dx < 0.5 && dy < 0.5) return dx > dy;
    return fmax(0, dx - 0.5) > fmax(0, dy - 0.5);
}

// Explicit Dock edges come from the actual layout, not from the window/icon
// displacement. Automatic keeps the old behavior for non-Dock targets.
enum { MSBDGenieAuto = -1, MSBDGenieBottom = 0, MSBDGenieLeft = 1, MSBDGenieRight = 2 };
typedef struct { int horizontal, towardLow; double extraTaper; } MSBDGenieRoute;

static inline MSBDGenieRoute MSBDGenieRouteFor(int edge, double w, double h, double x, double y) {
    int horizontal = edge == MSBDGenieAuto ? MSBDGenieFollowsHorizontalDock(w, h, x, y)
                                          : (edge == MSBDGenieLeft || edge == MSBDGenieRight);
    double length = horizontal ? w : h;
    double target = horizontal ? x : y;
    int low = edge == MSBDGenieAuto ? target < length * 0.5 : edge == MSBDGenieLeft;
    double gap = low ? -target : target - length;
    // Only long lateral flights gain extra taper. The original curve and
    // timing stay exact for a nearby Dock, and at the first/last keyframe.
    double longFlight = horizontal && edge != MSBDGenieAuto
        ? 0.88 * fmax(0., gap) * MSBDGenieSettle((gap / length - 0.24) / 0.95) : 0.;
    return (MSBDGenieRoute){horizontal, low, longFlight};
}

static inline double MSBDGenieProfileDepth(double t, double along, double mouth,
                                            double direction, double extraTaper) {
    double span = fabs(direction);
    // Extend the width profile along the flight as the neck takes shape.
    // Fade the correction out when the remaining material is already tiny.
    double active = MSBDGenieEase(t / 0.39) * (1. - MSBDGenieSettle((t - 0.76) / 0.24));
    return (along - mouth) / (direction * (1. + extraTaper * active / span));
}
// A dock-fixed silhouette and a moving interval of material are distinct.
// Local s increases toward the Dock from the original trailing edge.
typedef struct {
    int enabled;
    double sign, far, length, entry, aperture, glideBlend, formEnd;
} MSBDGenieDockFlow;
typedef struct { double mouth, end; } MSBDGenieFlowFrame;

static inline MSBDGenieDockFlow MSBDGenieDockFlowFor(int edge, double near, double far,
                                                     double destination, double cross,
                                                     double iconAlong, double iconCross) {
    MSBDGenieDockFlow f = {0};
    double len = fabs(near - far), sign = near > far ? 1. : -1.;
    double gap = sign * (destination - near);
    if (edge == MSBDGenieAuto || gap < 2. || len < 2. || cross < 2.) return f;
    double inset = fmin(0.52 * gap, iconAlong > 0. ? 0.34 * iconAlong : 8.);
    double ratio = gap / len;
    int side = edge != MSBDGenieBottom;
    double flight = MSBDGenieSettle((ratio - 0.18) / 1.17);
    return (MSBDGenieDockFlow){1, sign, far, len, len + gap - inset,
        iconCross > 0. ? fmin(0.15, fmax(0.012, 0.66 * iconCross / cross))
                       : fmin(0.085, fmax(0.028, 22. / cross)),
        side ? flight : 0.27 * MSBDGenieSettle((ratio - 0.85) / 1.90),
        side ? 0.49 + 0.13 * flight : 0.50};
}

static inline MSBDGenieFlowFrame MSBDGenieFlowAt(MSBDGenieDockFlow f, double t, double near,
                                                 double far, double target) {
    if (!f.enabled)
        return (MSBDGenieFlowFrame){MSBDGenieRefAxis(t,0.,near,far,target),
                                   MSBDGenieRefAxis(t,1.,near,far,target)};
    double pull = MSBDGenieRefPull(t);
    double early = MSBDGenieSettle(t / 0.79);
    double carry = f.entry * MSBDGenieEase(pow(t, 1.29));
    double gap = f.entry - f.length;
    double end = (1. - f.glideBlend) * f.entry * pull + f.glideBlend * carry;
    double front = f.length + (1. - f.glideBlend) * (gap * early + f.length * pull)
                            + f.glideBlend * carry;
    return (MSBDGenieFlowFrame){f.far + f.sign * front, f.far + f.sign * end};
}

static inline double MSBDGenieFlowClip(MSBDGenieDockFlow f, double along) {
    if (!f.enabled) return along;
    double s = (along - f.far) * f.sign;
    return s > f.entry ? f.far + f.sign * f.entry : along;
}

// How much of the original cross section still survives at this SCREEN
// coordinate. Once formed this is independent of which strip is here.
static inline double MSBDGenieFlowOpen(MSBDGenieDockFlow f, double t, double along) {
    double d = (f.entry - f.sign * (along - f.far)) / f.entry;
    double shape = MSBDGenieEase(d);
    double form = MSBDGenieEase(t / f.formEnd);
    return 1. - form * (1. - shape);
}
static inline double MSBDGenieSampleTime(unsigned j, unsigned samples, int reverse) {
    return (double)(reverse ? samples - 1 - j : j) / (samples - 1);
}
#endif
