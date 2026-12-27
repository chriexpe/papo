//! The webhooks that the fixture server keeps: made, listed, changed and revoked as on the backend,
//! which tells nobody of it. Leaves out who may do so, and posting with a webhook.

use base64::{Engine as _, engine::general_purpose::STANDARD as BASE64};
use papo_api::{
    Uuid,
    wire::{CreateWebhookRequest, UpdateWebhookIdentityRequest, Webhook, WebhookListResponse},
};
use serde_json::json;

use crate::{
    TestServer,
    resources::CREATED_AT,
    response::{Reply, problem},
    server::State,
};

/// Everything in the order in which it was made. A revoked webhook is gone, because the backend
/// lists it no longer.
#[derive(Default)]
pub(crate) struct Webhooks {
    kept: Vec<Webhook>,
    /// How many `POST /webhooks` made: their ids and tokens follow from it.
    made: u32,
}

impl TestServer {
    /// Gives the server exactly these webhooks. As on the backend nobody hears of it.
    pub async fn set_webhooks(&self, webhooks: Vec<Webhook>) {
        self.state.lock().await.webhooks.kept = webhooks;
    }
}

/// Answers `/webhooks` and `/webhooks/{id}`. The picture of one is `encoded_media`'s to answer.
pub(crate) fn handle(
    state: &mut State,
    method: &str,
    path: &str,
    user: Option<&str>,
    body: &[u8],
) -> Option<Reply> {
    let id = match path.strip_prefix("/webhooks")? {
        "" => None,
        rest => Some(rest.strip_prefix('/').filter(|id| !id.contains('/'))?),
    };
    let Some(user) = user else {
        return Some(problem(401, "unauthorized", path));
    };
    let reply = match (method, id) {
        ("GET", None) => Reply::json(
            200,
            json!(WebhookListResponse {
                webhooks: Some(state.webhooks.kept.clone()),
            }),
        ),
        ("POST", None) => create(state, user, body),
        ("PATCH", Some(id)) => update(state, id, body),
        ("DELETE", Some(id)) => revoke(state, id),
        _ => problem(404, "not-found", path),
    };
    Some(reply)
}

fn create(state: &mut State, user: &str, body: &[u8]) -> Reply {
    let Ok(request) = serde_json::from_slice::<CreateWebhookRequest>(body) else {
        return problem(400, "invalid-param", "/webhooks");
    };
    if !state.resources.channels.contains_key(&request.channel_id) {
        return problem(404, "not-found", "/webhooks");
    }
    let webhooks = &mut state.webhooks;
    webhooks.made = webhooks.made.saturating_add(1);
    let webhook = Webhook {
        id: Some(Uuid::from_u128(0xEB_0000 + u128::from(webhooks.made)).to_string()),
        channel_id: Some(request.channel_id),
        name: Some(request.name),
        created_by: Some(user.to_owned()),
        created_at: Some(CREATED_AT.into()),
        ..Webhook::default()
    };
    webhooks.kept.push(webhook.clone());
    let mut answer = json!(webhook);
    answer["token"] = format!("fixture-webhook-token-{}", webhooks.made).into();
    Reply::json(201, answer)
}

fn update(state: &mut State, id: &str, body: &[u8]) -> Reply {
    let path = format!("/webhooks/{id}");
    let Ok(request) = serde_json::from_slice::<UpdateWebhookIdentityRequest>(body) else {
        return problem(400, "invalid-param", &path);
    };
    let kept = &mut state.webhooks.kept;
    let Some(webhook) = kept.iter_mut().find(|webhook| is(webhook, id)) else {
        return problem(404, "not-found", &path);
    };
    if let Some(name) = request.display_name {
        // An empty one takes the override away.
        webhook.display_name = Some(name).filter(|name| !name.is_empty());
    }
    if let Some(avatar) = request.avatar {
        let picture = format!("{path}/avatar");
        match BASE64.decode(avatar) {
            Ok(bytes) if bytes.is_empty() => state.media.stop_serving(&picture),
            Ok(bytes) => state.media.serve(picture, bytes),
            Err(_) => return problem(400, "invalid-param", &path),
        }
    }
    Reply::json(200, json!(webhook))
}

fn revoke(state: &mut State, id: &str) -> Reply {
    let kept = &mut state.webhooks.kept;
    let count = kept.len();
    kept.retain(|webhook| !is(webhook, id));
    if kept.len() == count {
        return problem(404, "not-found", &format!("/webhooks/{id}"));
    }
    Reply::empty()
}

fn is(webhook: &Webhook, id: &str) -> bool {
    webhook.id.as_deref() == Some(id)
}
