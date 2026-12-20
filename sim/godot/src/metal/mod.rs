//! Metal interop for the Mobile renderer. Keep all object handles native.
//! The Godot render thread owns the texture and schedules both producers
//! and consumers on the same tracked MTLCommandQueue.
use godot::classes::{rendering_device::DriverResource, RenderingServer};
use godot::prelude::*;
use std::ffi::c_void;

extern "C" {
    fn pr_rays_supported() -> bool;
    fn pr_rays_create(queue: u64, texture: u64, source: *const u8, size: usize) -> *mut c_void;
    fn pr_rays_mesh(
        ctx: *mut c_void,
        vertices: *const Vector3,
        count: usize,
        indices: *const i32,
        kinds: *const i32,
        triangles: usize,
    ) -> i32;
    fn pr_rays_frame(ctx: *mut c_void, data: *const f32, count: usize) -> i32;
    fn pr_rays_destroy(ctx: *mut c_void);
}

#[derive(GodotClass)]
#[class(base=RefCounted, init)]
struct NativeMetalRays {
    // ARC retains the context until Drop. No script accepts or exposes pointers.
    context: usize,
}

impl Drop for NativeMetalRays {
    fn drop(&mut self) {
        if self.context != 0 {
            unsafe { pr_rays_destroy(self.context as *mut c_void) }
        }
    }
}

#[godot_api]
impl NativeMetalRays {
    #[func]
    fn supported() -> bool {
        unsafe { pr_rays_supported() }
    }

    #[func]
    fn start(&mut self, texture: Rid) -> bool {
        let server = RenderingServer::singleton();
        if self.context != 0
            || server.get_current_rendering_driver_name() != "metal"
            || !Self::supported()
        {
            return false;
        }
        let Some(rd) = server.get_rendering_device() else {
            return false;
        };
        let queue = rd.get_driver_resource(DriverResource::COMMAND_QUEUE, Rid::Invalid, 0);
        let image = rd.get_driver_resource(DriverResource::TEXTURE, texture, 0);
        if image == 0 || queue == 0 {
            return false;
        }
        let source = include_bytes!("road.metal");
        self.context =
            unsafe { pr_rays_create(queue, image, source.as_ptr(), source.len()) as usize };
        self.context != 0
    }

    #[func]
    fn upload(
        &mut self,
        vertices: PackedVector3Array,
        indices: PackedInt32Array,
        kinds: PackedInt32Array,
    ) -> i32 {
        let points = vertices.as_slice();
        let ids = indices.as_slice();
        let tags = kinds.as_slice();
        if self.context == 0
            || tags.is_empty()
            || ids.len() != tags.len() * 3
            || ids.iter().any(|&i| i as usize >= points.len())
            || points.iter().any(|v| !v.is_finite())
        {
            return -1;
        }
        unsafe {
            pr_rays_mesh(
                self.context as *mut c_void,
                points.as_ptr(),
                points.len(),
                ids.as_ptr(),
                tags.as_ptr(),
                tags.len(),
            )
        }
    }

    /// Four camera vectors, then five vectors per rigid instance. -1 fails
    /// closed, 0 waits for Metal compilation, 1 submitted a complete frame.
    #[func]
    fn trace(&mut self, packet: PackedFloat32Array) -> i32 {
        let data = packet.as_slice();
        if self.context == 0
            || data.len() < 16
            || (data.len() - 16) % 20 != 0
            || data.iter().any(|v| !v.is_finite())
        {
            return -1;
        }
        unsafe {
            pr_rays_frame(
                self.context as *mut c_void,
                data.as_ptr(),
                (data.len() - 16) / 20,
            )
        }
    }
}
