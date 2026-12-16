use godot::classes::native::AudioFrame;
use godot::classes::{AudioServer, AudioStream, AudioStreamPlayback, IAudioStream, IAudioStreamPlayback};
use godot_core::meta::RawPtr;
use godot::prelude::*;
use racer_core::engine_audio::cold_gas::Jets;
use racer_core::engine_audio::{EngineControl, EngineModel, EngineProfile, EngineVoice};
use std::sync::{Arc, Mutex};

static MODELS: Mutex<Vec<(EngineProfile, f32, Arc<EngineModel>)>> = Mutex::new(Vec::new());

fn number(dict: &VarDictionary, key: &str, fallback: f32) -> f32 {
    match dict.get(key) {
        Some(v) => {
            if let Ok(f) = v.try_to::<f64>() {
                f as f32
            } else if let Ok(i) = v.try_to::<i64>() {
                i as f32
            } else if let Ok(b) = v.try_to::<bool>() {
                if b {
                    1.0
                } else {
                    0.0
                }
            } else {
                fallback
            }
        }
        None => fallback,
    }
}

pub fn profile_from(dict: &VarDictionary) -> EngineProfile {
    let d = EngineProfile::default();
    EngineProfile {
        cylinders: number(dict, "cylinders", d.cylinders as f32).round().max(1.0) as usize,
        flat: number(dict, "flat", 0.0) > 0.5,
        burble: number(dict, "burble", d.burble),
        tone: number(dict, "tone", d.tone),
        rasp: number(dict, "rasp", d.rasp),
        intake: number(dict, "intake", d.intake),
        crackle: number(dict, "crackle", d.crackle),
        scream: number(dict, "scream", d.scream),
        idle: number(dict, "idle", d.idle),
        redline: number(dict, "redline", d.redline),
        electric: number(dict, "electric", 0.0) > 0.5,
        whine: number(dict, "whine", d.whine),
        inverter: number(dict, "inverter", d.inverter),
        fan: number(dict, "fan", d.fan),
        rush: number(dict, "rush", d.rush),
    }
}

pub fn model_for(profile: EngineProfile, rate: f32) -> Arc<EngineModel> {
    let mut cache = MODELS.lock().unwrap();
    if let Some(hit) = cache.iter().find(|(p, r, _)| *p == profile && *r == rate) {
        return hit.2.clone();
    }
    let model = EngineModel::new(profile, rate);
    if cache.len() >= 6 {
        cache.remove(0);
    }
    cache.push((profile, rate, model.clone()));
    model
}

#[derive(Default)]
struct Shared {
    control: EngineControl,
    jets: Jets,
    model: Option<Arc<EngineModel>>,
    version: u64,
    request: u64,
    mix_usec: f32,
    mix_usec_max: f32,
    mix_frames: i32,
}

#[derive(GodotClass)]
#[class(base = AudioStream)]
pub struct NativeEngineSynth {
    shared: Arc<Mutex<Shared>>,
    rate: f32,
    voice: Option<EngineVoice>,
    scratch: Vec<[f32; 2]>,
    base: Base<AudioStream>,
}

#[godot_api]
impl IAudioStream for NativeEngineSynth {
    fn init(base: Base<AudioStream>) -> Self {
        NativeEngineSynth { shared: Arc::new(Mutex::new(Shared::default())), rate: 48000.0, voice: None, scratch: Vec::new(), base }
    }

    fn instantiate_playback(&self) -> Option<Gd<AudioStreamPlayback>> {
        let shared = self.shared.clone();
        let playback = Gd::<NativeEngineSynthPlayback>::from_init_fn(|base| NativeEngineSynthPlayback { shared, voice: None, version: 0, playing: false, scratch: Vec::new(), base });
        Some(playback.upcast())
    }

    fn get_stream_name(&self) -> GString {
        GString::from("Engine")
    }

    fn get_length(&self) -> f64 {
        0.0
    }

    fn is_monophonic(&self) -> bool {
        true
    }
}

#[godot_api]
impl NativeEngineSynth {
    #[func]
    fn set_rate(&mut self, rate: f64) {
        self.rate = rate as f32;
    }

    #[func]
    fn use_mix_rate(&mut self) {
        self.rate = AudioServer::singleton().get_mix_rate();
    }

    #[func]
    fn configure(&mut self, params: VarDictionary) {
        let model = model_for(profile_from(&params), self.rate);
        let mut shared = self.shared.lock().unwrap();
        shared.model = Some(model);
        shared.request += 1;
        shared.version += 1;
        self.voice = None;
    }

    #[func]
    fn configure_async(&mut self, params: VarDictionary) {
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
    #[allow(clippy::too_many_arguments)]
    fn set_control(&mut self, rpm: f64, load: f64, throttle: f64, limit: f64, gain: f64, interior: f64, cabin: f64) {
        // A NaN here would reach the bus reverbs and compressors, whose state keeps it
        // for good: the car would go silent until the scene is rebuilt.
        let v = |x: f64| if x.is_finite() { x as f32 } else { 0.0 };
        let mut shared = self.shared.lock().unwrap();
        let rpm = if rpm.is_finite() { rpm as f32 } else { shared.control.rpm };
        let fans = shared.control.fans;
        shared.control = EngineControl { rpm, load: v(load), throttle: v(throttle), limit: v(limit), gain: v(gain), interior: v(interior), cabin: v(cabin), fans };
    }

    /// How hard the ground-effect fans run, 0 (off) to 1 (normal); kept apart from
    /// set_control so callers that don't know about fans leave them running.
    #[func]
    fn set_fans(&mut self, level: f64) {
        let level = if level.is_finite() { level.clamp(0.0, 1.0) as f32 } else { 1.0 };
        self.shared.lock().unwrap().control.fans = level;
    }

    #[func]
    fn set_jets(&mut self, forces: PackedFloat64Array) {
        let jets = Jets::from_forces(forces.as_slice());
        self.shared.lock().unwrap().jets = jets;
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
        let (control, jets, model) = {
            let shared = self.shared.lock().unwrap();
            (shared.control, shared.jets, shared.model.clone())
        };
        let n = frames.max(0) as usize;
        self.scratch.clear();
        self.scratch.resize(n, [0.0, 0.0]);
        if let Some(model) = model {
            let voice = self.voice.get_or_insert_with(|| EngineVoice::new(model, 1));
            voice.render_drive(&control, jets, &mut self.scratch);
        }
        self.scratch.iter().map(|f| Vector2::new(f[0], f[1])).collect()
    }
}

#[derive(GodotClass)]
#[class(base = AudioStreamPlayback, no_init)]
pub struct NativeEngineSynthPlayback {
    shared: Arc<Mutex<Shared>>,
    voice: Option<EngineVoice>,
    version: u64,
    playing: bool,
    scratch: Vec<[f32; 2]>,
    base: Base<AudioStreamPlayback>,
}

#[godot_api]
impl IAudioStreamPlayback for NativeEngineSynthPlayback {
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
        let (control, jets, fresh) = match self.shared.lock() {
            Ok(shared) => {
                let fresh = if shared.version != self.version { Some((shared.version, shared.model.clone())) } else { None };
                (shared.control, shared.jets, fresh)
            }
            Err(_) => (EngineControl::default(), Jets::default(), None),
        };
        if let Some((version, model)) = fresh {
            self.version = version;
            self.voice = model.map(|m| EngineVoice::new(m, 1));
        }
        match self.voice.as_mut() {
            Some(voice) if self.playing => {
                self.scratch.resize(n, [0.0, 0.0]);
                voice.render_drive(&control, jets, &mut self.scratch);
                if crate::finite_or_silence(&mut self.scratch) {
                    for (o, s) in out.iter_mut().zip(&self.scratch) {
                        o.left = s[0];
                        o.right = s[1];
                    }
                } else {
                    // Start the voice over from the model on the next block.
                    self.voice = None;
                    self.version = u64::MAX;
                    for o in out.iter_mut() {
                        o.left = 0.0;
                        o.right = 0.0;
                    }
                }
            }
            _ => {
                for o in out.iter_mut() {
                    o.left = 0.0;
                    o.right = 0.0;
                }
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
