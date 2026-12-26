#!/usr/bin/env python3
"""Builds the PocketBridge website: the home page and the privacy policy in English, Turkish and German.

    python3 site/build.py            # writes site/public/

Where to change what:
    site/content/<language>.json     all texts; every entry has to be there in every language
    site/templates/                  the HTML
    site/src/style.css               the look; the pages contain no JavaScript
    site/src/fonts/                  Hanken Grotesk, for all devices that do not have Apple's system font
    site/src/assets/                 screenshots, made by tools/site_shots.py
    brand/out/                       logo, favicons and link preview picture, made by brand/gen_assets.py

To add a language, copy site/content/en.json to <language>.json, translate it (also "lang" and "locale") and add it to
LANGUAGES in site/templates/edition.py. The pages show the English pictures until there are some in that language.

The download section reads version, file names, sizes and checksums from build/release/manifest.json, which
tools/release.sh writes. Without that file the site is built with disabled download buttons.

Optional environment variables:
    PB_SITE_URL          address of the site, for example https://pocketbridge.example (canonical links, link previews)
    PB_PUBLISHER_NAME    who publishes the site; appears in the privacy policy
    PB_SUPPORT_EMAIL     address behind the contact button in the privacy policy

Needs only Python 3.9 or later. It writes nothing outside site/public/, and the finished pages load nothing from
other servers.
"""
import json
import os
import shutil
import sys
from pathlib import Path

from templates.edition import LANGUAGES, SCREENSHOTS, Edition
from templates.home import home_page
from templates.layout import render_page
from templates.privacy_policy import privacy_policy

ROOT = Path(__file__).resolve().parent.parent
SITE = ROOT / "site"
OUTPUT = SITE / "public"
BRAND = ROOT / "brand" / "out"
RELEASE = ROOT / "build" / "release"

BRAND_FILES = ("icon.svg", "favicon.svg", "favicon-32.png", "apple-touch-icon.png", "og-image.png")
FONT_FILES = ("hanken-grotesk-latin.woff2", "hanken-grotesk-latin-ext.woff2", "OFL-HankenGrotesk.txt")


def main():
    release = load_release()
    contents = load_contents()
    site_url = os.environ.get("PB_SITE_URL", "")
    environment = {"name": os.environ.get("PB_PUBLISHER_NAME", ""), "email": os.environ.get("PB_SUPPORT_EMAIL", "")}
    notes = []
    screenshots = set()
    for language, folder in LANGUAGES:
        content = contents[language]
        # The environment wins over the content files, where both values are empty by default.
        publisher = {key: value or content["publisher"][key] for key, value in environment.items()}
        edition = Edition(content, folder, release, site_url, publisher)
        write_pages(edition)
        notes += notes_on_settings(site_url, publisher) + edition.notes
        screenshots |= edition.used_screenshots
    notes += copy_assets(screenshots)
    copy_downloads(release)
    print("== Done:", OUTPUT.relative_to(ROOT))
    for note in dict.fromkeys(notes):  # every language reports the same things; print each once
        print("NOTE:", note)


def load_release():
    """The release manifest, or None if no release was built yet."""
    manifest = RELEASE / "manifest.json"
    return json.loads(manifest.read_text(encoding="utf-8")) if manifest.exists() else None


def load_contents():
    """The texts of all languages. Stops the build if one language has an entry that another one lacks."""
    contents = {language: json.loads((SITE / "content" / f"{language}.json").read_text(encoding="utf-8"))
                for language, _ in LANGUAGES}
    for language, content in contents.items():
        differences = entries(contents["en"]) ^ entries(content)
        if differences:
            sys.exit(f"== STOP: only one of site/content/en.json and {language}.json has: "
                     + ", ".join(sorted(differences)))
    return contents


def entries(value, place=""):
    """Where the texts of a content file are, for example "faq.items.3.q" for the fourth question."""
    if isinstance(value, dict):
        children = value.items()
    elif isinstance(value, list):
        children = enumerate(value)
    else:
        return {place}
    return set().union(*(entries(child, f"{place}.{key}" if place else key) for key, child in children))


def notes_on_settings(site_url, publisher):
    """What the pages lack because an environment variable is not set."""
    notes = []
    if not publisher["name"]:
        notes.append("PB_PUBLISHER_NAME is not set: the privacy policy does not name a publisher")
    if not publisher["email"]:
        notes.append("PB_SUPPORT_EMAIL is not set: the privacy policy has no contact button")
    if not site_url:
        notes.append("PB_SITE_URL is not set: no canonical links, and link previews get relative addresses")
    return notes


def write_pages(edition):
    folder = OUTPUT / edition.folder
    folder.mkdir(parents=True, exist_ok=True)
    meta = edition.content["meta"]
    policy = edition.content["privacy_page"]
    home = render_page(edition, "index.html", meta["title"], meta["description"], home_page(edition))
    privacy = render_page(edition, "privacy.html", f'{policy["title"]} · PocketBridge', policy["lead"],
                          privacy_policy(edition))
    (folder / "index.html").write_text(home, encoding="utf-8")
    (folder / "privacy.html").write_text(privacy, encoding="utf-8")
    print(f"   {edition.folder}index.html, privacy.html")


def copy_assets(screenshots):
    """Copies style sheet, logos, fonts and the screenshots in use. Returns notes about missing logos."""
    assets = empty_folder(OUTPUT / "assets")
    notes = []
    for name in BRAND_FILES:
        if (BRAND / name).exists():
            shutil.copy2(BRAND / name, assets / name)
        else:
            notes.append(f"No brand/out/{name} (run python3 brand/gen_assets.py out)")
    shutil.copy2(SITE / "src" / "style.css", assets / "style.css")

    fonts = empty_folder(assets / "fonts")
    for name in FONT_FILES:
        shutil.copy2(SITE / "src" / "fonts" / name, fonts / name)
    for name in sorted(screenshots):
        shutil.copy2(SCREENSHOTS / name, assets / name)
    return notes


def copy_downloads(release):
    """Copies the files of the release, so that the download links work. build/release/ can also hold older ones."""
    downloads = empty_folder(OUTPUT / "downloads")
    if release:
        for name in (release["mac"]["file"], release["android"]["file"], "SHA256SUMS.txt", "manifest.json"):
            shutil.copy2(RELEASE / name, downloads / name)


def empty_folder(folder):
    """Creates the folder, or empties it: nothing an earlier build left behind may be published with the site."""
    if folder.is_dir():
        shutil.rmtree(folder)
    folder.mkdir(parents=True)
    return folder


if __name__ == "__main__":
    main()
