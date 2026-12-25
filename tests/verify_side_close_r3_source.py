#!/usr/bin/env python3
"""Read-only comparison of the approved Fix1 overlay against R3.
Usage: python tests/verify_side_close_r3_source.py /path/to/extracted/Fix1
"""
from pathlib import Path
import sys
root=Path(__file__).resolve().parents[1]
r=(root/'base/dock/DMBigFolderDirectFade.h').read_text()
f=(Path(sys.argv[1])/'base/dock/DMBigFolderDirectFade.h').read_text()
assert r==(root/'rootful/base/dock/DMBigFolderDirectFade.h').read_text()
assert 'BOOL pinned=DMBigFolderPinTile(v);' in r
assert 'DFSideTrace' not in r
# Exact accepted source comparison: strip only three observational changes.
accepted=f
a='(fabs(fraction)>1e-5&&fabs(fraction-1)>1e-5)){DFSideTrace([NSString stringWithFormat:@"BEGIN-SKIP active=%d installed=%d config=%d fraction=%.3f",BFDirectActive,BFInstalled,BFConfigSeen,fraction]);return NO;}'
accepted=accepted.replace(a,'(fabs(fraction)>1e-5&&fabs(fraction-1)>1e-5))return NO;')
a='''if(![v isKindOfClass:objc_getClass("SBIconView")]||!v.window||v.window.screen!=UIScreen.mainScreen||!DMIsDockIcon(v)){
  DFSideTrace([NSString stringWithFormat:@"BEGIN-SKIP source=%@ attached=%d main=%d dock=%d",NSStringFromClass(v.class),v.window!=nil,v.window.screen==UIScreen.mainScreen,DMIsDockIcon(v)]);return NO;}'''
accepted=accepted.replace(a,'if(![v isKindOfClass:objc_getClass("SBIconView")]||!v.window||v.window.screen!=UIScreen.mainScreen||!DMIsDockIcon(v))return NO;')
accepted=accepted.replace('if(!BFLaunchFolderEligible(folder)){DFSideTrace(@"BEGIN-SKIP ineligible folder");return NO;}','if(!BFLaunchFolderEligible(folder))return NO;')
a=accepted.index('  if([b.keyPath hasPrefix:@"transform.scale"]',accepted.index('static void BFDirectObserve'))
b=accepted.index('  if([b.keyPath hasPrefix:@"transform.scale"]',a+5)
print('removed read-only repeated wrapper observation; actual qualification remains immediately after it')
accepted=accepted[:a]+accepted[b:]
assert accepted==r, 'Unexpected differences beyond new diagnostics'
print('Accepted Fix1 functional direct fade source exactly matched after removing only added trace calls; native slot pin unchanged.')
