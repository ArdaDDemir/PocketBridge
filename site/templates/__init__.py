"""The HTML of the website, as plain Python functions that return strings.

    layout.py           the frame of every page: <head>, header, footer
    home.py             the home page, section by section
    feature_tiles.py    the illustrated tiles in the features section of the home page
    privacy_policy.py   the privacy policy
    components.py       small building blocks: icons, screenshots, window title bars, lists
    edition.py          what all of them need to know about the language they are rendered in

All visible text comes from site/content/<language>.json and goes through Edition.text(), which escapes it. The few
functions that take ready-made HTML instead say so.
"""
