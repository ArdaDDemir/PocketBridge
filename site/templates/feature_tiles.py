"""The tiles in the features section of the home page: a title, a text and something to look at.

A tile in the content file names either an "image", a screenshot of the app, or a "kind". The kinds are listed in
ILLUSTRATIONS. Most of them are drawn in HTML, so that their texts are translated and stay sharp at any size.
"""
from .components import icon, picture, window_bar


def feature_tile(edition, tile):
    kind = tile.get("kind")
    if kind:
        illustrate = ILLUSTRATIONS.get(kind)  # a kind that is not in the table shows only its text
        illustration = illustrate(edition, tile) if illustrate else ""
    else:
        illustration = screenshot(edition, tile)
    return (f'<article class="tile span-{tile.get("span", 1)} kind-{kind or "img"}">'
            f'<div class="tile-copy"><h3>{edition.text(tile["title"])}</h3><p>{edition.text(tile["text"])}</p></div>'
            f'{illustration}</article>')


def screenshot(edition, tile):
    """A part of the Mac app. style.css crops the tall ones at the bottom, so that the tiles of a row line up."""
    is_tall = tile.get("span", 1) == 2 or tile["image"] == "calls"
    classes = "tile-media img tall" if is_tall else "tile-media img"
    return f'<div class="{classes}">{picture(edition, "shot-" + tile["image"], tile["alt"])}</div>'


def verification_code(edition, tile):
    """A text message, and below it the banner with the code that PocketBridge found in it."""
    text = edition.text
    sender, message = text(tile["otp_from"]), text(tile["otp_sms"])
    label, code = text(tile["otp_label"]), text(tile["otp_code"])
    return (
        '<div class="tile-media otp-flow">'
        f'<div class="sms" role="img" aria-label="{sender}: {message}">{icon("message", "bubble")}'
        f'<span class="sms-text"><span class="sms-top">{sender}</span><span class="sms-body">{message}</span></span>'
        f'</div>{icon("arrow-down", "down")}'
        f'<div class="otp" role="img" aria-label="{label}: {code}">{icon("key")}'
        f'<div class="otp-text"><span class="otp-label">{label}</span><strong class="otp-code">{code}</strong></div>'
        f'<span class="otp-btn">{text(tile["otp_copy"])}</span></div></div>'
    )


def incoming_call(edition, tile):
    """The banner for an incoming call."""
    text = edition.text
    label, name = text(tile["call_label"]), text(tile["call_name"])
    return (
        f'<div class="tile-media"><div class="callb" role="img" aria-label="{label}: {name}">{icon("phone")}'
        f'<div class="call-text"><span class="call-label">{label}</span><strong class="call-name">{name}</strong>'
        f'<span class="call-num">{text(tile["call_number"])}</span></div>'
        f'<span class="call-btns"><span class="call-btn yes">{text(tile["call_answer"])}</span>'
        f'<span class="call-btn no">{text(tile["call_reject"])}</span></span></div></div>'
    )


def shared_clipboard(edition, tile):
    """Command-C on the Mac, and the button that Android shows for pasting on the phone."""
    text = edition.text
    mac, phone = text(tile["clip_mac"]), text(tile["clip_phone"])
    copy, paste = text(tile["clip_copy"]), text(tile["clip_paste"])
    return (
        f'<div class="tile-media"><div class="clip" role="img" aria-label="{copy} {mac} → {paste} {phone}">'
        '<div class="clip-side"><span class="keys"><kbd>⌘</kbd><kbd>C</kbd></span>'
        f'<span class="clip-dev">{mac}</span></div>{icon("arrow", "clip-arrow")}'
        f'<div class="clip-side"><span class="keys"><kbd class="word">{paste}</kbd></span>'
        f'<span class="clip-dev">{phone}</span></div></div></div>'
    )


def mirrored_phone(edition, tile):
    """The phone's screen in a Mac window."""
    title_bar = window_bar(edition, tile["mirror_title"], is_small=True)
    return (f'<div class="tile-media"><div class="mini-window">{title_bar}<div class="mini-body">'
            f'<div class="mini-screen">{picture(edition, "phone")}</div></div></div></div>')


def menu_bar_panel(edition, tile):
    return f'<div class="tile-media popover">{picture(edition, "shot-popover", tile["alt"])}</div>'


def dark_mode(edition, tile):
    """Always the dark screenshot, whatever the visitor's system uses. That is why this is not a picture()."""
    file_name = edition.screenshot("shot-hero-dark")
    if not file_name:
        return ""
    return (f'<div class="tile-media dark-shot">{window_bar(edition, "PocketBridge", is_small=True)}'
            f'<img src="{edition.root}assets/{file_name}" alt="{edition.text(tile["alt"])}" loading="lazy" '
            'decoding="async"></div>')


ILLUSTRATIONS = {
    "otp": verification_code,
    "call": incoming_call,
    "clipboard": shared_clipboard,
    "mirror": mirrored_phone,
    "popover": menu_bar_panel,
    "dark": dark_mode,
}
