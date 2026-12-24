"""Choose a single primary recording per verified pronunciation."""
import argparse
import collections
import json
import av
from audit_and_bundle import cached, provenance, STAGE
from build_recording_pack import OUT, require
from expand_recordings import transcode
from promote_recordings import BASE, read, install
from review_recordings import filename
from screen_speakers import screen, speaker, rank, valid_pair


def prepare(row, page, key, existing):
    src = OUT/'originals'/(row['metadata']['sha1']+'.audio')
    require(src.is_file(), 'missing original')
    info = provenance(row, page, src.read_bytes(), allow_recorder=True)
    info['speaker'] = speaker(row)
    if rank(row)==3:
        info['region'] = '新英格兰'
    if key in existing and existing[key]['originalSHA1']==info['originalSHA1']:
        require(all(existing[key].get(k)==v for k,v in info.items()), 'different existing entry')
        return key, existing[key], (BASE/(key+'.m4a')).read_bytes()
    with av.open(str(src)) as container:
        require(len(container.streams.audio)==1, 'stream')
        track = container.streams.audio[0]
        seconds = float(track.duration * track.time_base)
        require(.30 <= seconds <= 3.5, 'duration')
    dst = STAGE/(key+'.m4a')
    info.update(transcode(src, dst, seconds))
    return key, info, dst.read_bytes()


def quality(data, info):
    """Compare pre-screened native recordings, not pronunciation or meaning."""
    from io import BytesIO
    import numpy as np
    with av.open(BytesIO(data)) as f:
        samples = np.concatenate([frame.to_ndarray().astype(float).ravel() for frame in f.decode(audio=0)])
    peak = np.abs(samples).max()
    require(peak > 0, 'silent')
    samples /= peak
    energy = np.sqrt(np.mean(samples[:len(samples)//882*882].reshape(-1,882)**2,axis=1))
    voice = np.flatnonzero(energy > energy.max()*.07)
    require(len(voice)>0, 'no voice')
    span = (voice[-1]-voice[0]+1)*.02
    core = energy[voice[0]:voice[-1]+1]
    contrast = 20*np.log10((np.percentile(core,90)+1e-6)/(np.percentile(core,10)+1e-6))
    # Prefer unmarked US examples to dialect-specific ones. Padded edges, dynamics,
    # level and speech duration outrank file size; these are only technical proxies.
    return (not info.get('region'), bool(voice[0]>=6 and len(energy)-voice[-1]>=4),
            bool(.22<=span<=2.4), round(float(min(contrast,35)),1), -abs(info['gainDB']), -len(data))


def install_best(chosen, archive):
    import hashlib
    current = read(BASE/'index.json')
    manifest = read(BASE/'manifest.json')
    if manifest['version'] != 10:
        install(chosen, max(11,manifest['version']+1))
        return
    # One-time v10 migration. Verify both copies before moving any resource.
    require(len(chosen)==29 and len(archive)==58, 'incomplete selection')
    backup = OUT/'speaker-v10'
    backup.mkdir(exist_ok=True)
    for key,info,data in archive:
        require(current[key]==info and hashlib.sha256(data).hexdigest()==info['sha256'],key)
        dest = backup/(key+'.m4a')
        require(not dest.exists() or dest.read_bytes()==data,key)
        dest.write_bytes(data)
        require(dest.read_bytes()==data,key)
    (backup/'index.json').write_bytes((BASE/'index.json').read_bytes())
    (backup/'manifest.json').write_bytes((BASE/'manifest.json').read_bytes())
    for word,info,data in chosen:
        second = BASE/(word+'@2.m4a')
        require(second.resolve().parent==BASE.resolve() and second.read_bytes()==(backup/second.name).read_bytes(),word)
        second.replace(backup/second.name)
        (BASE/(word+'.m4a')).write_bytes(data)
        current.pop(word+'@2')
        current[word]=info
    index=(json.dumps(current,sort_keys=True,indent=2)+'\n').encode()
    (BASE/'index.json').write_bytes(index)
    (BASE/'manifest.json').write_bytes((json.dumps(dict(version=11,count=len(current),
        sha256=hashlib.sha256(index).hexdigest()))+'\n').encode())


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--install', action='store_true')
    args = parser.parse_args()
    decisions, rows = screen()
    require(rows == cached('speaker-inspect.json'), 'rerun screening')
    pages = {p['title'][5:]:p for f in OUT.glob('remaining-rights-*.json') for p in read(f)}
    existing = read(BASE/'index.json')
    STAGE.mkdir(exist_ok=True)
    groups = collections.defaultdict(list)
    for row in rows:
        groups[row['term'].lower()].append(row)
    additions, archive = [], []
    for word, group in groups.items():
        prepared = []
        for key,row in zip((word,word+'@2'),group,strict=True):
            title = filename(row['file'])
            try:
                prepared.append(prepare(row,pages[title],key,existing))
                decisions[title] = 'incomplete pair'
            except (ValueError,KeyError,IndexError,OSError,TypeError) as error:
                decisions[title] = str(error)[:100]
        if len(prepared)!=2 or not valid_pair(word, prepared[0][1], prepared[1][1]):
            continue
        archive.extend(prepared)
        best = max(range(2), key=lambda i:quality(prepared[i][2],prepared[i][1]))
        _,info,data = prepared[best]
        additions.append((word,info,data))
        for i,row in enumerate(group):
            decisions[filename(row['file'])] = ('bundled' if args.install else 'ready') if i==best else 'reserve'
    if args.install:
        require('missing original' not in decisions.values(), 'finish downloads first')
        install_best(additions, archive)
    (OUT/'speakers-audit.json').write_bytes(json.dumps(decisions,indent=2,ensure_ascii=False).encode())
    print(collections.Counter(decisions.values()))
    print('selected',[key for key,_,_ in additions if '@' not in key])


if __name__=='__main__':
    main()
