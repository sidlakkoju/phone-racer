use crate::engine_bind::{model_for, profile_from};
use godot::classes::native::AudioFrame;
use godot::classes::{AudioServer, AudioStream, AudioStreamPlayback, IAudioStream, IAudioStreamPlayback};
use godot_core::meta::RawPtr;
use godot::prelude::*;
use racer_core::engine_audio::EngineModel;
use racer_core::spatial_audio::{Clip, SpatialMixer, Target};
use std::sync::{Arc, Mutex};

#[derive(Default)]
struct Shared {
    targets: Vec<Target>,
    volume: f32,
    model: Option<Arc<EngineModel>>,
    clips: [Option<Arc<Clip>>; 2],
    version: u64,
    request: u64,
    mix_usec: f32,
    mix_usec_max: f32,
    mix_frames: i32,
}

fn sync(mixer: &mut SpatialMixer, shared: &Mutex<Shared>, version: &mut u64) {
    let Ok(s) = shared.lock() else {
        return;
    };
    if s.version != *version {
        *version = s.version;
        mixer.set_engine(s.model.clone());
        mixer.set_extras(s.clips[0].clone(), s.clips[1].clone());
    }
    mixer.volume = s.volume;
    if mixer.voice_count() != s.targets.len() {
        mixer.set_voice_count(s.targets.len());
    }
    for (i, t) in s.targets.iter().enumerate() {
        mixer.set_target(i, *t);
    }
}

#[derive(GodotClass)]
#[class(base = AudioStream)]
pub struct NativeSpatialMixer {
    shared: Arc<Mutex<Shared>>,
    rate: f32,
    mixer: SpatialMixer,
    version: u64,
    scratch: Vec<[f32; 2]>,
    base: Base<AudioStream>,
}

#[godot_api]
impl IAudioStream for NativeSpatialMixer {
    fn init(base: Base<AudioStream>) -> Self {
        let shared = Shared { volume: 1.0, ..Default::default() };
        NativeSpatialMixer { shared: Arc::new(Mutex::new(shared)), rate: 48000.0, mixer: SpatialMixer::new(48000.0), version: 0, scratch: Vec::new(), base }
    }

    fn instantiate_playback(&self) -> Option<Gd<AudioStreamPlayback>> {
        let shared = self.shared.clone();
        let rate = self.rate;
        let playback = Gd::<NativeSpatialMixerPlayback>::from_init_fn(|base| NativeSpatialMixerPlayback { shared, mixer: SpatialMixer::new(rate), version: 0, playing: false, scratch: Vec::new(), base });
        Some(playback.upcast())
    }

    fn get_stream_name(&self) -> GString {
        GString::from("Opponents")
    }

    fn get_length(&self) -> f64 {
        0.0
    }

    fn is_monophonic(&self) -> bool {
        true
    }
}

#[godot_api]
impl NativeSpatialMixer {
    #[func]
    fn set_rate(&mut self, rate: f64) {
        self.rate = rate as f32;
        self.mixer.rate = self.rate;
    }

    #[func]
    fn use_mix_rate(&mut self) {
        self.set_rate(AudioServer::singleton().get_mix_rate() as f64);
    }

    #[func]
    fn set_volume(&mut self, volume: f64) {
        self.shared.lock().unwrap().volume = volume as f32;
    }

    #[func]
    fn configure_engine(&mut self, params: VarDictionary) {
        let model = model_for(profile_from(&params), self.rate);
        let mut shared = self.shared.lock().unwrap();
        shared.model = Some(model);
        shared.request += 1;
        shared.version += 1;
    }

    #[func]
    fn configure_engine_async(&mut self, params: VarDictionary) {
        let profile = profile_from(&params);
        let rate = self.rate;
        let shared = self.shared.clone();
        let request = {
            let mut pending = self.shared.lock().unwrap();
            pending.request += 1;
            pending.request
        };
        crate::spawn_detached(move || {
            let model = model_for(profile, rate);
            if let Ok(mut shared) = shared.lock() {
                if shared.request == request {
                    shared.model = Some(model);
                    shared.version += 1;
                }
            }
        });
    }

    #[func]
    fn set_clip(&mut self, slot: i64, bytes: PackedByteArray, rate: f64, stereo: bool) {
        if !(0..2).contains(&slot) {
            return;
        }
        let raw = bytes.as_slice();
        let samples: Vec<f32> = raw.chunks_exact(2).map(|b| i16::from_le_bytes([b[0], b[1]]) as f32 / 32768.0).collect();
        let data = if stereo { samples.chunks_exact(2).map(|p| (p[0] + p[1]) * 0.5).collect() } else { samples };
        let mut shared = self.shared.lock().unwrap();
        shared.clips[slot as usize] = Some(Arc::new(Clip { data, rate: rate as f32 }));
        shared.version += 1;
    }

    #[func]
    fn set_voice_count(&mut self, n: i64) {
        self.shared.lock().unwrap().targets.resize(n.max(0) as usize, Target::default());
    }

    #[func]
    #[allow(clippy::too_many_arguments)]
    fn set_voice(&mut self, i: i64, position: Vector3, relative_velocity: Vector3, rpm: f64, load: f64, throttle: f64, limiter: bool, squeal: f64, speed: f64, active: bool) {
        if i < 0 {
            return;
        }
        let mut shared = self.shared.lock().unwrap();
        if i as usize >= shared.targets.len() {
            shared.targets.resize(i as usize + 1, Target::default());
        }
        shared.targets[i as usize] = Target {
            position: glam::Vec3::new(position.x, position.y, position.z),
            relative_velocity: glam::Vec3::new(relative_velocity.x, relative_velocity.y, relative_velocity.z),
            rpm: rpm as f32,
            load: load as f32,
            throttle: throttle as f32,
            limiter,
            squeal: squeal as f32,
            speed: speed as f32,
            active,
        };
    }

    #[func]
    fn mix_stats(&mut self) -> Vector3 {
        let mut shared = self.shared.lock().unwrap();
        let stats = Vector3::new(shared.mix_usec, shared.mix_usec_max, shared.mix_frames as f32);
        shared.mix_usec_max = 0.0;
        stats
    }

    #[func]
    fn render(&mut self, frames: i64) -> PackedVector2Array {
        sync(&mut self.mixer, &self.shared, &mut self.version);
        self.mixer.render(frames.max(0) as usize, &mut self.scratch);
        self.scratch.iter().map(|f| Vector2::new(f[0], f[1])).collect()
    }
}

#[derive(GodotClass)]
#[class(base = AudioStreamPlayback, no_init)]
pub struct NativeSpatialMixerPlayback {
    shared: Arc<Mutex<Shared>>,
    mixer: SpatialMixer,
    version: u64,
    playing: bool,
    scratch: Vec<[f32; 2]>,
    base: Base<AudioStreamPlayback>,
}

#[godot_api]
impl IAudioStreamPlayback for NativeSpatialMixerPlayback {
    fn start(&mut self, _from_pos: f64) {
        self.playing = true;
    }

    fn stop(&mut self) {
        self.playing = false;
    }

    fn is_playing(&self) -> bool {
        self.playing
    }

    fn get_loop_count(&self) -> i32 {
        0
    }

    fn get_playback_position(&self) -> f64 {
        0.0
    }

    fn seek(&mut self, _position: f64) {}

    unsafe fn mix_rawptr(&mut self, buffer: RawPtr<*mut AudioFrame>, _rate_scale: f32, frames: i32) -> i32 {
        let started = std::time::Instant::now();
        let n = frames.max(0) as usize;
        let out = unsafe { std::slice::from_raw_parts_mut(buffer.ptr(), n) };
        if self.playing {
            sync(&mut self.mixer, &self.shared, &mut self.version);
            self.mixer.render(n, &mut self.scratch);
            if !crate::finite_or_silence(&mut self.scratch) {
                let rate = self.mixer.rate;
                self.mixer = SpatialMixer::new(rate);
                self.version = u64::MAX;
            }
            for (o, s) in out.iter_mut().zip(&self.scratch) {
                o.left = s[0];
                o.right = s[1];
            }
        } else {
            for o in out.iter_mut() {
                o.left = 0.0;
                o.right = 0.0;
            }
        }
        if let Ok(mut shared) = self.shared.lock() {
            let usec = started.elapsed().as_secs_f32() * 1e6;
            shared.mix_usec += (usec - shared.mix_usec) * 0.02;
            shared.mix_usec_max = shared.mix_usec_max.max(usec);
            shared.mix_frames = frames;
        }
        frames
    }
}
