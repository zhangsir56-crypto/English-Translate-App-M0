"""Bundle only complete, source-verified pairs from the speaker shortlist."""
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
    if key in existing:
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
    additions = []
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
        additions.extend(prepared)
        for row in group:
            decisions[filename(row['file'])] = 'bundled' if args.install or word in existing else 'ready'
    if args.install:
        require('missing original' not in decisions.values(), 'finish downloads first')
        install(additions,read(BASE/'manifest.json')['version']+1)
    (OUT/'speakers-audit.json').write_bytes(json.dumps(decisions,indent=2,ensure_ascii=False).encode())
    print(collections.Counter(decisions.values()))
    print('paired',[key for key,_,_ in additions if '@' not in key])


if __name__=='__main__':
    main()
