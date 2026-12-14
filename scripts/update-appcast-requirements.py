#!/usr/bin/env python3
"""Keep Sparkle's functional OS requirement above the compatibility launcher's minimum."""

import plistlib
import sys
from pathlib import Path
from xml.dom import minidom

SPARKLE_NAMESPACE = "http://www.andymatuschak.org/xml-namespaces/sparkle"


def update_requirements(appcast_path: Path, info_path: Path) -> None:
    with info_path.open("rb") as source:
        info = plistlib.load(source)
    required = info["PinboardShotMinimumSystemVersion"]
    build = info["CFBundleVersion"]
    document = minidom.parse(str(appcast_path))
    matches = []
    for item in document.getElementsByTagName("item"):
        versions = item.getElementsByTagNameNS(SPARKLE_NAMESPACE, "version")
        if len(versions) == 1 and versions[0].firstChild.data == build:
            matches.append(item)
    if len(matches) != 1:
        raise ValueError("Expected exactly one appcast item for the current build")
    minimums = matches[0].getElementsByTagNameNS(SPARKLE_NAMESPACE, "minimumSystemVersion")
    if len(minimums) != 1:
        raise ValueError("Expected one generated minimumSystemVersion element")
    node = minimums[0]
    while node.firstChild:
        node.removeChild(node.firstChild)
    node.appendChild(document.createTextNode(required))
    # Only feed metadata changes. The generated enclosure and its EdDSA signature stay intact.
    appcast_path.write_bytes(document.toxml(encoding="utf-8"))


if __name__ == "__main__":
    if len(sys.argv) != 3:
        raise SystemExit("Usage: update-appcast-requirements.py <appcast.xml> <Info.plist>")
    update_requirements(Path(sys.argv[1]), Path(sys.argv[2]))
