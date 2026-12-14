//! Owns the Windows instance until shutdown. Rune forwards later launches
//! through its per-user pipe and reopens the first window. Explorer hosts
//! the tray, while the shell still checks that creating the icon succeeded.

use std::sync::Arc;
use std::sync::atomic::{AtomicBool, Ordering};
use std::time::Duration;

use super::{AppControl, Start};
use crate::window::APP_ID;

pub(crate) struct Lifecycle {
    quitting: Arc<AtomicBool>,
}

impl Lifecycle {
    pub(crate) fn start() -> Start {
        if !rune::single_instance(APP_ID) {
            return Start::HandedOff;
        }
        Start::Running(Self {
            quitting: Arc::new(AtomicBool::new(false)),
        })
    }

    #[expect(
        clippy::unused_self,
        clippy::needless_pass_by_value,
        reason = "same lifecycle interface as session hosts"
    )]
    pub(crate) fn attach(&mut self, app: Arc<dyn AppControl>, _tray_grace: Duration) {
        app.tray_host(true);
    }

    pub(crate) fn quitting(&self) {
        self.quitting.store(true, Ordering::Release);
    }

    pub(crate) fn quitting_flag(&self) -> Arc<AtomicBool> {
        Arc::clone(&self.quitting)
    }

    pub(crate) fn stop(self) {
        self.quitting();
        rune::release_instance();
    }
}
