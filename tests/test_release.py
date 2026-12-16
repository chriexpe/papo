"""Release asset completeness, checksum binding and AUR metadata."""

from hashlib import sha256
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory
from unittest import TestCase

from scripts.release_assets import render, verify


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
