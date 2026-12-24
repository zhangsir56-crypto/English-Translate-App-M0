"""Audit US pronunciation references. No media downloads or runtime changes."""
import argparse
import hashlib
import json
import sqlite3
from pathlib import Path


def candidates(snapshot, database):
    db = sqlite3.connect(database.resolve().as_uri() + "?mode=ro", uri=True)
    try:
        words = {row[0] for row in db.execute("SELECT word FROM entry")}
        sources = list(db.execute("SELECT * FROM source ORDER BY 1"))
    finally:
        db.close()
    found = {}
    for name, digest in sources:
        path = snapshot / name
        if hashlib.sha256(path.read_bytes()).hexdigest() != digest:
            raise ValueError(f"source mismatch: {name}")
        with path.open(encoding="utf8") as stream:
            for line in stream:
                if '"audio"' not in line:
                    continue
                row = json.loads(line)
                term = row["word"]
                if row.get("lang_code") != "en" or term not in words:
                    continue
                for sound in row.get("sounds", []):
                    audio = sound.get("audio")
                    if not audio:
                        continue
                    tags = set(sound.get("tags", []))
                    explicit = bool(tags & {"US", "General-American"})
                    if not explicit and not audio.lower().startswith("en-us-"):
                        continue
                    key = term, audio
                    record = found.setdefault(key, dict(term=term, file=audio, tagged=False,
                                                        tags=[], raw=[], part=[]))
                    record["tagged"] |= explicit
                    for field, values in (("tags", tags), ("raw", sound.get("raw_tags", [])),
                                          ("part", [row.get("pos", "")])):
                        record[field] = sorted(set(record[field]).union(values))
    return [found[k] for k in sorted(found)]


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("snapshot", type=Path)
    args = parser.parse_args()
    root = Path(__file__).resolve().parent
    rows = candidates(args.snapshot, root / "Core/English.sqlite")
    out = root / "build/m38"
    out.mkdir(parents=True, exist_ok=True)
    (out / "candidates.json").write_text(json.dumps(rows, ensure_ascii=False, indent=2), encoding="utf8")
    print(len(rows), len({r["term"] for r in rows}), len({r["file"] for r in rows}))
