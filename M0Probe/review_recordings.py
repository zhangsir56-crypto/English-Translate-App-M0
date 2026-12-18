"""Summarize cached Commons metadata and shortlist files for manual listening."""
import collections
import html
import json
import re
import sqlite3
from pathlib import Path

ROOT = Path(__file__).resolve().parent
OUT = ROOT / "build/m38"


def clean(text):
    return " ".join(html.unescape(re.sub("<[^>]*>", "", text)).split())


def filename(name):
    return name[0].upper() + name[1:].replace("_", " ")


def classify(row, info, readings, unique, licenses=('Public domain', 'CC0')):
    word = row["term"]
    if not info:
        return "missing"
    if not info["author"] or not info["license"]:
        return "incomplete"
    if info["license"] not in licenses or info["restrictions"]:
        return "rights_review"
    if not re.fullmatch("[a-z]{3,12}", word) or not unique:
        return "term_review"
    if filename(row["file"]) != "En-us-" + word + ".ogg":
        return "filename_review"
    if readings != 1:
        return "pronunciation_review"
    desc = info["description"].lower()
    if any(term != word for term in re.findall(r'["“]([a-z -]+)["”]', desc)):
        return "description_review"
    if not re.search(r"\b(u\.?s\.? english|american english|united states)\b", desc) or re.search(
            r"\b(synthetic|generated|tts|synthesized|computer|robot|espeak|ai)\b", desc):
        return "voice_review"
    if (info["mime"] not in {"audio/ogg", "application/ogg"} or
            not 0.35 <= info["duration"] <= 3 or not 1000 <= info["size"] <= 250000 or
            not re.fullmatch("[a-f0-9]{40}", info["sha1"]) or
            not info["url"].startswith("https://upload.wikimedia.org/wikipedia/commons/")):
        return "format_review"
    return "listen"


def load_pages():
    pages = {}
    for p in OUT.glob("commons-*.json"):
        for page in json.loads(p.read_text(encoding="utf-8-sig"))["pages"]:
            data = page.get("imageinfo", [None])[0]
            name = page["title"].removeprefix("File:")
            if not data:
                pages[name] = None
                continue
            meta = data.get("extmetadata", {})
            def field(key):
                return clean(meta.get(key, {}).get("value", ""))
            pages[name] = dict(author=field("Artist"), license=field("LicenseShortName"),
                               licenseURL=field("LicenseUrl"), restrictions=field("Restrictions"),
                               description=field("ImageDescription"), source=data["descriptionurl"],
                               sha1=data["sha1"], url=data["url"].split("?")[0], mime=data["mime"],
                               duration=data.get("duration", 0), size=data["size"])
    return pages


def main():
    pages = load_pages()
    rows = json.loads((OUT / "candidates.json").read_text(encoding="utf8"))
    db = sqlite3.connect((ROOT / "Core/CMUdict.sqlite").as_uri() + "?mode=ro", uri=True)
    readings = {word: len(json.loads(ipa)) for word, ipa in db.execute(
        "SELECT word, ipa FROM pronunciation WHERE ipa IS NOT NULL")}
    db.close()
    counts = collections.Counter(r["term"].lower() for r in rows)
    uses = collections.Counter(filename(r["file"]) for r in rows)
    wanted = set(uses)
    pending = wanted.difference(pages)
    for row in rows:
        name = filename(row["file"])
        term = row["term"]
        row["metadata"] = pages.get(name)
        row["status"] = "pending" if name in pending else classify(
            row, pages[name], readings.get(term), counts[term.lower()] == 1 and uses[name] == 1)
    print("normalized", len(wanted), "pending", len(pending), "missing",
          sum(pages[k] is None for k in wanted - pending))
    print("licenses", collections.Counter(pages[k]["license"] for k in wanted - pending if pages[k]))
    print("pairs", collections.Counter(r["status"] for r in rows))
    print("explicit", len({r["term"] for r in rows if r["tagged"]}))
    print("complete", sum(bool(pages[k] and pages[k]["license"] and pages[k]["author"]) for k in wanted - pending))
    (OUT / "review.json").write_text(json.dumps(rows, ensure_ascii=False, indent=2), encoding="utf8")
    if pending:
        print(sorted(pending)[:4])


if __name__ == "__main__":
    main()
