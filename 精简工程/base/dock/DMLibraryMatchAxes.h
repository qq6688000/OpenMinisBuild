#pragma once
// Model-space axes: bottom requires x only, the two side layouts X and Y.
typedef struct { int x,y; } DMLibraryMatchAxes;
static inline DMLibraryMatchAxes DMLibraryMatchAxesForClose(int side,int x,int y) {
    if (side==0) return (DMLibraryMatchAxes){0,y};
    if (side==1 || side==2) return (DMLibraryMatchAxes){0,0};
    return (DMLibraryMatchAxes){x,y};
}
