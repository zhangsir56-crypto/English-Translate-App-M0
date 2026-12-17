"""Generate a desktop listening sheet from the decoded iOS pack, new words first."""
import argparse
import hashlib
import html
import json
import sys
import wave

from build_listening_sheet import OUT, PAGE
from build_recording_pack import RATE, ROOT, decode, require


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--ffmpeg", default="ffmpeg")
    args = parser.parse_args()
    folder = ROOT / "App/USRecordings"
    index = json.loads((folder / "index.json").read_text(encoding="utf8"))
    pilot = {r["term"] for r in json.loads((OUT / "pilot.json").read_text(encoding="utf8"))}
    target = OUT / "decoded"
    target.mkdir(exist_ok=True)
    items = []
    for i, word in enumerate(sorted(index, key=lambda w: (w in pilot, w)), 1):
        record = index[word]
        media = folder / (word+".m4a")
        require(hashlib.sha256(media.read_bytes()).hexdigest() == record["sha256"], word)
        pcm = decode(args.ffmpeg, media)
        if sys.byteorder == "big":
            pcm.byteswap()
        with wave.open(str(target / (word+".wav")), "wb") as wav:
            wav.setparams((1, 2, RATE, 0, "NONE", "not compressed"))
            wav.writeframes(pcm.tobytes())
        label = "首批原件已听" if word in pilot else "新增"
        items.append(f"""<section><div><small>{i:03} · {label} · {record['codec'].upper()}</small>
        <b>{word}</b><br><a href="{html.escape(record['source'])}" target="_blank" rel="noopener noreferrer">
        {html.escape(record['author'])} · {html.escape(record['license'])}</a></div>
        <audio controls preload="none" src="decoded/{word}.wav"></audio>
        <select aria-label="{word}" data-word="{word}"><option>待听</option><option>通过</option>
        <option>口音待核</option><option>读音不符</option><option>截断或杂音</option><option>其他问题</option></select></section>""")
    page = PAGE.replace("100 词", f"{len(items)} 词 · 离线包复听").replace(" / 100", f" / {len(items)}")
    page = page.replace("请用桌面版", "前 79 条为新增录音。全部取自打包文件解码后音频。请用桌面版")
    page = page.replace("M38-listening.json", "M383-listening.json")
    (OUT / "pack.html").write_text(page.replace("<!--items-->", "\n".join(items)), encoding="utf8")
    print(len(items), "playable copies generated")


if __name__ == "__main__":
    main()
