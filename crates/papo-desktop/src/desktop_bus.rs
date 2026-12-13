//! Whether this platform has the freedesktop session and system buses (D-Bus): Linux does.
//! macOS and Windows have none, so single instance, the tray watch, reconnect hints, shortcuts
//! anywhere and the desktop's font setting skip the bus there and go straight to what they do
//! without one, instead of failing to connect and logging it on every start.
//!
//! Owns only that answer; each of those keeps its own fallback.

/// The session and system buses exist here.
pub(crate) const PRESENT: bool = cfg!(target_os = "linux");
