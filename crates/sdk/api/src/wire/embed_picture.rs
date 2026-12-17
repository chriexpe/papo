//! Generated wire record; transport and policy belong to other modules.

/// Wire record for `EmbedPicture`. Optional fields follow the pinned `OpenAPI` contract.
#[derive(Clone, Default, PartialEq, serde::Deserialize, serde::Serialize)]
pub struct EmbedPicture {
    /// Backend `id` field.
    pub r#id: String,
    /// Backend `mime_type` field.
    pub r#mime_type: String,
    /// Backend `width` field.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub r#width: Option<i64>,
    /// Backend `height` field.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub r#height: Option<i64>,
    /// Backend `alt_text` field.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub r#alt_text: Option<String>,
}
