#!/usr/bin/env python3
"""Writes Resources/catalog-<language>.tsv from emojibase-data, emojilib, gemoji, Unicode names and assets/emoticons.tsv.

Columns: kind, category, content, name, shortcodes, keywords, skin tones. Lists are separated by |.
"""
import json
import unicodedata
import urllib.request
from pathlib import Path

EMOJIBASE = "https://cdn.jsdelivr.net/npm/emojibase-data@18.0.0"
# related words such as suspicious for a raised eyebrow, English only
EMOJILIB = "https://cdn.jsdelivr.net/npm/emojilib@4.0.3/dist/emoji-en-US.json"
GEMOJI = "https://raw.githubusercontent.com/github/gemoji/v4.1.0/db/emoji.json"
# the newest emoji macOS 26.0 can draw
EMOJI_VERSION = 16
CATEGORIES = ["Smileys", "People", None, "Animals & Nature", "Food & Drink", "Travel & Places", "Activities", "Objects", "Symbols", "Flags"]
SHORTCODES = {
    "en": ["en/shortcodes/iamcal", "en/shortcodes/github", "en/shortcodes/emojibase"],
    "fr": ["fr/shortcodes/cldr", "en/shortcodes/iamcal"],
}
SYMBOLS = {
    "Arrows": [(0x2190, 0x21FF), (0x27F0, 0x27FF), (0x2900, 0x297F)],
    "Math": [(0xAC, 0xAC), (0xB1, 0xB1), (0xD7, 0xD7), (0xF7, 0xF7), (0x2200, 0x22FF), (0x2070, 0x209C), (0x2150, 0x215E)],
    "Currency": [(0xA2, 0xA5), (0x20A0, 0x20C0)],
    "Punctuation": [(0xA1, 0xA1), (0xA7, 0xA7), (0xB6, 0xB7), (0xBF, 0xBF), (0x2010, 0x2027), (0x2030, 0x205E)],
    "Letters": [(0xA9, 0xA9), (0xAE, 0xAE), (0xC0, 0xD6), (0xD8, 0xF6), (0xF8, 0xFF), (0x391, 0x3C9), (0x2100, 0x214F)],
    "Shapes": [(0x2580, 0x25FF), (0x2B12, 0x2B2F)],
    "Technical": [(0x2300, 0x23FF)],
    "Marks": [(0x2600, 0x26FF), (0x2701, 0x27BF)],
    "Box Drawing": [(0x2500, 0x257F)],
}
# the names people look for, Unicode calls these something else
ALIASES = {"⌘": ["command", "cmd"], "⌥": ["option", "alt"], "⇧": ["shift"], "⌃": ["control", "ctrl"], "⎋": ["escape", "esc"],
           "⏎": ["return"], "⌫": ["delete", "backspace"], "⇥": ["tab"], "⇪": ["caps-lock"], "—": ["em-dash"], "–": ["en-dash"],
           "•": ["bullet"], "…": ["ellipsis"], "°": ["degree"], "×": ["times"], "≠": ["not-equal"], "≈": ["approximately"], "√": ["sqrt"]}


def fetch(url):
    with urllib.request.urlopen(url) as response:
        return json.load(response)


def emojibase(path):
    return fetch(f"{EMOJIBASE}/{path}.json")


def bare(emoji):
    """Without the invisible character that some sources leave out"""
    return emoji.replace("\ufe0f", "")


def related_words():
    words = {bare(emoji): list(found) for emoji, found in fetch(EMOJILIB).items()}
    for entry in fetch(GEMOJI):
        words.setdefault(bare(entry["emoji"]), []).extend(entry["tags"])
    return words


def codes(value):
    return [value] if isinstance(value, str) else value or []


def fold(text):
    """Lowercase without accents, so typed letters match without folding the catalog at launch"""
    return "".join(c for c in unicodedata.normalize("NFD", text.lower()) if not unicodedata.combining(c))


def same(code):
    """Equal for spellings that the search does not tell apart"""
    return fold(code).replace("_", "-").replace(" ", "-")


def emoji(language):
    sources = [emojibase(path) for path in SHORTCODES[language]]
    related = related_words() if language == "en" else {}
    # sources disagree on a few shortcodes, the first source decides which emoji has it
    owners = {}
    for source in sources:
        for hexcode, value in source.items():
            for code in codes(value):
                owners.setdefault(same(code), hexcode)
    for entry in sorted(emojibase(f"{language}/data"), key=lambda e: e.get("order", 9999)):
        category = CATEGORIES[entry["group"]] if "group" in entry else None
        if category is None or entry["version"] > EMOJI_VERSION:
            continue
        # sources spell the same shortcode with - or _, the first spelling wins
        shortcodes = {}
        for source in sources:
            for code in codes(source.get(entry["hexcode"])):
                if owners[same(code)] == entry["hexcode"]:
                    shortcodes.setdefault(same(code), code)
        # five tones, two-person emoji also list mixed pairs that the preference cannot express
        tones = [skin["emoji"] for skin in entry.get("skins", []) if isinstance(skin["tone"], int)]
        # the name too, unless a shortcode already has it
        name = [entry["label"]] if same(entry["label"]) not in shortcodes else []
        words = [fold(word).replace("_", " ") for word in name + entry.get("tags", []) + related.get(bare(entry["emoji"]), [])]
        yield "emoji", category, entry["emoji"], entry["label"], shortcodes.values(), dict.fromkeys(words), tones


def symbols(taken):
    for category, ranges in SYMBOLS.items():
        for first, last in ranges:
            for character in map(chr, range(first, last + 1)):
                name = unicodedata.name(character, "").lower()
                # skips lookalikes that Unicode treats as the same character, such as ohm and omega
                if name and character not in taken and unicodedata.normalize("NFC", character) == character:
                    taken.add(character)
                    yield "symbol", category, character, name, dict.fromkeys(ALIASES.get(character, []) + [name.replace(" ", "-")]), [], []


def emoticons(root):
    for line in (root / "assets/emoticons.tsv").read_text(encoding="utf8").splitlines():
        content, name, shortcodes = line.split("\t")
        yield "symbol", "Emoticons", content, name, shortcodes.split("|"), [fold(name)], []


def main():
    root = Path(__file__).resolve().parent.parent
    for language in SHORTCODES:
        rows = list(map(list, emoji(language)))
        taken = {bare(row[2]) for row in rows}
        rows += map(list, [*emoticons(root), *symbols(taken)])
        # emoji keep a shortcode that a symbol has too
        owned = set()
        for row in rows:
            row[4] = [code + "-symbol" if same(code) in owned else code for code in row[4]]
            owned.update(map(same, row[4]))
        lines = ["\t".join([*row[:4], *("|".join(column) for column in row[4:])]) for row in rows]
        path = root / f"Resources/catalog-{language}.tsv"
        path.write_text("\n".join(lines) + "\n", encoding="utf8")
        print(f"{path.name}: {len(rows)} items, {path.stat().st_size // 1024} KB")


if __name__ == "__main__":
    main()
