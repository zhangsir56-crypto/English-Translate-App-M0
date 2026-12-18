"""Build offline assets from the ranked Commons cache. Never fetch at runtime."""
from pathlib import Path
from fractions import Fraction
import json, hashlib, re, argparse, shutil
from collections import Counter
from build_recording_pack import require, ROOT, OUT
from build_listening_sheet import verify
from recording_signature import sign, check, local_key, PUBLIC

BASE = ROOT/'App/USRecordings'
CACHE = OUT/'extended'
STAGE = OUT/'extension-audio'


def rights(r, page, data):
    w, m = r['term'], r['metadata']
    rev = page['revisions'][0]
    body = rev['slots']['main']['content'].lower()
    author = m['author']
    license = m['license']
    require(license in ('CC BY-SA 3.0','CC BY-SA 4.0') and not m['restrictions'], 'license')
    require(page['imageinfo'][0]['sha1']==m['sha1'] and page['title']==f'File:En-us-{w}.ogg','changed')
    require(author and author.lower() in body and 'assumed' not in body and 'assumed' not in author.lower(),'author')
    require(m['source']=='https://commons.wikimedia.org/wiki/'+page['title'],'source')
    require('cc-by-sa-'+license[-3:] in body or
            (license.endswith('3.0') and 'migration=relicense' in body),'template')
    require(not re.search(rb'(?i)(license|copyright|artist)=',data[:4096]),'embedded')
    require(not re.search(r'\b(synthetic|tts|synthesized|robot|espeak)\b',body),'voice')
    return dict(author=author,license=license,source=m['source'],embedded=[],
                originalSHA1=m['sha1'],revision=rev['revid'])


def transcode(src, dst, seconds):
    import av
    import numpy as np
    def read(path):
        with av.open(str(path)) as f:
            res = av.AudioResampler(format='fltp',layout='mono',rate=44100)
            arrays=[item.to_ndarray()[0] for frame in f.decode(audio=0) for item in res.resample(frame)]
            arrays.extend(item.to_ndarray()[0] for item in res.resample(None))
        return np.concatenate(arrays)
    pcm=read(src)
    require(abs(len(pcm)/44100-seconds)<.05,'duration')
    peak=np.max(abs(pcm))
    rms=lambda a: float(np.sqrt(np.mean(a*a)))
    require(.01<peak<1.5,'peak')
    gain=min(2.8,.69/peak,.079/rms(pcm))
    padded=np.pad(pcm*gain,(6615,4410)).astype('float32')
    frames=np.flatnonzero(np.max(abs(pcm))*.035 < np.sqrt(np.mean(pcm[:len(pcm)//882*882].reshape(-1,882)**2,axis=1)))
    require(len(frames)>0,'silent')
    for codec in ('aac','alac'):
        with av.open(str(dst),'w',format='ipod') as out:
            stream=out.add_stream(codec,rate=44100)
            stream.codec_context.layout='mono'
            if codec=='aac':
                stream.codec_context.bit_rate=64000
            frame=av.AudioFrame.from_ndarray(padded[None,:],format='fltp',layout='mono')
            frame.sample_rate=44100
            frame.pts=0
            frame.time_base=Fraction(1,44100)
            for packet in stream.encode(frame)+stream.encode(None):
                out.mux(packet)
        result=read(dst)
        if abs(len(result)-len(padded))>1323 or np.max(abs(result))>=1:
            continue
        if all(.45 < rms(result[i:i+882])/rms(padded[i:i+882]) < 2
               for i in (6615+frames[0]*882,6615+frames[-1]*882)):
            return dict(sha256=hashlib.sha256(dst.read_bytes()).hexdigest(),codec=codec,
                        gainDB=round(float(20*np.log10(gain)),3),seconds=round(len(padded)/44100,4))
    raise ValueError('edges')


def main():
    parser=argparse.ArgumentParser()
    parser.add_argument('--install',action='store_true')
    parser.add_argument('--version',type=int,required=True)
    parser.add_argument('--rebuild',action='store_true')
    args=parser.parse_args()
    STAGE.mkdir(exist_ok=True)
    pages={p['title']:p for f in OUT.glob('extended-rights-*.json') for p in json.loads(f.read_text(encoding='utf-8-sig'))}
    queue=json.loads((OUT/'queue.json').read_bytes())
    catalog=json.loads((BASE/'index.json').read_bytes())
    if args.rebuild:
        catalog={k:v for k,v in catalog.items() if not v['license'].startswith('CC BY-SA')}
    seen={v['originalSHA1'] for v in catalog.values()}
    extra, added, rejected = {}, {}, {}
    for r in queue:
        w=r['term']
        if w in catalog:
            continue
        try:
            require(re.fullmatch('[a-z]{3,12}',w) and w not in ('potassium','complimentary'),'word')
            m=r['metadata']
            require(m['sha1'] not in seen,'duplicate')
            page=pages['File:En-us-'+w+'.ogg']
            src=CACHE/(w+'.ogg')
            require(src.is_file(),'pending')
            seconds=verify(dict(r,status='listen'),CACHE)
            entry=rights(r,page,src.read_bytes())
            entry.update(transcode(src,STAGE/(w+'.m4a'),seconds))
            seen.add(m['sha1'])
            (added if r['hits']>=2 else extra)[w]=entry
        except (ValueError,KeyError,OSError) as e:
            rejected[w]=str(e)
    (OUT/'held.json').write_text(json.dumps(rejected,indent=2),encoding='utf8')
    print('pages',len(pages),'added',len(added),'extra',len(extra),'held',Counter(rejected.values()).most_common(12))
    if not args.install:
        return
    previous=set(json.loads((BASE/'index.json').read_bytes()))
    require(previous <= set(catalog)|set(added), "would lose bundled recordings")
    data=sign(local_key(),args.version,extra,STAGE)
    check(data,PUBLIC.read_bytes())
    target=OUT/f'American-English-{args.version}.uspack'
    if target.exists() and target.read_bytes()!=data:
        raise ValueError('Use a new version')
    if not args.rebuild and (BASE/'manifest.json').exists():
        require(not added,"Run --rebuild explicitly to update the app bundle")
    if not target.exists():
        with target.open("xb") as out:
            out.write(data)
    if not added:
        return
    for word in added:
        shutil.copyfile(STAGE/(word+'.m4a'),BASE/(word+'.m4a'))
    catalog.update(added)
    (BASE/'index.json').write_bytes((json.dumps(catalog,sort_keys=True,indent=2)+'\n').encode())
    (BASE/'manifest.json').write_bytes((json.dumps(dict(count=len(catalog),version=args.version,
        sha256=hashlib.sha256((BASE/'index.json').read_bytes()).hexdigest()))+'\n').encode())


if __name__=='__main__':
    main()
