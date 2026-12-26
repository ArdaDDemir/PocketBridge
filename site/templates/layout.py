"""The frame of every page: <head>, header and footer."""
import re

from .components import icon_sprite
from .edition import LANGUAGES

SOURCE_CODE = "https://github.com/ArdaDDemir/PocketBridge"

# Names with a hyphen after which the browser must not begin a new line.
UNBROKEN_NAMES = re.compile("AES-256-GCM|SHA-256|Wi-Fi")


def render_page(edition, file_name, title, description, main):
    """A complete HTML document. `main` is the ready-made HTML between header and footer."""
    text = edition.text
    assets = f"{edition.root}assets"
    canonical = open_graph_url = ""
    if edition.site_url:  # search engines and link previews only accept a full address here
        page_address = edition.address(edition.folder + file_name)
        canonical = f'<link rel="canonical" href="{page_address}">'
        open_graph_url = f'<meta property="og:url" content="{page_address}">'
    return f'''<!doctype html>
<html lang="{edition.language}">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{text(title)}</title>
<meta name="description" content="{text(description)}">
<meta name="color-scheme" content="light dark">
<meta name="theme-color" content="#ffffff" media="(prefers-color-scheme: light)">
<meta name="theme-color" content="#000000" media="(prefers-color-scheme: dark)">
<link rel="icon" href="{assets}/favicon.svg" type="image/svg+xml">
<link rel="icon" href="{assets}/favicon-32.png" sizes="32x32" type="image/png">
<link rel="apple-touch-icon" href="{assets}/apple-touch-icon.png">
<link rel="stylesheet" href="{assets}/style.css">
{canonical}{alternate_links(edition, file_name)}
<meta property="og:type" content="website">
<meta property="og:site_name" content="PocketBridge">
<meta property="og:title" content="{text(title)}">
<meta property="og:description" content="{text(description)}">
<meta property="og:image" content="{edition.address("assets/og-image.png")}">{open_graph_url}
<meta property="og:locale" content="{edition.content["locale"]}">
<meta name="twitter:card" content="summary_large_image">
</head>
<body>
{icon_sprite()}
{header(edition, file_name)}
<main id="main">
{with_line_break_rules(main)}
</main>
{footer(edition, file_name)}
</body>
</html>
'''


def with_line_break_rules(main):
    """Keeps the names above on one line, and a dash on the line of the word before it.

    `main` is ready-made HTML; only the text between its tags changes. The names get a <span> and not an invisible
    character that forbids the line break: with one, the Turkish voice of macOS reads "Wi-Fi" differently.
    """
    def in_text(match):
        text = match.group().replace(" — ", "&nbsp;— ").replace(" – ", "&nbsp;– ")
        if not UNBROKEN_NAMES.search(text):
            return text
        # The outer <span> keeps the text in one piece where it is laid out next to an icon, as in the questions.
        return "<span>" + UNBROKEN_NAMES.sub(r'<span class="nowrap">\g<0></span>', text) + "</span>"

    return re.sub(r"(?<=>)[^<]+", in_text, main)


def alternate_links(edition, file_name):
    """Tells search engines where the same page is in each language."""
    return "".join(f'<link rel="alternate" hreflang="{language}" href="{edition.address(folder + file_name)}">'
                   for language, folder in LANGUAGES)


def language_links(edition, file_name):
    """The language switch: links to `file_name` in every edition."""
    links = []
    for language, folder in LANGUAGES:
        current = ' aria-current="page"' if language == edition.language else ""
        links.append(f'<a href="{edition.root}{folder}{file_name}" lang="{language}" hreflang="{language}"{current}>'
                     f'{language.upper()}</a>')
    return "".join(links)


def home_address(edition, file_name):
    """What comes before #section in a link: nothing on the home page itself, so that the browser only scrolls."""
    return "" if file_name == "index.html" else edition.home_link


def header(edition, file_name):
    text, nav, home = edition.text, edition.content["nav"], home_address(edition, file_name)
    section_links = "".join(f'<a href="{home}#{section}">{text(nav[section])}</a>'
                            for section in ("features", "privacy", "setup", "faq"))
    logo = f'<img src="{edition.root}assets/icon.svg" alt="" width="28" height="28">'
    languages = language_links(edition, file_name)
    return f'''<a class="skip" href="#main">{text(edition.content["skip"])}</a>
<header class="nav"><div class="nav-inner">
  <a class="brand" href="{edition.home_link}">{logo}PocketBridge</a>
  <nav class="nav-links" aria-label="{text(nav["label_primary"])}">{section_links}</nav>
  <div class="nav-tools">
    <div class="lang" role="navigation" aria-label="{text(nav["label_language"])}">{languages}</div>
    <a class="btn btn-sm" href="{home}#download">{text(nav["cta"])}</a>
  </div>
</div></header>'''


def footer(edition, file_name):
    text, nav, section = edition.text, edition.content["nav"], edition.content["footer"]
    root, home = edition.root, home_address(edition, file_name)
    logo = f'<img src="{root}assets/icon.svg" alt="" width="24" height="24">'
    languages = language_links(edition, file_name)
    checksums = ""
    if edition.release:  # without a release there is no such file
        checksums = f'<a href="{root}downloads/SHA256SUMS.txt">{text(section["checksums"])}</a>'
    return f'''<footer class="footer"><div class="wrap">
  <div class="foot-top">
    <a class="brand" href="{edition.home_link}">{logo}PocketBridge</a>
    <div class="lang" role="navigation" aria-label="{text(nav["label_language"])}">{languages}</div>
    <nav class="foot-links" aria-label="{text(nav["label_footer"])}">
      <a href="{home}#download">{text(section["download"])}</a>
      <a href="{home}#setup">{text(section["setup"])}</a>
      <a href="{edition.privacy_link}">{text(section["privacy"])}</a>
      <a href="{SOURCE_CODE}/blob/main/docs/USER_GUIDE.md">{text(section["guide"])}</a>
      <a href="{SOURCE_CODE}/issues">{text(section["help"])}</a>
      {checksums}
      <a href="{SOURCE_CODE}">{text(section["source"])}</a>
    </nav>
  </div>
  <div class="foot-legal">
    <p>{text(section["copyright"])}</p>
    <p>{text(section["disclaimer"])}</p>
    <p><a href="{root}assets/fonts/OFL-HankenGrotesk.txt">{text(section["font"])}</a></p>
  </div>
</div></footer>'''
