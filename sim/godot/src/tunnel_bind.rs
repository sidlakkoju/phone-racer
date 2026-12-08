use godot::classes::native::AudioFrame;
use godot::classes::{AudioEffect, AudioEffectInstance, AudioServer, IAudioEffect, IAudioEffectInstance};
use godot::prelude::*;
use godot_core::meta::RawPtr;
use racer_core::tunnel_audio::{Cover, TunnelReverb, TunnelSpace};
use std::ffi::c_void;
use std::sync::{Arc, Mutex};

#[derive(Default)]
struct Shared {
    space: Option<TunnelSpace>,
    version: u64,
}

/// A bus effect for the sound inside a tunnel or under a bridge (see
/// racer_core::tunnel_audio). The game sets where the listener is once a frame; while
/// the listener is in the open it passes the bus through untouched.
#[derive(GodotClass)]
#[class(base = AudioEffect)]
pub struct NativeTunnelEffect {
    shared: Arc<Mutex<Shared>>,
    offline: Option<TunnelReverb>,
    base: Base<AudioEffect>,
}

#[godot_api]
impl IAudioEffect for NativeTunnelEffect {
    fn init(base: Base<AudioEffect>) -> Self {
        NativeTunnelEffect { shared: Arc::new(Mutex::new(Shared::default())), offline: None, base }
    }

    fn instantiate(&mut self) -> Option<Gd<AudioEffectInstance>> {
        let shared = self.shared.clone();
        let rate = AudioServer::singleton().get_mix_rate();
        let fx = Gd::<NativeTunnelEffectInstance>::from_init_fn(|base| NativeTunnelEffectInstance { shared, fx: TunnelReverb::new(rate as f32), rate: rate as f32, version: 0, scratch: Vec::new(), base });
        Some(fx.upcast())
    }
}

#[godot_api]
impl NativeTunnelEffect {
    /// Places the listener in a cover (Cover fields in order): `along` metres past its
    /// entry, `lateral` metres right of the centre line, the source `source_distance` away.
    /// `scale` fades the whole effect; `wet` scales the reflections and the tail (the
    /// cockpit hears the muffled cabin sound, but the outside noise is what comes back).
    /// Returns the enclosure used.
    #[func]
    #[allow(clippy::too_many_arguments)]
    fn place(&mut self, cover: PackedFloat32Array, along: f64, lateral: f64, source_distance: f64, listener_height: f64, source_height: f64, scale: f64, wet: f64) -> f64 {
        let c = Cover::from_slice(cover.as_slice());
        let mut space = c.space(along as f32, lateral as f32, source_distance as f32, listener_height as f32, source_height as f32);
        let scale = scale.clamp(0.0, 1.0) as f32;
        space.amount *= scale;
        space.front_gain *= scale;
        space.back_gain *= scale;
        space.early *= wet.max(0.0) as f32;
        space.late *= wet.max(0.0) as f32;
        self.apply(space);
        space.amount as f64
    }

    /// Silences the effect (it passes the bus through once its tail has gone).
    #[func]
    fn open_air(&mut self) {
        let mut space = TunnelSpace::default();
        if let Ok(s) = self.shared.lock() {
            if let Some(last) = s.space {
                space = last;
            }
        }
        space.amount = 0.0;
        space.front_gain = 0.0;
        space.back_gain = 0.0;
        self.apply(space);
    }

    /// The enclosure of a point `along` metres into a cover (Cover fields in order).
    #[func]
    fn enclosure(cover: PackedFloat32Array, along: f64) -> f64 {
        Cover::from_slice(cover.as_slice()).enclosure(along as f32) as f64
    }

    /// Offline use (tests and the render harness): process a block at `rate`.
    #[func]
    fn process(&mut self, rate: f64, frames: PackedVector2Array) -> PackedVector2Array {
        let space = self.shared.lock().ok().and_then(|s| s.space);
        let fx = self.offline.get_or_insert_with(|| TunnelReverb::new(rate as f32));
        if let Some(s) = space {
            fx.set_space(s);
        }
        let mut io: Vec<[f32; 2]> = frames.as_slice().iter().map(|v| [v.x, v.y]).collect();
        fx.process(&mut io);
        io.iter().map(|f| Vector2::new(f[0], f[1])).collect()
    }

    fn apply(&mut self, space: TunnelSpace) {
        if let Ok(mut s) = self.shared.lock() {
            s.space = Some(space);
            s.version += 1;
        }
    }
}

#[derive(GodotClass)]
#[class(base = AudioEffectInstance, no_init)]
pub struct NativeTunnelEffectInstance {
    shared: Arc<Mutex<Shared>>,
    fx: TunnelReverb,
    rate: f32,
    version: u64,
    scratch: Vec<[f32; 2]>,
    base: Base<AudioEffectInstance>,
}

#[godot_api]
impl IAudioEffectInstance for NativeTunnelEffectInstance {
    unsafe fn process_rawptr(&mut self, src: RawPtr<*const c_void>, dst: RawPtr<*mut AudioFrame>, frame_count: i32) {
        let n = frame_count.max(0) as usize;
        let input = unsafe { std::slice::from_raw_parts(src.ptr() as *const AudioFrame, n) };
        let output = unsafe { std::slice::from_raw_parts_mut(dst.ptr(), n) };
        if let Ok(s) = self.shared.try_lock() {
            if s.version != self.version {
                self.version = s.version;
                if let Some(space) = s.space {
                    self.fx.set_space(space);
                }
            }
        }
        if self.fx.idle() {
            self.fx.process(&mut []);
            for (o, i) in output.iter_mut().zip(input) {
                o.left = i.left;
                o.right = i.right;
            }
            return;
        }
        self.scratch.clear();
        self.scratch.extend(input.iter().map(|f| [f.left, f.right]));
        self.fx.process(&mut self.scratch);
        if !crate::finite_or_silence(&mut self.scratch) {
            self.fx = TunnelReverb::new(self.rate);
            self.version = u64::MAX;
        }
        for (o, f) in output.iter_mut().zip(&self.scratch) {
            o.left = f[0];
            o.right = f[1];
        }
    }

    fn process_silence(&self) -> bool {
        true
    }
}
