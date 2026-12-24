"""Prioritize words from local course samples without uploading course text."""
from review_recordings import OUT, ROOT, classify, filename
from collections import Counter
from pathlib import Path
import json, re, sqlite3, sys


def rank(paths):
    from pypdf import PdfReader
    freq = Counter()
    for path in paths:
        for page in PdfReader(path).pages:
            freq.update(re.findall(r"[a-z]+(?:'[a-z]+)?", page.extract_text().lower()))
    rows = json.loads((OUT/'review.json').read_text(encoding='utf8'))
    counts = Counter(r['term'].lower() for r in rows)
    uses = Counter(filename(r['file']) for r in rows)
    db = sqlite3.connect((ROOT/'Core/CMUdict.sqlite').as_uri()+'?mode=ro',uri=True)
    readings = {w:len(json.loads(i)) for w,i in db.execute('select word,ipa from pronunciation where ipa is not null')}
    db.close()
    choices = []
    for r in rows:
        m = r['metadata']
        w = r['term']
        if not m or m['license'] not in ('CC BY-SA 3.0','CC BY-SA 4.0') or 'assumed' in m['author'].lower():
            continue
        if classify(r,m,readings.get(w),counts[w.lower()]==1 and uses[filename(r['file'])]==1,
                    licenses={'CC BY-SA 3.0','CC BY-SA 4.0'}) != 'listen':
            continue
        if m['url'].split('/')[-1] != 'En-us-'+w+'.ogg':
            continue
        r.update(hits=freq[w],status='candidate')
        choices.append(r)
    choices.sort(key=lambda r:(-r['hits'],r['term']))
    (OUT/'queue.json').write_text(json.dumps(choices,ensure_ascii=False), encoding='utf8')
    print('samples',len(paths),'candidates',len(choices),'course matches',sum(r['hits']>0 for r in choices))


if __name__ == '__main__':
    rank(sys.argv[1:])
