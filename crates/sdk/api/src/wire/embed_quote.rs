//! Generated wire record; transport and policy belong to other modules.

/// Wire record for `EmbedQuote`. Optional fields follow the pinned `OpenAPI` contract.
#[derive(Clone, Default, PartialEq, serde::Deserialize, serde::Serialize)]
pub struct EmbedQuote {
    /// Backend `author_name` field.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub r#author_name: Option<String>,
    /// Backend `author_handle` field.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub r#author_handle: Option<String>,
    /// Backend `text` field.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub r#text: Option<String>,
    /// Backend `published_at` field. Timestamp strings are preserved verbatim.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub r#published_at: Option<String>,
    /// Backend `truncated` field.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub r#truncated: Option<bool>,
}
