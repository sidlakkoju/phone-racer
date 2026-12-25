use std::collections::BTreeMap;
use std::sync::{Arc, Mutex};

/// One line per link for the game to show: "connected", or why it isn't.
#[derive(Clone, Default)]
pub struct Status(Arc<Mutex<BTreeMap<u8, Entry>>>);

#[derive(Default)]
struct Entry {
    text: String,
    connected: u32,
}

pub(crate) struct Connected {
    status: Status,
    link: u8,
}

impl Status {
    pub fn set(&self, link: u8, text: &str) {
        let mut links = self.0.lock().unwrap();
        let entry = links.entry(link).or_default();
        if entry.text != text {
            entry.text = text.to_owned();
        }
    }

    pub fn lines(&self) -> Vec<(&'static str, String)> {
        let line = |(link, entry): (&u8, &Entry)| {
            (crate::name(*link), if entry.connected > 0 { "connected".to_owned() } else { entry.text.clone() })
        };
        self.0.lock().unwrap().iter().map(line).collect()
    }

    pub(crate) fn connected(&self, link: u8) -> Connected {
        self.0.lock().unwrap().entry(link).or_default().connected += 1;
        Connected { status: self.clone(), link }
    }
}

impl Drop for Connected {
    fn drop(&mut self) {
        if let Some(entry) = self.status.0.lock().unwrap().get_mut(&self.link) {
            entry.connected -= 1;
        }
    }
}
