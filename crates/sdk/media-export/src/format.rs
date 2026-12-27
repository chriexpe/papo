//! What a source file is, from its first bytes: which demuxer reads it, which muxer writes its
//! copy, and the brand an M4A copy must keep (or a recipient's server reads it as video).
//!
//! Owns the container names. Reading streams is the probe's.

use papo_sdk::ProbedContainer;
use std::io::Read;
use std::path::Path;

/// The bytes read to tell a container.
const HEAD_BYTES: usize = 64;

/// A container this exporter reads.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(super) enum SourceFormat {
    /// ISO media with an MP4 brand.
    Mp4,
    /// ISO media with the `M4A ` brand: audio.
    M4a,
    /// `QuickTime`.
    Mov,
    /// Matroska.
    Matroska,
    /// `WebM`.
    Webm,
}

impl SourceFormat {
    /// The format of the file at `path`; `None` for anything else or an unreadable file.
    pub(super) fn of(path: &Path) -> Option<Self> {
        let mut head = Vec::with_capacity(HEAD_BYTES);
        std::fs::File::open(path)
            .ok()?
            .take(HEAD_BYTES as u64)
            .read_to_end(&mut head)
            .ok()?;
        Self::sniff(&head)
    }

    /// The format of a file starting with `head`.
    pub(super) fn sniff(head: &[u8]) -> Option<Self> {
        if head.get(4..8) == Some(b"ftyp") {
            // A box size of 1 means a 64-bit size follows the type.
            let brand_at = if head.get(..4) == Some(&[0, 0, 0, 1]) {
                16
            } else {
                8
            };
            return Some(match head.get(brand_at..brand_at + 4) {
                Some(b"qt  ") => Self::Mov,
                Some(b"M4A ") => Self::M4a,
                _ => Self::Mp4,
            });
        }
        if matches!(head.get(4..8), Some(b"moov" | b"mdat" | b"wide" | b"free")) {
            return Some(Self::Mov);
        }
        if head.starts_with(&[0x1A, 0x45, 0xDF, 0xA3]) {
            let webm = head.windows(4).any(|window| window == b"webm");
            return Some(if webm { Self::Webm } else { Self::Matroska });
        }
        None
    }

    /// The container as the SDK's facts name it.
    pub(super) const fn container(self) -> ProbedContainer {
        match self {
            Self::Mp4 | Self::M4a | Self::Mov => ProbedContainer::Mp4,
            Self::Matroska | Self::Webm => ProbedContainer::Matroska,
        }
    }

    /// The demuxer element that reads it.
    pub(super) const fn demuxer(self) -> &'static str {
        match self {
            Self::Mp4 | Self::M4a | Self::Mov => "qtdemux",
            Self::Matroska | Self::Webm => "matroskademux",
        }
    }

    /// The muxer element that writes a copy of it.
    pub(super) const fn muxer(self) -> &'static str {
        match self {
            Self::Mp4 | Self::M4a => "mp4mux",
            Self::Mov => "qtmux",
            Self::Matroska => "matroskamux",
            Self::Webm => "webmmux",
        }
    }

    /// Whether its index can come first (`moov` before the media).
    pub(super) const fn is_iso(self) -> bool {
        matches!(self, Self::Mp4 | Self::M4a | Self::Mov)
    }
}

/// Writes the `M4A ` major brand into the `ftyp` box at the start of the MP4 at `path`: the MP4
/// muxer writes its own brand, and an M4A copy must stay audio.
pub(super) fn brand_m4a(path: &Path) -> std::io::Result<()> {
    use std::io::{Seek, SeekFrom, Write};
    let mut file = std::fs::OpenOptions::new()
        .read(true)
        .write(true)
        .open(path)?;
    let mut head = [0_u8; 12];
    file.read_exact(&mut head)?;
    if &head[4..8] != b"ftyp" {
        return Err(std::io::ErrorKind::InvalidData.into());
    }
    file.seek(SeekFrom::Start(8))?;
    file.write_all(b"M4A ")?;
    file.sync_all()
}

/// The most bytes of an MP4's `moov` box read to count its samples.
const MOST_INDEX_BYTES: u64 = 64 * 1024 * 1024;

/// How many samples the MP4 at `path` stores across its tracks (their `stsz`/`stz2` counts), for
/// a check against those a player shows. None when it has no readable index.
pub(super) fn stored_samples(path: &Path) -> std::io::Result<Option<u64>> {
    use std::io::{Seek, SeekFrom};
    let mut file = std::fs::File::open(path)?;
    let length = file.metadata()?.len();
    let mut at = 0;
    while at + 8 <= length {
        file.seek(SeekFrom::Start(at))?;
        let mut header = [0_u8; 16];
        file.read_exact(&mut header[..8])?;
        let mut size = u64::from(u32::from_be_bytes([
            header[0], header[1], header[2], header[3],
        ]));
        let mut header_len = 8;
        if size == 1 {
            file.read_exact(&mut header[8..16])?;
            size = u64::from_be_bytes([
                header[8], header[9], header[10], header[11], header[12], header[13], header[14],
                header[15],
            ]);
            header_len = 16;
        } else if size == 0 {
            size = length - at;
        }
        if size < header_len {
            return Ok(None);
        }
        if &header[4..8] == b"moov" {
            let body = size - header_len;
            if body > MOST_INDEX_BYTES {
                return Ok(None);
            }
            let mut moov = vec![0_u8; usize::try_from(body).unwrap_or(0)];
            file.read_exact(&mut moov)?;
            return Ok(Some(samples_in(&moov)));
        }
        at = at.saturating_add(size);
    }
    Ok(None)
}

/// The sample counts of every track's sample size box in `boxes` (a container's body).
fn samples_in(boxes: &[u8]) -> u64 {
    let mut total: u64 = 0;
    let mut at = 0;
    while let Some(header) = boxes.get(at..at + 8) {
        let size = usize::try_from(u32::from_be_bytes([
            header[0], header[1], header[2], header[3],
        ]))
        .unwrap_or(0);
        if size < 8 {
            break;
        }
        let Some(body) = boxes.get(at + 8..at + size) else {
            break;
        };
        match &header[4..8] {
            b"trak" | b"mdia" | b"minf" | b"stbl" => total += samples_in(body),
            // Version and flags, then a sample size and the count; stz2's count sits alike.
            b"stsz" | b"stz2" => {
                if let Some(count) = body.get(8..12) {
                    total +=
                        u64::from(u32::from_be_bytes([count[0], count[1], count[2], count[3]]));
                }
            }
            _ => {}
        }
        at += size;
    }
    total
}

#[cfg(test)]
mod tests {
    //! Containers told apart by their first bytes, as the desktop's exporter does.

    use super::*;

    #[test]
    fn iso_brands_and_matroska_doctypes_are_told_apart() {
        let iso = |brand: &[u8; 4]| [&[0, 0, 0, 0x20][..], b"ftyp", brand].concat();
        assert_eq!(SourceFormat::sniff(&iso(b"isom")), Some(SourceFormat::Mp4));
        assert_eq!(SourceFormat::sniff(&iso(b"M4A ")), Some(SourceFormat::M4a));
        assert_eq!(SourceFormat::sniff(&iso(b"qt  ")), Some(SourceFormat::Mov));
        let ebml = [0x1A, 0x45, 0xDF, 0xA3, 0x9F, 0x42, 0x82, 0x84];
        let webm = [&ebml[..], b"webm"].concat();
        assert_eq!(SourceFormat::sniff(&webm), Some(SourceFormat::Webm));
        let matroska = [&ebml[..], b"matroska"].concat();
        assert_eq!(SourceFormat::sniff(&matroska), Some(SourceFormat::Matroska));
        assert_eq!(SourceFormat::sniff(b"RIFF\0\0\0\0AVI "), None);
    }

    #[test]
    fn an_m4a_copy_gets_its_brand_back() {
        let directory = tempfile::tempdir().unwrap();
        let path = directory.path().join("copy.m4a");
        std::fs::write(
            &path,
            [&[0, 0, 0, 0x18][..], b"ftypmp42", &[0; 12]].concat(),
        )
        .unwrap();
        brand_m4a(&path).unwrap();
        let written = std::fs::read(&path).unwrap();
        assert_eq!(SourceFormat::sniff(&written), Some(SourceFormat::M4a));
    }
}
