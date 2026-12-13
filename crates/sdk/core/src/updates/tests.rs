use super::download::sha256_of_checksum_file;
use super::release::{is_github, newest};
use super::{UpdateError, UpdateSource};

const SUFFIX: &str = "-linux-x86_64.flatpak";

fn source(current: &str) -> UpdateSource {
    UpdateSource::new("chriexpe/papo-frontend", SUFFIX, current).unwrap()
}

fn asset(name: &str) -> serde_json::Value {
    serde_json::json!({
        "name": name,
        "size": 70_000_000,
        "browser_download_url":
            format!("https://github.com/chriexpe/papo-frontend/releases/download/x/{name}"),
    })
}

fn release(tag: &str, extra: &[(&str, serde_json::Value)]) -> serde_json::Value {
    let file = format!("Papo-{}{SUFFIX}", tag.trim_start_matches('v'));
    let mut value = serde_json::json!({
        "tag_name": tag,
        "draft": false,
        "prerelease": false,
        "body": format!("Notes for {tag}"),
        "assets": [asset(&file), asset(&format!("{file}.sha256")), asset("other.apk")],
    });
    for (key, field) in extra {
        value[*key] = field.clone();
    }
    value
}

fn pick(current: &str, releases: &[serde_json::Value]) -> Option<String> {
    let body = serde_json::to_vec(releases).unwrap();
    newest(&body, &source(current))
        .unwrap()
        .map(|update| update.version)
}

#[test]
fn the_newest_newer_stable_release_is_chosen() {
    let releases = [
        release("v2.0.1", &[]),
        release("v2.1.0", &[]),
        release("v1.9.0", &[]),
    ];
    assert_eq!(pick("2.0.0", &releases).as_deref(), Some("2.1.0"));
}

#[test]
fn nothing_is_offered_when_the_build_is_current_or_newer() {
    let releases = [release("v2.0.0", &[]), release("v1.0.0", &[])];
    assert_eq!(pick("2.0.0", &releases), None);
    assert_eq!(pick("2.0.1", &releases), None);
}

#[test]
fn drafts_are_passed_over() {
    let releases = [
        release("v3.0.0", &[("draft", true.into())]),
        release("v2.0.1", &[]),
    ];
    assert_eq!(pick("2.0.0", &releases).as_deref(), Some("2.0.1"));
}

#[test]
fn a_stable_build_is_never_offered_a_pre_release() {
    let releases = [release("v2.1.0-alpha.1", &[]), release("v2.0.1", &[])];
    assert_eq!(pick("2.0.0", &releases).as_deref(), Some("2.0.1"));
}

#[test]
fn a_pre_release_build_follows_newer_pre_releases_and_the_final_release() {
    let pre = [
        release("v2.0.0-alpha.2", &[]),
        release("v2.0.0-alpha.1", &[]),
    ];
    assert_eq!(
        pick("2.0.0-alpha.1", &pre).as_deref(),
        Some("2.0.0-alpha.2")
    );
    let with_final = [release("v2.0.0", &[]), release("v2.0.0-beta.1", &[])];
    assert_eq!(pick("2.0.0-alpha.2", &with_final).as_deref(), Some("2.0.0"));
}

#[test]
fn a_release_without_this_builds_file_or_its_checksum_is_passed_over() {
    let no_checksum = release(
        "v2.2.0",
        &[(
            "assets",
            serde_json::json!([asset("Papo-2.2.0-linux-x86_64.flatpak")]),
        )],
    );
    let no_file = release("v2.3.0", &[("assets", serde_json::json!([asset("x.apk")]))]);
    let releases = [no_checksum, no_file, release("v2.1.0", &[])];
    assert_eq!(pick("2.0.0", &releases).as_deref(), Some("2.1.0"));
}

#[test]
fn a_file_with_an_unsafe_name_or_off_github_is_passed_over() {
    let unsafe_name = release(
        "v2.2.0",
        &[(
            "assets",
            serde_json::json!([
                asset("../x-linux-x86_64.flatpak"),
                asset("../x-linux-x86_64.flatpak.sha256")
            ]),
        )],
    );
    let elsewhere = release(
        "v2.3.0",
        &[(
            "assets",
            serde_json::json!([
                {"name": "Papo-2.3.0-linux-x86_64.flatpak", "size": 1,
                 "browser_download_url": "https://example.com/Papo-2.3.0-linux-x86_64.flatpak"},
                asset("Papo-2.3.0-linux-x86_64.flatpak.sha256"),
            ]),
        )],
    );
    let releases = [unsafe_name, elsewhere, release("v2.1.0", &[])];
    assert_eq!(pick("2.0.0", &releases).as_deref(), Some("2.1.0"));
}

#[test]
fn the_update_carries_its_notes_file_and_size() {
    let body = serde_json::to_vec(&[release("v2.1.0", &[])]).unwrap();
    let update = newest(&body, &source("2.0.0")).unwrap().unwrap();
    assert_eq!(update.notes, "Notes for v2.1.0");
    assert_eq!(update.file_name, "Papo-2.1.0-linux-x86_64.flatpak");
    assert_eq!(update.size_bytes, 70_000_000);
}

#[test]
fn an_answer_that_is_not_a_release_list_is_invalid() {
    assert_eq!(
        newest(b"{\"message\":\"rate limited\"}", &source("2.0.0")),
        Err(UpdateError::InvalidRelease)
    );
}

#[test]
fn a_source_needs_a_version_a_repository_and_a_suffix() {
    assert!(UpdateSource::new("chriexpe/papo-frontend", SUFFIX, "v2.0.0").is_ok());
    for (repository, suffix, version) in [
        ("chriexpe/papo-frontend", SUFFIX, "2.0"),
        ("chriexpe", SUFFIX, "2.0.0"),
        ("chriexpe/papo/x", SUFFIX, "2.0.0"),
        ("chriexpe/papo frontend", SUFFIX, "2.0.0"),
        ("chriexpe/papo-frontend", "", "2.0.0"),
    ] {
        assert_eq!(
            UpdateSource::new(repository, suffix, version),
            Err(UpdateError::InvalidSource)
        );
    }
}

#[test]
fn only_https_on_githubs_hosts_counts_as_github() {
    let github = |address: &str| is_github(&url::Url::parse(address).unwrap());
    assert!(github("https://github.com/a/b/releases/download/v1/f"));
    assert!(github("https://release-assets.githubusercontent.com/x"));
    assert!(!github("http://github.com/a"));
    assert!(!github("https://github.com.example.com/a"));
    assert!(!github("https://user@github.com/a"));
    assert!(!github("https://github.com:8443/a"));
}

#[test]
fn a_checksum_file_gives_its_hash_in_lower_case() {
    let hash = "AB".repeat(32);
    let line = format!("{hash}  Papo-2.1.0-linux-x86_64.flatpak\n");
    assert_eq!(
        sha256_of_checksum_file(line.as_bytes()),
        Some("ab".repeat(32))
    );
    assert_eq!(
        sha256_of_checksum_file(hash.as_bytes()),
        Some("ab".repeat(32))
    );
    assert_eq!(sha256_of_checksum_file(b"not a hash  file"), None);
    assert_eq!(sha256_of_checksum_file(b""), None);
}
