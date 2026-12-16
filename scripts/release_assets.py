"""Check every release artifact against its sidecar and render the AUR recipe."""

import hashlib
from pathlib import Path
import re
import sys


def verify(directory, version):
    names = [
        f"Papo-{version}-android-arm64.apk",
        f"Papo-{version}-linux-x86_64.flatpak",
        f"papo-{version}-x86_64.tar.zst",
        f"Papo-{version}-macos-universal.dmg",
        f"Papo-{version}-windows-x86_64.exe",
    ]
    expected = set(names) | {name + ".sha256" for name in names}
    actual = {item.name for item in directory.iterdir()}
    if actual != expected:
        raise ValueError(f"Missing or unexpected release files: {sorted(expected ^ actual)}")
    digests = {}
    for name in names:
        package = directory / name
        if not package.is_file() or not package.stat().st_size:
            raise ValueError(f"Empty or invalid package: {name}")
        with package.open("rb") as stream:
            digest = hashlib.file_digest(stream, "sha256").hexdigest()
        sidecar = (directory / (name + ".sha256")).read_text().split()
        if sidecar != [digest, name]:
            raise ValueError(f"Invalid SHA-256 or filename for {name}")
        digests[name] = digest
    return digests[f"papo-{version}-x86_64.tar.zst"]


def render(template, version, digest):
    if not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", version):
        raise ValueError("Expected a numeric AUR release version")
    if not re.fullmatch(r"[0-9a-f]{64}", digest):
        raise ValueError("Invalid Arch package digest")
    for marker, value in [("@VERSION@", version), ("@SHA256@", digest)]:
        if template.count(marker) != 1:
            raise ValueError(f"Expected one {marker} in PKGBUILD.in")
        template = template.replace(marker, value)
    return template


if __name__ == "__main__":
    directory, version = Path(sys.argv[1]), sys.argv[2]
    digest = verify(directory, version)
    template = Path(__file__).resolve().parents[1] / "packaging/aur/PKGBUILD.in"
    (directory / "PKGBUILD").write_text(render(template.read_text(), version, digest))
