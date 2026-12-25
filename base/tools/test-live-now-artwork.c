// SPDX-License-Identifier: GPL-3.0-only
#include <assert.h>
#include <math.h>
#include <stdio.h>
#include "../common/LiveNowArtwork.h"
int main(void) {
    unsigned cases=0;
    for (int pos=8;pos<190;++pos) {
        for(int duration=175;duration<205;duration++) {
            // Providers change track-like IDs and change/omit duration on lyric pulses.
            assert(!MSBDLAArtTrackRestart(0,1,190.,duration,pos,pos+.17));
            assert(!MSBDLAArtTrackRestart(0,1,190.,duration,pos,NAN));
            assert(!MSBDLAArtTrackRestart(0,1,190.,0.,pos,NAN));
            cases+=3;
        }
    }
    assert(!MSBDLAArtTrackRestart(0,0,190,190,60,0)); // uncorroborated seek
    assert(MSBDLAArtTrackRestart(0,1,190,190,40,0));  // actual reset with distinct track
    assert(MSBDLAArtTrackRestart(0,0,190,220,40,1));  // reset with different length
    assert(MSBDLAArtTrackRestart(0,0,190,190,189,0)); // normal next at end
    assert(MSBDLAArtTrackRestart(1,0,190,190,60,NAN)); // actual source switch
    assert(!MSBDLAArtConfirm(1,1.03)); // matches measured old disappearance, too short
    assert(!MSBDLAArtConfirm(0,2.0)); // time alone must never commit it
    assert(MSBDLAArtConfirm(1,1.46)); // later confirming observation
    printf("%u changing metadata cases preserved the cover; genuine restart and repeat-observation checks passed.\n",cases);
}
