#!/usr/bin/env python3
"""Assemble Localizable.xcstrings from the English keys and the nine translations.

The catalogue is generated rather than hand edited because it is a machine
format: one wrong nesting level and Xcode silently ships the English default in
every language while the build stays green, which is exactly the failure this
project cannot afford after selling the app in ten storefronts.

Every entry is written with state "translated". A "needs_review" entry is
treated by Xcode as untranslated and falls back, so leaving one in would ship an
English string to a market that paid for its own.
"""
import json
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
I18N = ROOT / "scripts" / "i18n"
OUT = ROOT / "Sources" / "Sunlit" / "Resources" / "Localizable.xcstrings"

LANGUAGES = ["de", "fr", "it", "es", "es-MX", "nl", "pl", "ja", "pt-BR"]

# The English now comes from the compiler, so it carries real format specifiers
# such as %@. The translations were written against the earlier Swift-shaped
# source, so they carry \(name) instead. Converting them here, positionally
# against the English, is what keeps a translator's reordering intact: the first
# placeholder in the English becomes %1$@ wherever it lands in the translation.
# Not a regex: a Swift interpolation may contain its own parentheses, as in
# \(format.number(value, fraction: 0)), and a regex that stops at the first
# closing bracket cuts it in half. Three keys in this catalogue do exactly that,
# and the first version of this converter silently left them unconverted.
def swift_spans(text: str) -> list[tuple[int, int, str]]:
    r"""Yield (start, end, inner) for every \(...) with balanced brackets."""
    spans, i = [], 0
    while True:
        i = text.find("\\(", i)
        if i < 0:
            return spans
        depth, j = 0, i + 1
        while j < len(text):
            if text[j] == "(":
                depth += 1
            elif text[j] == ")":
                depth -= 1
                if depth == 0:
                    spans.append((i, j + 1, text[i + 2:j]))
                    break
            j += 1
        else:
            raise ValueError("unclosed Swift interpolation")
        i = j + 1


# The compiler currently emits only object and Int arguments for this app.
FORMAT_PLACEHOLDER = re.compile(r"%(lld|@)")


def swift_placeholder_order(text: str) -> list[str]:
    return [inner for _, _, inner in swift_spans(text)]


def to_format_string(
    translated: str, english_expressions: list[str], source_format: str
) -> str:
    """Keep the compiler's type for each argument, even after reordering."""
    formats = FORMAT_PLACEHOLDER.findall(source_format)
    if len(formats) != len(english_expressions) or "%" in FORMAT_PLACEHOLDER.sub("", source_format):
        raise ValueError("unsupported or missing compiler format")
    if "%" in translated:
        raise ValueError("use Swift interpolation instead of raw format specifiers")

    out, last = [], 0
    remaining = list(range(len(formats)))
    for start, end, inner in swift_spans(translated):
        index = next((i for i in remaining if english_expressions[i] == inner), None)
        if index is None:
            raise ValueError("unexpected or repeated argument")
        remaining.remove(index)
        out.append(translated[last:start])
        out.append(f"%{index + 1}${formats[index]}")
        last = end
    if remaining:
        raise ValueError("missing argument")
    out.append(translated[last:])
    return "".join(out)


def main() -> int:
    english = json.loads((I18N / "keys.json").read_text(encoding="utf-8"))
    # The Swift-shaped source the translators worked from, kept so the
    # placeholder NAMES are known and can be numbered in the English order.
    swift_path = I18N / "keys_swift_form.json"
    source_swift = json.loads(swift_path.read_text(encoding="utf-8")) if swift_path.exists() else {}
    problems = []
    translations = {}

    for code in LANGUAGES:
        path = I18N / f"{code}.json"
        if not path.exists():
            problems.append(f"{code}: file missing")
            continue
        data = json.loads(path.read_text(encoding="utf-8"))
        translations[code] = data

        missing = set(english) - set(data)
        extra = set(data) - set(english)
        if missing:
            problems.append(f"{code}: {len(missing)} keys missing, first {sorted(missing)[:3]}")
        if extra:
            problems.append(f"{code}: {len(extra)} keys not in the source, first {sorted(extra)[:3]}")

        converted = {}
        for key, value in data.items():
            if key not in english:
                continue
            try:
                names = swift_placeholder_order(source_swift.get(key, ""))
                rewritten = to_format_string(value, names, english[key])
            except ValueError as exc:
                problems.append(f"{code}: {key!r} {exc}")
                continue
            converted[key] = rewritten
            if re.search(r"[–—]", value):
                problems.append(f"{code}: dash punctuation in {key!r}")
        translations[code] = converted

    if problems:
        print(f"{len(problems)} problems, catalogue NOT written:\n")
        for p in problems[:40]:
            print("  " + p)
        if len(problems) > 40:
            print(f"  ... and {len(problems) - 40} more")
        return 1

    strings = {}
    for key, source in sorted(english.items()):
        localisations = {
            "en": {"stringUnit": {"state": "translated", "value": source}}
        }
        for code in LANGUAGES:
            localisations[code] = {
                "stringUnit": {"state": "translated", "value": translations[code][key]}
            }
        strings[key] = {"extractionState": "manual", "localizations": localisations}

    catalogue = {"sourceLanguage": "en", "strings": strings, "version": "1.0"}
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(json.dumps(catalogue, ensure_ascii=False, indent=2), encoding="utf-8")

    print(f"{len(strings)} keys x {len(LANGUAGES) + 1} languages -> "
          f"{OUT.relative_to(ROOT)} ({OUT.stat().st_size // 1024} KB)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
