use crate::Config;

pub const MAX_PACKET: usize = 2048;
const HELLO: u8 = 16;
const HELLO_VERSION: u8 = 1;
const HELLO_SIZE: usize = 24;
const HEADER: [u8; 3] = [0x52, 0x50, 1];

/// The hello packet with its length prefix.
pub fn hello(link: u8, config: &Config) -> [u8; HELLO_SIZE + 2] {
    let mut out = [0; HELLO_SIZE + 2];
    out[0] = HELLO_SIZE as u8;
    out[2..5].copy_from_slice(&HEADER);
    out[5] = HELLO;
    out[6] = HELLO_VERSION;
    out[7] = link;
    out[10..18].copy_from_slice(&config.id);
    out[18..26].copy_from_slice(&config.key);
    out
}

#[derive(Debug, PartialEq, Eq)]
pub enum Greeting {
    Valid,
    /// A hello, for another computer or another link.
    Other,
    NotHello,
}

pub fn check_hello(packet: &[u8], link: u8, config: &Config) -> Greeting {
    if packet.len() < HELLO_SIZE || packet[..3] != HEADER || packet[3] != HELLO || packet[4] == 0 {
        return Greeting::NotHello;
    }
    if packet[5] == link && packet[8..16] == config.id && packet[16..24] == config.key {
        Greeting::Valid
    } else {
        Greeting::Other
    }
}

#[derive(Debug, PartialEq, Eq)]
pub struct BadLength;

/// Splits a byte stream into packets, however its reads are cut.
pub struct FrameReader {
    buffer: Box<[u8]>,
    start: usize,
    end: usize,
}

impl Default for FrameReader {
    fn default() -> Self {
        FrameReader { buffer: vec![0; 4 * (MAX_PACKET + 2)].into(), start: 0, end: 0 }
    }
}

impl FrameReader {
    /// Where to read the next bytes: at least 4 KB once `next` has returned `None`,
    /// so a Bluetooth message always fits whole.
    pub fn space(&mut self) -> &mut [u8] {
        self.buffer.copy_within(self.start..self.end, 0);
        self.end -= self.start;
        self.start = 0;
        &mut self.buffer[self.end..]
    }

    pub fn filled(&mut self, bytes: usize) {
        self.end += bytes;
    }

    #[allow(clippy::should_implement_trait)]
    pub fn next(&mut self) -> Result<Option<&[u8]>, BadLength> {
        let data = &self.buffer[self.start..self.end];
        let &[low, high, ..] = data else { return Ok(None) };
        let length = u16::from_le_bytes([low, high]) as usize;
        if length == 0 || length > MAX_PACKET {
            return Err(BadLength);
        }
        if data.len() < 2 + length {
            return Ok(None);
        }
        let packet = self.start + 2;
        self.start = packet + length;
        Ok(Some(&self.buffer[packet..packet + length]))
    }
}
