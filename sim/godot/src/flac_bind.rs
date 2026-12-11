//! FLAC for the web build's baked sound effects (BakedSfx in game/scripts/audio): the
//! bake compresses each clip's 16-bit PCM losslessly, and the web build decodes a clip
//! the first time it is needed. Native builds render their clips and never call this.
//!
//! The encoder is only on desktop, where the bake runs; the decoder is on desktop (for
//! the test that checks a round trip is bit-exact) and the web. iOS has neither.

use godot::prelude::*;

#[derive(GodotClass)]
#[class(base=RefCounted, init)]
pub struct NativeFlac {}

#[godot_api]
impl NativeFlac {
    /// Compresses interleaved 16-bit little-endian PCM to a FLAC stream. Empty if it
    /// fails, or where there is no encoder (the web and iOS).
    #[func]
    fn encode(pcm: PackedByteArray, channels: i64, rate: i64) -> PackedByteArray {
        #[cfg(not(any(target_os = "ios", target_family = "wasm")))]
        {
            match codec::encode(pcm.as_slice(), channels as usize, rate as usize) {
                Ok(bytes) => PackedByteArray::from(bytes.as_slice()),
                Err(e) => {
                    godot_error!("NativeFlac.encode: {e}");
                    PackedByteArray::new()
                }
            }
        }
        #[cfg(any(target_os = "ios", target_family = "wasm"))]
        {
            let _ = (pcm, channels, rate);
            PackedByteArray::new()
        }
    }

    /// Decodes a 16-bit FLAC stream back to the interleaved 16-bit little-endian PCM
    /// it was made from. Empty if it fails, or on iOS.
    #[func]
    fn decode(flac: PackedByteArray) -> PackedByteArray {
        #[cfg(not(target_os = "ios"))]
        {
            match codec::decode(flac.as_slice()) {
                Ok(bytes) => PackedByteArray::from(bytes.as_slice()),
                Err(e) => {
                    godot_error!("NativeFlac.decode: {e}");
                    PackedByteArray::new()
                }
            }
        }
        #[cfg(target_os = "ios")]
        {
            let _ = flac;
            PackedByteArray::new()
        }
    }
}

#[cfg(not(target_os = "ios"))]
mod codec {
    /// FLAC's usual block size. With LPC up to order 12 it comes within 0.3% of the
    /// reference encoder's best setting on these clips (`flac --best -e -p`).
    #[cfg(not(target_family = "wasm"))]
    const BLOCK: usize = 4096;
    #[cfg(not(target_family = "wasm"))]
    const LPC_ORDER: usize = 12;

    #[cfg(not(target_family = "wasm"))]
    pub fn encode(pcm: &[u8], channels: usize, rate: usize) -> Result<Vec<u8>, String> {
        use flacenc::component::BitRepr;
        use flacenc::error::Verify;
        if !(1..=2).contains(&channels) || pcm.len() % (2 * channels) != 0 {
            return Err(format!("{} bytes isn't whole 16-bit frames of {channels} channels", pcm.len()));
        }
        // A stream's blocks are 16 frames or more (the decoder rejects shorter ones).
        if pcm.len() < 16 * 2 * channels {
            return Err(format!("{} frames is too short for FLAC", pcm.len() / (2 * channels)));
        }
        let samples: Vec<i32> = pcm.chunks_exact(2).map(|b| i16::from_le_bytes([b[0], b[1]]) as i32).collect();
        let mut config = flacenc::config::Encoder::default();
        config.block_size = BLOCK;
        config.multithread = false;
        config.subframe_coding.qlpc.lpc_order = LPC_ORDER;
        let config = config.into_verified().map_err(|(_, e)| e.to_string())?;
        let source = flacenc::source::MemSource::from_samples(&samples, channels, 16, rate);
        let stream = flacenc::encode_with_fixed_block_size(&config, source, BLOCK).map_err(|e| e.to_string())?;
        let mut sink = flacenc::bitsink::ByteSink::new();
        stream.write(&mut sink).map_err(|e| e.to_string())?;
        Ok(sink.as_slice().to_vec())
    }

    pub fn decode(flac: &[u8]) -> Result<Vec<u8>, String> {
        let mut reader = claxon::FlacReader::new(std::io::Cursor::new(flac)).map_err(|e| e.to_string())?;
        let info = reader.streaminfo();
        if info.bits_per_sample != 16 {
            return Err(format!("{} bits per sample, not 16", info.bits_per_sample));
        }
        let channels = info.channels as usize;
        let mut out = Vec::with_capacity(info.samples.unwrap_or(0) as usize * channels * 2);
        let mut blocks = reader.blocks();
        let mut buffer = Vec::new();
        while let Some(block) = blocks.read_next_or_eof(buffer).map_err(|e| e.to_string())? {
            let n = block.duration();
            for i in 0..n {
                for ch in 0..channels as u32 {
                    out.extend_from_slice(&(block.sample(ch, i) as i16).to_le_bytes());
                }
            }
            buffer = block.into_buffer();
        }
        if let Some(total) = info.samples {
            if out.len() != total as usize * channels * 2 {
                return Err(format!("{} frames decoded of {total}", out.len() / (channels * 2)));
            }
        }
        Ok(out)
    }

    #[cfg(all(test, not(target_family = "wasm")))]
    mod tests {
        /// Noise with some tone and silence in it, mono and stereo, of lengths that
        /// do and don't fill the last block: each comes back exactly.
        #[test]
        fn round_trip_is_exact() {
            let mut seed = 0x2545_f491_u32;
            for (channels, frames) in [(1usize, 16usize), (1, 1471), (1, 4096), (2, 9000), (2, 24000)] {
                let mut pcm = Vec::new();
                for i in 0..frames * channels {
                    seed ^= seed << 13;
                    seed ^= seed >> 17;
                    seed ^= seed << 5;
                    let tone = ((i as f32 * 0.03).sin() * 20000.0) as i32;
                    let noise = (seed >> 20) as i32 - 2048;
                    let v = if i % 5000 < 300 { 0 } else { (tone + noise).clamp(-32768, 32767) };
                    pcm.extend_from_slice(&(v as i16).to_le_bytes());
                }
                pcm[0..2].copy_from_slice(&i16::MIN.to_le_bytes());
                let flac = super::encode(&pcm, channels, 24000).unwrap();
                assert_eq!(super::decode(&flac).unwrap(), pcm, "{channels} channels, {frames} frames");
            }
            assert!(super::encode(&[0; 30], 1, 24000).is_err(), "15 frames are too short");
            assert!(super::encode(&[0; 6], 2, 24000).is_err(), "half a stereo frame");
        }
    }
}
