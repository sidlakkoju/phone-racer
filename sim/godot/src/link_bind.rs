use godot::prelude::*;

/// The controller's cable, peer-to-peer Wi-Fi and Bluetooth links, relayed to the game's
/// UDP port. Computers only.
#[derive(GodotClass)]
#[class(base=RefCounted, init)]
pub struct PhoneLinks {
    #[cfg(any(target_os = "linux", target_os = "macos"))]
    active: Option<desktop::Active>,
}

#[godot_api]
impl PhoneLinks {
    /// `id` and `key` are the 8 bytes each from the pairing code. Returns false where no
    /// link exists or an argument is wrong.
    #[func]
    fn start(&mut self, game_port: i64, id: PackedByteArray, key: PackedByteArray) -> bool {
        #[cfg(any(target_os = "linux", target_os = "macos"))]
        {
            self.stop();
            let (Ok(game_port @ 1..), Ok(id), Ok(key)) = (u16::try_from(game_port), id.as_slice().try_into(), key.as_slice().try_into()) else {
                return false;
            };
            self.active = Some(desktop::Active::start(racer_link::Config { game_port, id, key }));
            true
        }
        #[cfg(not(any(target_os = "linux", target_os = "macos")))]
        {
            let _ = (game_port, id, key);
            false
        }
    }

    #[func]
    fn stop(&mut self) {
        #[cfg(any(target_os = "linux", target_os = "macos"))]
        {
            self.active = None;
        }
    }

    /// What each link this computer has is doing: "connected", or why it isn't.
    /// Empty when stopped.
    #[func]
    fn status(&self) -> VarDictionary {
        #[allow(unused_mut)]
        let mut out = VarDictionary::new();
        #[cfg(any(target_os = "linux", target_os = "macos"))]
        if let Some(active) = &self.active {
            for (link, text) in active.status.lines() {
                out.set(link, text);
            }
        }
        out
    }
}

#[cfg(any(target_os = "linux", target_os = "macos"))]
mod desktop {
    use racer_link::{Config, Links, Status};

    pub struct Active {
        pub status: Status,
        _links: Links,
        #[cfg(target_os = "macos")]
        _apple: crate::links::AppleLinks,
    }

    impl Active {
        pub fn start(config: Config) -> Active {
            let status = Status::default();
            Active {
                _links: Links::start(config, &status),
                #[cfg(target_os = "macos")]
                _apple: crate::links::AppleLinks::start(config, &status),
                status,
            }
        }
    }
}
