"""Audit labelled pairs together. A CMU variant alone never establishes a sense."""
import argparse
import collections
import json
import av
from audit_and_bundle import cached, provenance, STAGE
from build_recording_pack import OUT, require
from expand_recordings import transcode
from promote_recordings import BASE, read, install
from review_recordings import filename
from screen_readings import screen, PAIRS, reading_label, complete_pair


def prepare(row, pages, existing):
    title = filename(row['file'])
    word = row['term'].lower()
    kind = row['reading']
    if word in PAIRS and kind == PAIRS[word][1]:
        word += '@2'
    src = OUT/'originals'/(row['metadata']['sha1']+'.audio')
    require(src.is_file(), 'missing original')
    info = provenance(row, pages[title], src.read_bytes())
    info.update(reading=kind, readingLabel=reading_label(row['term'].lower(), kind))
    if word in existing:
        require(all(existing[word].get(k)==v for k,v in info.items()), 'different existing entry')
        return word, existing[word], (BASE/(word+'.m4a')).read_bytes()
    with av.open(str(src)) as container:
        require(len(container.streams.audio)==1, 'stream')
        track = container.streams.audio[0]
        seconds = float(track.duration * track.time_base)
        require(.30 <= seconds <= 3.5, 'duration')
    dst = STAGE/(word+'.m4a')
    info.update(transcode(src, dst, seconds))
    return word, info, dst.read_bytes()


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--install', action='store_true')
    args = parser.parse_args()
    decisions, rows = screen()
    require(rows == cached('reading-inspect.json'), 'rerun screening')
    pages = {p['title'][5:]:p for f in OUT.glob('remaining-rights-*.json') for p in read(f)}
    existing = read(BASE/'index.json')
    STAGE.mkdir(exist_ok=True)
    groups = collections.defaultdict(list)
    for r in rows:
        groups[r['term'].lower()].append(r)
    additions = []
    for word, group in groups.items():
        prepared = []
        for r in group:
            title = filename(r['file'])
            try:
                prepared.append((title, prepare(r, pages, existing)))
            except (ValueError, KeyError, IndexError, OSError, TypeError) as error:
                decisions[title] = str(error)[:100]
        if word in PAIRS and not complete_pair(word, [item for _,item in prepared]):
            for title,_ in prepared:
                decisions[title] = 'incomplete pair'
            continue
        for title,item in prepared:
            additions.append(item)
            decisions[title] = 'bundled' if args.install or item[0] in existing else 'ready'
    if args.install:
        require('missing original' not in decisions.values(), 'finish downloads first')
        install(additions, max(9, read(BASE/'manifest.json')['version']+1))
    (OUT/'readings-audit.json').write_bytes(json.dumps(decisions,indent=2,ensure_ascii=False).encode())
    print(collections.Counter(decisions.values()))
    print('paired',sorted(key[:-2] for key,_,_ in additions if key.endswith('@2')))


if __name__=='__main__':
    main()
