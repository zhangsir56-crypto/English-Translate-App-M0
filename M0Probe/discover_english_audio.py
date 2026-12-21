"""Find audio via public English Wiktionary entries, without sending learner data."""
from review_credits import (ROOT, OUT, english_audio, filename, pages, load, save, body, recorded_by)
from review_recordings import clean
from collections import Counter
import json
from urllib.parse import unquote


def discover():
    terms = load('new-titles')
    wiki = pages('new-source-*')
    if set(terms) != set(wiki):
        raise ValueError('incomplete English snapshot')
    known = {filename(r['file']) for r in load('review')}
    catalog = json.loads((ROOT / 'App/USRecordings/index.json').read_bytes())
    prior = {key for key, entry in catalog.items() if entry.get('supplement') != 'external'}
    candidates, report = {}, []
    for term in terms:
        page = wiki[term]
        refs = english_audio(page)
        matches = [t for t in refs if t not in known and
                   (t.rsplit('.', 1)[0].lower() == 'en-us-' + term.lower() or
                    (t.startswith('LL-Q1860 (eng)-') and t.endswith('-' + term + '.wav')))]
        special = {'record': 'En-us-record-verb.ogg', 'live': 'En-us-live-adj.ogg',
                   'lead': 'En-us-lead-guide.oga', 'row': 'En-us-row-fight.ogg'}.get(term)
        if special in refs and special not in known:
            matches = [special]
        if not refs:
            status = 'no explicit US or GA file'
        elif (term.lower() in prior and not special) or term.lower() == 'complimentary':
            status = 'already covered'
        elif not matches:
            status = 'known file or noncanonical title'
        elif len(matches) > 1:
            status = 'competing candidates'
        else:
            status = 'inspect'
            candidates[matches[0]] = term
        report.append(dict(term=term, revision=page.get('revisions', [{}])[0].get('revid', ''),
                           references=len(refs), decision=status, file=matches[0] if status=='inspect' else ''))
    print(len(terms), Counter(row['decision'] for row in report))
    return candidates, report


def prepare():
    candidates, report = discover()
    save('files-titles', ['File:' + title for title in sorted(candidates)])
    save('discovery', report)


def inspect():
    candidates, _ = discover()
    files = pages('files-source-*')
    if files.keys() != candidates.keys():
        raise ValueError('incomplete Commons snapshot')
    rows = []
    for title, term in candidates.items():
        page = files[title]
        info = page['imageinfo'][0]
        def field(key):
            return clean(info.get('extmetadata', {}).get(key, {}).get('value', ''))
        author = field('Artist')
        if not author and recorded_by(body(page), info['user']):
            author = info['user']
        meta = dict(author=author, license=field('LicenseShortName'), restrictions=field('Restrictions'),
                    description=field('ImageDescription'), source=info['descriptionurl'],
                    sha1=info['sha1'], url=info['url'].split('?')[0], mime=info['mime'], size=info['size'])
        if not (1000 <= meta['size'] <= 500000 and unquote(meta['url'].split('/')[-1]).replace('_',' ') == title):
            raise ValueError('unexpected file metadata: ' + title)
        rows.append(dict(term=term, file=title, tagged=True, part=[], metadata=meta))
    save('external-inspect', rows)
    print('candidates', len(rows), Counter(row['metadata']['license'] for row in rows))


if __name__ == '__main__':
    if not (OUT/'new-titles.json').exists():
        import csv
        with (ROOT.parent/'docs/M3_8_15_DISCOVERY.csv').open(encoding='utf-8-sig', newline='') as f:
            save('new-titles', [row['term'] for row in csv.DictReader(f)])
        print('Restored public terms. Fetch the new snapshot before preparing files.')
    else:
        prepare()
