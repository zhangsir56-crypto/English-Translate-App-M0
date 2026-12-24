"""Build the offline IPA index from the pinned CMUdict and its unmodified LICENSE."""
import hashlib
import json
import re
import sqlite3
import sys
from collections import defaultdict
from pathlib import Path

SOURCE = "81917843c7f44ce2b094ac63873c2c7a4cf802040792c455ba3ca406891c3d22"
LICENSE = "bd4ce8e44170a5f9f481310ca85c51de3c4f851a65e679b40e603b143bd3542a"
VOWELS = dict(AA="ɑ", AE="æ", AH="ʌ", AO="ɔ", AW="aʊ", AY="aɪ", EH="ɛ", ER="ɝ",
              EY="eɪ", IH="ɪ", IY="i", OW="oʊ", OY="ɔɪ", UH="ʊ", UW="u")
WEAK = {"AH0": "ə", "ER0": "ɚ"}
CONS = dict(B="b", CH="tʃ", D="d", DH="ð", F="f", G="ɡ", HH="h", JH="dʒ", K="k",
            L="l", M="m", N="n", NG="ŋ", P="p", R="ɹ", S="s", SH="ʃ", T="t",
            TH="θ", V="v", W="w", Y="j", Z="z", ZH="ʒ")
# Approximate syllable boundaries with the longest common English onset.
ONSETS = {(p,) for p in CONS if p != "NG"}
ONSETS.update(tuple(cluster.split()) for cluster in (
    "B L", "B R", "D R", "F L", "F R", "G L", "G R", "K L", "K R", "K W",
    "P L", "P R", "S K", "S L", "S M", "S N", "S P", "S T", "S W", "SH R",
    "T R", "T W", "TH R", "TH W", "D W", "G W", "S K L", "S K R", "S K W",
    "S P L", "S P R", "S T R", "S K Y", "S P Y"))
ONSETS.update((p, "Y") for p in "B F G HH K M P V".split())


def ipa(phones):
    pieces = []
    previous = -1
    for i, phone in enumerate(phones):
        if phone in CONS:
            pieces.append(CONS[phone])
            continue
        if phone[-1] not in "012" or phone[:-1] not in VOWELS:
            raise ValueError(phone)
        pieces.append(WEAK.get(phone, VOWELS[phone[:-1]]))
        if phone[-1] != "0":
            start = 0 if previous < 0 else i
            if previous >= 0:
                for j in range(max(previous + 1, i - 3), i):
                    if tuple(phones[j:i]) in ONSETS:
                        start = j
                        break
            pieces[start] = ("ˈ" if phone[-1] == "1" else "ˌ") + pieces[start]
        previous = i
    return "".join(pieces)


def checked(path, expected):
    data = path.read_bytes()
    if hashlib.sha256(data).hexdigest() != expected:
        raise ValueError(f"Unexpected source hash for {path.name}")
    return data.decode("utf-8")


def build(folder, target):
    source = checked(folder / "cmudict.dict", SOURCE)
    license_text = checked(folder / "LICENSE", LICENSE)
    rows = defaultdict(list)
    for line in source.splitlines():
        fields = line.partition("#")[0].split()
        if not fields:
            continue
        word = re.sub(r"\(\d+\)$", "", fields[0])
        phones = fields[1:]
        result = ipa(phones)
        assert result and result.count("ˈ") == sum(p.endswith("1") for p in phones)
        assert result.count("ˌ") == sum(p.endswith("2") for p in phones)
        rows[word].append((" ".join(phones), result))
    assert len(source.splitlines()) == sum(map(len, rows.values())) == 135166
    assert [v for _, v in rows["record"]] == ["ɹəˈkɔɹd", "ˈɹɛkɚd", "ɹɪˈkɔɹd"]
    assert rows["complimentary"][0][1] == "ˌkɑmpləˈmɛntɚi"
    if target.exists():
        raise FileExistsError(target)
    db = sqlite3.connect(target)
    try:
        db.execute("CREATE TABLE pronunciation(word TEXT PRIMARY KEY, ipa TEXT, phones TEXT) WITHOUT ROWID")
        db.execute("CREATE TABLE attribution(license TEXT, source_sha256 TEXT)")
        db.execute("INSERT INTO attribution VALUES (?,?)", (license_text, SOURCE))
        for word, variants in sorted(rows.items()):
            readings = list(dict.fromkeys(value for _, value in variants))
            db.execute("INSERT INTO pronunciation VALUES (?,?,?)",
                       (word, json.dumps(readings, ensure_ascii=False), "\n".join(p for p, _ in variants)))
        db.commit()
        db.execute("VACUUM")
        assert db.execute("PRAGMA integrity_check").fetchone() == ("ok",)
        print("CMUDICT", len(rows), target.stat().st_size, hashlib.sha256(target.read_bytes()).hexdigest())
    finally:
        db.close()


if __name__ == "__main__":
    build(Path(sys.argv[1]), Path(sys.argv[2]))
