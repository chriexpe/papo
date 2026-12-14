//! Native integration checks use only temporary Papo data.

use super::{Pages, WebEvent};
use std::sync::{Arc, mpsc};

#[test]
#[ignore = "requires the installed WebView2 runtime and a UI apartment"]
fn clearing_a_provider_preserves_other_providers_and_profiles() {
    let temp = tempfile::tempdir().unwrap();
    let (tx, rx) = mpsc::channel();
    let first = Pages::start(
        temp.path().join("first"),
        Arc::new(move |event| {
            tx.send(event).unwrap();
        }),
    )
    .unwrap();
    let second = Pages::start(temp.path().join("second"), Arc::new(|_| {})).unwrap();
    let selected = first.site("youtube").unwrap();
    let other = first.site("vimeo").unwrap();
    let other_profile = second.site("youtube").unwrap();
    for site in [&selected, &other, &other_profile] {
        std::fs::create_dir_all(site).unwrap();
        std::fs::write(site.join("sample"), b"test").unwrap();
    }
    assert!(first.site("../second").is_none());
    first.clear_site("youtube");
    assert!(matches!(
        rx.recv_timeout(std::time::Duration::from_secs(8)).unwrap(),
        WebEvent::SiteData {site,has_data:false} if site=="youtube"
    ));
    assert!(!selected.exists());
    assert!(other.join("sample").is_file());
    assert!(other_profile.join("sample").is_file());
}
