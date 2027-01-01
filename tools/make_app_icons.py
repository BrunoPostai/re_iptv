"""Renders the platform icon sets from the branding mark.

The mark is drawn on a full-bleed square plate, because iOS and Android mask an
icon to their own shape: a rounded plate inside a rounded mask shows the canvas
at the corners and rounds twice. Windows does not mask, so its icon is rounded
here, and each of its sizes is drawn separately with the mark larger in the
small ones.

Icons are flattened to RGB for iOS because the App Store rejects an alpha
channel.

Android 8 and later gets an adaptive icon: a background and a foreground that the
launcher masks to its own shape and may slide against each other. Older versions
draw a bitmap as it is, so theirs has its corners rounded here.

Usage:
    python tools/make_app_icons.py
"""

from __future__ import annotations

import io
import json
import os
import struct
import sys

from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from make_branding import (  # noqa: E402  (path set up above)
    MARK,
    PLATE,
    draw_icon,
    mark_mask,
    plate_mask,
)

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
APPICON = os.path.join(
    ROOT, "app", "ios", "Runner", "Assets.xcassets", "AppIcon.appiconset"
)
CATALOGUE = os.path.join(APPICON, "Contents.json")
WINDOWS_ICO = os.path.join(ROOT, "app", "windows", "runner", "resources", "app_icon.ico")

MASTER = 1024

# Windows asks for these from the shell, the taskbar and Explorer's own zoom
# levels; 256 is the largest an .ico can describe.
WINDOWS_SIZES = (256, 128, 64, 48, 40, 32, 24, 20, 16)

ANDROID_RES = os.path.join(ROOT, "app", "android", "app", "src", "main", "res")
ANDROID_DENSITIES = {"mdpi": 1, "hdpi": 1.5, "xhdpi": 2, "xxhdpi": 3, "xxxhdpi": 4}
# In dp. An adaptive layer is 108 square, of which the launcher shows the middle
# 72; the rest is there to be slid into view.
ANDROID_LEGACY = 48
ANDROID_LAYER = 108
ANDROID_VISIBLE = 72
# How much of the visible part the mark fills, next to its size on the plate. Any
# larger and a round launcher mask comes close to the foot of the letter.
ANDROID_MARK_SCALE = 1.1


def rounded_icon(size):
    """The whole icon with rounded corners, for platforms that do not mask."""
    image = draw_icon(size).convert("RGBA")
    image.putalpha(plate_mask(size))
    return image


def catalogue_images():
    with open(CATALOGUE, encoding="utf-8") as handle:
        catalogue = json.load(handle)
    for image in catalogue["images"]:
        points = float(image["size"].split("x")[0])
        scale = int(image["scale"].rstrip("x"))
        yield image["filename"], int(round(points * scale))


def write_ios_icons():
    master = draw_icon(MASTER)
    written = 0
    for filename, pixels in catalogue_images():
        icon = master if pixels == MASTER else master.resize((pixels, pixels), Image.LANCZOS)
        icon.save(os.path.join(APPICON, filename), "PNG")
        written += 1
    return written


def _single_size_ico(image, size):
    buffer = io.BytesIO()
    image.save(buffer, format="ICO", sizes=[(size, size)])
    return buffer.getvalue()


def write_windows_ico():
    """A real multi-size icon: each size is drawn, not one image shrunk.

    Pillow writes one image to an .ico, so each size is written as its own
    one-entry icon and the entries are stitched back together - which keeps
    Pillow's BMP encoding for the small sizes, as Explorer expects.
    """
    blobs = [
        _single_size_ico(rounded_icon(size), size)
        for size in WINDOWS_SIZES
    ]

    header = struct.pack("<HHH", 0, 1, len(blobs))
    entries = b""
    payload = b""
    offset = 6 + 16 * len(blobs)
    for blob in blobs:
        width, height, colours, reserved, planes, bits, length, start = struct.unpack_from(
            "<BBBBHHII", blob, 6
        )
        entries += struct.pack(
            "<BBBBHHII", width, height, colours, reserved, planes, bits, length, offset + len(payload)
        )
        payload += blob[start : start + length]

    with open(WINDOWS_ICO, "wb") as handle:
        handle.write(header + entries + payload)


def _android_foreground(layer, visible):
    """The mark alone on transparent, centred in the part the launcher shows."""
    image = Image.new("RGBA", (layer, layer), MARK + (0,))
    image.putalpha(mark_mask(layer, ANDROID_MARK_SCALE * visible / layer))
    return image


def write_android_icons():
    for density, scale in ANDROID_DENSITIES.items():
        folder = os.path.join(ANDROID_RES, f"mipmap-{density}")
        layer, visible = int(ANDROID_LAYER * scale), int(ANDROID_VISIBLE * scale)
        for name, image in (
            ("ic_launcher", rounded_icon(int(ANDROID_LEGACY * scale))),
            ("ic_launcher_background", Image.new("RGB", (layer, layer), PLATE)),
            ("ic_launcher_foreground", _android_foreground(layer, visible)),
        ):
            image.save(os.path.join(folder, f"{name}.png"), "PNG", optimize=True)
    return 3 * len(ANDROID_DENSITIES)


def main():
    if not os.path.isdir(APPICON):
        raise SystemExit(
            f"no asset catalogue at {APPICON} - is this the app's repository root?"
        )

    print(f"wrote {write_ios_icons()} icons into {APPICON}")
    write_windows_ico()
    print("wrote", WINDOWS_ICO)
    print(f"wrote {write_android_icons()} icons into {ANDROID_RES}")


if __name__ == "__main__":
    main()
