"""Check the cached pilot and generate an offline human listening sheet."""
import hashlib
import html
import json
import re
from pathlib import Path
from urllib.parse import urlsplit

OUT = Path(__file__).resolve().parent / "build/m38"


def verify(row, directory=OUT / "ogg"):
    word = row["term"]
    meta = row["metadata"]
    if not re.fullmatch("[a-z]{3,12}", word) or row["status"] != "listen":
        raise ValueError(word)
    data = (directory / (word + ".ogg")).read_bytes()
    if len(data) != meta["size"] or hashlib.sha1(data).hexdigest() != meta["sha1"]:
        raise ValueError("hash: " + word)
    offset = 0
    sequence = 0
    rate = None
    while offset < len(data):
        page = data[offset:]
        if len(page) < 27 or page[:5] != b"OggS\x00" or int.from_bytes(page[18:22], "little") != sequence:
            raise ValueError("page: " + word)
        start = 27 + page[26]
        if sequence == 0:
            packet = page[start:]
            if packet[:7] != b"\x01vorbis" or not page[5] & 2:
                raise ValueError("header: " + word)
            rate = int.from_bytes(packet[12:16], "little")
        offset += start + sum(page[27:start])
        sequence += 1
    if offset != len(data) or not page[5] & 4 or not rate:
        raise ValueError("truncated: " + word)
    duration = int.from_bytes(page[6:14], "little") / rate
    if not 0 < duration <= 5:
        raise ValueError("duration: " + word)
    return duration


def main():
    rows = json.loads((OUT / "pilot.json").read_text(encoding="utf8"))
    if len(rows) != 100 or len({row["term"] for row in rows}) != 100:
        raise ValueError("invalid queue")
    items = []
    seconds = []
    for i, row in enumerate(rows, 1):
        seconds.append(verify(row))
        word = row["term"]
        m = row["metadata"]
        if urlsplit(m["source"]).netloc != "commons.wikimedia.org" or not m["source"].startswith("https://"):
            raise ValueError("source")
        flag = ""
        if abs(seconds[-1] - m["duration"]) > 0.05:
            print("duration mismatch", word, seconds[-1], m["duration"])
            flag = "<br><strong>时长有差异，请复核首尾</strong>"
        tags = re.findall(rb"(?i)license=([ -~]{2,100})", (OUT / "ogg" / (word + ".ogg")).read_bytes()[:4096])
        if any(b"CC0" not in tag or m["license"] != "CC0" for tag in tags):
            print("license review", word)
            flag += "<br><strong>内嵌许可待核，仅供试听</strong>"
        items.append(f"""<section><div><small>{i:03}</small> <b>{word}</b>{flag}<br>
        <a href="{html.escape(m['source'])}" target="_blank" rel="noopener noreferrer">{html.escape(m['author'])} · {html.escape(m['license'])}</a></div>
        <audio controls preload="none" src="ogg/{word}.ogg"></audio>
        <select aria-label="{word}" data-word="{word}"><option>待听</option><option>通过</option>
        <option>口音待核</option><option>读音不符</option><option>截断或杂音</option><option>其他问题</option></select></section>""")
    (OUT / "listen.html").write_text(PAGE.replace("<!--items-->", "\n".join(items)), encoding="utf8")
    print(len(items), min(seconds), max(seconds), sum(seconds))


PAGE = """<!DOCTYPE html><html lang="zh-CN"><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>M3 美式录音试听</title>
<style>
body{font:16px system-ui;background:#f5f6f8;color:#162844;max-width:940px;margin:auto;padding:16px}
header{position:sticky;top:0;background:#f5f6f8;z-index:2;padding:12px 0;border-bottom:1px solid #bbc}
h1{font-size:23px;margin:0}p,small,a{color:#536780;font-size:14px}
section{display:flex;align-items:center;justify-content:space-between;flex-wrap:wrap;background:white;
margin:8px 0;padding:16px;gap:8px;border-radius:12px}section div{width:250px;overflow-wrap:anywhere}
strong{color:#993806;font-size:14px}b{font-size:20px}button,select{font:inherit;padding:7px;border-radius:7px;border:1px solid #b5c5d5}
button{background:#184997;color:white}audio{max-width:100%}
</style>
<header><h1>美式录音试听 · 100 词</h1>
<p>请用桌面版 Edge 或 Chrome 打开。核对读音、美式口音、首尾与杂音。仅来源链接需要联网。关闭前请导出结果。</p>
<label>倍速 <select id="speed"><option>0.5</option><option>0.75</option><option selected>1</option>
<option>1.25</option><option>1.5</option></select></label>
<button id="export">导出试听结果</button> <span id="progress">已听评 0 / 100</span></header>
<!--items-->
<script>
const list=[...document.querySelectorAll('audio')], choices=[...document.querySelectorAll('[data-word]')];
const speed=document.querySelector('#speed');
speed.onchange=()=>list.forEach(a=>a.playbackRate=Number(speed.value));
list.forEach(a=>a.onplay=()=>{list.forEach(b=>{if(b!==a)b.pause()});a.playbackRate=Number(speed.value)});
choices.forEach(c=>c.onchange=()=>document.querySelector('#progress').textContent='已听评 '+choices.filter(x=>x.selectedIndex).length+' / 100');
document.querySelector('#export').onclick=()=>{
 const data=choices.map(c=>({word:c.dataset.word,result:c.value}));
 const a=document.createElement('a');
 a.href=URL.createObjectURL(new Blob([JSON.stringify(data,null,2)],{type:'application/json'}));
 a.download='M38-listening.json';a.click();setTimeout(()=>URL.revokeObjectURL(a.href),1000);
};
</script></html>"""


if __name__ == "__main__":
    main()
