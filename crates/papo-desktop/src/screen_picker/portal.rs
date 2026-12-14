//! The `ScreenCast` portal's picker (`screencast_portal`), on the session bus: the screen it
//! picked as the call takes it, whose release closes the portal's session, and the portal's own
//! close as the system stopping the share. Without a session bus (no desktop bus here, or it
//! failed) there is no picker.

use std::sync::Arc;

use tokio::sync::oneshot;

use super::{Picked, Stopping};
use crate::call::control::SharedScreen;
use crate::screencast_portal::{self, ScreenChoice, ScreenSession};

pub(super) async fn pick(serial: u64, abandoned: oneshot::Receiver<()>) -> Picked {
    if !crate::desktop_bus::PRESENT {
        return Picked::Unreachable;
    }
    let connection = match zbus::Connection::session().await {
        Ok(connection) => connection,
        Err(error) => {
            log::warn!("no session bus for the ScreenCast portal: {error}");
            return Picked::Unreachable;
        }
    };
    let abandoned = async {
        // Given up, or its picker dropped: either way abandoned.
        let _ = abandoned.await;
    };
    match screencast_portal::choose(&connection, serial, abandoned).await {
        ScreenChoice::Chosen(session) => shared(*session),
        ScreenChoice::Cancelled => Picked::Cancelled,
        ScreenChoice::NoPortal => Picked::Unreachable,
        ScreenChoice::Failed => Picked::Failed,
    }
}

/// The picked session as the call takes it: a screen whose release closes the session on the
/// SDK's runtime (it must not block), and what hears the system close it until then.
fn shared(session: ScreenSession) -> Picked {
    let (remote, node_id, closer, closing) = session.split();
    let runtime = tokio::runtime::Handle::current();
    let (released, let_go) = oneshot::channel::<()>();
    let screen = papo_call::HostScreen::pipewire(remote, node_id, move || {
        let _ = released.send(());
        runtime.spawn(closer.close());
    });
    let stopping = Stopping::new(async move {
        tokio::select! {
            () = closing.closed() => true,
            _ = let_go => false,
        }
    });
    Picked::Screen(SharedScreen(Arc::new(screen)), stopping)
}
