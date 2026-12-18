"""Review all previous holds and remaining source titles, one decision per file."""
from pathlib import Path
import json, re, sqlite3, collections
from urllib.parse import unquote
from review_recordings import OUT, ROOT, filename

def load(name):
    return json.loads((OUT/name).read_bytes())

def screen(title, rows, readings, cases):
    r=rows[0]
    m=r['metadata']
    term=r['term']
    word=term.lower()
    if word=='potassium':
        return 'author mismatch'
    if len(rows)!=1 or cases[word]>1:
        return 'ambiguous mapping'
    if not re.fullmatch('[A-Za-z]{2,20}',term) or word in ('con','prn','aux','nul'):
        return 'not a single supported word'
    if readings.get(word,0)!=1:
        return 'missing or multiple US readings'
    if m['license'] not in ('CC0','Public domain','CC BY-SA 3.0','CC BY-SA 4.0','CC BY 4.0','CC BY 3.0','CC BY 2.5') or m['restrictions']:
        return 'license review'
    if not m['author'] or 'assumed' in m['author'].lower():
        return 'unconfirmed author'
    stem=title.rsplit('.',1)[0]
    if not (stem.lower()=='en-us-'+word or (stem.startswith('LL-Q1860 (eng)-') and stem.endswith('-'+term) and r['tagged'])):
        return 'unconfirmed word or accent'
    if re.search(r'\b(synthetic|tts|generated|synthesized|robot|espeak|ai)\b',m['description'],re.I):
        return 'voice review'
    if not (0.35<=m['duration']<=3 and 1000<=m['size']<=500000 and re.fullmatch('[0-9a-f]{40}',m['sha1'])):
        return 'format review'
    if not m['url'].startswith('https://upload.wikimedia.org/wikipedia/commons/') or unquote(m['url'].split('/')[-1]).replace('_',' ')!=title:
        return 'file reference'
    return 'review original'

def main():
    rows=load('review.json')
    baseline=json.loads((ROOT/'App/USRecordings/index.json').read_bytes())
    initial={v['originalSHA1'] for v in baseline.values() if 'originalFormat' not in v and not v['license'].startswith('CC BY-SA')}
    queued={r['metadata']['sha1'] for r in load('queue.json')}
    cases=collections.Counter(r['term'].lower() for r in rows)
    db=sqlite3.connect((ROOT/'Core/CMUdict.sqlite').as_uri()+'?mode=ro',uri=True)
    readings={w:len(json.loads(i)) for w,i in db.execute('select word,ipa from pronunciation where ipa is not null')}
    db.close()
    rest=collections.defaultdict(list)
    for r in rows:
        if r['metadata'] and r['metadata']['sha1'] not in initial|queued:
            rest[filename(r['file'])].append(r)
    decisions={title:screen(title,values,readings,cases) for title,values in rest.items()}
    if len(rest)!=2168:
        raise ValueError("snapshot mismatch")
    (OUT/'remaining.json').write_text(json.dumps(sorted(rest)),encoding='utf8')
    (OUT/'screen.json').write_text(json.dumps(decisions,ensure_ascii=False),encoding='utf8')
    todo=[rest[k][0] for k,v in decisions.items() if v=='review original']
    (OUT/'inspect.json').write_text(json.dumps(todo,ensure_ascii=False),encoding='utf8')
    print(collections.Counter(decisions.values()))

if __name__=='__main__':
    main()
