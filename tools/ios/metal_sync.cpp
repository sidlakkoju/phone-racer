
// App startup, before Godot creates its rendering device. In Godot 4.8
// "none" disables engine-managed barriers and selects Metal's native
// hazard tracking. The ray pass writes a Godot texture from a separate
// command buffer on the same queue and must reject untracked textures.
#include <stdlib.h>

__attribute__((constructor)) static void racer_use_metal_hazard_tracking() {
    setenv("GODOT_MTL_SYNC_MODE", "none", 1);
}
