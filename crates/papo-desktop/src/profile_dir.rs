//! Where the SDK keeps this user's profile on disk, where files opened through the system
//! wait (a file card's Open), and where a downloaded update waits for the installer.
//!
//! Owns only the choice of directories, which is each platform's convention as
//! `rune::dirs` knows it: on Linux the XDG folders (`$XDG_DATA_HOME`, else
//! `~/.local/share`; `$XDG_CACHE_HOME`, else `~/.cache`; Flatpak points them inside
//! the app's sandbox), on macOS `~/Library/Application Support` and `~/Library/Caches`,
//! on Windows roaming app data for the profile and local app data for the cache.
//! `RUNE_DIRS_ROOT` moves them all under one folder for an isolated run. The SDK
//! creates the profile with private permissions, lays out its files and locks it
//! against a second owner.

use std::path::PathBuf;

use rune::dirs::AppDirs;

use crate::window::APP_ID;

/// The profile directory: the app's data folder (`…/io.github.chriexpe.Papo`),
/// or its `profile` folder where the data folder is also the config folder
/// (macOS and Windows), so the SDK's root holds only the SDK's files and not Rune's
/// `prefs.json`. `None` when no home folder can be found.
pub(crate) fn profile_dir() -> Option<PathBuf> {
    Some(profile_in(&AppDirs::new(APP_ID)?))
}

/// The profile directory within `dirs`.
fn profile_in(dirs: &AppDirs) -> PathBuf {
    if dirs.data() == dirs.config() {
        dirs.data().join("profile")
    } else {
        dirs.data().to_path_buf()
    }
}

/// Where a file opened through the system is saved first, so its app can read it:
/// `opened` in the app's cache folder.
pub(crate) fn opened_files_dir() -> Option<PathBuf> {
    Some(cache_dir()?.join("opened"))
}

/// Where a downloaded update waits for the system's installer (`docs/design.md` §18):
/// `updates` in the app's cache folder. Only the newest download is kept there.
pub(crate) fn updates_dir() -> Option<PathBuf> {
    Some(cache_dir()?.join("updates"))
}

/// This app's cache folder.
pub(crate) fn cache_dir() -> Option<PathBuf> {
    Some(AppDirs::new(APP_ID)?.cache().to_path_buf())
}

#[cfg(test)]
mod tests {
    use std::ffi::OsString;
    use std::path::{Path, PathBuf};

    use rune::dirs::AppDirs;

    use crate::window::APP_ID;

    /// The profile and cache folders for an environment of `vars`.
    fn dirs(vars: &[(&str, &str)]) -> Option<(PathBuf, PathBuf)> {
        let found = AppDirs::from_env(APP_ID, |name| {
            vars.iter()
                .find(|(key, _)| *key == name)
                .map(|(_, value)| OsString::from(value))
        })?;
        Some((super::profile_in(&found), found.cache().to_path_buf()))
    }

    #[cfg(target_os = "linux")]
    #[test]
    fn on_linux_the_profile_and_cache_follow_xdg() {
        let (data, cache) = dirs(&[
            ("HOME", "/home/u"),
            ("XDG_DATA_HOME", "/data"),
            ("XDG_CACHE_HOME", "/cache"),
        ])
        .unwrap();
        assert_eq!(data, Path::new("/data/io.github.chriexpe.Papo"));
        assert_eq!(cache, Path::new("/cache/io.github.chriexpe.Papo"));
    }

    #[cfg(target_os = "linux")]
    #[test]
    fn on_linux_unset_or_relative_xdg_folders_fall_back_to_home() {
        let (data, cache) = dirs(&[("HOME", "/home/u"), ("XDG_DATA_HOME", "data")]).unwrap();
        assert_eq!(
            data,
            Path::new("/home/u/.local/share/io.github.chriexpe.Papo")
        );
        assert_eq!(cache, Path::new("/home/u/.cache/io.github.chriexpe.Papo"));
    }

    #[cfg(target_os = "macos")]
    #[test]
    fn on_macos_the_profile_and_cache_are_in_library() {
        let (data, cache) = dirs(&[("HOME", "/Users/u")]).unwrap();
        assert_eq!(
            data,
            Path::new("/Users/u/Library/Application Support/io.github.chriexpe.Papo/profile")
        );
        assert_eq!(
            cache,
            Path::new("/Users/u/Library/Caches/io.github.chriexpe.Papo")
        );
    }

    #[cfg(target_os = "windows")]
    #[test]
    fn on_windows_only_the_profile_roams_and_preferences_stay_outside_it() {
        let (data, cache) =
            dirs(&[("APPDATA", r"C:\Roaming"), ("LOCALAPPDATA", r"C:\Local")]).unwrap();
        assert_eq!(
            data,
            Path::new(r"C:\Roaming\io.github.chriexpe.Papo\profile")
        );
        assert_eq!(cache, Path::new(r"C:\Local\io.github.chriexpe.Papo\Cache"));
    }

    #[test]
    fn an_isolated_run_keeps_everything_under_its_root() {
        let (data, cache) = dirs(&[("HOME", "/home/u"), ("RUNE_DIRS_ROOT", "/scratch")]).unwrap();
        assert!(data.starts_with("/scratch"), "{data:?}");
        assert!(cache.starts_with("/scratch"), "{cache:?}");
    }

    #[test]
    fn with_no_home_there_is_no_profile() {
        assert_eq!(dirs(&[]), None);
    }
}
