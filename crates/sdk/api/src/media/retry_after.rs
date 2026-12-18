//! Parse server timing hints for media. The SDK owns the retry decision.

use crate::Error;
use reqwest::{Response, StatusCode, header};
use std::time::{Duration, SystemTime};

pub(crate) fn rate_limit(response: &Response) -> Option<Error> {
    if response.status() != StatusCode::TOO_MANY_REQUESTS {
        return None;
    }
    let raw = response.headers().get(header::RETRY_AFTER)?.to_str().ok()?;
    let retry_after = delay(raw.trim(), SystemTime::now())?;
    Some(Error::RateLimited { retry_after })
}

fn delay(raw: &str, now: SystemTime) -> Option<Duration> {
    if raw.bytes().all(|b| b.is_ascii_digit()) {
        return raw.parse().ok().map(Duration::from_secs);
    }
    let date = httpdate::parse_http_date(raw).ok()?;
    Some(date.duration_since(now).unwrap_or_default())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn accepts_delay_seconds_or_http_date_and_rejects_invalid_headers() {
        let now = SystemTime::UNIX_EPOCH + Duration::from_secs(4);
        assert_eq!(delay("7", now), Some(Duration::from_secs(7)));
        assert_eq!(
            delay("Thu, 01 Jan 1970 00:00:11 GMT", now),
            Some(Duration::from_secs(7))
        );
        assert_eq!(
            delay("Thu, 01 Jan 1970 00:00:01 GMT", now),
            Some(Duration::ZERO)
        );
        for invalid in ["", "-1", "+5", "3.2", "18446744073709551616"] {
            assert_eq!(delay(invalid, now), None);
        }
    }
}
