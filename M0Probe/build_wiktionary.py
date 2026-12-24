"""Build on Windows from the two Kaikki Chinese Wiktionary English JSONL files.
Source pages, attribution and license are recorded in docs/M3_STATUS.md.
"""
from collections import defaultdict
import ctypes
import hashlib
import json
from pathlib import Path
import re
import sqlite3
import sys

POS = dict(noun="名词", verb="动词", adj="形容词", adv="副词", phrase="短语", prep="介词",
           pron="代词", conj="连词", det="限定词", article="冠词", intj="感叹词",
           num="数词", abbrev="缩写", contraction="缩约形式", particle="小品词", name="专有名词")
FORM = {("plural",): ("noun", "复数"), ("past",): ("verb", "过去式"),
        ("past", "participle"): ("verb", "过去分词"), ("present", "participle"): ("verb", "现在分词"),
        ("third-person", "singular", "present"): ("verb", "第三人称单数")}
TERM = re.compile(r"[A-Za-z][A-Za-z0-9'. -]{0,99}")
HASHES = ["9598fe14edb6330d0d503764279f0776d4a76f9caed2ca267396cab90dcfbd76",
          "e6fed7e4500d7f8d914f1977acd19cbf81a9908442ee04a950b05a134879f3c6"]


def simplified(text):
    # Windows LCMAP_SIMPLIFIED_CHINESE. Keep IPA and English headwords untouched.
    out = ctypes.create_unicode_buffer(len(text) * 3 + 4)
    if not ctypes.windll.kernel32.LCMapStringW(0x804, 0x02000000, text, -1, out, len(out)):
        raise OSError("LCMapStringW failed")
    return out.value


def build(folder, target):
    entries = {}
    forms = defaultdict(set)
    hashes = []
    for i, expected in enumerate(HASHES, 1):
        path = folder / f"en{i}.jsonl"
        hashes.append(hashlib.sha256(path.read_bytes()).hexdigest())
        if hashes[-1] != expected:
            raise ValueError(f"Check snapshot hash: {path}")
        with path.open(encoding="utf8") as stream:
            for line in stream:
                row = json.loads(line)
                word, pos = row["word"], row.get("pos")
                if row.get("lang_code") != "en" or not TERM.fullmatch(word) or word != " ".join(word.split()):
                    continue
                glosses = []
                for sense in row.get("senses", []):
                    if sense.get("form_of") or "form-of" in sense.get("tags", []):
                        continue
                    for gloss in sense.get("glosses", [])[-1:]:
                        if not re.search(r"[\u3400-\u9fff]", gloss) or re.search(r"[{}<>|]|\[\[|翻譯請求|请补充", gloss):
                            continue
                        if not 1 <= len(gloss) <= 150:
                            continue
                        glosses.append(simplified(" ".join(gloss.split())).rstrip("："))
                if not glosses:
                    continue
                senses, ipa, types = entries.setdefault(word, ([], [], set()))
                types.add(pos)
                for gloss in glosses:
                    label = POS.get(pos, "词性暂未提供") + " · " + gloss
                    if label not in senses and len(senses) < 12:
                        senses.append(label)
                for sound in row.get("sounds", []):
                    value = sound.get("ipa")
                    if value and set(sound.get("tags", [])) & {"General-American", "US"} and value not in ipa:
                        ipa.append(value)
                for item in row.get("forms", []):
                    tag = FORM.get(tuple(item.get("tags", [])))
                    form = item.get("form", "")
                    raw = item.get("raw_tags", [])
                    if raw in (["簡單過去時"], ["简单过去时"]) and pos == "verb":
                        if not item.get("tags") or tag == ("verb", "过去分词"):
                            tag = ("verb", "过去式或过去分词" if tag else "过去式")
                        else:
                            continue
                    elif raw:
                        continue
                    if (tag and tag[0] == pos and TERM.fullmatch(form) and word.islower()
                            and (len(word) >= 3 or word in ("be", "do", "go"))
                            and form.islower() and word != form):
                        forms[form].update((word, kind) for kind in tag[1].split("或"))
    curated = json.loads((Path(__file__).parent / "Core/Wiktionary.json").read_text(encoding="utf8"))
    for word, item in curated.items():
        entries[word] = (item['senses'], [item["usIPA"]] if item.get("usIPA") else [],
                         {"noun"} if item.get("noun") else set())
    if target.exists():
        raise FileExistsError(target)
    db = sqlite3.connect(target)
    try:
        db.executescript("""
            CREATE TABLE entry(word TEXT PRIMARY KEY, senses TEXT NOT NULL, ipa TEXT, noun INTEGER, revision INTEGER) WITHOUT ROWID;
            CREATE TABLE form(word TEXT PRIMARY KEY, lemma TEXT, kind TEXT) WITHOUT ROWID;
            CREATE TABLE source(file TEXT PRIMARY KEY, sha256 TEXT) WITHOUT ROWID;
        """)
        db.executemany("INSERT INTO source VALUES (?,?)", [(f"en{i}.jsonl", h) for i,h in enumerate(hashes,1)])
        for word, (senses, ipa, types) in sorted(entries.items()):
            db.execute("INSERT INTO entry VALUES (?,?,?,?,?)",
                       (word, json.dumps(senses, ensure_ascii=False), ", ".join(ipa) or None, int(types == {"noun"}),
                        curated.get(word, {}).get("revision")))
        for word, options in sorted(forms.items()):
            if word not in entries and len({lemma for lemma, _ in options}) == 1:
                db.execute("INSERT INTO form VALUES (?,?,?)",
                           (word, min(options)[0], "或".join(sorted((kind for _,kind in options), key=lambda x: (len(x), x)))))
        db.commit()
        db.execute("VACUUM")
        print("SOURCE_SHA256", hashes)
        print("ENTRIES", len(entries), "FORMS", db.execute("SELECT count(*) FROM form").fetchone()[0])
        print("BYTES", target.stat().st_size, db.execute("PRAGMA integrity_check").fetchone())
    finally:
        db.close()


if __name__ == "__main__":
    build(Path(sys.argv[1]), Path(sys.argv[2]))
