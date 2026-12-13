//! GStreamer inside Papo.app (macOS). The app carries GStreamer's libraries in
//! `Contents/Frameworks/GStreamer`, its plugins in `Contents/PlugIns/GStreamer` and the plugin
//! scanner in `Contents/Helpers` (`scripts/papo-desktop-macos.sh`). GStreamer looks for plugins
//! only beside its own library, under folder names code signing can't have in an app, so before
//! anything starts GStreamer this points it at the app's: it then reads only the app's plugins,
//! never another GStreamer installed on the Mac.
//!
//! Owns only where GStreamer looks. A build run outside an app (development, tests) finds no
//! plugins folder beside it and uses the system's GStreamer as on Linux.

#![expect(
    unsafe_code,
    reason = "setting the environment before any thread starts"
)]

use std::path::{Path, PathBuf};

/// Points GStreamer at the plugins of the app this binary runs from, when it runs from one.
/// Call before any thread starts.
pub(crate) fn use_the_apps() {
    let Some(contents) = std::env::current_exe()
        .ok()
        .and_then(|binary| app_contents(&binary))
    else {
        return;
    };
    for (name, value) in settings(&contents) {
        // SAFETY: called first thing in `run`, before any thread exists to read the environment.
        unsafe { std::env::set_var(name, value) };
    }
}

/// The app's `Contents` folder, for `binary` in its `Contents/MacOS` with the app's plugins
/// beside it.
fn app_contents(binary: &Path) -> Option<PathBuf> {
    let contents = binary.parent()?.parent()?;
    contents
        .join("PlugIns/GStreamer")
        .is_dir()
        .then(|| contents.to_path_buf())
}

/// GStreamer's own settings for the app at `contents`: its plugins and scanner, and a registry
/// of its own, so another GStreamer's never mixes in.
fn settings(contents: &Path) -> [(&'static str, PathBuf); 3] {
    // GStreamer makes the folder when it first writes the registry; never inside the app, whose
    // signature covers every file in it.
    let registry = crate::profile_dir::cache_dir()
        .unwrap_or_else(std::env::temp_dir)
        .join("gstreamer-registry.bin");
    [
        (
            "GST_PLUGIN_SYSTEM_PATH_1_0",
            contents.join("PlugIns/GStreamer"),
        ),
        (
            "GST_PLUGIN_SCANNER_1_0",
            contents.join("Helpers/gst-plugin-scanner"),
        ),
        ("GST_REGISTRY_1_0", registry),
    ]
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_a_binary_inside_an_app_with_plugins_uses_them() {
        let root = tempfile::tempdir().unwrap();
        let contents = root.path().join("Papo.app/Contents");
        std::fs::create_dir_all(contents.join("MacOS")).unwrap();
        let binary = contents.join("MacOS/papo-desktop");
        assert_eq!(app_contents(&binary), None, "no plugins beside it");
        std::fs::create_dir_all(contents.join("PlugIns/GStreamer")).unwrap();
        assert_eq!(app_contents(&binary), Some(contents.clone()));
        let found = settings(&contents);
        assert_eq!(found[0].1, contents.join("PlugIns/GStreamer"));
        assert_eq!(found[1].1, contents.join("Helpers/gst-plugin-scanner"));
    }
}
