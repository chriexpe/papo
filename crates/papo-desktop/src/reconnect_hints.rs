//! Hints that the SDK's sockets should reconnect now: the machine woke from
//! suspend (`sleep`), or the network came back (`network`).
//!
//! Owns the hint sources and turning a hint into `ClientHandle::reconnect_account`
//! for every signed-in account: an online account checks its socket and
//! reconnects only if it doesn't answer, any other reconnects now. The SDK
//! reconnects on its own backoff and heartbeat, so a missing source (no logind,
//! no network monitor) costs time, not correctness. Runs on the SDK client's runtime, started when
//! the client opens and cancelled by the exit fence.

#[cfg(unix)]
mod network;
#[cfg(unix)]
mod sleep;
#[cfg(test)]
#[cfg(unix)]
mod tests;

use papo_sdk::{ClientError, ClientHandle};
#[cfg(unix)]
use tokio::sync::mpsc;
#[cfg(unix)]
use zbus::Connection;

#[cfg(unix)]
use self::network::NetworkUps;
#[cfg(unix)]
use self::sleep::Resumes;

/// Why the sockets should reconnect.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum Hint {
    /// The machine woke from suspend: its sockets are likely dead, and
    /// nothing told the server.
    Resumed,
    /// The internet came back (through the portal, also a network).
    NetworkUp,
}

/// Runs until the client closes: watches the hint sources and reconnects
/// every signed-in account on each hint.
#[cfg(unix)]
pub(crate) async fn run(client: ClientHandle) {
    if !crate::desktop_bus::PRESENT {
        // No logind or network monitor to hear from: the SDK's own backoff and heartbeat
        // reconnect.
        return;
    }
    let (hints, mut heard) = mpsc::unbounded_channel();
    let sources = async move {
        let system = connect("system", zbus::connection::Builder::system()).await;
        let session = connect("session", zbus::connection::Builder::session()).await;
        tokio::join!(
            watch_resumes(system.as_ref(), hints.clone()),
            watch_network(session.as_ref(), system.as_ref(), hints),
        );
    };
    let reconnects = async {
        while let Some(hint) = heard.recv().await {
            reconnect_all(&client, hint);
        }
    };
    tokio::join!(sources, reconnects);
}

#[cfg(unix)]
async fn connect(bus: &str, builder: zbus::connection::Builder<'_>) -> Option<Connection> {
    builder
        .build()
        .await
        .inspect_err(|error| log::info!("no {bus} bus for reconnect hints: {error}"))
        .ok()
}

#[cfg(unix)]
async fn watch_resumes(system: Option<&Connection>, hints: mpsc::UnboundedSender<Hint>) {
    let Some(system) = system else {
        return;
    };
    let mut resumes = match Resumes::subscribe(system).await {
        Ok(resumes) => {
            log::debug!("resume hints from logind");
            resumes
        }
        Err(error) => {
            log::info!("no resume hints from logind: {error}");
            return;
        }
    };
    while resumes.next().await.is_some() {
        if hints.send(Hint::Resumed).is_err() {
            return;
        }
    }
}

#[cfg(unix)]
async fn watch_network(
    session: Option<&Connection>,
    system: Option<&Connection>,
    hints: mpsc::UnboundedSender<Hint>,
) {
    let Some(mut network) = NetworkUps::subscribe(session, system).await else {
        log::info!("no network hints: neither the portal nor NetworkManager answered");
        return;
    };
    while network.next().await.is_some() {
        if hints.send(Hint::NetworkUp).is_err() {
            return;
        }
    }
}

/// Hints every account that can connect: after a resume or a network change
/// an open socket may be dead without knowing it, and would wait out the
/// SDK's heartbeat (up to two 25 s rounds). An online account's socket is
/// checked within seconds and kept if it answers, with the call on it; any
/// other reconnects now. A signed-out account cannot connect, and is left alone.
pub(crate) fn reconnect_all(client: &ClientHandle, hint: Hint) {
    let registry = std::sync::Arc::clone(&client.subscribe_registry().borrow());
    let mut reconnected = 0_usize;
    for account in &registry.accounts {
        match client.reconnect_account(account.id) {
            Ok(()) => reconnected += 1,
            Err(ClientError::SignedOut) => {}
            Err(error) => log::debug!("an account did not reconnect: {error}"),
        }
    }
    log::info!("{hint:?}: hinted {reconnected} account(s) to reconnect");
}
