#!/usr/bin/env python3
"""Merge a prepared release into the existing feed; signing is a separate step."""
import copy
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

SPARKLE = "http://www.andymatuschak.org/xml-namespaces/sparkle"
ET.register_namespace("sparkle", SPARKLE)


def merge(existing_path, prepared_path, version, build, download_url):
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
    description = new_item.find("description")
    if description is None:
        description = ET.SubElement(new_item, "description")
    description.text = (
        "<p>Developer ID signed, Apple-notarized release with a stapled ticket. "
        "Also available through the-shoemaker/tap/dynamite on Homebrew.</p>"
        "<p>When upgrading from an older locally signed build, macOS may ask you to "
        "grant Accessibility and other permissions again. Settings are preserved.</p>"
    )
    first_item = channel.find("item")
    channel.insert(list(channel).index(first_item) if first_item is not None else len(channel), new_item)
    # Parsing discards the old signature comment. The caller must re-sign this XML.
    ET.indent(existing, space="  ")
    existing.write(prepared_path, encoding="utf-8", xml_declaration=True)


if __name__ == "__main__":
    if len(sys.argv) != 6:
        sys.exit("Usage: merge-appcast.py existing.xml prepared.xml version build download-url")
    try:
        merge(Path(sys.argv[1]), Path(sys.argv[2]), *sys.argv[3:])
    except (ValueError, ET.ParseError) as error:
        sys.exit(str(error))
