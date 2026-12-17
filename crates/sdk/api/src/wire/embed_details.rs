//! Generated wire record; transport and policy belong to other modules.

/// Wire record for `EmbedDetails`. Optional fields follow the pinned `OpenAPI` contract.
#[derive(Clone, Default, PartialEq, serde::Deserialize, serde::Serialize)]
pub struct EmbedDetails {
    /// Backend `content_type` field.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub r#content_type: Option<String>,
    /// Backend `author_handle` field.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub r#author_handle: Option<String>,
    /// Backend `published_at` field. Timestamp strings are preserved verbatim.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub r#published_at: Option<String>,
    /// Backend `truncated` field.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub r#truncated: Option<bool>,
    /// Backend `quote` field.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub r#quote: Option<super::EmbedQuote>,
    /// Backend `media_from_quote` field.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub r#media_from_quote: Option<bool>,
    /// Backend `duration_seconds` field.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub r#duration_seconds: Option<i64>,
    /// Backend `word_count` field.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub r#word_count: Option<i64>,
}
