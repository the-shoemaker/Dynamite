#!/usr/bin/env python3
"""Merge a prepared release into the existing feed; signing is a separate step."""
import copy
import html
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

SPARKLE = "http://www.andymatuschak.org/xml-namespaces/sparkle"
LANGUAGE = "{http://www.w3.org/XML/1998/namespace}lang"
ET.register_namespace("sparkle", SPARKLE)
# The headings are English in every file, because they are the names of the groups.
WORDS = {
    "en": {"after": "When upgrading from a version before 1.0.9, macOS may ask you to "
                    "grant Accessibility and other permissions again. Settings are preserved."},
    "de": {"New": "Neu", "Better": "Besser", "Fixed": "Behoben",
           "after": "Kommst du von einer Version vor 1.0.9, fragt macOS vielleicht nochmals nach "
                    "Bedienungshilfen und anderen Rechten. Deine Einstellungen bleiben."},
}


def notes_html(markdown, language="en"):
    """Show the "### Group" titles and "- " points of the release notes in the update window."""
    parts, points = [], []

    def flush():
        if points:
            parts.append("<ul>" + "".join(f"<li>{html.escape(point, quote=False)}</li>" for point in points) + "</ul>")
            points.clear()

    for line in markdown.splitlines():
        if line.startswith("### "):
            flush()
            title = line[4:].strip()
            parts.append(f"<h3>{html.escape(WORDS[language].get(title, title), quote=False)}</h3>")
        elif line.startswith("- "):
            points.append(line[2:].strip())
    flush()
    if not any(part.startswith("<ul>") for part in parts):
        raise ValueError('Release notes need at least one "- " point')
    return "".join(parts)


def merge(existing_path, prepared_path, version, build, download_url, notes_path):
    existing = ET.parse(existing_path)
    prepared = ET.parse(prepared_path)
    channel = existing.find("channel")
    new_items = prepared.findall("./channel/item")
    if channel is None or len(new_items) != 1:
        raise ValueError("Expected an existing channel and exactly one prepared update")
    new_item = copy.deepcopy(new_items[0])
    if new_item.findtext(f"{{{SPARKLE}}}version") != build:
        raise ValueError("Prepared update has an unexpected build number")
    if new_item.findtext(f"{{{SPARKLE}}}shortVersionString") != version:
        raise ValueError("Prepared update has an unexpected version")
    enclosure = new_item.find("enclosure")
    if enclosure is None or enclosure.get("url") != download_url:
        raise ValueError("Prepared update has an unexpected download URL")
    if not enclosure.get(f"{{{SPARKLE}}}edSignature"):
        raise ValueError("Prepared update is missing its archive signature")
    for item in channel.findall("item"):
        old_build = item.findtext(f"{{{SPARKLE}}}version", "")
        if old_build.isdigit() and int(old_build) >= int(build):
            raise ValueError("The feed already has this build or a newer one")
    hardware = new_item.find(f"{{{SPARKLE}}}hardwareRequirements")
    if hardware is None:
        hardware = ET.SubElement(new_item, f"{{{SPARKLE}}}hardwareRequirements")
    hardware.text = "arm64"
    for description in new_item.findall("description"):
        new_item.remove(description)
    # Sparkle picks the description in the language of the app.
    notes = Path(notes_path)
    for language, file in (("en", notes), ("de", notes.parent / "de" / notes.name)):
        description = ET.SubElement(new_item, "description", {LANGUAGE: language})
        description.text = (notes_html(file.read_text(encoding="utf-8"), language) +
                            f"<p>{WORDS[language]['after']}</p>")
    first_item = channel.find("item")
    channel.insert(list(channel).index(first_item) if first_item is not None else len(channel), new_item)
    # Parsing discards the old signature comment. The caller must re-sign this XML.
    ET.indent(existing, space="  ")
    existing.write(prepared_path, encoding="utf-8", xml_declaration=True)


if __name__ == "__main__":
    if len(sys.argv) != 7:
        sys.exit("Usage: merge-appcast.py existing.xml prepared.xml version build download-url notes.md")
    try:
        merge(Path(sys.argv[1]), Path(sys.argv[2]), *sys.argv[3:])
    except (ValueError, OSError, ET.ParseError) as error:
        sys.exit(str(error))
