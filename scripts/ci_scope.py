"""Select CI jobs from a complete Git diff. Tags and manual runs use full coverage."""

import os
from pathlib import Path
import subprocess


def select(paths, full=False):
    def touches(*prefixes):
        return full or any(path.startswith(prefixes) for path in paths)

    all_jobs = touches(
        ".github/workflows/ci.yml", ".github/workflows/release.yml",
        "scripts/ci_scope.py", "scripts/release_assets.py", "scripts/flatpak-media.sh",
        "tests/test_ci_scope.py", "tests/test_release.py",
    )
    rust = all_jobs or touches("Cargo.", "clippy.toml", "rust-toolchain", ".cargo/")
    shared_sdk = rust or touches(
        "crates/sdk/api/", "crates/sdk/core/", "crates/sdk/ui/",
        "crates/sdk/test-server/", "tests/fixtures/",
    )
    headless = shared_sdk or touches("crates/sdk/ffi/")
    calls = touches("crates/papo-call/")
    media_crates = headless or calls or touches(
        "crates/sdk/android-native/", "crates/sdk/media-export/",
    )
    arch = touches("scripts/deps.sh", ".github/actions/arch/")
    gradle = touches(
        "android/gradle", "android/settings.gradle", "android/build.gradle",
        ".github/actions/install-cargo-ndk/",
    )
    gst_download = touches("scripts/ci-gstreamer-download.sh")
    media = gst_download or touches(".github/actions/provision-gstreamer-android/", "scripts/ci-apt.sh")
    bindings = touches(
        "android/sdk/", "scripts/papo-sdk-android.sh", "scripts/papo-sdk-android-release.sh",
    )
    android = all_jobs or touches(".github/workflows/android.yml")
    sdk_ci = all_jobs or touches(".github/workflows/papo-sdk.yml")
    protocol = sdk_ci or touches(
        "scripts/papo-api-", "scripts/papo-backend-proof", "scripts/papo-permission-proof",
        "scripts/papo-operations-proof", "scripts/papo-provisioning-proof",
        "tests/test_papo_api_contract.py",
    )
    return {
        "workspace": media_crates or arch or touches(
            "crates/sdk/ios-native/", "tests/call-sfu/client/",
        ),
        "deps": all_jobs or arch or touches("scripts/ci-apt.sh"),
        "desktop": shared_sdk or calls or arch or gst_download or touches(
            "crates/papo-desktop/", "packaging/", "assets/icons/",
            "scripts/papo-desktop-", ".github/workflows/papo-desktop.yml",
            ".github/actions/provision-gstreamer-macos/",
        ),
        "compose": android or media_crates or gradle or media or bindings or touches(
            "android/compose/", "scripts/compose-instrumentation.sh",
        ),
        "format": android or gradle or touches("android/compose/"),
        "script": android or touches(
            "scripts/android-compose.sh", "tests/test_android_compose_script.py",
        ),
        "core": headless or protocol or touches(
            "scripts/papo-sdk-check.sh", "scripts/check-sdk-boundaries.py",
            "tests/test_sdk_boundaries.py",
        ),
        "budgets": sdk_ci or shared_sdk,
        "protocol": protocol or shared_sdk,
        "arm64": sdk_ci or headless or gradle or bindings,
        "proof": sdk_ci or headless or gradle or bindings or touches(
            "android/sdk-proof/", "scripts/papo-sdk-android-proof.sh",
            "scripts/papo-sdk-emulator-test.sh",
        ),
        "native": sdk_ci or media_crates or gradle or media or bindings or touches(
            "android/sdk-native-proof/", "scripts/papo-sdk-native-emulator-test.sh",
        ),
    }


def main():
    base = os.environ["BASE_SHA"]
    full = os.environ["GITHUB_REF"].startswith("refs/tags/") or not base or not base.strip("0")
    paths = []
    if not full:
        # HEAD is GitHub's test merge on a PR. Include both paths of a rename.
        diff = subprocess.check_output(
            ["git", "diff", "--no-renames", "--name-only", "-z", base, "HEAD"]
        )
        paths = os.fsdecode(diff).split("\0")
    jobs = select(paths, full)
    with Path(os.environ["GITHUB_OUTPUT"]).open("a") as output:
        for name, run in jobs.items():
            print(f"{name}={str(run).lower()}", file=output)
            print(f"{name} {'selected' if run else 'skipped'}")


if __name__ == "__main__":
    main()
