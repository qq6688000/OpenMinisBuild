#pragma once
#include <math.h>
static inline int DMFCEligible(int side,int folder,int dock,int host,int sameWindow,int sameContainer,int nativePic,int descendant,double a,double b,double c,double d,double tx,double ty) {
    return (side==1||side==2)&&folder&&dock&&host&&sameWindow&&sameContainer&&nativePic&&descendant&&
      isfinite(a+b+c+d+tx+ty)&&a>=.05&&a<=3&&fabs(a-d)<=.001&&fabs(b)+fabs(c)+fabs(tx)+fabs(ty)<=.001;
}
