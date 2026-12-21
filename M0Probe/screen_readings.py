"""Classify the previous holds without using CMU ordering to guess what a speaker said."""
import collections
import json
import re
import sqlite3
from urllib.parse import unquote
from review_recordings import OUT, ROOT, filename

# The suffix is part of the Commons title. Only these explicitly labelled pairs
# may share a headword. The first is the default example, not a context prediction.
PAIRS = {
    'close': ('adj', 'verb'), 'object': ('noun', 'verb'), 'wind': ('air', 'turn'),
    'produce': ('verb', 'noun'), 'increase': ('verb', 'noun'), 'estimate': ('noun', 'verb'),
    'conflict': ('noun', 'verb'), 'attribute': ('noun', 'verb'), 'approximate': ('adj', 'verb'),
    'affiliate': ('noun', 'verb'), 'articulate': ('adj', 'verb'), 'incense': ('noun', 'verb'),
    'suspect': ('noun-adj', 'verb'), 'the': ('unstressed', 'stressed')
}
SINGLES = {'frequent':'adj', 'imprint':'noun', 'live':'verb', 'record':'noun', 'sow':'noun'}
BUNDLED_PAIRS = PAIRS | {'record': ('noun', 'verb'), 'live': ('verb', 'adj')}
LABELS = {'adj':'形容词', 'noun':'名词', 'verb':'动词', 'noun-adj':'名词或形容词',
          'air':'名词 · 风', 'turn':'动词 · 缠绕', 'stressed':'重读', 'unstressed':'弱读'}
# Brief usage cues for the picker, not additional dictionary senses.
CUES = {
    'affiliate': ('附属机构', '使隶属'), 'approximate': ('大致的', '接近'),
    'articulate': ('善表达的', '清楚表达'), 'attribute': ('属性', '归因于'),
    'close': ('靠近的', '关闭'), 'conflict': ('冲突', '抵触'),
    'estimate': ('估计值', '估算'), 'incense': ('香', '激怒'),
    'increase': ('增幅', '增加'), 'object': ('物体', '反对'),
    'produce': ('生产', '农产品'), 'suspect': ('嫌疑人／可疑的', '怀疑'),
}


def reading_label(word, kind):
    if (word, kind) == ('record', 'verb'):
        return '动词 · 录制'
    if (word, kind) == ('live', 'adj'):
        return '现场的 · 直播'
    if (word, kind) == ('read', 'present'):
        return '现在时 · 阅读'
    if kind == 'sample':
        return '多读音示例'
    if word in CUES:
        return LABELS[kind]+' · '+CUES[word][PAIRS[word].index(kind)]
    if word in SINGLES:
        return {'record':'名词 · 记录','live':'动词 · 生活','sow':'名词 · 母猪',
                'imprint':'名词 · 印记','frequent':'形容词 · 频繁的'}[word]
    return LABELS[kind]


# Do not serve an unspecified recording when the meaning can change its reading.
HOLD = {'lead','read','dove','resume','desolate','reject','torment','transfer','insult',
        'subordinate','lived','august','fine','abs','ross','tuna','welsh'}


def classify(r, readings, prior):
    w = r['term'].lower()
    title = filename(r['file'])
    if len(readings.get(w, [])) < 2:
        return 'no multiple readings'
    if prior == 'ambiguous mapping' and w not in PAIRS:
        return 'other candidates'
    labels = PAIRS.get(w, (SINGLES.get(w),))
    for suffix in labels:
        if suffix and title == f'En-us-{w}-{suffix}.ogg':
            return suffix
    if w in PAIRS or w in SINGLES or w in HOLD:
        return 'unresolved sense'
    if title.lower().rsplit('.', 1)[0] == 'en-us-' + w or (
            r['tagged'] and title.startswith('LL-Q1860 (eng)-') and title.endswith('-'+r['term']+'.wav')):
        return 'sample'
    return 'title review'


def complete_pair(word, items):
    return (len(items)==2 and {item[0] for item in items}=={word,word+'@2'}
            and len({item[1]['sha256'] for item in items})==2)


def screen():
    load = lambda name: json.loads((OUT/name).read_bytes())
    audit = load('remaining-audit.json')
    db = sqlite3.connect((ROOT/'Core/CMUdict.sqlite').as_uri()+'?mode=ro', uri=True)
    readings = {w:json.loads(i) for w,i in db.execute('select word,ipa from pronunciation where ipa is not null')}
    db.close()
    decisions = {}
    selected = []
    for r in load('review.json'):
        title = filename(r['file'])
        prior = audit.get(title)
        if prior != 'missing or multiple US readings' and not (
                prior == 'ambiguous mapping' and r['term'].lower() in PAIRS
                and title in {f"En-us-{r['term'].lower()}-{s}.ogg" for s in PAIRS[r['term'].lower()]}):
            continue
        kind = classify(r, readings, prior)
        m = r['metadata']
        if kind in LABELS or kind == 'sample':
            if not m['author'] or 'assumed' in m['author'].lower() or m['restrictions']:
                kind = 'author review'
            elif not (1000 <= m['size'] <= 500000 and unquote(m['url'].split('/')[-1]).replace('_',' ') == title):
                kind = 'file reference'
            elif re.search(r'\b(synthetic|tts|generated|synthesized|robot|espeak|ai)\b',m['description'],re.I):
                kind = 'voice review'
            else:
                selected.append(dict(r,reading=kind))
        decisions[title] = kind
    if len(decisions) != 833 + 2*len(PAIRS):
        raise ValueError('unexpected baseline')
    return decisions, sorted(selected, key=lambda r: r['reading']=='sample')


if __name__ == '__main__':
    decisions, rows = screen()
    print(len(rows),collections.Counter(decisions.values()),flush=True)
    (OUT/'reading-inspect.json').write_bytes(json.dumps(rows,ensure_ascii=False).encode())
