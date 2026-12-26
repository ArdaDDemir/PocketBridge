"""The home page, section by section in the order in which they appear."""
from html import escape

from .components import (collapsed_definitions, definition_rows, icon, info_box, picture, section_head, titled_items,
                         window_bar)
from .edition import file_size
from .feature_tiles import feature_tile


def home_page(edition):
    sections = (hero, pillars, features, privacy, setup, download, faq)
    return "".join(section(edition) for section in sections)


def hero(edition):
    """The opening: the Mac window next to the phone.

    The window is put together from two screenshots, the toolbar and the area below it. The banners for a call and
    for a verification code lie between them as HTML, so they are translated and stay sharp.
    """
    text, section = edition.text, edition.content["hero"]
    # The same call and the same code appear again in the feature tiles below.
    samples = {tile["kind"]: tile for tile in edition.content["features"]["tiles"] if "kind" in tile}
    download_button = f'<a class="btn btn-lg" href="#download">{text(section["cta"])}</a>'
    features_link = f'<a class="link" href="#features">{text(section["link"])}{icon("chevron")}</a>'
    return f'''<section class="hero">
  <div class="hero-copy">
    <h1>{text(section["title_a"])}<br>{text(section["title_b"])}</h1>
    <p class="lead">{text(section["lead"])}</p>
    <p class="hero-actions">{download_button}{features_link}</p>
    <p class="hero-note">{text(section["cta_note"])}</p>
  </div>
  <div class="hero-visual">
    <figure class="mac-window hero-window">
      {window_bar(edition, section["window_title"])}
      {picture(edition, "shot-hero-bar", is_above_the_fold=True)}
      {hero_call_banner(edition, samples["call"])}
      {hero_code_banner(edition, samples["otp"])}
      {picture(edition, "shot-hero-main", section["visual_alt"], is_above_the_fold=True)}
    </figure>
    <figure class="phone">{picture(edition, "phone", is_above_the_fold=True)}</figure>
  </div>
</section>'''


def hero_call_banner(edition, sample):
    text = edition.text
    label, name, number = text(sample["call_label"]), text(sample["call_name"]), text(sample["call_number"])
    answer, reject = text(sample["call_answer"]), text(sample["call_reject"])
    return f'''<div class="hb hb-call" role="img" aria-label="{label}: {name}">
        {icon("phone")}<div class="hb-text"><span class="hb-label">{label}</span>
          <span class="hb-line"><strong class="hb-name">{name}</strong><span class="hb-num">{number}</span></span></div>
        <span class="hb-actions"><span class="hb-btn yes">{answer}</span><span class="hb-btn no">{reject}</span></span>
      </div>'''


def hero_code_banner(edition, sample):
    text = edition.text
    label, code = text(sample["otp_label"]), text(sample["otp_code"])
    label_and_code = f'<span class="hb-label">{label}</span><strong class="hb-code">{code}</strong>'
    return f'''<div class="hb hb-otp" role="img" aria-label="{label}: {code}">
        {icon("key")}<div class="hb-text">{label_and_code}</div>
        <span class="hb-btn copy">{text(sample["otp_copy"])}</span>{icon("close", "icon-close")}
      </div>'''


def pillars(edition):
    """The three promises below the opening."""
    items = titled_items(edition, edition.content["pillars"], heading="h2")
    return f'<section class="pillars"><div class="wrap"><ul class="pillar-list">{items}</ul></div></section>'


def features(edition):
    text, section = edition.text, edition.content["features"]
    tiles = "".join(feature_tile(edition, tile) for tile in section["tiles"])
    more = "".join(f"<li>{text(feature)}</li>" for feature in section["more"])
    return (
        '<section class="band band-features" id="features"><div class="wrap-wide">'
        f'{section_head(edition, section)}<div class="bento">{tiles}</div>'
        f'<div class="more"><h3>{text(section["more_title"])}</h3><ul>{more}</ul></div></div></section>'
    )


def privacy(edition):
    """How the connection is protected, and what each Android permission is for."""
    text, section = edition.text, edition.content["privacy"]
    permissions = [(entry["perm"], entry["why"]) for entry in section["perms"]]
    return f'''<section class="band band-dark" id="privacy"><div class="wrap">
  {section_head(edition, section)}
  <div class="pair">
    <div class="pair-cards">{matching_codes(edition)}</div>
    <h3>{text(section["pair_title"])}</h3>
    <p>{text(section["pair_text"])}</p>
  </div>
  <ul class="points">{titled_items(edition, section["points"])}</ul>
  <p class="cache-note">{text(section["cache_note"])}</p>
  <p class="band-link"><a class="link" href="{edition.privacy_link}">{text(section["link"])}{icon("chevron")}</a></p>
  {collapsed_definitions(edition, section["perms_title"], "perms", permissions)}
</div></section>'''


def matching_codes(edition):
    """The Mac and the phone showing the same pairing code."""
    text, section = edition.text, edition.content["privacy"]

    def device_card(css_class, name):
        return (f'<div class="pair-card"><span class="pair-dev"><i class="dev {css_class}"></i>{text(name)}</span>'
                f'<span class="pair-code">{text(section["pair_code"])}</span></div>')

    return (
        device_card("dev-mac", section["pair_mac"])
        + f'<div class="pair-sep"><span class="pair-check">{icon("check")}</span>'
        + f'<span>{text(section["pair_match"])}</span></div>'
        + device_card("dev-phone", section["pair_phone"])
    )


def setup(edition):
    """The steps for Mac, phone and pairing, and what to change on phones that stop background apps."""
    section = edition.content["setup"]
    steps = "".join(setup_step(edition, step) for step in section["steps"])
    brands = [(brand["name"], brand["text"]) for brand in section["brands"]]
    return f'''<section class="band" id="setup"><div class="wrap">
  {section_head(edition, section)}
  <div class="steps">{steps}</div>
  {collapsed_definitions(edition, section["brands_title"], "brands", brands)}
</div></section>'''


def setup_step(edition, step):
    items = "".join(f"<li>{edition.text(item)}</li>" for item in step["items"])
    tip = f'<p class="tip">{edition.text(step["tip"])}</p>' if step.get("tip") else ""
    return f'<div class="step"><h3>{edition.text(step["title"])}</h3><ol>{items}</ol>{tip}</div>'


def download(edition):
    """Both apps with their checksums. As long as no release was built, the buttons are disabled."""
    section = edition.content["download"]
    columns = "".join(download_column(edition, platform) for platform in ("mac", "android"))
    if edition.release:
        below = checksums(edition)
        if edition.release["mac"].get("notarized"):
            edition.notes.append('The Mac app is notarized now: remove from site/content the steps, the tip and the '
                                 'question about "Open Anyway"')
        else:
            below += info_box(edition, section["notarized_note"])
    else:
        below = info_box(edition, section["unavailable"])
        edition.notes.append("No build/release/manifest.json: the download buttons are disabled "
                             "(run tools/release.sh first)")
    return ('<section class="band band-tint" id="download"><div class="wrap">'
            f'{section_head(edition, section)}<div class="dl">{columns}</div>{below}</div></section>')


def download_column(edition, platform):
    """Button and file details of one app. `platform` is "mac" or "android", as in the release manifest."""
    text, section = edition.text, edition.content["download"]
    label = text(section[f"{platform}_btn"])
    if edition.release:
        file = edition.release[platform]
        button = f'<a class="btn" href="{edition.root}downloads/{file["file"]}" download>{icon("download")}{label}</a>'
        details = file_details(edition, file)
    else:
        button = f'<span class="btn" role="link" aria-disabled="true">{label}</span>'
        details = ""
    return (f'<article class="dl-col"><h3>{text(section[f"{platform}_title"])}</h3>'
            f'<p class="req">{text(section[f"{platform}_req"])}</p>{button}{details}</article>')


def file_details(edition, file):
    text, section, release = edition.text, edition.content["download"], edition.release
    rows = [
        (text(section["row_file"]), escape(file["file"])),
        (text(section["row_size"]), file_size(file["size"], edition.language)),
        (text(section["row_version"]), escape(f'{release["version"]} ({release["build"]})')),
        (text(section["row_sha"]), escape(file["sha256"])),
    ]
    return (f'<details class="disclosure minor"><summary>{text(section["details"])}{icon("down", "chev")}</summary>'
            f'<div class="disclosure-body"><dl class="specs">{definition_rows(rows)}</dl></div></details>')


def checksums(edition):
    """What a visitor needs to verify a download: checksums and the certificate that signed the Android app."""
    text, section, release = edition.text, edition.content["download"], edition.release
    downloads = f"{edition.root}downloads"
    sums = "\n".join(f'{file["sha256"]}  {file["file"]}' for file in (release["mac"], release["android"]))
    certificate = in_groups_of_eight(release["android"].get("signer_cert_sha256"))
    return (
        f'<details class="disclosure verify" id="verify"><summary>{text(section["verify_title"])}'
        '<span class="plus" aria-hidden="true"></span></summary>'
        f'<div class="disclosure-body"><p>{edition.rich_text(section["verify_text"])}</p><pre>{escape(sums)}</pre>'
        f'<p><strong>{text(section["apk_cert"])}</strong><br><code class="cert">{escape(certificate)}</code></p>'
        f'<p class="verify-links"><a href="{downloads}/SHA256SUMS.txt">{text(section["verify_sums"])}</a>'
        f'<a href="{downloads}/manifest.json">{text(section["verify_manifest"])}</a></p></div></details>'
    )


def in_groups_of_eight(digits):
    """Makes a long hexadecimal number readable. release.sh leaves it empty if it cannot read the certificate."""
    if not digits:
        return "—"
    return " ".join(digits[start:start + 8] for start in range(0, len(digits), 8))


def faq(edition):
    text, section = edition.text, edition.content["faq"]
    questions = "".join(
        f'<details><summary>{text(item["q"])}{icon("down", "chev")}</summary>'
        f'<div class="disclosure-body"><p>{text(item["a"])}</p></div></details>'
        for item in section["items"])
    return ('<section class="band" id="faq"><div class="wrap wrap-narrow">'
            f'<h2 class="faq-title">{text(section["title"])}</h2><div class="faq">{questions}</div></div></section>')
