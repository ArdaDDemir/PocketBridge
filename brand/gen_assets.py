#!/usr/bin/env python3
"""Draws every PocketBridge logo and app icon from one description of the bridge mark.

    python3 brand/gen_assets.py all [DIR]            everything below
    python3 brand/gen_assets.py out                  brand/out: logos, favicons and the link preview picture
    python3 brand/gen_assets.py mac-iconset [DIR]    PNG files for the Mac app icon, in build/mac/AppIcon.iconset or DIR
    python3 brand/gen_assets.py android              the icon XML files in android/app/src/main/res

mac/build_mac.sh runs "mac-iconset" for every build. The other files are part of the repository: run "out" and
"android" after a change to a drawing and commit the result.

Needs Python 3.9 or later. PNG files also need rsvg-convert (brew install librsvg), logos with text need swift.
Writes only into the folders above.

The mark is a through-arch bridge: an arch, a deck that crosses it and thin hangers between the two, drawn as white
lines with round ends. It stands on a tile in International Orange, the paint of the Golden Gate Bridge, that gets a
little darker from top to bottom. There is no gloss and no shadow under the mark, on purpose.
"""
import json
import math
import os
import shutil
import subprocess
import sys
from dataclasses import dataclass
from functools import lru_cache
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
BRAND_OUT = ROOT / "brand" / "out"
FONT = ROOT / "brand" / "fonts" / "HankenGrotesk.ttf"
TEXT_OUTLINER = ROOT / "brand" / "outline_text.swift"
MAC_ICONSET = ROOT / "build" / "mac" / "AppIcon.iconset"
ANDROID_RES = ROOT / "android" / "app" / "src" / "main" / "res"

# Top and bottom of the tile. The Mac app repeats them behind the phone symbol on its overview page, and the flat orange
# of the website (--brand in site/src/style.css) lies between them.
ORANGE_TOP = "#FF6B2E"
ORANGE_BOTTOM = "#E9480F"
INK = "#141416"
WHITE = "#FFFFFF"

# The empty share on each side of a Mac app icon. Its shadow falls there.
MAC_ICON_MARGIN = 0.098


# The mark. It is drawn in an area of 100 x 100, and its arch is a half circle around the middle of the deck.

MIDDLE_X = 50.0
DECK_Y = 60.0
HANGER_WIDTH = 2.3


@dataclass(frozen=True)
class Mark:
    """The bridge as a set of lines. SVG and Android understand the same path data."""
    arch_width: float = 9.6  # line width of the arch and its legs
    deck_width: float = 8.2  # line width of the deck
    radius: float = 27.5     # of the arch
    leg: float = 15.0        # how far the arch continues below the deck
    overhang: float = 7.5    # how far the deck continues beyond the arch, on both sides
    has_hangers: bool = True

    def lines(self):
        """All lines as pairs of path data and line width."""
        left, right, foot = MIDDLE_X - self.radius, MIDDLE_X + self.radius, DECK_Y + self.leg
        arch = (f"M{left:g},{foot:g} L{left:g},{DECK_Y:g} "
                f"A{self.radius:g},{self.radius:g} 0 0 1 {right:g},{DECK_Y:g} L{right:g},{foot:g}")
        deck = f"M{left - self.overhang:g},{DECK_Y:g} L{right + self.overhang:g},{DECK_Y:g}"
        lines = [(arch, self.arch_width), (deck, self.deck_width)]
        return lines + self.hangers() if self.has_hangers else lines

    def hangers(self):
        """Five vertical lines from the inner edge of the arch to the upper edge of the deck."""
        inner_radius = self.radius - self.arch_width / 2
        hangers = []
        for position in (-0.78, -0.42, 0.0, 0.42, 0.78):  # 0 is the middle, 1 would be the inner edge of the arch
            offset = inner_radius * position
            # The line stops just before the arch and the deck; its round ends close the gap.
            top = DECK_Y - math.sqrt(inner_radius ** 2 - offset ** 2) + HANGER_WIDTH * 0.35
            bottom = DECK_Y - self.deck_width / 2 - 0.3
            hangers.append((f"M{MIDDLE_X + offset:.2f},{top:.2f} L{MIDDLE_X + offset:.2f},{bottom:.2f}", HANGER_WIDTH))
        return hangers

    def bounds(self):
        """Left, top, right and bottom edge, including the width of the lines."""
        half_deck = self.radius + self.overhang + self.deck_width / 2
        return (MIDDLE_X - half_deck, DECK_Y - self.radius - self.arch_width / 2,
                MIDDLE_X + half_deck, DECK_Y + self.leg + self.arch_width / 2)

    def placement(self, center, width):
        """Scale and translation that give the mark this width and put its middle at (center, center)."""
        left, top, right, bottom = self.bounds()
        scale = width / (right - left)
        return scale, center - (left + right) / 2 * scale, center - (top + bottom) / 2 * scale


FULL_MARK = Mark()
PLAIN_MARK = Mark(has_hangers=False)
MEDIUM_MARK = Mark(arch_width=11.4, deck_width=9.6, radius=27.2, leg=13.5, overhang=7.0, has_hangers=False)
SMALL_MARK = Mark(arch_width=13.0, deck_width=11.0, radius=27.0, leg=12.0, overhang=6.0, has_hangers=False)


def mark_for_tile(size):
    """The smaller the tile, the fewer details and the thicker the lines."""
    if size < 40:
        return SMALL_MARK
    if size < 88:
        return MEDIUM_MARK
    return FULL_MARK


# SVG

def svg_document(width, height, content):
    return (f'<svg xmlns="http://www.w3.org/2000/svg" width="{width:g}" height="{height:g}" '
            f'viewBox="0 0 {width:g} {height:g}">\n{content}\n</svg>\n')


def svg_lines(mark, color):
    return "\n".join(
        f'<path d="{path}" fill="none" stroke="{color}" stroke-width="{width:g}" stroke-linecap="round" '
        'stroke-linejoin="round"/>' for path, width in mark.lines())


def mark_svg():
    """The mark alone. It takes the color of the text around it."""
    left, top, right, bottom = FULL_MARK.bounds()
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="{left:g} {top:g} {right - left:g} {bottom - top:g}" '
            f'fill="none">\n{svg_lines(FULL_MARK, "currentColor")}\n</svg>\n')


def squircle(size, margin):
    """Path data for the outline of a Mac app icon: a superellipse with the exponent 5.

    `margin` is the share of the size that stays empty on each side.
    """
    radius = size / 2 * (1 - 2 * margin)
    center = size * margin + radius
    points = []
    for step in range(360):
        angle = 2 * math.pi * step / 360
        x, y = (center + radius * math.copysign(abs(value) ** (2 / 5), value)
                for value in (math.cos(angle), math.sin(angle)))
        points.append(f"{x:.2f},{y:.2f}")
    return "M" + "L".join(points) + "Z"


def tile(size, margin=MAC_ICON_MARGIN, has_shadow=False, id_prefix=""):
    """The app icon as the content of an <svg>: the mark on a tile with the shape of a Mac app icon.

    `id_prefix` keeps the ids of this drawing apart from those of another one in the same document.
    """
    definitions = tile_gradient(f"{id_prefix}bg")
    filter_attribute = ""
    if has_shadow:  # soft and short, as in Apple's template for app icons
        definitions += (f'<filter id="{id_prefix}sh" x="-20%" y="-20%" width="140%" height="150%">'
                        f'<feDropShadow dx="0" dy="{size * 0.0105:.2f}" stdDeviation="{size * 0.0125:.2f}" '
                        'flood-color="#000" flood-opacity="0.22"/></filter>')
        filter_attribute = f'filter="url(#{id_prefix}sh)" '
    shape = f'<path {filter_attribute}d="{squircle(size, margin)}" fill="url(#{id_prefix}bg)"/>'
    return mark_on(shape, definitions, size, mark_width=size * (1 - 2 * margin) * 0.56)


def square_tile(size):
    """The app icon without rounded corners and margin, for iPhones and iPads: they cut the corners themselves."""
    shape = f'<rect width="{size:g}" height="{size:g}" fill="url(#bg)"/>'
    return mark_on(shape, tile_gradient("bg"), size, mark_width=size * 0.5)


def tile_gradient(gradient_id):
    return (f'<linearGradient id="{gradient_id}" x1="0" y1="0" x2="0" y2="1">'
            f'<stop offset="0" stop-color="{ORANGE_TOP}"/><stop offset="1" stop-color="{ORANGE_BOTTOM}"/>'
            '</linearGradient>')


def mark_on(shape, definitions, size, mark_width):
    """A background shape of the given size with the white mark in its middle."""
    mark = mark_for_tile(size)
    scale, x, y = mark.placement(size / 2, mark_width)
    return f'''<defs>
{definitions}
</defs>
{shape}
<g transform="translate({x:.3f},{y:.3f}) scale({scale:.5f})">
{svg_lines(mark, WHITE)}
</g>'''


def icon_svg(size, margin=MAC_ICON_MARGIN, has_shadow=False):
    return svg_document(size, size, tile(size, margin, has_shadow))


# Text and logos

@lru_cache(maxsize=None)
def outline(text, weight, size, tracking):
    """A text as path data ("d"), with its width ("advance") and the height of its capitals ("capHeight")."""
    command = ["swift", TEXT_OUTLINER, FONT, text, str(weight), str(size), str(tracking)]
    return json.loads(subprocess.run(command, check=True, stdout=subprocess.PIPE, text=True).stdout)


def logo(text_color, tile_size, cap_height):
    """The tile with the name of the app next to it. Returns the content of an <svg> and its width."""
    name, weight, tracking = "PocketBridge", 600, -0.024
    cap_height_per_size = outline(name, weight, 100.0, tracking)["capHeight"] / 100.0
    word = outline(name, weight, cap_height / cap_height_per_size, tracking)
    word_x = tile_size + tile_size * 0.30
    baseline = (tile_size + cap_height) / 2  # the capitals are centered on the tile
    content = f'''{tile(tile_size, id_prefix="lk")}
<g transform="translate({word_x:.2f},{baseline:.2f})"><path d="{word["d"]}" fill="{text_color}"/></g>'''
    return content, round(word_x + word["advance"], 1)


def logo_svg(text_color):
    content, width = logo(text_color, tile_size=96, cap_height=36)
    return svg_document(width, 96, content)


def link_preview_svg():
    """What messengers and social networks show for a link to the website. No slogan: all languages share it."""
    width, height = 1200, 630
    logo_content, logo_width = logo(INK, tile_size=168, cap_height=60)
    systems = outline("Android  ·  macOS", 500, 40, 0.0)
    return svg_document(width, height, f'''<rect width="{width}" height="{height}" fill="#F5F5F7"/>
<g transform="translate({(width - logo_width) / 2:.1f},186)">{logo_content}</g>
<g transform="translate({(width - systems["advance"]) / 2:.1f},440)"><path d="{systems["d"]}" fill="#6E6E73"/></g>''')


# Android XML

ANDROID_HEADER = '''<?xml version="1.0" encoding="utf-8"?>
<!-- Generated by brand/gen_assets.py. Do not edit. -->
'''
ANDROID_NAMESPACE = 'xmlns:android="http://schemas.android.com/apk/res/android"'


def android_drawable(mark, size, mark_width, color=WHITE):
    """A vector drawable of size x size dp with the mark in its middle."""
    scale, x, y = mark.placement(size / 2, mark_width)
    position = f'android:translateX="{x:.3f}" android:translateY="{y:.3f}"'
    lines = "".join(
        f'        <path android:pathData="{path}" android:strokeColor="{color}" android:strokeWidth="{width:g}"'
        ' android:strokeLineCap="round" android:strokeLineJoin="round"/>\n' for path, width in mark.lines())
    return f'''{ANDROID_HEADER}<vector {ANDROID_NAMESPACE}
    android:width="{size}dp" android:height="{size}dp"
    android:viewportWidth="{size}" android:viewportHeight="{size}">
    <group {position} android:scaleX="{scale:.5f}" android:scaleY="{scale:.5f}">
{lines}    </group>
</vector>
'''


def android_icon_background():
    colors = f'android:startColor="{ORANGE_TOP}" android:endColor="{ORANGE_BOTTOM}"'
    return f'''{ANDROID_HEADER}<shape {ANDROID_NAMESPACE} android:shape="rectangle">
    <gradient android:angle="270" {colors} android:type="linear" />
</shape>
'''


def android_adaptive_icon():
    """Puts the layers of the app icon together."""
    return f'''{ANDROID_HEADER}<adaptive-icon {ANDROID_NAMESPACE}>
    <background android:drawable="@drawable/ic_launcher_background" />
    <foreground android:drawable="@drawable/ic_launcher_foreground" />
    <monochrome android:drawable="@drawable/ic_launcher_monochrome" />
</adaptive-icon>
'''


# Files

def generate_brand_out():
    print("== brand/out")
    write_text(BRAND_OUT / "mark.svg", mark_svg())
    write_text(BRAND_OUT / "icon.svg", icon_svg(512))  # for the header of the website, without a shadow
    write_text(BRAND_OUT / "logo-on-light.svg", logo_svg(INK))
    write_text(BRAND_OUT / "logo-on-dark.svg", logo_svg(WHITE))
    for size in (256, 512, 1024):
        write_png(BRAND_OUT / f"icon-{size}.png", icon_svg(size, has_shadow=True))
    # Favicons are tiny: the tile fills the whole picture.
    write_text(BRAND_OUT / "favicon.svg", icon_svg(64, margin=0))
    for size in (16, 32, 48):
        write_png(BRAND_OUT / f"favicon-{size}.png", icon_svg(size, margin=0))
    write_png(BRAND_OUT / "apple-touch-icon.png", svg_document(180, 180, square_tile(180)))
    write_png(BRAND_OUT / "og-image.png", link_preview_svg())


def generate_mac_iconset(folder):
    """The sizes and names that `iconutil` expects. @2x files have twice as many pixels."""
    folder.mkdir(parents=True, exist_ok=True)
    print(f"== Mac icon set -> {relative_to_root(folder)}")
    for size in (16, 32, 128, 256, 512):
        render_png(folder / f"icon_{size}x{size}.png", icon_svg(size, has_shadow=True))
        render_png(folder / f"icon_{size}x{size}@2x.png", icon_svg(size * 2, has_shadow=True))


def generate_android():
    print(f"== Android icons -> {relative_to_root(ANDROID_RES)}")
    drawable = ANDROID_RES / "drawable"
    # The app icon. Launchers cut their own shape out of 108 dp, but never into the circle of 66 dp in the middle.
    write_text(drawable / "ic_launcher_foreground.xml", android_drawable(FULL_MARK, 108, mark_width=54))
    # For themed icons (Android 13 and later). The system replaces the color.
    write_text(drawable / "ic_launcher_monochrome.xml", android_drawable(PLAIN_MARK, 108, 54, color="#FF000000"))
    write_text(drawable / "ic_launcher_background.xml", android_icon_background())
    write_text(ANDROID_RES / "mipmap-anydpi-v26" / "ic_launcher.xml", android_adaptive_icon())
    # For notifications and the tile in the quick settings. Android only looks at the shape and colors it itself.
    write_text(drawable / "ic_stat_pocketbridge.xml", android_drawable(PLAIN_MARK, 24, mark_width=19))


def write_text(path, text):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text, encoding="utf-8")
    print("  ", relative_to_root(path))


def write_png(path, svg):
    path.parent.mkdir(parents=True, exist_ok=True)
    render_png(path, svg)
    print("  ", relative_to_root(path))


def render_png(path, svg):
    subprocess.run([rsvg_convert(), "-o", path, "-"], input=svg.encode("utf-8"), check=True)


def rsvg_convert():
    """The tool that turns SVG into PNG: from PATH, or from Homebrew, which is not on PATH in every shell."""
    for place in ("rsvg-convert", "/opt/homebrew/bin/rsvg-convert", "/usr/local/bin/rsvg-convert"):
        tool = shutil.which(place)
        if tool:
            return tool
    sys.exit("rsvg-convert is missing. It draws the PNG files. Install it with: brew install librsvg")


def relative_to_root(path):
    return os.path.relpath(path, ROOT)  # unlike Path.relative_to(), this also works for a folder outside


def main():
    mode = sys.argv[1] if len(sys.argv) > 1 else "all"
    folder = sys.argv[2] if len(sys.argv) > 2 else ""
    if mode not in ("all", "out", "mac-iconset", "android"):
        sys.exit(__doc__)
    if mode in ("all", "out"):
        generate_brand_out()
    if mode in ("all", "mac-iconset"):
        generate_mac_iconset(Path(folder) if folder else MAC_ICONSET)
    if mode in ("all", "android"):
        generate_android()


if __name__ == "__main__":
    main()
