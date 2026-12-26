#!/usr/bin/env python3
"""Checks the translations of both apps and generates their string resources.

  python3 tools/l10n.py check                       check translations and source code, exit code 1 on errors
  python3 tools/l10n.py build-mac <Resources>       write en/de/tr .lproj (Localizable.strings, InfoPlist.strings)
  python3 tools/l10n.py build-android <res folder>  write values, values-de and values-tr (strings.xml)

The build commands also end with exit code 1 when a translation is missing or wrong. With PB_SKIP_L10N_CHECK=1 they do
not, and use the English text instead of a missing one.

Every text of the apps lives in a JSON file, next to its translations:

  mac/Strings/parts/<part>.json       {"<English text>": {"en": "...", "tr": "...", "de": "..."}}
  android/strings/parts/<part>.json   {"<name>": {"en": "...", "tr": "...", "de": "..."}}

To add a text, use it in the code and add it to one of these files; `check` names whatever is missing.

Rules:
- On the Mac the key is the English text itself. SwiftUI's `Text("…")` and our own `L("…")` look it up and show the
  key when there is no translation. Values go into the translated text through format specifiers, `L("%@ file", name)`;
  an interpolation `\\(…)` is an error, because it changes the key that is looked up.
  On Android the key is a name, used as `R.string.<name>`.
- Every language uses the same values. If it needs them in another order, its format specifiers have numbers:
  `%2$ld files from %1$@`. On Android, a text with several values always needs the numbers.
- No string in the source code contains Turkish letters: interface texts come from the JSON files, log texts are
  English. The exceptions are strings that are data, see MATCHER_FILES, MATCHER_MARK and UNICODE_PROBE.
"""
import glob
import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LANGUAGES = ("en", "tr", "de")
MAC_PARTS = os.path.join(ROOT, "mac", "Strings", "parts")
MAC_SOURCES = os.path.join(ROOT, "mac", "Sources")
ANDROID_PARTS = os.path.join(ROOT, "android", "strings", "parts")
ANDROID_MAIN = os.path.join(ROOT, "android", "app", "src", "main")

# Collected while reading and checking. An error stops a build, a warning does not.
errors, warnings = [], []


def relative(path):
    return os.path.relpath(path, ROOT)


def files_below(folder, pattern):
    return sorted(glob.glob(os.path.join(folder, "**", pattern), recursive=True))


# Format specifiers

# A printf-style specifier such as %d, %ld, %@, %.1f or %1$s. Group 1: its number, group 2: its conversion. The flag
# " " is left out, because "20 % der" is an ordinary text.
FORMAT_SPEC = re.compile(
    r"%(?:(\d+)\$)?[-+0#]*(?:\d+|\*)?(?:\.(?:\d+|\*))?(?:hh|h|ll|l|q|z|t|L)?([@diufFeEgGxXoOcsSpaAC])")
SPEC_KIND = {"d": "int", "i": "int", "u": "int", "@": "str", "s": "str", "S": "str",
             "f": "float", "F": "float", "e": "float", "E": "float", "g": "float", "G": "float", "a": "float",
             "x": "hex", "X": "hex", "o": "hex", "c": "char", "C": "char", "p": "ptr"}


def format_specs(text):
    """The format specifiers of the text, without `%%`, which stands for a percent sign."""
    return list(FORMAT_SPEC.finditer(text.replace("%%", "")))


def spec_kinds(text):
    """The kind of each value the text takes, by its number: [(1, "str"), (2, "int")]."""
    return sorted({(int(spec.group(1) or number), SPEC_KIND.get(spec.group(2), "?"))
                   for number, spec in enumerate(format_specs(text), 1)})


# Translations

def part_files(folder):
    return sorted(glob.glob(os.path.join(folder, "*.json")))


def load_translations(folder, platform):
    """Reads and checks the JSON files of one app ("mac" or "android"). Returns {key: {language: text}}."""
    translations = {}
    for path in part_files(folder):
        part = relative(path)
        for key, value in read_part(path).items():
            if not isinstance(value, dict):
                errors.append(f"{part}: {key!r} must be an object with en, tr and de")
                continue
            texts = read_texts(part, key, value, platform)
            check_format_specs(part, key, texts, platform)
            # The same key may appear in two files, but only with the same texts.
            if key in translations and translations[key] != texts:
                errors.append(f"{part}: {key!r} has other texts in another file")
            translations[key] = texts
    return translations


def read_part(path):
    """The content of one JSON file. Stops if it is broken: otherwise all its texts would be reported as missing."""
    try:
        with open(path, encoding="utf-8") as file:
            content = json.load(file, object_pairs_hook=unique_keys)
    except (OSError, ValueError) as problem:
        sys.exit(f"ERROR: {relative(path)}: cannot read the JSON: {problem}")
    if not isinstance(content, dict):
        sys.exit(f"ERROR: {relative(path)}: the root must be an object")
    return content


def unique_keys(pairs):
    """json.load() would silently keep only the last of several entries with the same key."""
    content = {}
    for key, value in pairs:
        if key in content:
            raise ValueError(f"the key {key!r} is there twice")
        content[key] = value
    return content


def read_texts(part, key, value, platform):
    """The texts of one key by language, without the ones that are missing (each of them is an error)."""
    texts = {}
    for language in LANGUAGES:
        text = value.get(language)
        if text is None and language == "en" and platform == "mac" and not is_info_plist_key(key):
            text = key  # the key is the English text, so "en" may be left out
        if not isinstance(text, str) or not text.strip():
            errors.append(f"{part}: {key!r} → {language} is missing or empty")
            continue
        if language == "en" and platform == "mac" and text != key and not is_info_plist_key(key):
            errors.append(f"{part}: {key!r} → en must be the same as the key (it is {text!r})")
        texts[language] = text
    if platform == "mac" and key != key.strip():
        errors.append(f"{part}: the key starts or ends with a space: {key!r}")
    return texts


def is_info_plist_key(key):
    """True for a permission text such as NSBluetoothAlwaysUsageDescription: macOS reads it by this fixed name."""
    return key.startswith("NS") and key.endswith("Description")


def check_format_specs(part, key, texts, platform):
    kinds = {language: spec_kinds(text) for language, text in texts.items()}
    if len({tuple(kind_list) for kind_list in kinds.values()}) > 1:
        errors.append(f"{part}: {key!r} has different format specifiers in its languages: {kinds}")
    for language, text in texts.items():
        specs = format_specs(text)
        if platform == "android" and len(specs) > 1 and not all(spec.group(1) for spec in specs):
            errors.append(f"{part}: {key!r} → {language}: number the format specifiers (%1$s, %2$s)")  # for aapt2
        if specs and text.replace("%%", "").count("%") > len(specs):
            errors.append(f"{part}: {key!r} → {language}: next to a format specifier, a percent sign must be %%")


# Keys used by the source code

# What treats its first argument as a key: SwiftUI views, modifiers of views, and our own L(…).
LOCALIZING_VIEWS = ("Text", "Button", "Toggle", "Label", "TextField", "SecureField", "Picker", "Section", "GroupBox",
                    "Stepper", "DatePicker", "Link", "Menu", "NavigationLink", "ProgressView", "LabeledContent")
LOCALIZING_MODIFIERS = ("help", "navigationTitle", "alert", "confirmationDialog", "accessibilityLabel",
                        "accessibilityHint", "accessibilityValue")
MAC_KEY = re.compile(
    r"(?:(?<![\w.])(?:" + "|".join(LOCALIZING_VIEWS) + r"|L)\(\s*"
    r"|\.(?:" + "|".join(LOCALIZING_MODIFIERS) + r")\(\s*"
    r"|\bprompt:\s*)"
    r'"((?:[^"\\]|\\.)*)"')
ANDROID_NAME = re.compile(r"(?:R\.string\.|@string/)([A-Za-z0-9_]+)")
ESCAPES = {"n": "\n", "t": "\t", "r": "\r", "0": "\0"}


def unescape(literal):
    """The text a Swift string literal stands for."""
    return re.sub(r"\\(.)", lambda escape: ESCAPES.get(escape.group(1), escape.group(1)), literal, flags=re.DOTALL)


def keys_used_on_mac():
    """Every key the Swift code looks up, with the first file that uses it."""
    used = {}
    for path in files_below(MAC_SOURCES, "*.swift"):
        if os.path.basename(path) == "Localization.swift":
            continue  # it defines L(…); the keys in its comments are only examples
        with open(path, encoding="utf-8") as file:
            source = file.read()
        for match in MAC_KEY.finditer(source):  # not line by line: a long call has its text in the next line
            key = unescape(match.group(1))
            if "\\(" in match.group(1):
                line_number = source.count("\n", 0, match.start(1)) + 1
                errors.append(f"{relative(path)}:{line_number}: localized text with an interpolation \\(…): "
                              'use L("… %@ …", value)')
            elif key.strip():
                used.setdefault(key, relative(path))
    return used


def names_used_on_android():
    """Every string resource the Java code and the hand-written XML refer to, with the first file that uses it."""
    used = {}
    paths = files_below(os.path.join(ANDROID_MAIN, "java"), "*.java")
    paths += [os.path.join(ANDROID_MAIN, "res", "xml", "accessibility_service_config.xml"),
              os.path.join(ANDROID_MAIN, "AndroidManifest.xml")]
    for path in filter(os.path.exists, paths):
        with open(path, encoding="utf-8") as file:
            for name in ANDROID_NAME.findall(file.read()):
                used.setdefault(name, relative(path))
    return used


# Turkish left in the source code

TURKISH_LETTER = re.compile(r"[çğıöşüÇĞİÖŞÜ]")
# Matchers search the phone's texts for words in all three languages. One file consists of them; elsewhere the mark
# at the end of a line exempts that line.
MATCHER_FILES = {"OtpExtractor.swift"}
MATCHER_MARK = "l10n:matcher"
# The connection test sends these letters to the phone and back to see whether they survive.
UNICODE_PROBE = "ğüşiöç"


def turkish_literals():
    """String literals with Turkish letters in the code of both apps, as (file:line, literal)."""
    found = []
    for path in files_below(MAC_SOURCES, "*.swift") + files_below(os.path.join(ANDROID_MAIN, "java"), "*.java"):
        if os.path.basename(path) in MATCHER_FILES:
            continue
        with open(path, encoding="utf-8") as file:
            source = file.read()
        lines = source.split("\n")
        for offset, literal in string_literals(source):
            if UNICODE_PROBE in literal or not TURKISH_LETTER.search(literal):
                continue
            line_index = source.count("\n", 0, offset)
            if MATCHER_MARK not in lines[line_index]:
                found.append((f"{relative(path)}:{line_index + 1}", literal))
    return found


COMMENT_OR_LITERAL = re.compile(r'/\*|//|"')


def string_literals(source):
    """The string literals of Swift or Java code outside its comments, as (offset, text between the quotes)."""
    literals = []
    opening = COMMENT_OR_LITERAL.search(source)
    while opening:
        if opening.group() == "/*":
            end = position_after("*/", source, opening.end())
        elif opening.group() == "//":
            end = position_after("\n", source, opening.end())
        else:
            text, end = read_literal(source, opening.start())
            literals.append((opening.start(), text))
        opening = COMMENT_OR_LITERAL.search(source, end)
    return literals


def position_after(mark, source, start):
    """The position after the next `mark`, or the end of the source when there is none."""
    found = source.find(mark, start)
    return len(source) if found < 0 else found + len(mark)


def read_literal(source, start):
    """Reads the literal whose opening quote is at `start`. Returns its text and the position after it.

    A Swift interpolation is code, not text; it becomes the single piece `\\(…)`."""
    pieces = []
    position = start + 1
    while position < len(source) and source[position] != '"':
        if source.startswith("\\(", position):
            pieces.append("\\(…)")
            position = skip_interpolation(source, position + 1)
        elif source[position] == "\\":
            pieces.append(source[position:position + 2])
            position += 2
        else:
            pieces.append(source[position])
            position += 1
    return "".join(pieces), position + 1


def skip_interpolation(source, start):
    """The position after the interpolation whose opening parenthesis is at `start`."""
    depth = 1
    position = start + 1
    while position < len(source) and depth > 0:
        if source[position] == '"':
            position = read_literal(source, position)[1]  # parentheses in a string do not count
            continue
        if source[position] == "(":
            depth += 1
        elif source[position] == ")":
            depth -= 1
        position += 1
    return position


# Generated files

GENERATED = "generated by tools/l10n.py, do not edit"


def text_in(language, key, texts):
    """The text of a key in one language, or the English one if it is missing."""
    return texts.get(language, texts.get("en", key))


def write_lines(folder, name, lines):
    os.makedirs(folder, exist_ok=True)
    with open(os.path.join(folder, name), "w", encoding="utf-8") as file:
        file.write("\n".join(lines) + "\n")


def build_mac(resources):
    translations = load_translations(MAC_PARTS, "mac")
    for language in LANGUAGES:
        interface, info_plist = [], []
        for key in sorted(translations):
            text = escape_for_strings_file(text_in(language, key, translations[key]))
            if is_info_plist_key(key):
                info_plist.append(f'"{key}" = "{text}";')
            else:
                interface.append(f'"{escape_for_strings_file(key)}" = "{text}";')
        folder = os.path.join(resources, f"{language}.lproj")
        write_lines(folder, "Localizable.strings", [f"/* PocketBridge — {language} ({GENERATED}) */"] + interface)
        if info_plist:
            write_lines(folder, "InfoPlist.strings",
                        [f"/* PocketBridge Info.plist — {language} ({GENERATED}) */"] + info_plist)
        print(f"   {language}.lproj: {len(interface)} texts"
              + (f", {len(info_plist)} for Info.plist" if info_plist else ""))


def escape_for_strings_file(text):
    return (text.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n")
            .replace("\r", "").replace("\t", "\\t"))


def build_android(res_folder):
    translations = load_translations(ANDROID_PARTS, "android")
    for language in LANGUAGES:
        rows = []
        for key in sorted(translations):
            text = text_in(language, key, translations[key])
            # Plain percent signs only: this is no format string, and aapt2 would reject a text with several of them.
            attribute = ' formatted="false"' if "%" in text and not format_specs(text) else ""
            rows.append(f'    <string name="{key}"{attribute}>{escape_for_android(text)}</string>')
        folder_name = "values" if language == "en" else f"values-{language}"
        write_lines(os.path.join(res_folder, folder_name), "strings.xml",
                    ['<?xml version="1.0" encoding="utf-8"?>',
                     f"<!-- PocketBridge strings — {language} ({GENERATED}) -->",
                     "<resources>"] + rows + ["</resources>"])
        print(f"   {folder_name}/strings.xml: {len(rows)} texts")


def escape_for_android(text):
    escaped = text.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")
    escaped = escaped.replace("\\", "\\\\").replace("'", "\\'").replace('"', '\\"')
    escaped = escaped.replace("\n", "\\n").replace("\r", "").replace("\t", "\\t")
    if escaped[:1] in ("@", "?"):
        escaped = "\\" + escaped  # otherwise read as a reference to a resource or a theme attribute
    if escaped != escaped.strip():
        escaped = '"' + escaped + '"'  # spaces at the ends are only kept inside quotes
    return escaped


# The check

MAX_PRINTED_ERRORS = 120
MAX_PRINTED_TURKISH_LITERALS = 40


def check():
    """Checks everything, prints the result and returns the exit code."""
    mac = load_translations(MAC_PARTS, "mac")
    mac_used = keys_used_on_mac()
    compare_with_usage("mac", mac, mac_used)
    warn_about_untranslated("mac", mac)

    android = load_translations(ANDROID_PARTS, "android")
    android_used = names_used_on_android()
    compare_with_usage("android", android, android_used)
    warn_about_untranslated("android", android)

    turkish = turkish_literals()
    for location, literal in turkish[:MAX_PRINTED_TURKISH_LITERALS]:
        errors.append(f'{location}: Turkish text in the source code: "{literal[:70]}"')
    if len(turkish) > MAX_PRINTED_TURKISH_LITERALS:
        errors.append(f"… and {len(turkish) - MAX_PRINTED_TURKISH_LITERALS} more Turkish texts")

    print(f"Mac: {len(mac)} keys, {len(mac_used)} used (JSON files: {len(part_files(MAC_PARTS))})")
    print(f"Android: {len(android)} keys, {len(android_used)} used (JSON files: {len(part_files(ANDROID_PARTS))})")
    print(f"Turkish texts in the source code: {len(turkish)}")
    for warning in warnings:
        print("WARNING:", warning)
    for error in errors[:MAX_PRINTED_ERRORS]:
        print("ERROR:", error)
    if len(errors) > MAX_PRINTED_ERRORS:
        print(f"ERROR: … and {len(errors) - MAX_PRINTED_ERRORS} more errors")
    print("RESULT:", f"{len(errors)} error(s)" if errors else "OK")
    return 1 if errors else 0


def compare_with_usage(platform, translations, used):
    """Compares the translations with the keys the code uses, given as {key: first file that uses it}."""
    def shown(key):
        return repr(key) if platform == "mac" else f"R.string.{key}"

    for key in sorted(used):
        if key not in translations:
            errors.append(f"{platform}: no translation: {shown(key)}  ({used[key]})")
    for key in sorted(translations):
        if key not in used and not (platform == "mac" and is_info_plist_key(key)):
            warnings.append(f"{platform}: unused key: {shown(key)}")


def warn_about_untranslated(platform, translations):
    """A longer text that reads the same as in English was probably never translated."""
    for key, texts in sorted(translations.items()):
        for language in ("tr", "de"):
            if language in texts and texts[language] == texts.get("en") and len(texts["en"]) > 3:
                warnings.append(f"{platform}: {key!r} → {language} is the same as in English")


def main():
    command, *folders = sys.argv[1:] or ["check"]
    if command == "check" and not folders:
        sys.exit(check())
    elif command == "build-mac" and len(folders) == 1:
        build_mac(folders[0])
    elif command == "build-android" and len(folders) == 1:
        build_android(folders[0])
    else:
        sys.exit(__doc__)
    if errors and os.environ.get("PB_SKIP_L10N_CHECK") != "1":
        sys.exit("\n".join("ERROR: " + error for error in errors))


if __name__ == "__main__":
    main()
