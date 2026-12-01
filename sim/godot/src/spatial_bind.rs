use godot::classes::{AudioStreamGeneratorPlayback, RefCounted};
use godot::prelude::*;
use racer_core::spatial_audio::{Clip, SpatialMixer, Target};

#[derive(GodotClass)]
#[class(base = RefCounted)]
pub struct NativeSpatialMixer {
    mixer: SpatialMixer,
    scratch: Vec<[f32; 2]>,
    base: Base<RefCounted>,
}

#[godot_api]
impl IRefCounted for NativeSpatialMixer {
    fn init(base: Base<RefCounted>) -> Self {
        NativeSpatialMixer { mixer: SpatialMixer::new(48000.0), scratch: Vec::new(), base }
    }
}

fn index(v: i64) -> Option<usize> {
    if v >= 0 {
        Some(v as usize)
    } else {
        None
    }
}

#[godot_api]
impl NativeSpatialMixer {
    #[func]
    fn set_rate(&mut self, rate: f64) {
        self.mixer.rate = rate as f32;
    }

    #[func]
    fn set_volume(&mut self, volume: f64) {
        self.mixer.volume = volume as f32;
    }

    #[func]
    fn clear_clips(&mut self) {
        self.mixer.clear_clips();
    }

    #[func]
    fn add_clip(&mut self, bytes: PackedByteArray, rate: f64, anchor: f64, stereo: bool) -> i64 {
        let raw = bytes.as_slice();
        let samples: Vec<f32> = raw.chunks_exact(2).map(|b| i16::from_le_bytes([b[0], b[1]]) as f32 / 32768.0).collect();
        let data = if stereo { samples.chunks_exact(2).map(|p| (p[0] + p[1]) * 0.5).collect() } else { samples };
        self.mixer.add_clip(Clip { data, rate: rate as f32, anchor: anchor as f32 }) as i64
    }

    #[func]
    fn set_engine(&mut self, on: PackedInt32Array, off: PackedInt32Array, limiter: i64) {
        let to = |a: &PackedInt32Array| a.as_slice().iter().map(|&v| v as usize).collect::<Vec<_>>();
        self.mixer.set_engine(to(&on), to(&off), index(limiter));
    }

    #[func]
    fn set_extras(&mut self, squeal: i64, road: i64) {
        self.mixer.set_extras(index(squeal), index(road));
    }

    #[func]
    fn set_voice_count(&mut self, n: i64) {
        self.mixer.set_voice_count(n.max(0) as usize);
    }

    #[func]
    #[allow(clippy::too_many_arguments)]
    fn set_voice(&mut self, i: i64, position: Vector3, relative_velocity: Vector3, rpm: f64, load: f64, throttle: f64, limiter: bool, squeal: f64, speed: f64, active: bool) {
        if i < 0 {
            return;
        }
        self.mixer.set_target(
            i as usize,
            Target {
                position: glam::Vec3::new(position.x, position.y, position.z),
                relative_velocity: glam::Vec3::new(relative_velocity.x, relative_velocity.y, relative_velocity.z),
                rpm: rpm as f32,
                load: load as f32,
                throttle: throttle as f32,
                limiter,
                squeal: squeal as f32,
                speed: speed as f32,
                active,
            },
        );
    }

    #[func]
    fn render(&mut self, frames: i64) -> PackedVector2Array {
        self.mixer.render(frames.max(0) as usize, &mut self.scratch);
        self.scratch.iter().map(|f| Vector2::new(f[0], f[1])).collect()
    }

    #[func]
    fn fill(&mut self, mut playback: Gd<AudioStreamGeneratorPlayback>, frames: i64) -> i64 {
        let n = frames.min(playback.get_frames_available() as i64).max(0);
        if n == 0 {
            return 0;
        }
        let buffer = self.render(n);
        playback.push_buffer(&buffer);
        n
    }
}
