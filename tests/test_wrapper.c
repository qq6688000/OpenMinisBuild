#include <assert.h>
#include <math.h>
#include "../dock/DMLibrarySourceX.h"
int main(void) {
    assert(fabs(DMLibrarySourceDelta(1024,132.75,957.60,957.60,64)+824.85)<1e-8);
    assert(fabs(DMLibrarySourceDelta(1024,132.75,300,300,64)+167.25)<1e-8);
    assert(DMLibrarySourceDelta(1024,940.75,957.60,957.60,64)==0);
    assert(DMLibrarySourceDelta(1024,132.75,957.60,132.75,64)==0);
    assert(DMLibraryWrapperUndo(1024,512,495.15,0)==0);
    assert(fabs(-692.10+DMLibraryWrapperUndo(1024,512,-312.85,0)-132.75)<.001);
    assert(fabs(-636.97+DMLibraryWrapperUndo(1024,512,-257.72,0)-132.75)<.001);
    assert(fabs(-283.73+DMLibraryWrapperUndo(1024,512,95.52,0)-132.75)<.001);
    assert(DMLibraryWrapperUndo(1024,512,NAN,1)==0);
    assert(DMLibraryWrapperUndo(1024,512,512,1)==0);
    for(int width=600;width<=1400;width+=100) {
        double center=width*.5, l=width*.13;
        for(int i=0;i<100;i++) {
            double shift=-width*(.06+i*.009);
            assert(fabs(l+shift+DMLibraryWrapperUndo(width,center,center+shift,0)-l)<1e-8);
        }
    }
}
