use godot::prelude::*;

#[derive(GodotClass)]
#[class(base=RefCounted, init)]
pub struct NativeDevice {}

#[godot_api]
impl NativeDevice {
    #[func]
    fn thermal_state() -> i64 {
        #[cfg(target_os = "ios")]
        {
            ios::thermal_state()
        }
        #[cfg(not(target_os = "ios"))]
        {
            -1
        }
    }

    #[func]
    fn low_power() -> bool {
        #[cfg(target_os = "ios")]
        {
            ios::low_power()
        }
        #[cfg(not(target_os = "ios"))]
        {
            false
        }
    }

    #[func]
    fn set_display_rate(fps: i64) -> bool {
        #[cfg(target_os = "ios")]
        {
            ios::set_display_rate(fps as f32)
        }
        #[cfg(not(target_os = "ios"))]
        {
            let _ = fps;
            false
        }
    }
}

#[cfg(target_os = "ios")]
mod ios {
    use objc2::msg_send;
    use objc2::runtime::{AnyClass, AnyObject, Sel};
    use objc2::sel;
    use objc2_foundation::NSProcessInfo;

    pub fn thermal_state() -> i64 {
        NSProcessInfo::processInfo().thermalState().0 as i64
    }

    pub fn low_power() -> bool {
        NSProcessInfo::processInfo().isLowPowerModeEnabled()
    }

    fn responds(obj: &AnyObject, sel: Sel) -> bool {
        unsafe { msg_send![obj, respondsToSelector: sel] }
    }

    pub fn set_display_rate(fps: f32) -> bool {
        let Some(service) = AnyClass::get(c"GDTAppDelegateService") else {
            return false;
        };
        unsafe {
            let controller: *mut AnyObject = msg_send![service, viewController];
            if controller.is_null() || !responds(&*controller, sel!(godotView)) {
                return false;
            }
            let view: *mut AnyObject = msg_send![&*controller, godotView];
            if view.is_null() || !responds(&*view, sel!(setPreferredFrameRate:)) {
                return false;
            }
            let _: () = msg_send![&*view, setPreferredFrameRate: fps];
            true
        }
    }
}
