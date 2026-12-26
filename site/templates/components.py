"""Small pieces of HTML that several parts of the website share."""
import struct

from .edition import SCREENSHOTS

# Outlines on a 24 x 24 grid. style.css sets color and line width.
ICONS = {
    "chevron": "M9 5l7 7-7 7",
    "down": "M5 9l7 7 7-7",
    "download": "M12 4v11M12 15l-4.5-4.5M12 15l4.5-4.5M5 19.5h14",
    "check": "M4.5 12.5l5 5L19.5 7",
    "key": "M8 15a5 5 0 1 0 0-10 5 5 0 0 0 0 10zM12 10h9.5M18 10v3.5M14.5 10v2.5",
    "phone": ("M19.2 21.4A13.1 13.1 0 0 1 2.6 4.8L4.8 2.6A1.9 1.9 0 0 1 7.4 2.6L9.2 4.4A1.9 1.9 0 0 1 9.2 7L7 9.2"
              "A16.2 16.2 0 0 0 14.8 17L17 14.8A1.9 1.9 0 0 1 19.6 14.8L21.4 16.6A1.9 1.9 0 0 1 21.4 19.2z"),
    "arrow": "M4 12h16M13 5l7 7-7 7",
    "arrow-left": "M20 12H4M11 5l-7 7 7 7",
    "info": "M12 3a9 9 0 1 0 0 18 9 9 0 0 0 0-18zM12 11v6M12 7.5h.01",
    "close": "M6 6l12 12M18 6L6 18",
    "message": "M4 6a2 2 0 0 1 2-2h12a2 2 0 0 1 2 2v9a2 2 0 0 1-2 2H9l-5 4z",
    "arrow-down": "M12 4v14M12 18l-5-5M12 18l5-5",
}


def icon_sprite():
    """All icons as one invisible SVG at the top of the page; icon() refers to its parts."""
    symbols = "".join(f'<symbol id="i-{name}" viewBox="0 0 24 24"><path d="{outline}"/></symbol>'
                      for name, outline in ICONS.items())
    return f'<svg xmlns="http://www.w3.org/2000/svg" style="display:none" aria-hidden="true">{symbols}</svg>'


def icon(name, css_class=""):
    classes = f"icon {css_class}" if css_class else "icon"
    return f'<svg class="{classes}" aria-hidden="true"><use href="#i-{name}"/></svg>'


def picture(edition, name, alt="", is_above_the_fold=False):
    """A screenshot that follows the light or dark appearance of the visitor's system.

    The dark version has "-dark" in its name. <picture> makes the browser load only the one that matches.
    Pictures above the fold, which are visible at once, load at once; all others when the visitor scrolls near them.
    """
    light = edition.screenshot(name)
    if not light:
        edition.notes.append(f"No screenshot site/src/assets/{name}-{edition.language}.webp: the picture is left out")
        return ""
    dark = edition.screenshot(f"{name}-dark")
    folder = f"{edition.root}assets"
    dark_source = f'<source media="(prefers-color-scheme: dark)" srcset="{folder}/{dark}">' if dark else ""
    loading = "" if is_above_the_fold else ' loading="lazy"'
    return (f'<picture>{dark_source}<img src="{folder}/{light}" alt="{edition.text(alt)}"'
            f'{size_attributes(light)} decoding="async"{loading}></picture>')


def size_attributes(file_name):
    """Width and height of a screenshot for <img>, so that the page does not jump while pictures load."""
    size = webp_size(SCREENSHOTS / file_name)
    return ' width="{}" height="{}"'.format(*size) if size else ""


def webp_size(path):
    """Width and height from the header of a WebP file, in each of its three variants; None for anything else."""
    with open(path, "rb") as file:
        header = file.read(30)
    if len(header) < 30 or header[:4] != b"RIFF" or header[8:12] != b"WEBP":
        return None
    variant = header[12:16]
    if variant == b"VP8 ":  # lossy: 14 bits each, the top two bits hold a scaling hint
        width, height = struct.unpack("<HH", header[26:30])
        return width & 0x3FFF, height & 0x3FFF
    if variant == b"VP8L":  # lossless: 14 bits each, packed, both stored minus one
        bits = int.from_bytes(header[21:25], "little")
        return (bits & 0x3FFF) + 1, ((bits >> 14) & 0x3FFF) + 1
    if variant == b"VP8X":  # extended: 24 bits each, both stored minus one
        return int.from_bytes(header[24:27], "little") + 1, int.from_bytes(header[27:30], "little") + 1
    return None


def window_bar(edition, title, is_small=False):
    """The title bar of a Mac window with its three buttons. The screenshots do not include one."""
    classes = "win-bar small" if is_small else "win-bar"
    return (f'<div class="{classes}"><span class="win-lights" aria-hidden="true"><i></i><i></i><i></i></span>'
            f'<span class="win-title">{edition.text(title)}</span></div>')


def section_head(edition, section):
    """Title and introduction of a section."""
    introduction = section.get("text") or section.get("lead")
    paragraph = f"<p>{edition.text(introduction)}</p>" if introduction else ""
    return f'<div class="section-head"><h2>{edition.text(section["title"])}</h2>{paragraph}</div>'


def titled_items(edition, entries, heading="h3"):
    """List items that consist of a title and a text."""
    text = edition.text
    return "".join(f'<li><{heading}>{text(entry["title"])}</{heading}><p>{text(entry["text"])}</p></li>'
                   for entry in entries)


def definition_rows(rows):
    """The rows of a <dl>, from pairs of term and description that are already HTML."""
    return "".join(f"<div><dt>{term}</dt><dd>{description}</dd></div>" for term, description in rows)


def definition_list(edition, css_class, rows):
    """A <dl> from pairs of term and description that are texts of the content file."""
    text = edition.text
    definitions = definition_rows((text(term), text(description)) for term, description in rows)
    return f'<dl class="{css_class}">{definitions}</dl>'


def collapsed_definitions(edition, title, css_class, rows):
    """A list of terms and descriptions that stays closed until the visitor clicks its title."""
    title = f'{edition.text(title)}<span class="plus" aria-hidden="true"></span>'
    return f'''<details class="disclosure"><summary>{title}</summary>
    <div class="disclosure-body">{definition_list(edition, css_class, rows)}</div></details>'''


def info_box(edition, source):
    return f'<div class="note">{icon("info")}<p>{edition.text(source)}</p></div>'
