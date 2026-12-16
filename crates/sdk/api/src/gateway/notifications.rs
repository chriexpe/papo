//! Generated gateway payloads; leaves transport and policy outside.
/// Backend `new_notification` payload; contains no client state.
#[derive(Clone, Default, serde::Deserialize, serde::Serialize)]
pub struct NewNotificationEvent {
    /// Backend `id` field.
    pub id: String,
    /// Backend `user_id` field.
    pub user_id: String,
    /// Backend `message_id` field.
    pub message_id: String,
    /// Backend `message_content` field.
    pub message_content: String,
}
/// Backend `read_state` payload; contains no client state.
#[derive(Clone, Default, serde::Deserialize, serde::Serialize)]
pub struct ReadStateEvent {
    /// Backend `reads` field.
    #[serde(default, deserialize_with = "crate::gateway::nullable_list")]
    pub reads: Vec<ReadState>,
}
/// Backend `_ReadState` payload; contains no client state.
#[derive(Clone, Default, serde::Deserialize, serde::Serialize)]
pub struct ReadState {
    /// Backend `channel_id` field.
    pub channel_id: String,
    /// Backend `message_id` field.
    pub message_id: String,
    /// Backend `message_created_at` field.
    pub message_created_at: String,
    /// Backend `last_read_at` field.
    pub last_read_at: String,
}
