//! What a notification opens, carried in the notification itself, so a click
//! still opens it after Papo restarted: macOS keeps notifications in
//! Notification Center after the app quits (D12; Android's intent carries the
//! same IDs). Only IDs and the message's time travel, never a name, an address
//! or words of the message.
//!
//! Owns the notification's info keys and reading them back. Opening the message
//! is the shell's (`shell/notified`); checking it is still readable is the SDK's
//! (`NotificationService::restored_target`).

use papo_sdk::{AccountId, MessageKey, ServerId, Uuid};

/// The keys, versioned so a later shape can tell an older notification apart.
const SERVER: &str = "papo.route.v1.server";
const USER: &str = "papo.route.v1.user";
const CHANNEL: &str = "papo.route.v1.channel";
const MESSAGE: &str = "papo.route.v1.message";
/// The message's server time in microseconds, for opening history at it.
const AT_US: &str = "papo.route.v1.at_us";
/// "1" for a direct message.
const DIRECT: &str = "papo.route.v1.direct";

/// The message a notification opens.
#[derive(Clone, Debug, PartialEq, Eq)]
pub(crate) struct Route {
    pub(crate) account: AccountId,
    pub(crate) channel: Uuid,
    pub(crate) message: Uuid,
    /// The message's place in history, when the delivery gave it.
    pub(crate) at: Option<MessageKey>,
    pub(crate) direct: bool,
}

impl Route {
    /// The notification's info entries for this route.
    pub(crate) fn info(&self) -> Vec<(String, String)> {
        let mut info = vec![
            (SERVER.to_owned(), self.account.server().to_string()),
            (USER.to_owned(), self.account.user().to_string()),
            (CHANNEL.to_owned(), self.channel.to_string()),
            (MESSAGE.to_owned(), self.message.to_string()),
            (
                DIRECT.to_owned(),
                if self.direct { "1" } else { "0" }.to_owned(),
            ),
        ];
        if let Some(at) = self.at {
            info.push((AT_US.to_owned(), at.created_at_us.to_string()));
        }
        info
    }

    /// The route a clicked notification's info names; none when it names none
    /// (another app's keys, an older Papo) or any ID doesn't read.
    pub(crate) fn from_info(info: &[(String, String)]) -> Option<Route> {
        let get = |key: &str| {
            info.iter()
                .find(|(each, _)| each == key)
                .map(|(_, value)| value.as_str())
        };
        let server = ServerId::parse(get(SERVER)?).ok()?;
        let user: Uuid = get(USER)?.parse().ok()?;
        let channel: Uuid = get(CHANNEL)?.parse().ok()?;
        let message: Uuid = get(MESSAGE)?.parse().ok()?;
        let at = get(AT_US)
            .and_then(|value| value.parse::<i64>().ok())
            .map(|created_at_us| MessageKey {
                created_at_us,
                message_id: message,
            });
        Some(Route {
            account: AccountId::new(server, user),
            channel,
            message,
            at,
            direct: get(DIRECT) == Some("1"),
        })
    }
}

#[cfg(test)]
mod tests {
    //! The route through a notification's info and back.

    use papo_sdk::ServerAddress;

    use super::*;

    fn route(at: Option<i64>, direct: bool) -> Route {
        let server = ServerAddress::parse("https://chat.example.invalid")
            .unwrap()
            .id();
        let message = Uuid::from_u128(3);
        Route {
            account: AccountId::new(server, Uuid::from_u128(1)),
            channel: Uuid::from_u128(2),
            message,
            at: at.map(|created_at_us| MessageKey {
                created_at_us,
                message_id: message,
            }),
            direct,
        }
    }

    #[test]
    fn a_route_comes_back_whole_from_its_info() {
        for original in [route(Some(1_700_000_000_000_000), false), route(None, true)] {
            assert_eq!(Route::from_info(&original.info()), Some(original));
        }
    }

    #[test]
    fn the_info_holds_ids_only() {
        let info = route(Some(5), true).info();
        assert!(
            info.iter()
                .all(|(_, value)| !value.contains("example") && !value.contains(' ')),
            "{info:?}"
        );
    }

    #[test]
    fn info_without_a_route_or_with_a_bad_id_opens_nothing() {
        assert_eq!(Route::from_info(&[]), None);
        let mut info = route(None, false).info();
        info.retain(|(key, _)| key != CHANNEL);
        info.push((CHANNEL.to_owned(), "not-a-uuid".to_owned()));
        assert_eq!(Route::from_info(&info), None);
    }
}
