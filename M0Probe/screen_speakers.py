"""Select two distinct US speakers, never combining this with alternate readings."""
import collections
import json
import sqlite3
import re
from urllib.parse import unquote
from review_recordings import ROOT, OUT, filename
from screen_readings import PAIRS

# Explicitly reviewed spellings. Numbered files alone don't establish a new speaker.
WORDS = set('belarus china five japan mercury pole turkey aardvark berry burial burrow catholic comparative dog estrogen ferry four goon hafnium happy irony marry notwithstanding one parallel shenanigan sparrow teens thrice various'.split())


def speaker(row):
    name = row['metadata']['author'].removeprefix('recorded by ').rstrip('.')
    return name.removeprefix('Speaker: ').split(' Recorder: ')[0]


def rank(row):
    w = row['term'].lower()
    title = filename(row['file'])
    stem = title.rsplit('.', 1)[0].lower()
    m = row['metadata']
    if not speaker(row) or 'assumed' in speaker(row).lower() or m['restrictions']:
        return None
    if not (1000 <= m['size'] <= 500000 and unquote(m['url'].split('/')[-1]).replace('_',' ') == title):
        return None
    if re.search(r'\b(synthetic|tts|synthesized|espeak|robot)\b',m['description'],re.I):
        return None
    if stem == 'en-us-'+w:
        return 0
    if row['tagged'] and title.startswith('LL-Q1860 (eng)-') and title.endswith('-'+row['term']+'.wav'):
        return 1
    if stem == 'en-us-'+w+'-2' and w in ('belarus','irony','notwithstanding'):
        return 2
    if stem == 'en-us-ne-'+w and speaker(row)=='Tharthan' and 'New England' in m['description']:
        return 3
    return None


def valid_pair(word, first, second):
    if word not in WORDS or word in PAIRS:
        return False
    for item in (first,second):
        if not item.get('speaker') or any(k in item for k in ('reading','readingLabel','articleMatch')):
            return False
        if item['speaker'] not in item['author']:
            return False
    return first['source'] != second['source'] and all(first[k].strip().casefold()!=second[k].strip().casefold()
               for k in ('speaker','originalSHA1','sha256'))


def screen():
    def load(name):
        return json.loads((OUT/(name+'.json')).read_bytes())
    todo = {k for k,v in load('remaining-audit').items() if v=='ambiguous mapping'} - set(load('readings-audit'))
    if len(todo)!=278:
        raise ValueError('unexpected speaker baseline')
    db = sqlite3.connect((ROOT/'Core/CMUdict.sqlite').as_uri()+'?mode=ro',uri=True)
    single = {w for w,i in db.execute('select word,ipa from pronunciation where ipa is not null') if len(json.loads(i))==1}
    db.close()
    groups = collections.defaultdict(dict)
    decisions = dict.fromkeys(sorted(todo),'not a verified speaker pair')
    for row in load('review'):
        title = filename(row['file'])
        word = row['term'].lower()
        if title in todo and word in WORDS and word in single and word not in PAIRS and rank(row) is not None:
            groups[word][title] = row
    selected = []
    for word, group in sorted(groups.items()):
        if len(group)==2 and len({speaker(r).casefold() for r in group.values()})==2:
            selected.extend(sorted(group.values(),key=lambda r:(rank(r),filename(r['file']))))
    return decisions, selected


if __name__=='__main__':
    decisions, rows = screen()
    print(len(rows),[r['term'] for r in rows[::2]],flush=True)
    (OUT/'speaker-inspect.json').write_bytes(json.dumps(rows,ensure_ascii=False).encode())
