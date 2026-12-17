//! Generated wire record; transport and policy belong to other modules.

/// Wire record for `EmbedDetails`. Optional fields follow the pinned `OpenAPI` contract.
#[derive(Clone, Default, PartialEq, serde::Deserialize, serde::Serialize)]
pub struct EmbedDetails {
    /// Backend `author_name` field.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub r#author_name: Option<String>,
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
    /// Backend `community` field.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub r#community: Option<String>,
    /// Backend `duration_seconds` field.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub r#duration_seconds: Option<i64>,
    /// Backend `reading_minutes` field.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub r#reading_minutes: Option<i64>,
    /// Backend `repository` field.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub r#repository: Option<String>,
    /// Backend `language` field.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub r#language: Option<String>,
    /// Backend `stars` field.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub r#stars: Option<i64>,
    /// Backend `license` field.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub r#license: Option<String>,
    /// Backend `updated_at` field. Timestamp strings are preserved verbatim.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub r#updated_at: Option<String>,
    /// Backend `number` field.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub r#number: Option<i64>,
    /// Backend `state` field.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub r#state: Option<String>,
    /// Backend `comments` field.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub r#comments: Option<i64>,
    /// Backend `labels` field.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub r#labels: Option<Vec<String>>,
}
