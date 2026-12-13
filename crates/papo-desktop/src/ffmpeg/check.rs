//! Reading `ffprobe`'s packet listings for the SDK's output check (`papo_sdk::export_check`):
//! one listing with edit lists applied (what a player shows) and one with them ignored (what
//! the file stores). The rules are the SDK's; this module only maps the listing onto them.

use papo_sdk::export_check::ShownPacket;

/// The packets in `ffprobe -show_entries packet=codec_type,pts_time,flags -of csv=p=0` output:
/// each line's stream kind, time and discard flag (`D`); lines it can't read are left out.
pub(super) fn packets(listing: &[u8]) -> Vec<ShownPacket> {
    let mut packets = Vec::new();
    for line in listing.split(|byte| *byte == b'\n') {
        let Ok(line) = std::str::from_utf8(line) else {
            continue;
        };
        let mut fields = line.trim().split(',');
        let (Some(kind), Some(time)) = (fields.next(), fields.next()) else {
            continue;
        };
        let discarded = fields.next().is_some_and(|flags| flags.contains('D'));
        let Ok(seconds) = time.parse::<f64>() else {
            continue;
        };
        if !seconds.is_finite() {
            continue;
        }
        packets.push(ShownPacket::new(
            kind == "video",
            micros(seconds),
            discarded,
        ));
    }
    packets
}

/// Seconds to microseconds, clamped to what an `i64` holds.
#[expect(
    clippy::cast_possible_truncation,
    reason = "a finite number of seconds, clamped to the i64 range"
)]
fn micros(seconds: f64) -> i64 {
    (seconds * 1_000_000.0).round().clamp(-9.2e18, 9.2e18) as i64
}

#[cfg(test)]
mod tests {
    //! Listings shaped like `ffprobe`'s.

    use super::*;

    #[test]
    fn a_listing_reads_as_typed_packets() {
        let listing = b"audio,-0.021333,KD_\nvideo,0.072786,K__\nvideo,N/A,K__\n\naudio,0.0,K__\n";
        assert_eq!(
            packets(listing),
            [
                ShownPacket::new(false, -21_333, true),
                ShownPacket::new(true, 72_786, false),
                ShownPacket::new(false, 0, false),
            ]
        );
    }
}
