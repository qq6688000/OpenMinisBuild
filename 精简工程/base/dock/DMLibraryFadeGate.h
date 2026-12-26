#pragma once
// Pure predicate for the launchpad-only native fade selection.
static inline int DMLibraryFadeEligible(int enabled,int launchpad,int mainPresenter,int mainThread,int animated,int ready) {
    return enabled && launchpad && mainPresenter && mainThread && animated && ready;
}
