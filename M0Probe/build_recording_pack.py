"""Build reviewed, exact-match US recordings. Run offline after the Commons audit."""
import array
import argparse
import hashlib
import json
import math
import re
import subprocess
from pathlib import Path

from build_listening_sheet import OUT, verify

ROOT = Path(__file__).resolve().parent
RATE = 44100


def require(condition, reason):
    if not condition:
        raise ValueError(reason)


def attribution(row, page, data):
    word = row["term"]
    meta = row["metadata"]
    info = page["imageinfo"][0]
    revision = page["revisions"][0]
    text = revision["slots"]["main"]["content"]
    author = meta["author"]
    license_name = meta["license"]
    require(word != "potassium" and row["status"] == "listen", word)
    require(page["title"] == f"File:En-us-{word}.ogg" and info["sha1"] == meta["sha1"], word)
    require(meta["source"] == "https://commons.wikimedia.org/wiki/" + page["title"], word)
    require(not meta["restrictions"] and license_name in ("CC0", "Public domain"), word)
    pattern = r"cc-zero|cc0" if license_name == "CC0" else r"pd-self|pd-user"
    require(re.search(pattern, text, re.I), "check rights: " + word)
    if "assumed" in author.lower():
        # Resolve only original uploads with an explicit matching speaker credit.
        author = info["user"]
        require(author in ("Dvortygirl", "Xnux") and
                "recorded by " + author + "," in meta["description"] and
                "User:" + author in text, "unverified speaker: " + word)
    require(author and author.lower() in text.lower(), "no author: " + word)
    # Inspect length-prefixed Vorbis comments rather than the following binary bytes.
    start = data.index(b"\x03vorbis") + 7
    def number():
        nonlocal start
        value = int.from_bytes(data[start:start+4], "little")
        start += 4
        return value
    def field():
        nonlocal start
        size = number()
        start += size
        return data[start-size:start].decode("utf8")
    field()
    tags = {}
    for _ in range(number()):
        key, _, value = field().partition("=")
        tags.setdefault(key.upper(), set()).add(value)
    embedded = sorted({v for k in tags if "LICENSE" in k or "COPYRIGHT" in k for v in tags[k]})
    if embedded and not (license_name == "CC0" and all("CC0" in v for v in embedded)):
        require(author == "DroEsperanto" and tags.get("SWAC_SPEAK_NAME") == {author}
                and embedded == ["Creative Commons BY"] and "public domain" in text.lower(),
                "unresolved license: " + word)
    return dict(author=author, license=license_name, source=meta["source"],
                embedded=embedded, revision=revision["revid"], originalSHA1=info["sha1"])


def decode(exe, path):
    raw = subprocess.check_output([exe, "-v", "error", "-xerror", "-i", path, "-ac", "1",
                                   "-ar", str(RATE), "-f", "s16le", "-"])
    return array.array("h", raw)


def rms(samples):
    return math.sqrt(sum(x*x for x in samples)/len(samples))


def encode(exe, src, dst, length, codec='aac'):
    pcm = decode(exe, src)
    require(abs(len(pcm)/RATE - length) < 0.05, "duration " + src.name)
    peak = max(map(abs, pcm))
    require(peak > 300, "silent " + src.name)
    gain = min(9, -3 - 20*math.log10(peak/32768), -22 - 20*math.log10(rms(pcm)/32768))
    # Never trim to the API duration. Keep the entire recording and protect both edges.
    filters = f"aresample=44100,volume={gain:.3f}dB,adelay=150:all=1,apad=pad_dur=0.1"
    options = ["-profile:a", "aac_low", "-b:a", "64k"] if codec == "aac" else []
    subprocess.run([exe, "-v", "error", "-xerror", "-y", "-i", src, "-map_metadata", "-1",
                    "-af", filters, "-ac", "1", "-ar", str(RATE), "-c:a", codec, *options, "-flags:a", "+bitexact",
                    "-fflags", "+bitexact", dst], check=True)
    result = decode(exe, dst)
    require(abs(len(result)/RATE - len(pcm)/RATE - .25) < .03, "AAC length " + src.name)
    require(max(map(abs, result)) < 32767, "clipping " + src.name)
    start = round(.15*RATE)
    body = result[start:start+len(pcm)]
    # Compare the first/last audible 20 ms frames as well as overall energy.
    frames = [i for i in range(0, len(pcm)-881, 882) if rms(pcm[i:i+882]) > peak*.035]
    require(frames, "no speech energy " + src.name)
    for i in (frames[0], frames[-1]):
        ratio = rms(body[i:i+882]) / (rms(pcm[i:i+882]) * 10**(gain/20))
        require(.45 < ratio < 2, "edge energy " + src.name)
    return dict(codec=codec, sha256=hashlib.sha256(dst.read_bytes()).hexdigest(),
                seconds=round(len(pcm)/RATE + .25, 4), gainDB=round(gain, 3))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--ffmpeg", default="ffmpeg")
    args = parser.parse_args()
    pages = {p["title"]: p for f in OUT.glob("rights-*.json")
             for p in json.loads(f.read_text(encoding="utf-8-sig"))}
    rows = json.loads((OUT/"review.json").read_text(encoding="utf8"))
    stage = OUT / "encoded"
    stage.mkdir(exist_ok=True)
    catalog = {}
    hashes = set()
    lengths = {}
    for row in rows:
        word = row["term"]
        if row["status"] != "listen" or word == "potassium":
            continue
        lengths[word] = verify(row)
        src = OUT / "ogg" / (word + ".ogg")
        entry = attribution(row, pages[f"File:En-us-{word}.ogg"], src.read_bytes())
        require(word not in catalog and entry["originalSHA1"] not in hashes, "duplicate " + word)
        hashes.add(entry["originalSHA1"])
        catalog[word] = entry
    require(len(catalog) == 178, "unexpected snapshot")
    for word, entry in catalog.items():
        src = OUT / "ogg" / (word + ".ogg")
        dst = stage / (word+".m4a")
        try:
            result = encode(args.ffmpeg, src, dst, lengths[word])
        except ValueError as exc:
            if not str(exc).startswith(("edge energy", "clipping")):
                raise
            print("retry lossless", exc, flush=True)
            result = encode(args.ffmpeg, src, dst, lengths[word], "alac")
        entry.update(result)
    (stage/"index.json").write_bytes((json.dumps(catalog, sort_keys=True, indent=2)+"\n").encode())
    print(len(catalog), "verified in", stage)


if __name__ == "__main__":
    main()
