"""Verify the shipped bytes independently, then build an offline audition page."""
from pathlib import Path
from io import BytesIO
import argparse, hashlib, html, json, re, wave
import av
from recording_signature import check, PUBLIC
from build_recording_pack import require, OUT, ROOT
from build_listening_sheet import PAGE


def read_pack(data):
    header = check(data, PUBLIC.read_bytes())
    pos = 72 + int.from_bytes(data[68:72], "big")
    for record in header["entries"]:
        end = pos + record["size"]
        yield record["word"], record, data[pos:end]
        pos = end


def make_preview(blob, destination, expected):
    with av.open(BytesIO(blob)) as f:
        require(len(f.streams)==1 and f.streams.audio[0].codec_context.sample_rate==44100, "format")
        resampler = av.AudioResampler(format="s16", layout="mono", rate=44100)
        frames = [x.to_ndarray().tobytes() for frame in f.decode(audio=0) for x in resampler.resample(frame)]
        frames.extend(x.to_ndarray().tobytes() for x in resampler.resample(None))
    samples = b"".join(frames)
    require(abs(len(samples)/88200-expected)<.031, destination.name)
    with wave.open(str(destination),"wb") as out:
        out.setparams((1,2,44100,0,"NONE",""))
        out.writeframes(samples)


def main():
    parser=argparse.ArgumentParser()
    parser.add_argument("pack", type=Path)
    args=parser.parse_args()
    folder=ROOT/"App/USRecordings"
    catalog=json.loads((folder/"index.json").read_bytes())
    data=args.pack.read_bytes()
    header=check(data,PUBLIC.read_bytes())
    version=header["version"]
    output=OUT/f"试听-v{version}"
    output.mkdir(exist_ok=True)
    words=set(catalog)|{"complimentary","potassium"}
    hashes={r["originalSHA1"] for r in catalog.values()}
    items=[]
    summary=[]
    def add(word,r,blob,label):
        require(re.fullmatch("[a-z]{3,12}",word) and r["source"]==f"https://commons.wikimedia.org/wiki/File:En-us-{word}.ogg",word)
        require(hashlib.sha256(blob).hexdigest()==r["sha256"],word)
        require(r["license"] in ("CC BY-SA 3.0","CC BY-SA 4.0"),word)
        make_preview(blob,output/(word+".wav"),r["seconds"])
        version=r['license'][-3:]
        items.append(f"""<section data-label="{label}" data-term="{word}"><div>
        <small>{len(items)+1:04} · {label}</small> <b>{word}</b><br>
        <a href="{html.escape(r['source'])}" target="_blank" rel="noreferrer">{html.escape(r['author'])}</a>
        · <a href="https://creativecommons.org/licenses/by-sa/{version}/" target="_blank" rel="noreferrer">{r['license']}</a></div>
        <audio controls preload="none" src="{word}.wav"></audio>
        <select data-word="{word}" aria-label="{word}"><option>待听</option><option>通过</option><option>读音存疑</option><option>音质问题</option></select></section>""")
        summary.append(dict(r,word=word,group=label))
    for word,r in catalog.items():
        if r["license"].startswith("CC BY-SA"):
            add(word,r,(folder/(word+".m4a")).read_bytes(),"新增内置")
    builtin=len(items)
    for word,r,blob in read_pack(data):
        require(word not in words and r["originalSHA1"] not in hashes,word)
        words.add(word)
        hashes.add(r["originalSHA1"])
        add(word,r,blob,"扩展包")
    count=len(items)
    page=PAGE.replace("100 词",f"v{version} · 本轮新增 {count} 词").replace(" / 100",f" / {count}")
    page=page.replace("请用桌面版",f"新增内置 {builtin} 条，扩展包 {count-builtin} 条。OGG 转码、调整音量并增加首尾静音，试听副本转为 WAV，沿用各条原许可。请用桌面版")
    page=page.replace("<!--items-->","\n".join(items)).replace("M38-listening.json",f"US-v{version}-review.json")
    page=page.replace("</header>",'<input type="search" placeholder="搜索英文单词" aria-label="搜索" id="query"></header>')
    page=page.replace("</script>", """document.querySelector('#query').oninput=e=>{
    for(const s of document.querySelectorAll('section'))s.style.display=s.dataset.term.includes(e.target.value.trim().toLowerCase())?'':'none'
    };</script>""")
    (output/"index.html").write_text(page,encoding="utf8")
    (output/"credits.json").write_text(json.dumps(summary,ensure_ascii=False,indent=2),encoding="utf8")
    print("verified",builtin,count-builtin,"combined",len(words)-1,"bytes",len(data),hashlib.sha256(data).hexdigest())


if __name__=="__main__":
    main()
