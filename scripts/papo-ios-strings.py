#!/usr/bin/env python3
"""Fails when a text in the iPhone app is missing from its string catalog, or has no Portuguese there.

Usage: papo-ios-strings.py <Xcode's derived data> <Localizable.xcstrings>

Xcode lists the texts it found beside each compiled Swift file (SWIFT_EMIT_LOC_STRINGS), so nothing
here has to read Swift.
"""

import json
import pathlib
import re
import sys

LANGUAGE = "pt-BR"
TABLE = "Localizable"
# What Swift writes for a value in the middle of a text.
PLACEHOLDER = re.compile(r"%(\d+\$)?(@|l*[diu]|l?f)")


def has_words(text):
    """Whether there is anything to translate: a text may be put together from values alone."""
    return bool(PLACEHOLDER.sub("", text).strip())


def texts_in_sources(derived_data):
    """Every text of the app target, with the file it stands in."""
    found = {}
    for path in pathlib.Path(derived_data).glob("**/Papo.build/**/*.stringsdata"):
        data = json.loads(path.read_text())
        for entry in data.get("tables", {}).get(TABLE, []):
            if has_words(entry["key"]):
                found.setdefault(entry["key"], path.stem)
    return found


def main():
    derived_data, catalog_path = sys.argv[1:]
    catalog = json.loads(pathlib.Path(catalog_path).read_text())["strings"]
    found = texts_in_sources(derived_data)
    if not found:
        sys.exit("Xcode listed no texts: did the build emit them?")
    problems = [
        f"{key!r} ({file}.swift) is not in the catalog"
        for key, file in sorted(found.items())
        if key not in catalog
    ]
    problems += [
        f"{key!r} has no {LANGUAGE}"
        for key, entry in sorted(catalog.items())
        if LANGUAGE not in entry.get("localizations", {})
    ]
    problems += [f"{key!r} is not used any more" for key in sorted(catalog.keys() - found.keys())]
    print(f"{len(found)} texts in the app, {len(catalog)} in the catalog")
    if problems:
        sys.exit("\n".join(problems))


if __name__ == "__main__":
    main()
