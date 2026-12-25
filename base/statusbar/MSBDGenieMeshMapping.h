// SPDX-License-Identifier: GPL-3.0-only
#ifndef MSBD_GENIE_MESH_MAPPING_H
#define MSBD_GENIE_MESH_MAPPING_H

typedef struct { float x,y,u,v; } MSBDMeshVertex;

static inline double MSBDGenieMeshAlong(double mouth,double end,double texAlong,int towardLow) {
    // Always sample the original capture in increasing texture coordinates.
    double material=towardLow ? texAlong : 1.-texAlong;
    return mouth+(end-mouth)*material;
}

static inline MSBDMeshVertex MSBDGenieMeshVertexAt(int horizontal,double along,double across,
        double texAlong,double texAcross,double ox,double oy,double width,double height) {
    double x=horizontal ? along : across;
    double y=horizontal ? across : along;
    return (MSBDMeshVertex){(float)(2.*(x-ox)/width-1.),(float)(1.-2.*(y-oy)/height),
        (float)(horizontal ? texAlong : texAcross),(float)(horizontal ? texAcross : texAlong)};
}
#endif
