//! Generated wire record; transport and policy belong to other modules.

/// Wire record for `ReadState`. Optional fields follow the pinned `OpenAPI` contract.
#[derive(Clone, Default, PartialEq, serde::Deserialize, serde::Serialize)]
pub struct ReadState {
    /// Backend `channel_id` field.
    pub r#channel_id: String,
    /// Backend `message_id` field.
    pub r#message_id: String,
    /// Backend `message_created_at` field. Timestamp strings are preserved verbatim.
    pub r#message_created_at: String,
    /// Backend `last_read_at` field. Timestamp strings are preserved verbatim.
    pub r#last_read_at: String,
}
