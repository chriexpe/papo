//! Sending a GIF picked in the GIF tab (`docs/design.md` §16.3, §16.4): it leaves at once as its
//! own message, to the shown conversation. GIPHY's goes as its link, which the server makes a
//! `gif` embed; the account's own copy goes as an attachment the SDK makes of it
//! (`owned_gifs::owned_gif_message`). An open reply applies to it and closes; the field's text
//! stays. The tab is `gif_picker`'s; the queue is the SDK's.

use papo_sdk::{MessageTarget, OutgoingMessage, Session, Uuid};
use rune::Tx;

use super::Shell;
use crate::gif_picker::PickedGif;
use crate::gif_picker::view::GIF_SEARCH_KEY;
use crate::notice::Refusal;
use crate::timeline::TimelineKey;

/// What a picked GIF sends.
enum Outgoing {
    /// GIPHY's link, checked.
    Link(Box<OutgoingMessage>),
    /// The account's own copy with this ID, made an attachment on the SDK's side.
    Owned(Uuid),
}

/// What a picked GIF's message replies to, if a reply was being written.
#[derive(Clone, Copy)]
struct Reply {
    to: Uuid,
    /// Its author is notified (the reply's @ switch).
    notify: bool,
}

impl Shell {
    /// Tile `at` was pressed (or Enter on it): the GIF is sent at once, as its own message, to
    /// the shown conversation; an open reply applies to it and closes. Shift (`keep`) keeps the
    /// tab open.
    pub(crate) fn gif_pressed(&mut self, at: usize, keep: bool, tx: &mut Tx) {
        let Some(gif) = self
            .gif_picker()
            .and_then(|picker| picker.gifs().get(at).cloned())
        else {
            return;
        };
        let Some((key, draft)) = self.composer.shown() else {
            return;
        };
        let reply = draft.mode.reply().map(|reply| Reply {
            to: reply.id,
            notify: reply.mention,
        });
        // A GIF that can't be sent leaves the reply and the tab as they were, and says so.
        if !self.send_gif(key, gif, reply) {
            self.refuse(Refusal::Gif, tx);
            return;
        }
        if reply.is_some()
            && let Some(effects) = self.composer.cancel_reply()
        {
            self.run_composer(effects, Some(tx));
        }
        if keep {
            tx.focus(GIF_SEARCH_KEY, false);
        } else {
            self.close_emoji_picker(tx);
        }
    }

    /// Queues `gif` in conversation `key` as its own message, a reply when one was being
    /// written. Returns whether it went on its way; one the SDK refuses later (an own copy it
    /// can't attach, a message the queue doesn't take) is said, as a refused send is.
    fn send_gif(&mut self, key: TimelineKey, gif: PickedGif, reply: Option<Reply>) -> bool {
        let Some(sdk) = &self.sdk else {
            return false;
        };
        // GIPHY's metadata is checked before anything leaves: a bad link never queues.
        let outgoing = match gif {
            PickedGif::Provider(gif) => match gif.message() {
                Ok(message) => Outgoing::Link(Box::new(message)),
                Err(_) => return false,
            },
            PickedGif::Owned(gif) => Outgoing::Owned(gif.id),
        };
        let local = (self.local_ids)();
        let updates = sdk.updates();
        sdk.run(move |client| async move {
            let queued = match client.session(key.account) {
                Ok(session) => {
                    let message = match outgoing {
                        Outgoing::Link(message) => Ok(*message),
                        Outgoing::Owned(id) => super::owned_gifs::owned_gif_message(&session, id)
                            .await
                            .map_err(|error| error.to_string()),
                    };
                    match message {
                        Ok(message) => queue(&session, key, local, message, reply).await,
                        Err(error) => Err(error),
                    }
                }
                Err(error) => Err(error.to_string()),
            };
            if let Err(error) = queued {
                log::warn!("a GIF was not queued: {error}");
                updates.send_tx(|shell, tx| {
                    shell.refuse(Refusal::Gif, tx);
                    true
                });
            }
        });
        true
    }
}

/// Queues `message` in conversation `key` as `local`, a reply to `reply`'s message when given.
async fn queue(
    session: &Session,
    key: TimelineKey,
    local: Uuid,
    mut message: OutgoingMessage,
    reply: Option<Reply>,
) -> Result<(), String> {
    message.reply_to = reply.map(|reply| MessageTarget::Remote(reply.to));
    message.notify_reply = reply.map(|reply| reply.notify);
    super::draft_writes::queue_message(session, key.channel, local, message)
        .await
        .map_err(|error| error.to_string())
}
