//! What everyone hears of a profile that its person changed, as from the backend: a presence update
//! for their presence, names and words, an event of its own for the photo, and nothing at all for the
//! banner. It also serves the new pictures. Off until [`TestServer::announce_profiles`], because the
//! fixture otherwise takes such a change in silence. The change itself is `operation_requests`'.

use base64::{Engine as _, engine::general_purpose::STANDARD as BASE64};
use papo_api::{
    NullableText,
    gateway::{AvatarUpdateEvent, KnownEvent},
};
use sha2::{Digest as _, Sha256};

use crate::{TestServer, controls::emit, server::State};

impl TestServer {
    /// From now on an account that changes its own profile is heard of by everyone, itself
    /// included, and its new photo and banner can be fetched. The profiles that are there by now say
    /// of a missing text that there is none, as the backend does and as changing only one asks for.
    pub async fn announce_profiles(&self) {
        let mut state = self.state.lock().await;
        state.operations.announces_profiles = true;
        for profile in state.resources.profiles.values_mut() {
            let texts = [
                &mut profile.nickname,
                &mut profile.status_message,
                &mut profile.typing,
            ];
            for text in texts {
                if matches!(text, NullableText::Missing) {
                    *text = NullableText::Null;
                }
            }
        }
    }
}

/// Tells what follows from a change that `user`'s profile has already: of `action`, or of names and
/// words without one.
pub(crate) fn tell(state: &mut State, user: &str, action: Option<&str>) {
    let Some(profile) = state.resources.profiles.get_mut(user) else {
        return;
    };
    match action {
        Some("avatar") => {
            let path = format!("/users/{user}/avatar");
            match picture(profile.avatar_blob.as_deref()) {
                Some(photo) => state.media.serve(path, photo),
                None => state.media.stop_serving(&path),
            }
            let event = AvatarUpdateEvent {
                user_id: user.to_owned(),
            };
            // An event of two strings always encodes.
            let _ = emit(state, None, KnownEvent::AvatarUpdate(Box::new(event)));
        }
        Some("banner") => {
            let banner = picture(profile.banner_media.as_deref());
            // The backend names a picture by what is in it.
            let name = banner
                .as_ref()
                .map(|bytes| format!("{:x}", Sha256::digest(bytes)));
            profile.banner_media.clone_from(&name);
            if let (Some(name), Some(banner)) = (name, banner) {
                state.media.serve(format!("/media/{name}"), banner);
            }
        }
        Some("status") => {
            let status = profile.status.as_deref().unwrap_or("online");
            state.presence.profile_changed(profile, Some(status));
        }
        _ => state.presence.profile_changed(profile, None),
    }
}

/// The picture that came as this text. None for an empty one, with which a picture is removed.
fn picture(blob: Option<&str>) -> Option<Vec<u8>> {
    let blob = blob.filter(|blob| !blob.is_empty())?;
    BASE64.decode(blob).ok()
}
