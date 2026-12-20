#pragma once

#include "ngx_bridge.h"
#include "servers/rendering/renderer_rd/effects/fsr2.h"

// Single SDR window. Save the scene before the canvas, then interpolate with
// both color buffers after the HUD has been drawn. Both stages use the RD graph.
namespace FrameGeneration {
void begin(NVSDK_NGX_Parameter *caps, const RendererRD::FSR2Effect::Parameters &params, Size2i target, uint64_t frame, bool reset);
void scene(RID color, uint64_t frame, const Projection &proj, const Projection &prev_proj, const Transform3D &view, const Transform3D &prev_view);
void composite(RID color, uint64_t frame);
void shutdown();
}
