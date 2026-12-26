"""The website in one language."""
import datetime
import html
from pathlib import Path

SCREENSHOTS = Path(__file__).resolve().parent.parent / "src" / "assets"

# Language and folder of each edition. English is the default and lives at the root of the site.
LANGUAGES = (("en", ""), ("tr", "tr/"), ("de", "de/"))


class Edition:
    """The website in one language: its texts, where its pages live and the release they offer.

    Both pages of a language are rendered with the same Edition. On the way it collects which screenshots they use
    and what was missing; build.py copies the first and prints the second.
    """

    def __init__(self, content, folder, release, site_url, publisher):
        self.content = content
        self.language = content["lang"]
        self.folder = folder
        self.root = "../" if folder else ""  # relative path from the pages of this edition to the root of the site
        self.home_link = "index.html"  # both pages of an edition lie in the same folder
        self.privacy_link = "privacy.html"
        self.release = release  # build/release/manifest.json, or None when no release was built
        self.site_url = site_url.rstrip("/")
        self.publisher = publisher
        self.used_screenshots = set()
        self.notes = []

    def text(self, source):
        """A text from the content file as HTML: escaped, and with the current year in place of {year}."""
        return html.escape(source).replace("{year}", str(datetime.date.today().year))

    def rich_text(self, source):
        """Like text(), but <code> stays a tag. No other markup is allowed in the content files."""
        return self.text(source).replace("&lt;code&gt;", "<code>").replace("&lt;/code&gt;", "</code>")

    def address(self, path):
        """Address of a file, given from the root of the site: absolute if PB_SITE_URL is known, else relative."""
        return f"{self.site_url}/{path}" if self.site_url else self.root + path

    def screenshot(self, name):
        """File name of a screenshot in this language, or else of the English one; None if there is none at all."""
        for file_name in (f"{name}-{self.language}.webp", f"{name}-en.webp"):
            if (SCREENSHOTS / file_name).exists():
                self.used_screenshots.add(file_name)
                return file_name
        return None


def file_size(size, language):
    """A size in bytes as KB or MB, with a decimal comma in Turkish and German; "—" if it is not known."""
    if size is None:
        return "—"
    if size < 1024 * 1024:
        return f"{round(size / 1024)} KB"
    megabytes = f"{size / (1024 * 1024):.1f} MB"
    return megabytes if language == "en" else megabytes.replace(".", ",")
