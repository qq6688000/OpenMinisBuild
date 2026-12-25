#include <assert.h>
#include <stdio.h>
#include "../base/dock/DMBigFolderRule.h"
static DFPoint pt(double x,double y){return (DFPoint){x,y};}
static void check(DFPoint raw,DFPoint model,DFPoint live,DFPoint tap,int side,bool close,double sx,double sy,DFPoint expected){
 DFPoint wrong=pt(side==2?408:616,512),center=pt(512,408);
 DFPoint n,l,p;
 assert(BFRectZoomPivot(model,live,tap,raw,wrong,center,sx,sy,side,1024,192,close,&n,&l,&p));
 assert(DFNear(n,close?live:live,1e-7));assert(DFNear(l,expected,1e-7));
 DFPoint target=pt(p.x+sx*(l.x-p.x),p.y+sy*(l.y-p.y));assert(DFNear(target,center,1e-7));
 // The native translation to the visible icon is applied before zoom.
 DFPoint translation=pt(l.x-n.x,l.y-n.y);
 assert(DFNear(pt(n.x+translation.x,n.y+translation.y),expected,1e-7));
 assert(!BFRectZoomPivot(model,live,tap,pt(raw.x+300,raw.y+100),wrong,center,sx,sy,side,1024,192,close,&n,&l,&p));
 assert(!BFRectZoomPivot(model,live,tap,raw,wrong,center,sx,sy,0,1024,192,close,&n,&l,&p));
}
int main(void){
 double sx=24.64089574989054, sy=sx*600/932;assert(fabs(sy-15.86323760722567)<1e-12);
 DFPoint r=pt(988.41165015793183,493.91165015793189),rh=pt(r.x+76,r.y),
         l=pt(35.588349842068169,493.91165015793189),lh=pt(l.x-76,l.y);
 check(pt(1012.9628201431308,492.69466430867959),rh,r,r,2,false,sx,sy,r);
 check(pt(1092.1775883483651,492.69466430867959),r,rh,r,2,true,sx,sy,r);
 check(pt(11.037179856869143,492.69466430867959),lh,l,l,1,false,sx,sy,l);
 check(pt(-68.177588348364978,492.69466430867959),l,lh,l,1,true,sx,sy,l);
 unsigned count=4;
 for(int side=1;side<=2;side++)for(int y=80;y<=680;y+=15)for(int w=720;w<=1024;w+=16)for(int h=500;h<=620;h+=20){
   double W=w+92,H=h+168;DFPoint center=pt(W/2,H/2+24),wrong=pt(side==2?center.y:W-center.y,center.x);
   if(W<=H||hypot(wrong.x-center.x,wrong.y-center.y)<3)continue;
   double xx=side==1?35:W-35;DFPoint visible=pt(xx,y),hidden=pt(xx+(side==1?-76:76),y);
   double xscale=w/38.,yscale=h/38.;
   for(int closing=0;closing<=1;closing++){
    DFPoint source=closing?hidden:visible;
    DFPoint raw=pt(source.x+(source.x-wrong.x)/(xscale-1),source.y+(source.y-wrong.y)/(yscale-1));
    DFPoint n,b,p;
    assert(BFRectZoomPivot(closing?visible:hidden,source,visible,raw,wrong,center,xscale,yscale,side,W,192,closing,&n,&b,&p));
    assert(DFNear(n,source,1e-8));assert(DFNear(b,visible,1e-8));
    assert(DFNear(pt(p.x+xscale*(b.x-p.x),p.y+yscale*(b.y-p.y)),center,1e-8));count++;
   }
 }
 printf("rectangular folder pivot cases: %u passed\n",count);return 0;
}
