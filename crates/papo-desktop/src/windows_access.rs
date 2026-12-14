//! Explicit Windows privacy refusals for an unpackaged desktop app.
//! Check on a device action, without opening hardware. A missing capability
//! declaration or an unavailable API leaves the actual device open to decide.

use windows::Security::Authorization::AppCapabilityAccess::{
    AppCapability, AppCapabilityAccessStatus as Status,
};
use windows::core::HSTRING;

#[derive(Clone, Copy)]
pub(crate) enum Device {
    Camera,
    Microphone,
}

#[derive(PartialEq, Eq, Debug)]
enum Access {
    Allowed,
    Refused,
}

fn decision(status: Option<Status>) -> Access {
    match status {
        Some(Status::DeniedByUser | Status::DeniedBySystem) => Access::Refused,
        _ => Access::Allowed,
    }
}

fn access(device: Device) -> Access {
    if cfg!(test) {
        return Access::Allowed;
    }
    let capability = match device {
        Device::Camera => "webcam",
        Device::Microphone => "microphone",
    };
    decision(
        AppCapability::Create(&HSTRING::from(capability))
            .and_then(|capability| capability.CheckAccess())
            .ok(),
    )
}

/// Query on a blocking worker. This can require IPC with Windows.
pub(crate) async fn ask(device: Device) -> bool {
    tokio::task::spawn_blocking(move || access(device) == Access::Allowed)
        .await
        .unwrap_or(true)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_a_confirmed_denial_is_a_privacy_refusal() {
        for status in [Status::DeniedByUser, Status::DeniedBySystem] {
            assert_eq!(decision(Some(status)), Access::Refused);
        }
        for status in [
            None,
            Some(Status::NotDeclaredByApp),
            Some(Status::UserPromptRequired),
            Some(Status::Allowed),
        ] {
            assert_eq!(decision(status), Access::Allowed);
        }
    }
}
