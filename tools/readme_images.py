#!/usr/bin/env python3
"""Composes the picture at the top of the README: the window of the Mac app with the phone in front of it.

    sh tools/mac_snapshots.sh build/site-shots     # first: the snapshots, the same as for tools/site_shots.py
    python3 tools/readme_images.py                 # then: docs/images/hero-light.webp and hero-dark.webp

The README shows the one that fits the light or dark appearance of the reader's system. The background is
transparent. The phone shows site/src/assets/phone-main-en.png or phone-dark-en.png, which come from
tools/phone_shots.sh.

Needs Pillow with WebP support (python3 -m pip install pillow). Writes only to docs/images.
"""
import sys

from site_shots import ASSETS, ROOT, SNAPSHOTS, save_webp  # before PIL: it says how to get Pillow if it is missing

from PIL import Image, ImageDraw, ImageFilter

IMAGES = ROOT / "docs" / "images"
CANVAS_SIZE = (2000, 1240)
OVERSAMPLING = 4  # round shapes are drawn this much larger and then scaled down, which makes their edges smooth

WINDOW_WIDTH = 1600
TITLE_BAR_HEIGHT = 46
TITLE_BAR_COLORS = {  # the bar, and the line between it and the content
    "light": ((235, 235, 235), (208, 208, 210)),
    "dark": ((56, 56, 58), (20, 20, 22)),
}
WINDOW_BUTTONS = ((255, 95, 87), (254, 188, 46), (40, 200, 64))  # close, minimize, zoom

PHONE_SCREEN_WIDTH = 392
PHONE_BEZEL = 12
PHONE_COLOR = (18, 18, 20)


def main():
    IMAGES.mkdir(parents=True, exist_ok=True)
    for appearance, phone_name in (("light", "phone-main"), ("dark", "phone-dark")):
        window = mac_window(open_picture(SNAPSHOTS / "en" / f"{appearance}-01-overview.png"), appearance)
        phone = phone_body(open_picture(ASSETS / f"{phone_name}-en.png"))
        save_webp(compose(window, phone, appearance), IMAGES / f"hero-{appearance}.webp", quality=90)


def open_picture(path):
    if not path.exists():
        sys.exit(f"MISSING: {path.relative_to(ROOT)} (the start of this script says where it comes from)")
    with Image.open(path) as picture:
        return picture.convert("RGB")


def compose(window, phone, appearance):
    """The window at the top left and the phone at the bottom right, on a transparent background."""
    canvas = Image.new("RGBA", CANVAS_SIZE)
    is_dark = appearance == "dark"  # a shadow has to be stronger to be seen on a dark page
    place(canvas, window, (70, 50), corner_radius=20,
          shadow_offset=18, shadow_blur=34, shadow_opacity=120 if is_dark else 80)
    place(canvas, phone, (canvas.width - phone.width - 60, canvas.height - phone.height - 66), corner_radius=52,
          shadow_offset=16, shadow_blur=30, shadow_opacity=140 if is_dark else 100)
    return canvas


def place(canvas, picture, position, corner_radius, shadow_offset, shadow_blur, shadow_opacity):
    """Puts a picture with round corners on the canvas, and a soft shadow a little below it."""
    left, top = position
    mask = rounded_mask(picture.size, corner_radius)
    shadow = Image.new("RGBA", canvas.size)
    shadow.paste((0, 0, 0, shadow_opacity), (left, top + shadow_offset), mask)
    canvas.alpha_composite(shadow.filter(ImageFilter.GaussianBlur(shadow_blur)))
    canvas.paste(picture, position, mask)


def rounded_mask(size, radius):
    width, height = size[0] * OVERSAMPLING, size[1] * OVERSAMPLING
    mask = Image.new("L", (width, height))
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, width - 1, height - 1), radius * OVERSAMPLING, fill=255)
    return mask.resize(size, Image.LANCZOS)


def mac_window(content, appearance):
    """A snapshot of the main window with a title bar above it, which the snapshots do not include."""
    bar_color, line_color = TITLE_BAR_COLORS[appearance]
    content = scaled_to_width(content, WINDOW_WIDTH)
    window = Image.new("RGB", (WINDOW_WIDTH, TITLE_BAR_HEIGHT + content.height))
    window.paste(title_bar(bar_color), (0, 0))
    window.paste(content, (0, TITLE_BAR_HEIGHT))
    line_y = TITLE_BAR_HEIGHT - 1
    ImageDraw.Draw(window).line((0, line_y, WINDOW_WIDTH, line_y), fill=line_color)
    return window


def title_bar(color):
    size = (WINDOW_WIDTH, TITLE_BAR_HEIGHT)
    bar = Image.new("RGB", (size[0] * OVERSAMPLING, size[1] * OVERSAMPLING), color)
    draw = ImageDraw.Draw(bar)
    radius, middle = 10 * OVERSAMPLING, bar.height // 2
    for index, button_color in enumerate(WINDOW_BUTTONS):
        center = (28 + index * 34) * OVERSAMPLING
        draw.ellipse((center - radius, middle - radius, center + radius, middle + radius), fill=button_color)
    return bar.resize(size, Image.LANCZOS)


def phone_body(screen):
    """A phone without buttons or a brand: the screen in a dark frame."""
    screen = scaled_to_width(screen, PHONE_SCREEN_WIDTH)
    body = Image.new("RGB", (screen.width + 2 * PHONE_BEZEL, screen.height + 2 * PHONE_BEZEL), PHONE_COLOR)
    body.paste(screen, (PHONE_BEZEL, PHONE_BEZEL), rounded_mask(screen.size, 40))
    return body


def scaled_to_width(picture, width):
    return picture.resize((width, round(picture.height * width / picture.width)), Image.LANCZOS)


if __name__ == "__main__":
    main()
