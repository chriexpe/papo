//! Process activation and shutdown. Rune handles the Windows instance and
//! the Unix lifecycle thread owns the session bus and signals. The SDK
//! releases its profile before the instance is released on either path.

mod exit_worker;
pub(crate) use exit_worker::ExitWorker;

#[cfg(unix)]
mod session;
#[cfg(unix)]
pub(crate) use session::Lifecycle;
#[cfg(target_os = "windows")]
mod windows;
#[cfg(target_os = "windows")]
pub(crate) use windows::Lifecycle;

/// What the lifecycle thread asks of the app.
pub(crate) trait AppControl: Send + Sync {
    /// Shows and focuses the window, with the launcher's token when a later
    /// launch forwarded one.
    fn activate(&self, token: Option<String>);
    /// Quits as the window closing would: the exit fence runs after.
    #[cfg(unix)]
    fn quit(&self);
    /// Whether a system tray shows the app's icon now.
    fn tray_host(&self, present: bool);
}

impl AppControl for rune::AppHandle<crate::shell::Shell> {
    fn activate(&self, token: Option<String>) {
        match token {
            Some(token) => rune::AppHandle::activate(self, token),
            None => self.open(),
        }
    }

    #[cfg(unix)]
    fn quit(&self) {
        rune::AppHandle::quit(self);
    }

    fn tray_host(&self, present: bool) {
        let app = self.clone();
        self.update_if(move |shell: &mut crate::shell::Shell, _tx: &mut rune::Tx| {
            shell.tray_host_changed(present, &app)
        });
    }
}

/// How the launch starts.
pub(crate) enum Start {
    /// This process runs Papo.
    Running(Lifecycle),
    /// The running Papo took the launch and raises its window; this process
    /// exits without opening one.
    HandedOff,
}
