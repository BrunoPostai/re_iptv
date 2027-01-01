"""Renders the platform icon sets from the branding mark.

Two things stop the mark from being used as-is. It is a rounded plate drawn for
use *inside* the app, on top of the app's own background: an app icon is masked
by the OS, so a rounded plate ends up with the canvas showing at the corners and
drawn twice. And its word mark is only legible down to about 32 px, below which
it is three gold smudges in the taskbar.

So the plate is drawn full bleed - square corners, no rim - and the OS does the
rounding, while the Windows icon drops the word mark at its small sizes. iOS
goes down only to 40 px across the catalogue and keeps it everywhere.

Icons are flattened to RGB for iOS because the App Store rejects an alpha
channel.

Android 8 and later gets an adaptive icon: a background and a foreground that the
launcher masks to its own shape and may slide against each other. It carries the
play mark alone, because the launcher writes the app's name underneath and a
circular mask leaves no room for a word mark. Older versions draw a bitmap as it
is, so theirs has its corners rounded here.

Usage:
    python tools/make_app_icons.py
"""

from __future__ import annotations

import io
import json
import os
import struct
import sys

from PIL import Image, ImageDraw

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from make_branding import make_logo, play_triangle  # noqa: E402  (path set up above)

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
WINDOWS_WORDMARK_FROM = 48

ANDROID_RES = os.path.join(ROOT, "app", "android", "app", "src", "main", "res")
ANDROID_DENSITIES = {"mdpi": 1, "hdpi": 1.5, "xhdpi": 2, "xxhdpi": 3, "xxxhdpi": 4}
# In dp. An adaptive layer is 108 square, of which the launcher shows the middle
# 72; the rest is there to be slid into view.
ANDROID_LEGACY = 48
ANDROID_LAYER = 108
ANDROID_VISIBLE = 72
# Pillow draws shapes without antialiasing, so they are drawn large and reduced.
SUPERSAMPLE = 4


def render(size, wordmark=True, play=True):
    """One square icon, drawn rather than resampled, so edges stay crisp."""
    master_path = os.path.join(APPICON, f".{size}-{int(wordmark)}.png")
    make_logo(master_path, size, full_bleed=True, wordmark=wordmark, play=play)
    with Image.open(master_path) as image:
        image.load()
        rendered = image.convert("RGB")
    os.remove(master_path)
    return rendered


def catalogue_images():
    with open(CATALOGUE, encoding="utf-8") as handle:
        catalogue = json.load(handle)
    for image in catalogue["images"]:
        points = float(image["size"].split("x")[0])
        scale = int(image["scale"].rstrip("x"))
        yield image["filename"], int(round(points * scale))


def write_ios_icons():
    master = render(MASTER)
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
        _single_size_ico(render(size, wordmark=size >= WINDOWS_WORDMARK_FROM), size)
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


def _android_background(layer, visible):
    """The plate's gradient across the visible part, its edge colours beyond."""
    plate = render(visible, wordmark=False, play=False)
    margin = (layer - visible) // 2
    row = Image.new("RGB", (layer, 1), plate.getpixel((0, 0)))
    row.paste(plate.getpixel((visible - 1, 0)), (margin + visible, 0, layer, 1))
    row.paste(plate.crop((0, 0, visible, 1)), (margin, 0))
    return row.resize((layer, layer), Image.NEAREST)


def _android_foreground(layer, visible):
    """The play mark alone, white on transparent."""
    big = layer * SUPERSAMPLE
    margin = (layer - visible) / 2 * SUPERSAMPLE
    mask = Image.new("L", (big, big), 0)
    points = play_triangle(visible * SUPERSAMPLE, wordmark=False)
    ImageDraw.Draw(mask).polygon([(x + margin, y + margin) for x, y in points], fill=255)
    image = Image.new("RGBA", (layer, layer), (255, 255, 255, 0))
    image.putalpha(mask.resize((layer, layer), Image.LANCZOS))
    return image


def _android_legacy(size):
    """The whole icon with rounded corners, for launchers that do not mask."""
    big = size * SUPERSAMPLE
    mask = Image.new("L", (big, big), 0)
    ImageDraw.Draw(mask).rounded_rectangle(
        [0, 0, big - 1, big - 1], radius=int(big * 0.22), fill=255
    )
    image = render(big, wordmark=False).convert("RGBA")
    image.putalpha(mask)
    return image.resize((size, size), Image.LANCZOS)


def write_android_icons():
    for density, scale in ANDROID_DENSITIES.items():
        folder = os.path.join(ANDROID_RES, f"mipmap-{density}")
        layer, visible = int(ANDROID_LAYER * scale), int(ANDROID_VISIBLE * scale)
        for name, image in (
            ("ic_launcher", _android_legacy(int(ANDROID_LEGACY * scale))),
            ("ic_launcher_background", _android_background(layer, visible)),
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
