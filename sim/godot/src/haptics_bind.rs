use godot::prelude::*;

#[derive(GodotClass)]
#[class(base=RefCounted, init)]
pub struct NativeHaptics {
    #[cfg(target_os = "ios")]
    engine: Option<ios::Haptics>,
}

#[godot_api]
impl NativeHaptics {
    #[func]
    fn available(&self) -> bool {
        #[cfg(target_os = "ios")]
        {
            ios::supported()
        }
        #[cfg(not(target_os = "ios"))]
        {
            false
        }
    }

    #[func]
    fn start(&mut self) -> bool {
        #[cfg(target_os = "ios")]
        {
            if self.engine.as_ref().is_some_and(|e| e.ready) {
                return true;
            }
            if !ios::supported() {
                return false;
            }
            self.engine = ios::Haptics::start();
            self.engine.is_some()
        }
        #[cfg(not(target_os = "ios"))]
        {
            false
        }
    }

    #[func]
    fn is_ready(&self) -> bool {
        #[cfg(target_os = "ios")]
        {
            self.engine.as_ref().is_some_and(|e| e.ready)
        }
        #[cfg(not(target_os = "ios"))]
        {
            false
        }
    }

    #[func]
    fn set_continuous(&mut self, which: i64, intensity: f64, sharpness_offset: f64) {
        #[cfg(target_os = "ios")]
        if let Some(e) = self.engine.as_mut() {
            e.set_continuous(which, intensity as f32, sharpness_offset as f32);
        }
        #[cfg(not(target_os = "ios"))]
        let _ = (which, intensity, sharpness_offset);
    }

    #[func]
    fn transient(&mut self, intensity: f64, sharpness: f64, delay: f64) {
        #[cfg(target_os = "ios")]
        if let Some(e) = self.engine.as_mut() {
            e.transient(intensity as f32, sharpness as f32, delay);
        }
        #[cfg(not(target_os = "ios"))]
        let _ = (intensity, sharpness, delay);
    }

    #[func]
    fn thud(&mut self, intensity: f64, duration: f64) {
        #[cfg(target_os = "ios")]
        if let Some(e) = self.engine.as_mut() {
            e.thud(intensity as f32, duration);
        }
        #[cfg(not(target_os = "ios"))]
        let _ = (intensity, duration);
    }

    #[func]
    fn stop(&mut self) {
        #[cfg(target_os = "ios")]
        if let Some(e) = self.engine.take() {
            e.stop();
        }
    }
}

#[cfg(target_os = "ios")]
mod ios {
    use objc2::rc::Retained;
    use objc2::runtime::ProtocolObject;
    use objc2::AnyThread;
    use objc2_core_haptics::{
        CHHapticAdvancedPatternPlayer, CHHapticDeviceCapability, CHHapticDynamicParameter, CHHapticDynamicParameterIDHapticIntensityControl,
        CHHapticDynamicParameterIDHapticSharpnessControl, CHHapticEngine, CHHapticEvent, CHHapticEventParameter, CHHapticEventParameterIDHapticIntensity,
        CHHapticEventParameterIDHapticSharpness, CHHapticEventTypeHapticContinuous, CHHapticEventTypeHapticTransient, CHHapticParameterCurve,
        CHHapticParameterCurveControlPoint, CHHapticPattern, CHHapticPatternPlayer, CHHapticTimeImmediate,
    };
    use objc2_foundation::NSArray;

    const CONTINUOUS_SECONDS: f64 = 30.0;

    pub fn supported() -> bool {
        unsafe { CHHapticEngine::capabilitiesForHardware().supportsHaptics() }
    }

    pub struct Haptics {
        engine: Retained<CHHapticEngine>,
        players: Vec<Retained<ProtocolObject<dyn CHHapticAdvancedPatternPlayer>>>,
        pub ready: bool,
    }

    fn param(id: &objc2_foundation::NSString, value: f32) -> Retained<CHHapticEventParameter> {
        unsafe { CHHapticEventParameter::initWithParameterID_value(CHHapticEventParameter::alloc(), id, value.clamp(0.0, 1.0)) }
    }

    fn intensity(value: f32) -> Retained<CHHapticEventParameter> {
        param(unsafe { CHHapticEventParameterIDHapticIntensity }, value)
    }

    fn sharpness(value: f32) -> Retained<CHHapticEventParameter> {
        param(unsafe { CHHapticEventParameterIDHapticSharpness }, value)
    }

    fn transient_event(i: f32, s: f32, at: f64) -> Retained<CHHapticEvent> {
        let params = NSArray::from_retained_slice(&[intensity(i), sharpness(s)]);
        unsafe { CHHapticEvent::initWithEventType_parameters_relativeTime(CHHapticEvent::alloc(), CHHapticEventTypeHapticTransient, &params, at) }
    }

    fn continuous_event(i: f32, s: f32, duration: f64) -> Retained<CHHapticEvent> {
        let params = NSArray::from_retained_slice(&[intensity(i), sharpness(s)]);
        unsafe {
            CHHapticEvent::initWithEventType_parameters_relativeTime_duration(CHHapticEvent::alloc(), CHHapticEventTypeHapticContinuous, &params, 0.0, duration)
        }
    }

    fn dynamic(id: &objc2_foundation::NSString, value: f32) -> Retained<CHHapticDynamicParameter> {
        unsafe { CHHapticDynamicParameter::initWithParameterID_value_relativeTime(CHHapticDynamicParameter::alloc(), id, value, 0.0) }
    }

    impl Haptics {
        pub fn start() -> Option<Self> {
            unsafe {
                let engine = CHHapticEngine::initAndReturnError(CHHapticEngine::alloc()).ok()?;
                engine.setPlaysHapticsOnly(true);
                engine.setAutoShutdownEnabled(false);
                engine.startAndReturnError().ok()?;
                let mut h = Haptics { engine, players: Vec::new(), ready: false };
                for s in [0.15_f32, 0.5] {
                    h.players.push(h.continuous(s)?);
                }
                h.ready = true;
                Some(h)
            }
        }

        fn continuous(&self, sharp: f32) -> Option<Retained<ProtocolObject<dyn CHHapticAdvancedPatternPlayer>>> {
            unsafe {
                let events = NSArray::from_retained_slice(&[continuous_event(1.0, sharp, CONTINUOUS_SECONDS)]);
                let pattern = CHHapticPattern::initWithEvents_parameters_error(CHHapticPattern::alloc(), &events, &NSArray::new()).ok()?;
                let player = self.engine.createAdvancedPlayerWithPattern_error(&pattern).ok()?;
                player.setLoopEnabled(true);
                let zero = NSArray::from_retained_slice(&[dynamic(CHHapticDynamicParameterIDHapticIntensityControl, 0.0)]);
                player.sendParameters_atTime_error(&zero, CHHapticTimeImmediate).ok()?;
                player.startAtTime_error(CHHapticTimeImmediate).ok()?;
                Some(player)
            }
        }

        pub fn set_continuous(&mut self, which: i64, i: f32, sharp_offset: f32) {
            if !self.ready {
                return;
            }
            let Some(player) = usize::try_from(which).ok().and_then(|w| self.players.get(w)) else {
                return;
            };
            let params = NSArray::from_retained_slice(&[
                dynamic(unsafe { CHHapticDynamicParameterIDHapticIntensityControl }, i.clamp(0.0, 1.0)),
                dynamic(unsafe { CHHapticDynamicParameterIDHapticSharpnessControl }, sharp_offset.clamp(-1.0, 1.0)),
            ]);
            if unsafe { player.sendParameters_atTime_error(&params, CHHapticTimeImmediate) }.is_err() {
                self.ready = false;
            }
        }

        fn play(&mut self, pattern: Option<Retained<CHHapticPattern>>) {
            let Some(pattern) = pattern else {
                return;
            };
            let ok = unsafe {
                match self.engine.createPlayerWithPattern_error(&pattern) {
                    Ok(player) => player.startAtTime_error(CHHapticTimeImmediate).is_ok(),
                    Err(_) => false,
                }
            };
            if !ok {
                self.ready = false;
            }
        }

        pub fn transient(&mut self, i: f32, s: f32, delay: f64) {
            if !self.ready || i <= 0.02 {
                return;
            }
            let events = NSArray::from_retained_slice(&[transient_event(i, s, delay.max(0.0))]);
            let pattern = unsafe { CHHapticPattern::initWithEvents_parameters_error(CHHapticPattern::alloc(), &events, &NSArray::new()).ok() };
            self.play(pattern);
        }

        pub fn thud(&mut self, i: f32, duration: f64) {
            if !self.ready || i <= 0.02 {
                return;
            }
            let duration = duration.max(0.02);
            let events = NSArray::from_retained_slice(&[transient_event(i.min(1.0), 0.35, 0.0), continuous_event((i * 0.7).min(1.0), 0.1, duration)]);
            let pattern = unsafe {
                let points = NSArray::from_retained_slice(&[
                    CHHapticParameterCurveControlPoint::initWithRelativeTime_value(CHHapticParameterCurveControlPoint::alloc(), 0.0, 1.0),
                    CHHapticParameterCurveControlPoint::initWithRelativeTime_value(CHHapticParameterCurveControlPoint::alloc(), duration, 0.0),
                ]);
                let curve = CHHapticParameterCurve::initWithParameterID_controlPoints_relativeTime(
                    CHHapticParameterCurve::alloc(),
                    CHHapticDynamicParameterIDHapticIntensityControl,
                    &points,
                    0.0,
                );
                CHHapticPattern::initWithEvents_parameterCurves_error(CHHapticPattern::alloc(), &events, &NSArray::from_retained_slice(&[curve])).ok()
            };
            self.play(pattern);
        }

        pub fn stop(self) {
            unsafe {
                for p in &self.players {
                    let _ = p.stopAtTime_error(CHHapticTimeImmediate);
                }
                self.engine.stopWithCompletionHandler(std::ptr::null_mut());
            }
        }
    }
}
