//! What a message offers at once, from synthetic messages and channel capabilities.

use std::sync::Arc;

use papo_sdk_ui::sdk;

use super::{FfiDeleteAs, FfiMessageActions};
use crate::{capabilities::FfiChannelCapabilities, error::FfiError, message::FfiMessage};

const ME: &str = "00000000-0000-0000-0000-000000000001";
const SOMEONE: &str = "00000000-0000-0000-0000-000000000002";

fn message_by(author: &str) -> Arc<FfiMessage> {
    FfiMessage::from_arc(Arc::new(sdk::Message {
        author_id: Some(author.into()),
        ..sdk::Message::default()
    }))
}

fn moderator() -> FfiChannelCapabilities {
    FfiChannelCapabilities {
        read: true,
        send: true,
        attach: true,
        pin: true,
        unpin: true,
        add_reaction: true,
        remove_reaction: true,
        type_here: true,
        connect_voice: false,
        delete_others: true,
        direct: false,
    }
}

fn offers_nothing(actions: &FfiMessageActions) -> bool {
    !actions.reply
        && !actions.edit
        && !actions.react
        && !actions.view_reactions
        && actions.pin.is_none()
        && actions.delete.is_none()
}

#[test]
fn a_moderator_may_delete_someone_elses_message_but_not_edit_it() -> Result<(), FfiError> {
    let actions = message_by(SOMEONE).actions(ME, false, None, Some(moderator()))?;
    assert!(matches!(actions.delete, Some(FfiDeleteAs::Moderator)));
    assert!(actions.reply && !actions.edit);
    Ok(())
}

#[test]
fn unknown_capabilities_leave_only_deleting_your_own_message() -> Result<(), FfiError> {
    let own = message_by(ME).actions(ME, false, None, None)?;
    assert!(matches!(own.delete, Some(FfiDeleteAs::Author)));
    assert!(!own.reply && !own.edit);
    assert!(offers_nothing(
        &message_by(SOMEONE).actions(ME, false, None, None)?
    ));
    Ok(())
}

#[test]
fn a_message_being_deleted_offers_nothing() -> Result<(), FfiError> {
    let actions = message_by(ME).actions(ME, true, Some(false), Some(moderator()))?;
    assert!(offers_nothing(&actions));
    Ok(())
}

#[test]
fn an_account_without_an_identity_is_refused() {
    let refused = message_by(ME).actions("me", false, None, None);
    assert!(matches!(refused, Err(FfiError::InvalidInput)));
}
