"""Check that the PR selector covers shared inputs without rebuilding unrelated clients."""

from unittest import TestCase

from scripts.ci_scope import select


class ScopeTests(TestCase):
    def test_docs_only(self):
        self.assertFalse(any(select(["README.md", "README.pt-BR.md", "assets/screenshots/chat.webp"]).values()))

    def test_full_run(self):
        self.assertTrue(all(select([], full=True).values()))
        self.assertTrue(all(select([".github/workflows/release.yml"]).values()))

    def test_desktop_uses_test_server(self):
        self.assertTrue(select(["crates/sdk/test-server/src/lib.rs"])["desktop"])

    def test_native_proof_does_not_rebuild_app(self):
        jobs = select(["android/sdk-native-proof/src/Test.kt"])
        self.assertTrue(jobs["native"])
        self.assertFalse(jobs["compose"])

    def test_android_production_scripts(self):
        for name in ["papo-sdk-android.sh", "papo-sdk-android-release.sh"]:
            jobs = select(["scripts/" + name])
            self.assertTrue(jobs["compose"] and jobs["native"])

    def test_call_changes(self):
        jobs = select(["crates/papo-call/src/camera.rs"])
        for job in ["desktop", "compose", "native", "workspace"]:
            self.assertTrue(jobs[job])
        for job in ["arm64", "protocol", "core", "proof"]:
            self.assertFalse(jobs[job])

    def test_gradle_and_plugins(self):
        for path in ["android/gradle/libs.versions.toml", ".github/actions/provision-gstreamer-android/action.yml"]:
            jobs = select([path])
            self.assertTrue(jobs["compose"] and jobs["native"])

    def test_packaging_changes(self):
        jobs = select(["scripts/ci-gstreamer-download.sh"])
        self.assertTrue(jobs["desktop"] and jobs["compose"] and jobs["native"])
        for path in ["packaging/aur/PKGBUILD.in", "scripts/papo-desktop-install-test.ps1",
                     ".github/actions/provision-gstreamer-macos/action.yml",
                     "scripts/papo-desktop-macos-libs.py", "packaging/flatpak/app.yml"]:
            self.assertTrue(select([path])["desktop"])

    def test_exporter_changes_skip_headless_jobs(self):
        jobs = select(["crates/sdk/android-native/src/export/tests.rs"])
        self.assertEqual({k for k, run in jobs.items() if run}, {"workspace", "compose", "native"})

    def test_ios_host_runs_the_workspace_checks_only(self):
        jobs = select(["crates/sdk/ios-native/src/lib.rs"])
        self.assertEqual({k for k, run in jobs.items() if run}, {"workspace"})

    def test_budgets_follow_shared_sdk_changes(self):
        jobs = select(["crates/sdk/core/src/history.rs"])
        self.assertTrue(jobs["budgets"] and jobs["core"])
        self.assertFalse(select(["crates/sdk/ffi/src/lib.rs"])["budgets"])
