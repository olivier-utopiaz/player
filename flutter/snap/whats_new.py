#!/usr/bin/env python3
"""Adds "What's new" (English and French) to the description in snapcraft.yaml.

The Snap Store has no field for release notes, so they go in the description, taken from the
<releases> of the metainfo file. Run by the CI just before "snapcraft pack", from the flutter folder:
the change is not committed.
"""
import re
import sys
import xml.etree.ElementTree as ET

METAINFO = "packaging/linux/net.utopiaz.player.metainfo.xml"
SNAPCRAFT = "snap/snapcraft.yaml"
VERSIONS = 4  # Versions shown.
LIMIT = 4096  # Longest description accepted by the Snap Store.
LANG = "{http://www.w3.org/XML/1998/namespace}lang"


def about_linux(text):
    """False for a version made only for other platforms (see how its notes begin or what they say)."""
    platforms = text.split(":")[0]
    others = re.match(r"(Mac|iPhone|iPad|Android|Windows)\b", text) and "Linux" not in platforms
    return not others and not re.search(r"nothing changes on [^.;]*Linux", text)


def news(releases):
    """[(version, English sentence, French sentence)] of the latest versions that matter on Linux."""
    found = []
    for release in releases:
        first = {}  # First paragraph in each language.
        for p in release.findall("description/p"):
            first.setdefault(p.get(LANG, "en"), " ".join("".join(p.itertext()).split()))
        english = first.get("en")
        if english and about_linux(english):
            found.append((release.get("version"), english, first.get("fr") or english))
    return found[:VERSIONS]


def add_news(yaml, found):
    """snapcraft.yaml with the news before the list of features, in each language."""
    before, block, after = re.split(r"(?ms)^(description: \|\n(?:  [^\n]*\n|\n)+)", yaml, maxsplit=1)
    english, separator, french = block.partition("  **En français**\n")
    if not separator:
        raise ValueError("no French part in the description")
    parts = []
    for part, title, i in ((english, "What's new", 1), (french, "Nouveautés", 2)):
        intro, bullet, features = part.partition("\n  * ")
        if not bullet:
            raise ValueError("no list of features in the description")
        lines = "".join(f"  * {n[0]}{' :' if i == 2 else ':'} {n[i]}\n" for n in found)
        parts.append(f"{intro}\n  **{title}**\n\n{lines}\n  **{'Features' if i == 1 else 'Fonctions'}**\n{bullet}{features}")
    block = separator.join(parts)
    length = len(re.sub(r"(?m)^  ", "", block.split("\n", 1)[1]))
    return before + block + after, length


if __name__ == "__main__":
    found = news(ET.parse(METAINFO).iter("release"))
    with open(SNAPCRAFT, encoding="utf-8") as f:
        yaml = f.read()
    text, length = add_news(yaml, found)
    while length > LIMIT and len(found) > 1:
        found.pop()
        text, length = add_news(yaml, found)
    if length > LIMIT:
        sys.exit(f"Description too long for the Snap Store: {length} characters")
    with open(SNAPCRAFT, "w", encoding="utf-8") as f:
        f.write(text)
    print(f"What's new: {', '.join(n[0] for n in found)} ({length} characters)")
