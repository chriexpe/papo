#!/usr/bin/env python3
"""GStreamer inside Papo.app (`papo-desktop-macos.sh`): which of the framework's files the app
carries, and how they find each other.

    bundle FRAMEWORK CONTENTS PLUGIN...  copy the plugins (to CONTENTS/PlugIns/GStreamer), the
                                         plugin scanner (to CONTENTS/Helpers) and every library
                                         they and Papo's binary load (to
                                         CONTENTS/Frameworks/GStreamer), and point each at the
                                         others through @rpath
    check CONTENTS                       fail if a file in the app loads anything outside the app
                                         and the system
    inspector FRAMEWORK CONTENTS         add the framework's gst-inspect-1.0 to CONTENTS/MacOS (a
                                         copy of the app's GStreamer parts), for the build's own
                                         check

No folder in the app has a dot in its name (code signing would take it for a bundle), so the
app tells GStreamer where its plugins and scanner are (`gstreamer_bundle`). Each library is
copied once, under the name of its own install name, so no library loads twice under two names. The framework's own rpaths are dropped: nothing in the app can reach
/Library/Frameworks. Changed files are re-signed by the caller (`bundle`) or here (`inspector`).
"""

import os
import shutil
import subprocess
import sys
from pathlib import Path

LIBRARIES = "Frameworks/GStreamer"
PLUGINS = "PlugIns/GStreamer"
HELPERS = "Helpers"
SYSTEM = ("/usr/lib/", "/System/Library/")


def run(*args: str) -> str:
    return subprocess.run(args, check=True, capture_output=True, text=True).stdout


def is_mach_o(path: Path) -> bool:
    if not path.is_file() or path.is_symlink():
        return False
    with path.open("rb") as file:
        magic = file.read(4)
    return magic in (
        b"\xcf\xfa\xed\xfe",  # 64-bit
        b"\xca\xfe\xba\xbe",  # universal
        b"\xbe\xba\xfe\xca",
    )


def entries(output: str) -> list[str]:
    """An otool listing's entries, once each: for a file with both architectures, otool lists
    each architecture's under a header line (`path (architecture arm64):`), which is left out."""
    found = []
    for line in output.splitlines():
        entry = line.strip()
        if not entry or entry.endswith(":") or entry in found:
            continue
        found.append(entry)
    return found


def install_name(path: Path) -> str | None:
    names = entries(run("otool", "-D", str(path)))
    return names[0] if names else None


def dependencies(path: Path) -> list[str]:
    """The libraries `path` loads, its own install name left out."""
    own = install_name(path)
    found = []
    for entry in entries(run("otool", "-L", str(path))):
        name = entry.split(" (compatibility")[0]
        if name != own and name not in found:
            found.append(name)
    return found


def rpaths(path: Path) -> list[str]:
    found = []
    lines = run("otool", "-l", str(path)).splitlines()
    for index, line in enumerate(lines):
        if line.strip() == "cmd LC_RPATH":
            entry = lines[index + 2].strip()
            rpath = entry.split("path ", 1)[1].split(" (offset")[0]
            if rpath not in found:
                found.append(rpath)
    return found


def resolve(name: str, library_dir: Path) -> Path | None:
    """The framework file a dependency names, when it is one of the framework's."""
    if name.startswith(SYSTEM):
        return None
    candidate = library_dir / Path(name).name
    if candidate.exists():
        return candidate.resolve()
    sys.exit(f"{name} is neither the system's nor GStreamer's")


def rewire(path: Path, library_dir: Path, rpath: str, names: dict[Path, str]) -> None:
    """Points `path`'s framework dependencies at @rpath and gives it `rpath` alone."""
    for dependency in dependencies(path):
        target = resolve(dependency, library_dir)
        if target is not None:
            run("install_name_tool", "-change", dependency, f"@rpath/{names[target]}", str(path))
    for old in rpaths(path):
        run("install_name_tool", "-delete_rpath", old, str(path))
    run("install_name_tool", "-add_rpath", rpath, str(path))


def gather(starts: list[Path], library_dir: Path) -> dict[Path, str]:
    """Every framework library `starts` load, directly or through each other, by file, with the
    name each is carried under (its install name's last part)."""
    names: dict[Path, str] = {}
    queue = list(starts)
    while queue:
        for dependency in dependencies(queue.pop()):
            target = resolve(dependency, library_dir)
            if target is None or target in names:
                continue
            own = install_name(target)
            names[target] = Path(own).name if own else target.name
            queue.append(target)
    return names


def bundle(framework: Path, contents: Path, plugins: list[str]) -> None:
    library_dir = framework / "lib"
    lib = contents / LIBRARIES
    plugin_dir = contents / PLUGINS
    helper_dir = contents / HELPERS
    for folder in (lib, plugin_dir, helper_dir):
        folder.mkdir(parents=True, exist_ok=True)

    sources = [framework / "lib" / "gstreamer-1.0" / f"libgst{plugin}.dylib" for plugin in plugins]
    missing = [source.name for source in sources if not source.exists()]
    if missing:
        sys.exit(f"plugins the framework lacks: {', '.join(missing)}")
    scanner = framework / "libexec" / "gstreamer-1.0" / "gst-plugin-scanner"
    binary = contents / "MacOS" / "papo-desktop"

    names = gather([binary, scanner, *sources], library_dir)
    copied_plugins = []
    for source in sources:
        destination = plugin_dir / source.name
        shutil.copy2(source.resolve(), destination)
        os.chmod(destination, 0o755)
        copied_plugins.append(destination)
    copied_scanner = helper_dir / scanner.name
    shutil.copy2(scanner.resolve(), copied_scanner)
    os.chmod(copied_scanner, 0o755)
    copied_libs = []
    for source, name in names.items():
        destination = lib / name
        shutil.copy2(source, destination)
        os.chmod(destination, 0o755)
        run("install_name_tool", "-id", f"@rpath/{name}", str(destination))
        copied_libs.append(destination)

    rewire(binary, library_dir, f"@executable_path/../{LIBRARIES}", names)
    for path in copied_libs:
        rewire(path, library_dir, "@loader_path", names)
    for path in copied_plugins:
        rewire(path, library_dir, f"@loader_path/../../{LIBRARIES}", names)
    rewire(copied_scanner, library_dir, f"@loader_path/../{LIBRARIES}", names)
    size = sum(
        path.stat().st_size
        for folder in (lib, plugin_dir, helper_dir)
        for path in folder.rglob("*")
        if path.is_file()
    )
    print(f"GStreamer in the app: {len(copied_plugins)} plugins, {len(copied_libs)} libraries, "
          f"{size / 1e6:.0f} MB")


def check(contents: Path) -> None:
    lib = contents / LIBRARIES
    carried = {path.name for path in lib.iterdir()} if lib.exists() else set()
    problems = []
    for path in sorted(contents.rglob("*")):
        if not is_mach_o(path):
            continue
        for dependency in dependencies(path):
            if dependency.startswith(SYSTEM):
                continue
            if dependency.startswith("@rpath/") and Path(dependency).name in carried:
                continue
            problems.append(f"{path.relative_to(contents)} loads {dependency}")
        for rpath in rpaths(path):
            if not rpath.startswith(("@loader_path", "@executable_path")):
                problems.append(f"{path.relative_to(contents)} searches {rpath}")
    if problems:
        sys.exit("files in the app reach outside it:\n  " + "\n  ".join(problems))
    print("every file in the app loads only the app's libraries and the system's")


def inspector(framework: Path, contents: Path) -> None:
    library_dir = framework / "lib"
    tool = framework / "bin" / "gst-inspect-1.0"
    names = gather([tool], library_dir)
    lib = contents / LIBRARIES
    for source, name in names.items():
        destination = lib / name
        if not destination.exists():
            shutil.copy2(source, destination)
            os.chmod(destination, 0o755)
            run("install_name_tool", "-id", f"@rpath/{name}", str(destination))
            rewire(destination, library_dir, "@loader_path", names)
            run("codesign", "--force", "--sign", "-", str(destination))
    (contents / "MacOS").mkdir(exist_ok=True)
    copy = contents / "MacOS" / tool.name
    shutil.copy2(tool.resolve(), copy)
    os.chmod(copy, 0o755)
    rewire(copy, library_dir, f"@executable_path/../{LIBRARIES}", names)
    run("codesign", "--force", "--sign", "-", str(copy))


def main() -> None:
    if len(sys.argv) < 3:
        sys.exit(__doc__)
    command = sys.argv[1]
    if command == "bundle" and len(sys.argv) >= 5:
        bundle(Path(sys.argv[2]), Path(sys.argv[3]), sys.argv[4:])
    elif command == "check" and len(sys.argv) == 3:
        check(Path(sys.argv[2]))
    elif command == "inspector" and len(sys.argv) == 4:
        inspector(Path(sys.argv[2]), Path(sys.argv[3]))
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main()
