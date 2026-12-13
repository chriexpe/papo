//! The image's Rust logs in logcat: the SDK's and papo-call's `log` records (what the call
//! engine chose, what failed and why) under the tag `papo`, at info and above, so a call on a
//! phone can be followed with `adb logcat -s papo`. Those crates keep secrets, server addresses
//! and message content out of their records; this only carries them.
//!
//! Owns the process's logger; nothing on the host (tests log through their own harness).

/// The tag every record carries in logcat.
#[cfg(target_os = "android")]
const TAG: &std::ffi::CStr = c"papo";

#[cfg(target_os = "android")]
struct Logcat;

#[cfg(target_os = "android")]
impl log::Log for Logcat {
    fn enabled(&self, metadata: &log::Metadata<'_>) -> bool {
        metadata.level() <= log::Level::Info
    }

    fn log(&self, record: &log::Record<'_>) {
        if !self.enabled(record.metadata()) {
            return;
        }
        let priority = match record.level() {
            log::Level::Error => ndk_sys::android_LogPriority::ANDROID_LOG_ERROR,
            log::Level::Warn => ndk_sys::android_LogPriority::ANDROID_LOG_WARN,
            _ => ndk_sys::android_LogPriority::ANDROID_LOG_INFO,
        };
        // A NUL inside a record would end it early in C; it becomes a space.
        let text = format!("{}: {}", record.target(), record.args()).replace('\0', " ");
        let Ok(text) = std::ffi::CString::new(text) else {
            return;
        };
        let priority = i32::try_from(priority.0).unwrap_or(0);
        // SAFETY: both strings are NUL-terminated and outlive the call; logcat copies them.
        unsafe { ndk_sys::__android_log_write(priority, TAG.as_ptr(), text.as_ptr()) };
    }

    fn flush(&self) {}
}

/// Sends this process's `log` records to logcat, once; later calls change nothing.
pub(crate) fn install() {
    #[cfg(target_os = "android")]
    {
        static LOGCAT: Logcat = Logcat;
        if log::set_logger(&LOGCAT).is_ok() {
            log::set_max_level(log::LevelFilter::Info);
        }
    }
}
