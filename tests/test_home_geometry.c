#include "../dock/DMHomeGeometry.h"
#include <assert.h>
#include <stdio.h>
static void near(DHPoint a,DHPoint b){assert(hypot(a.x-b.x,a.y-b.y)<.015);}
int main(void){
 DHPoint out;int mode;
 DHPoint lr={-35.986846226119724,415.98684622611961},rr={1059.9868462261197,415.98684622611961};
 DHPoint li={-35.986846226119724,484.48684622611961},ri={1059.9868462261197,484.48684622611961};
 DHPoint l={32.513153773880276,484.48684622611961},r={991.4868462261197,484.48684622611961};
 assert(DHCorrectTarget(lr,li,1,1024,768,34, -68.5,60,&out,&mode));near(out,l);assert(mode==2);
 assert(DHCorrectTarget(rr,ri,2,1024,768,34,1092.5,60,&out,&mode));near(out,r);assert(mode==2);
 assert(DHCorrectTarget(lr,li,1,1024,768,34,0,60,&out,&mode));near(out,l);assert(mode==3);
 assert(DHCorrectTarget(rr,ri,2,1024,768,34,NAN,60,&out,&mode));near(out,r);assert(mode==3);
 assert(DHCorrectTarget(lr,l,1,1024,768,34,0,60,&out,&mode));near(out,l);assert(mode==1);
 assert(DHCorrectTarget(rr,r,2,1024,768,34,1024,60,&out,&mode));near(out,r);assert(mode==1);
 assert(!DHCorrectTarget(r,r,2,1024,768,34,1024,60,&out,&mode));
 assert(!DHCorrectTarget((DHPoint){623.23,732.23},(DHPoint){623.23,808.73},0,1024,768,38,768,60,&out,&mode));
 assert(!DHCorrectTarget(lr,(DHPoint){-30,484},1,1024,768,34,-68.5,60,&out,&mode));
 assert(!DHCorrectTarget(lr,(DHPoint){li.x,li.y-60},1,1024,768,34,-68.5,60,&out,&mode));
 unsigned n=0;
 for(int side=1;side<=2;side++)for(int width=768;width<=1600;width+=128)for(int size=24;size<=64;size+=8)for(int y=100;y<700;y+=20)for(int dy=size+14;dy<size*2.5;dy+=7){
    double dir=side==1?1:-1,e=side==1?0:width,inset=size*.85;
    DHPoint visible={e+dir*inset,y},hidden={visible.x-dir*dy,y},raw={hidden.x,y-dy};
    if(dir*(raw.x-e)>=0)continue;
    assert(DHCorrectTarget(raw,hidden,side,width,768,size,e-dir*dy,size*1.7,&out,&mode));near(out,visible);
    assert(DHCorrectTarget(raw,visible,side,width,768,size,e,size*1.7,&out,&mode));near(out,visible);n+=2;
 }
 printf("PASS actual left/right hidden frames, bottom and visible frames unchanged; %u variable geometry checks\n",n);
}
