"""Release asset completeness, checksum binding and AUR metadata."""

from hashlib import sha256
import os
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory
from unittest import TestCase

from scripts.release_assets import render, verify


class GStreamerDownloadTests(TestCase):
    def setUp(self):
        tmp = TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.package = self.root / "download.pkg"
        self.command = ["bash", "scripts/ci-gstreamer-download.sh", "https://example.invalid/sdk",
                        str(self.package), sha256(b"complete").hexdigest()]
        self.env = dict(os.environ, PATH=f"{self.root}:{os.environ['PATH']}")
        self.stub("sleep", "exit 0")

    def stub(self, name, script):
        path = self.root / name
        path.write_text("#!/usr/bin/env bash\nset -eu\n" + script)
        path.chmod(0o755)

    def test_resumes_a_truncated_file_then_reuses_only_verified_bytes(self):
        self.package.write_bytes(b"broken")
        self.stub("curl", """
            [[ " $* " == *" --continue-at - "* ]] || exit 1
            while [[ "$1" != --output ]]; do shift; done
            if [[ ! -s "$2" ]]; then
                printf comp > "$2"
                exit 18
            fi
            printf lete >> "$2"
        """)
        subprocess.run(self.command, env=self.env, check=True, capture_output=True)
        self.assertEqual(self.package.read_bytes(), b"complete")
        self.stub("curl", "exit 1")
        subprocess.run(self.command, env=self.env, check=True, capture_output=True)

    def test_wrong_checksum_never_installs_a_package_or_leaves_partial_files(self):
        self.stub("curl", """
            while [[ "$1" != --output ]]; do shift; done
            printf corrupt > "$2"
        """)
        result = subprocess.run(self.command, env=self.env, capture_output=True)
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(list(self.root.glob("download.pkg*")), [])


class FlatpakTests(TestCase):
    def test_published_baseapp_matches_the_current_recipe(self):
        source = subprocess.check_output(
            ["scripts/papo-desktop-flatpak-base.sh", "--source-hash"], text=True
        ).strip()
        pin = Path("packaging/flatpak/baseapp.lock").read_text()
        self.assertRegex(pin, rf"^{source} sha256:[0-9a-f]{{64}}$",
                         "Refresh baseapp.lock from the Flatpak BaseApp workflow summary")


class ReleaseTests(TestCase):
    def setUp(self):
        tmp = TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.arch = self.root / "papo-1.2.3-x86_64.tar.zst"
        for name in ["Papo-1.2.3-android-arm64.apk", "Papo-1.2.3-linux-x86_64.flatpak",
                     self.arch.name, "Papo-1.2.3-macos-universal.dmg", "Papo-1.2.3-windows-x86_64.exe"]:
            data = name.encode()
            (self.root / name).write_bytes(data)
            (self.root / (name + ".sha256")).write_text(f"{sha256(data).hexdigest()}  {name}\n")

    def test_recipe(self):
        digest = verify(self.root, "1.2.3")
        template = Path("packaging/aur/PKGBUILD.in").read_text()
        recipe = render(template, "1.2.3", digest)
        self.assertIn("pkgver=1.2.3", recipe)
        self.assertIn(f"sha256sums=('{sha256(self.arch.read_bytes()).hexdigest()}')", recipe)
        self.assertNotIn("SKIP", recipe)

    def test_missing(self):
        self.arch.unlink()
        with self.assertRaises(ValueError):
            verify(self.root, "1.2.3")

    def test_wrong_bytes(self):
        self.arch.write_bytes(b"different package")
        with self.assertRaises(ValueError):
            verify(self.root, "1.2.3")

    def test_invalid_sidecar(self):
        (self.root / (self.arch.name + ".sha256")).write_text("SKIP")
        with self.assertRaises(ValueError):
            verify(self.root, "1.2.3")
