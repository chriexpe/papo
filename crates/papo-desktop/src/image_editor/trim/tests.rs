//! The fields and the drag on a voice message's grid; the trim's own rules are the SDK's
//! (`papo_sdk::trim_selection`).

use super::*;

/// 9.4 s of 48 kHz Opus in 20 ms frames, 312 samples of pre-skip.
fn voice() -> Trim {
    Trim::new(TrimGrid::new(48_000, 451_200, 960, 312).unwrap(), None)
}

#[test]
fn committing_one_field_keeps_what_is_typed_in_the_other() {
    let mut edit = TrimEdit::new(voice());
    edit.start.replace_text("2");
    edit.end.replace_text("5");
    edit.commit(Handle::Start);
    assert_eq!(edit.end.text, "5");
    edit.commit(Handle::End);
    let kept = edit.trim.kept();
    assert!(kept.start_us <= 2_000_000 && kept.end_us >= 5_000_000 && kept.end_us < 5_020_000);
}
