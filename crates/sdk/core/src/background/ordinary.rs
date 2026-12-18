//! Resolves a push for an all-messages channel without an inbox row. Only the
//! authenticated, validated history response supplies message facts or content.

use crate::{
    BackendMode, Generation, HistoryQuery, NotificationError, Session, Uuid,
    notifications::{
        deliver, ledger,
        policy::{Candidate, PolicyResources},
    },
};

pub(super) async fn resolve(
    session: &Session,
    rest: &papo_api::RestClient,
    generation: Generation,
    resources: &PolicyResources,
    (channel, message): (Uuid, Uuid),
) -> Result<deliver::DeliveryOutcome, NotificationError> {
    if resources.channel_mode(channel) != Some(&BackendMode::All)
        || ledger::is_claimed(session, generation, message).await?
    {
        return Ok(deliver::DeliveryOutcome::Handled(None));
    }
    // A wake may be stale or fabricated. Check one recent page only and never
    // grant history coverage, move read marks or infer a mention from the hint.
    let page = session
        .client
        .inner
        .request(rest.messages(
            channel,
            &HistoryQuery {
                limit: Some(100),
                ..HistoryQuery::default()
            },
        ))
        .await?;
    session.inner.epochs.validate(generation)?;
    let validated = crate::history::validate_descending_page(channel, None, 100, &page)?;
    let Some((point, row)) = validated
        .points
        .into_iter()
        .zip(page.messages.unwrap_or_default())
        .find(|(point, _)| point.message_id == message)
    else {
        return Ok(deliver::DeliveryOutcome::Handled(None));
    };
    let author = crate::history::person_author(
        row.author_id.as_deref(),
        row.webhook_id.as_deref(),
        row.external_author.as_ref(),
    );
    let webhook = row.webhook_id.as_deref().and_then(|id| id.parse().ok());
    if author.is_none() && webhook.is_none() && row.external_author.is_none() {
        return Ok(deliver::DeliveryOutcome::Handled(None));
    }
    let candidate = Candidate {
        channel,
        message,
        author,
        webhook,
        external: row.external_author,
        content: row.content.unwrap_or_default(),
        attachments: row.attachments.unwrap_or_default(),
        triggered: false,
        read: false,
        trigger_revision: None,
        observed_at_us: point.created_at_us,
        message_point: Some(point),
    };
    deliver::deliver_with_resources(session, generation, candidate, resources).await
}
