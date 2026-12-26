#!/usr/bin/env python3
"""Makes the screenshots of the website: cuts them out of the snapshots of the Mac app, converts those of the phone
app, and writes all of them to site/src/assets as WebP.

    sh tools/mac_snapshots.sh build/site-shots     # first: the snapshots, in all three languages
    python3 tools/site_shots.py                    # then: site/src/assets/<name>-<language>.webp

A name with "-dark" is the version for visitors whose system uses the dark appearance. The phone screenshots come
from tools/phone_shots.sh and lie in site/src/assets as PNG files.

tools/readme_images.py makes the picture at the top of the README from the same snapshots.

Needs Pillow with WebP support (python3 -m pip install pillow). Writes only to site/src/assets.
"""
import sys
from importlib.util import find_spec
from pathlib import Path
# Without this check, a missing Pillow would end in a traceback.
if not find_spec("PIL"):
    sys.exit("Pillow is missing. Install it with: python3 -m pip install pillow")

from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
SNAPSHOTS = ROOT / "build" / "site-shots"
ASSETS = ROOT / "site" / "src" / "assets"
LANGUAGES = ("en", "tr", "de")

WHOLE = "whole"

# Each screenshot of the Mac app: its name, the snapshot it comes from, and the part to cut out as (left, top, right,
# bottom) in pixels. The main window has 1920 x 1240 pixels, two for each point.
CROPS = [
    # The window at the top of the page. The website puts banners for a call and a verification code between the
    # toolbar and the area below it.
    ("shot-hero-bar", "01-overview", (0, 0, 1920, 90)),
    ("shot-hero-main", "01-overview", (0, 90, 1920, 1240)),
    # The feature tiles. Most of them leave out the toolbar and the sidebar.
    ("shot-notifications", "03-notifications", (372, 100, 1920, 1160)),
    ("shot-messages", "02-messages", (372, 90, 1920, 1240)),
    ("shot-calls", "04-calls", (372, 190, 1020, 1240)),
    ("shot-files", "06-transfer", (372, 560, 1200, 1010)),
    ("shot-popover", "13-Popover", WHOLE),
]


def main():
    is_complete = True
    for language in LANGUAGES:
        for source, name, part in mac_screenshots(language) + phone_screenshots(language):
            if not source.exists():
                print("MISSING:", source.relative_to(ROOT))
                is_complete = False
                continue
            with Image.open(source) as picture:
                save_webp(cut_out(picture.convert("RGB"), part), ASSETS / f"{name}-{language}.webp")
    if not is_complete:
        sys.exit("Some sources are missing. The snapshots of the Mac app come from: "
                 "sh tools/mac_snapshots.sh build/site-shots\nThe screenshots of the phone app come from: "
                 "sh tools/phone_shots.sh")


def mac_screenshots(language):
    """The screenshots of the Mac app as (source, name, part)."""
    folder = SNAPSHOTS / language
    screenshots = []
    for name, snapshot, part in CROPS:
        screenshots.append((folder / f"light-{snapshot}.png", name, part))
        screenshots.append((folder / f"dark-{snapshot}.png", f"{name}-dark", part))
    # The tile about the dark appearance shows the dark window to every visitor.
    screenshots.append((folder / "dark-01-overview.png", "shot-hero-dark", WHOLE))
    return screenshots


def phone_screenshots(language):
    """The screenshots of the phone app as (source, name, part)."""
    screenshots = [(ASSETS / f"phone-main-{language}.png", "phone", WHOLE)]
    dark = ASSETS / f"phone-dark-{language}.png"
    if dark.exists():  # not required: without it the website shows the light one to everybody
        screenshots.append((dark, "phone-dark", WHOLE))
    return screenshots


def cut_out(picture, part):
    return picture if part == WHOLE else picture.crop(part)


def save_webp(picture, path, quality=88):
    picture.save(path, "WEBP", quality=quality, method=6)  # method 6: slowest, but the smallest file
    print(f"   {path.relative_to(ROOT)}  ({picture.width}x{picture.height}, {path.stat().st_size // 1024} KB)")


if __name__ == "__main__":
    main()
