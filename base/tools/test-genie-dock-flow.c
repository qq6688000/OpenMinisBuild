#include "../statusbar/MSBDGenieGeometry.h"
#include <assert.h>
#include <math.h>
#include <stdio.h>
static void nearEq(double a,double b){assert(fabs(a-b)<1e-9);}
int main(void) {
 int checks=0;
 const double gaps[]={3,25,70,160,310,550,900};
 const double lens[]={92,216,331,462,850};
 for(int edge=0;edge<3;edge++) for(int x=0;x<5;x++) for(int y=0;y<7;y++){
   const double l=lens[x], gap=gaps[y], sign=edge==MSBDGenieLeft?-1.:1.;
   double far=sign>0?0:l, near=l-far, dest=near+sign*gap;
   MSBDGenieDockFlow f=MSBDGenieDockFlowFor(edge,near,far,dest,410,43,32);
   assert(f.enabled && f.entry>=l && f.entry<=l+gap);
   double lastA=-1.,lastB=-1.;
   for(int j=0;j<=560;j++){
     double t=j/560.;
     MSBDGenieFlowFrame z=MSBDGenieFlowAt(f,t,near,far,dest);
     double a=f.sign*(MSBDGenieFlowClip(f,z.mouth)-far);
     double b=f.sign*(MSBDGenieFlowClip(f,z.end)-far);
     assert(a>=b-1e-7 && a <= f.entry+1e-7 && b<=f.entry+1e-7);
     assert(a>=lastA-1e-7 && b>=lastB-1e-7);
     assert((z.mouth-z.end)*sign>=l-1e-7);
     if(!j){nearEq(a,l);nearEq(b,0.);nearEq(MSBDGenieFlowOpen(f,t,near),1.);}
     if(j==560){nearEq(a,f.entry);nearEq(b,f.entry);}
     lastA=a;lastB=b;
     for(int q=0;q<10;q++){
       double p=far+sign*f.entry*(q/9.);
       double open=MSBDGenieFlowOpen(f,t,p);
       assert(open>=-1e-9 && open<=1.+1e-9);
       if(t>f.formEnd) nearEq(open,MSBDGenieFlowOpen(f,1.,p));
     }
     checks++;
   }
 }
 // Fixed screen columns from the supplied original right-side recording:
 // top x=700, middle x=650, lower x=600, with measured terminal x≈757.
 const struct {double from,l,c,sample,width;} actual[]={
   {8,216,400,700,26},{9,331,406,650,39},{2,462,320,600,50}
 };
 for(int i=0;i<3;i++){
    double d=actual[i].from, l=actual[i].l, c=actual[i].c;
    MSBDGenieDockFlow f=MSBDGenieDockFlowFor(MSBDGenieRight,d+l,d,769,c,36,32);
    double w=c*(f.aperture+(1.-f.aperture)*MSBDGenieFlowOpen(f,.80,actual[i].sample));
    nearEq(MSBDGenieFlowOpen(f,.80,actual[i].sample),MSBDGenieFlowOpen(f,.97,actual[i].sample));
    assert(fabs(w-actual[i].width)<10.);
    printf("Mac case %d, late fixed-column width: native ~%.0f px / model %.1f px\n", i+1,actual[i].width,w);
 }
 MSBDGenieDockFlow near=MSBDGenieDockFlowFor(MSBDGenieRight,275,0,302,250,36,32);
 assert(near.glideBlend==0.);
 MSBDGenieFlowFrame k=MSBDGenieFlowAt(near,.33,275,0,302);
 nearEq(k.end,0.);
 assert(k.mouth>275);
 MSBDGenieDockFlow autoV=MSBDGenieDockFlowFor(MSBDGenieAuto,300,0,450,200,0,0);
 assert(!autoV.enabled && !MSBDGenieDockFlowFor(MSBDGenieRight,300,0,230,200,40,40).enabled);
 puts("Terminal edge anchored and visible material shrinks to zero for both Dock axes.");
 printf("%d edge/time combinations (bottom, right, left; mixed distances/sizes).\n",checks);
}
