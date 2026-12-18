#import <UIKit/UIKit.h>

#ifdef __cplusplus
extern "C" {
#endif

// R5.6 preserves the native parent and only restores guarded keyboard-host alignment within that parent.
void PVKeyboardPlacementRegister(UIView *presentation, UIView *sourceRegion, id sourceScene);
void PVKeyboardPlacementConfigureOpposite(UIView *presentation, UIView *targetRegion, UIView *overlay, BOOL active);
void PVKeyboardPlacementRefresh(UIView *presentation);
void PVKeyboardPlacementUnregister(UIView *presentation);
void PVKeyboardPlacementWillLayout(UIView *container);
void PVKeyboardPlacementDidLayout(UIView *container);
void PVKeyboardPlacementWillAlign(UIView *container, UIView *host);
void PVKeyboardPlacementDidAlign(UIView *container, UIView *host);

#ifdef __cplusplus
}
#endif
