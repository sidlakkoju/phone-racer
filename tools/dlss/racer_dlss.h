#pragma once

#include "servers/rendering/renderer_rd/effects/fsr2.h"

namespace RacerDLSS {
bool requested();
// The experiment borrows Forward+'s temporal inputs, before tone mapping/UI.
void upscale(RendererRD::FSR2Effect *fsr, RendererRD::FSR2Effect::Parameters &params, Size2i target, bool cut, uint64_t frame);
void shutdown();
}
