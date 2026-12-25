use godot::prelude::*;

#[derive(GodotClass)]
#[class(base=RefCounted, init)]
pub struct NativeDevice {}

#[godot_api]
impl NativeDevice {
    /// Everything on the command line. Godot's own list leaves out the flags it handles,
    /// such as --fullscreen and --max-fps.
    #[func]
    fn launch_args() -> PackedStringArray {
        std::env::args_os().skip(1).map(|a| GString::from(a.to_string_lossy().as_ref())).collect()
    }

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

    #[func]
    fn declare_user_activity() -> bool {
        #[cfg(target_os = "macos")]
        {
            macos::declare_user_activity()
        }
        #[cfg(not(target_os = "macos"))]
        {
            false
        }
    }
}

#[cfg(target_os = "macos")]
mod macos {
    use std::ffi::{c_char, c_void};
    use std::sync::atomic::{AtomicU32, Ordering};

    type CFStringRef = *const c_void;

    const UTF8: u32 = 0x0800_0100;
    const USER_ACTIVE_LOCAL: u32 = 0;

    #[link(name = "CoreFoundation", kind = "framework")]
    extern "C" {
        fn CFStringCreateWithCString(alloc: *const c_void, c_str: *const c_char, encoding: u32) -> CFStringRef;
        fn CFRelease(cf: *const c_void);
    }

    #[link(name = "IOKit", kind = "framework")]
    extern "C" {
        fn IOPMAssertionDeclareUserActivity(name: CFStringRef, user_type: u32, assertion: *mut u32) -> i32;
    }

    static ASSERTION: AtomicU32 = AtomicU32::new(0);

    pub fn declare_user_activity() -> bool {
        unsafe {
            let name = CFStringCreateWithCString(std::ptr::null(), c"Roadster Racing Controller".as_ptr(), UTF8);
            if name.is_null() {
                return false;
            }
            let mut assertion = ASSERTION.load(Ordering::Relaxed);
            let result = IOPMAssertionDeclareUserActivity(name, USER_ACTIVE_LOCAL, &mut assertion);
            CFRelease(name);
            ASSERTION.store(assertion, Ordering::Relaxed);
            result == 0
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
