"""Explicit recording credits and per-file inputs from the M3-8.12 snapshot."""
import csv
import json
import re
from collections import Counter
from hashlib import sha1
from review_recordings import OUT, ROOT, filename


def load(name):
    return json.loads((OUT / (name + '.json')).read_bytes())


def save(name, value):
    (OUT / (name + '.json')).write_bytes(json.dumps(value, ensure_ascii=False, indent=2).encode())


def pages(pattern):
    return {page['title'].removeprefix('File:'): page for path in OUT.glob(pattern + '.json')
            for page in json.loads(path.read_bytes())}


def body(page):
    return page['revisions'][0]['slots']['main']['content']


def recorded_by(text, account):
    matches = re.findall(r'recorded by\s+\[\[:?user:([^|\]]+)(?:\|[^\]]+)?\]\]', text, re.I)
    return bool(account and matches and
                {name.replace('_', ' ').casefold() for name in matches} == {account.casefold()})


def original(row):
    meta = row['metadata']
    path = OUT / 'originals' / (meta['sha1'] + '.audio')
    if path.exists():
        return path
    legacy = OUT / 'extended' / (row['term'].lower() + '.ogg')
    if legacy.is_file() and sha1(legacy.read_bytes()).hexdigest() == meta['sha1']:
        return legacy
    return path


def snapshot():
    with (ROOT.parent / 'docs/M3_AUDIO_HOLDS.csv').open(encoding='utf-8-sig', newline='') as f:
        records = {x['commons_file']: (x['last_audit'], x['hold_reason']) for x in csv.DictReader(f)}
    if len(records) != 1028:
        raise ValueError('Unexpected hold snapshot')
    return records


def source_rows(titles):
    rows = [r for r in load('review') if filename(r['file']) in titles]
    if Counter(filename(r['file']) for r in rows) != Counter(list(titles)):
        raise ValueError('Non-unique source file')
    return {filename(r['file']): r for r in rows}


def credit_titles():
    reasons = {'unconfirmed author', 'author review', 'speaker', 'speaker mismatch', 'license evidence',
               'credit', 'unresolved alternate credit', 'license review', 'author mismatch'}
    return sorted(t for t, (_, reason) in snapshot().items() if reason in reasons)


def credit_inputs():
    titles = credit_titles()
    rows = source_rows(titles)
    if len(titles) != 288:
        raise ValueError('Unexpected rights review total')
    for data, label in [(['File:' + t for t in titles], 'history'), (sorted(r['term'] for r in rows.values()), 'english')]:
        if (OUT / (label + '-titles.json')).exists() and set(load(label + '-titles')) != set(data):
            raise ValueError('Existing snapshot differs')
        if not (OUT / (label + '-titles.json')).exists():
            save(label + '-titles', data)
    todo = [r for r in rows.values() if not original(r).is_file() and r['metadata']['size'] <= 500000]
    save('rights-inspect', todo)
    print('review', len(titles), 'missing originals', len(todo))


def grant_inputs():
    first = pages('history-source-*')
    if set(first) != set(credit_titles()):
        raise ValueError('First Commons revisions missing')
    todo = sorted('File:' + title for title, page in first.items()
                  if recorded_by(body(page), page['revisions'][0]['user'])
                  and not re.search(r'(?i)cc-by|\bpd[-|]|cc-zero|cc0|\{\{pd\}\}', body(page)))
    save('grant-titles', todo)
    print('additional grant checks', len(todo))


def english_audio(page):
    """Exact, explicitly American recordings in the English section only."""
    if not page or not page.get('revisions'):
        return {}
    text = re.sub(r'<!--.*?-->', '', body(page), flags=re.S)
    section = re.search(r'(?ms)^==[ ]*English[ ]*==[ \t]*\r?\n(.*?)(?=^==[^=]|\Z)', text)
    if not section:
        return {}
    result = {}
    for audio in re.findall(r'\{\{audio\|en\|([^{}]+?)\}\}', section[1], flags=re.I):
        title, *params = (p.strip() for p in audio.split('|'))
        accents = [arg.partition('=')[2] for arg in params if arg.startswith('a=')]
        if title and len(accents) == 1 and accents[0] in ('US', 'GA', 'GenAm', 'General American'):
            result[filename(title)] = accents[0]
    return result


def grant_id(first, later, license_name):
    markers = {
        'Public domain': r'\bpd-self\b',
        'CC BY-SA 3.0': r'\bcc-by-sa-(?:2\.5|3\.0)\b',
        'CC BY-SA 4.0': r'\bcc-by-sa-4\.0\b',
        'CC0': r'\bcc-zero\b',
    }
    marker = markers.get(license_name)
    if not marker:
        return None
    initial = first['revisions'][0]
    versions = [initial] + (later or {}).get('revisions', [])
    for version in versions:
        content = version['slots']['main']['content']
        if version.get('user') == initial['user'] and re.search(marker, content, re.I):
            return version['revid']
    return None


def explicit_recorder(title, row, page, first, later=None):
    """Match both the initial recording and its documented license to this exact upload."""
    meta = row['metadata']
    upload = page['imageinfo'][0]
    initial = first['revisions'][0]
    user = upload['user']
    if first['title'] != page['title'] or user != initial['user'] or upload['timestamp'] != initial['timestamp']:
        raise ValueError('different initial upload')
    now, then = body(page), body(first)
    if title.startswith('LL-Q1860'):
        speaker, _, recorder = meta['author'].removeprefix('Speaker: ').partition(' Recorder: ')
        if not (recorder == user and speaker and row['tagged'] and
                all('Lingua Libre record' in text and
                    re.search(r'(?mi)^\s*\|\s*speaker\s*=\s*' + re.escape(speaker) + r'\s*$', text) and
                    re.search(r'(?mi)^\s*\|\s*transcription\s*=\s*' + re.escape(row['term']) + r'\s*$', text) and
                    '[[User:' + user + '|' in text for text in [now, then])):
            raise ValueError('unconfirmed speaker or transcription')
        author = meta['author']
    elif all(recorded_by(text, user) for text in [now, then]):
        author = user
        if meta['author'] and 'assumed' not in meta['author'].lower() and meta['author'] != author:
            raise ValueError('different credited author')
        if 'assumed' in now.lower():
            # Do not rely on a bot's autogenerated template. The surrounding
            # text must independently name exactly this account as recorder.
            marker = r'(?i)\{\{author assumed\|\[\[user:' + re.escape(user) + r'\|[^\]]+\]\]\}\}'
            if not re.search(marker, now):
                raise ValueError('different assumed account')
    else:
        raise ValueError('no matching first and current recorder statements')
    grant = grant_id(first, later, meta['license'])
    if not grant:
        raise ValueError('no matching original license statement')
    if meta['license'] == 'CC BY-SA 3.0' and 'cc-by-sa-3.0' not in then.lower():
        if not ('cc-by-sa-3.0-migrated' in now.lower() and 'cc-by-sa-2.5' in now.lower()):
            raise ValueError('unconfirmed license migration')
    return dict(row, metadata=dict(meta, author=author)), grant



def repair_titles():
    # 114 is the historical total. 63 license/credit cases were already reviewed
    # in M3-8.13. Include the additional technical defects exposed by that review.
    prior = [t for t, (stage, reason) in snapshot().items()
             if stage in ('held', 'remaining') and reason != 'unconfirmed author']
    unexamined = sorted(set(prior) - set(credit_titles()))
    if len(prior) != 114 or len(unexamined) != 51:
        raise ValueError('Unexpected technical review snapshot')
    technical = [t for t, v in load('rights-audit').items()
                 if v in ('invalid wave', 'low level or possible clipping', 'incomplete ogg', 'duration')]
    return unexamined, sorted(technical)


def repair_inputs():
    names, extra = repair_titles()
    rows = source_rows(names)
    save('repair-titles', sorted(r['term'] for r in rows.values()))
    # Check both aliases against their actual canonical file names.
    versions = {r['metadata']['source'].split('File:', 1)[1] for t, r in rows.items()
                if snapshot()[t][1] in ('peak', 'truncated: shriek', 'file reference', 'format review')}
    versions.update(t for t in extra if t.endswith('.ogg'))
    save('versions-titles', sorted('File:' + t for t in versions))
    save('repair-inspect', [r for r in rows.values() if not original(r).exists()
                            and r['metadata']['size'] <= 500000])
    print('technical', len(rows), 'from rights', len(extra), 'versions', len(versions))


if __name__ == '__main__':
    credit_inputs()
