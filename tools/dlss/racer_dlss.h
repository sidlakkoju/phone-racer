#pragma once

#include "servers/rendering/renderer_rd/effects/fsr2.h"

namespace RacerDLSS {
// Script-facing controls in the experimental player only.
Dictionary status();
void set_mode(int mask);

bool initialize();
void begin_frame();
void presented(bool real, bool generated);
bool requested();
// The experiment borrows Forward+'s temporal inputs, before tone mapping/UI.
void upscale(RendererRD::FSR2Effect *fsr, RendererRD::FSR2Effect::Parameters &params, Size2i target, bool cut, uint64_t frame);
void shutdown();
}
