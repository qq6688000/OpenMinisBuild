#pragma once
// All three positions are indices in one actual root, never screen coordinates.
// A missing index is passed as -1. Only move the exact measured arrangement.
static inline int DMHOShouldOrder(int side,int app,int portal,long host,long old,long moving) {
    return (side==1||side==2) && app && portal &&
        host>=0 && old>=0 && moving>=0 && host<old && old<moving;
}
