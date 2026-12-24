"""Review locally cached source evidence before adding any recordings to the app."""
import argparse
import csv
import hashlib
import io
import json
import re
import sqlite3
from collections import Counter
from urllib.parse import unquote

from audit_and_bundle import comments, provenance
from build_recording_pack import require
from expand_recordings import transcode
from promote_recordings import BASE, LIMIT, install, read, valid_key
from review_credits import (ROOT, OUT, credit_titles, english_audio, explicit_recorder,
                            original, pages, save, snapshot, source_rows)
from screen_readings import HOLD, PAIRS, SINGLES, reading_label


SPECIAL = {
    'En-us-record-verb.ogg': ('record@2', 'verb', '动词 · 录制', 'record (verb)'),
    'En-us-live-adj.ogg': ('live@2', 'adj', '现场的 · 直播', 'live (adjective)'),
    'En-us-read.ogg': ('read', 'present', '现在时 · 阅读', 'read (present)'),
}


def readings():
    db = sqlite3.connect((ROOT / 'Core/CMUdict.sqlite').as_uri() + '?mode=ro', uri=True)
    try:
        return {w: len(json.loads(v)) for w, v in db.execute('SELECT word,ipa FROM pronunciation WHERE ipa IS NOT NULL')}
    finally:
        db.close()


def fix_pcm_header(data):
    """Only the four-byte RIFF size may differ. Verify every PCM byte."""
    import struct
    require(len(data) > 44 and data[:4] == b'RIFF' and data[8:16] == b'WAVEfmt ' and
            data[36:40] == b'data' and data[16:36] == struct.pack('<IHHIIHH', 16, 1, 1, 48000, 96000, 2, 16)
            and int.from_bytes(data[40:44], 'little') == len(data) - 44 and len(data) % 2 == 0
            and int.from_bytes(data[4:8], 'little') == len(data) - 12, 'unverified wave size')
    return data[:4] + (len(data) - 8).to_bytes(4, 'little') + data[8:]


def inspect_audio(data, phrase):
    """Decode a complete, bounded local file. Reject truncation before transcoding."""
    import av
    import numpy as np
    if data.startswith(b'OggS'):
        offset = 0
        sequence = 0
        stream = data[14:18]
        while offset < len(data):
            head = data[offset:offset + 27]
            require(len(head) == 27 and head[:5] == b'OggS\x00' and head[14:18] == stream and
                    int.from_bytes(head[18:22], 'little') == sequence, 'invalid ogg page')
            lace = data[offset+27:offset+27+head[26]]
            require(len(lace) == head[26], 'invalid ogg lacing')
            offset += 27 + len(lace) + sum(lace)
            require(bool(head[5] & 2) == (sequence == 0) and bool(head[5] & 4) == (offset == len(data)),
                    'incomplete ogg')
            sequence += 1
        require(offset == len(data), 'truncated ogg')
        media = 'ogg'
    else:
        require(data[:4] == b'RIFF' and data[8:12] == b'WAVE' and
                len(data) == 8 + int.from_bytes(data[4:8], 'little'), 'invalid wave')
        media = 'wav'
    maximum = 4.95 if phrase else 3.5
    with av.open(io.BytesIO(data), format=media) as f:
        require(len(f.streams) == len(f.streams.audio) == 1, 'stream')
        seconds = 0
        peak = 0
        for frame in f.decode(audio=0):
            require(not frame.is_corrupt and 8000 <= frame.sample_rate <= 192000, 'damaged stream')
            seconds += frame.samples / frame.sample_rate
            require(seconds <= maximum, 'long audio')
            values = frame.to_ndarray()
            scale = 1 if values.dtype.kind == 'f' else 2 ** (values.itemsize * 8 - 1)
            peak = max(peak, float(np.max(np.abs(values.astype(float)))) / scale)
    if media == 'ogg':
        require(seconds > 0 and abs(int.from_bytes(head[6:14], 'little') / frame.sample_rate - seconds) <= .05,
                'inconsistent ogg duration')
    require(.30 <= seconds <= maximum, 'duration')
    require(.01 < peak < 1.0, 'low level or possible clipping')
    return seconds


def check_word(row, title, counts):
    word = row['term'].lower()
    require(valid_key(word) and word not in HOLD | PAIRS.keys() | SINGLES.keys() |
            {'con', 'aux', 'prn', 'nul', 'complimentary', 'potassium', 'row', 'mater'}, 'ambiguous or unsupported term')
    stem = title.rsplit('.', 1)[0]
    require(stem.lower() == 'en-us-' + word or (row['tagged'] and stem.startswith('LL-Q1860 (eng)-')
            and stem.endswith('-' + row['term'])), 'source spelling or accent')
    extra = {}
    if word.isalpha():
        require(counts.get(word, 0) > 0, 'missing local IPA')
        if counts[word] > 1:
            extra.update(reading='sample', readingLabel=reading_label(word, 'sample'))
    elif ' ' in word and 'noun' in row['part']:
        extra['articleMatch'] = True
    return word, extra


def audit_entry(row, title, page, english, details, counts, first=None, later=None):
    meta = row['metadata']
    src = original(row)
    require(src.is_file(), 'missing original')
    data = src.read_bytes()
    require(1000 <= len(data) <= 500000 and hashlib.sha1(data).hexdigest() == meta['sha1'], 'original hash')
    tags = comments(data)
    details['embedded'] = 'present' if tags else 'none found'
    evidence = english_audio(english)
    require(title in evidence, 'no exact US or GA audio reference')
    details['accent'] = evidence[title]
    if details['previous'] == 'English Wiktionary':
        from review_credits import body
        content = body(page).lower()
        require(row['term'].lower() not in {'address', 'discount', 'use'}, 'unresolved reading')
        if title in SPECIAL:
            word, kind, label, marker = SPECIAL[title]
            require(row['term'].lower() == word.removesuffix('@2') and marker in content,
                    'missing sense evidence')
            extra = dict(reading=kind, readingLabel=label)
        else:
            word, extra = check_word(row, title, counts)
    else:
        word, extra = check_word(row, title, counts)
    require(unquote(meta['url'].split('/')[-1]).replace('_', ' ') == title, 'file redirect')
    history = None
    if first:
        history = (row, first, later)
        row, grant = explicit_recorder(title, row, page, first, later)
        details['license_revision'] = grant
        extra.update(firstRevision=details['first_revision'], grantRevision=grant)
    entry = provenance(row, page, data, allow_recorder=True, recording_history=history)
    entry.update(extra, wiktionaryRevision=details['english_revision'])
    external = details['previous'] == 'English Wiktionary'
    if external:
        require(not entry['embedded'] or entry['embedded'] == ['Creative Commons BY']
                or entry['license'] == 'CC0', 'additional embedded license review')
    if details['previous'] == 'invalid wave' or (external and data.startswith(b'RIFF') and
            int.from_bytes(data[4:8], 'little') == len(data) - 12):
        require(title.startswith('LL-Q1860 ') and (first or external), 'unverified origin')
        data = fix_pcm_header(data)
        src = OUT / ('fixed-' + meta['sha1'] + '.wav')
        src.write_bytes(data)
        extra_duration = (len(data) - 44) / 96000
        entry['repair'] = 'RIFF size'
    seconds = inspect_audio(data, not word.isalpha())
    if 'repair' in entry:
        require(abs(seconds - extra_duration) < 0.00001, 'lost PCM frames')
    details['decoded_ms'] = round(1000 * seconds)
    return word, entry, seconds, src


def export_audit(name, records):
    stream = io.StringIO(newline='')
    writer = csv.DictWriter(stream, fieldnames=list(records[0]), lineterminator='\n')
    writer.writeheader()
    writer.writerows(records)
    (ROOT.parent / 'docs' / (name + '.csv')).write_bytes(stream.getvalue().encode('utf-8-sig'))


def run(stage, apply):
    titles = credit_titles()
    rows = source_rows(titles)
    source = {**pages('remaining-rights-*'), **pages('extended-rights-*')}
    first = pages('history-source-*')
    grants = pages('grant-source-*')
    english = pages('english-source-*')
    require(len(rows) == 288 and set(titles) == set(first) and len(grants) == 25, 'incomplete rights cache')
    require(set(rows) <= set(source) and all(r['term'] in english for r in rows.values()), 'missing pages')
    prior = snapshot()
    if stage == 'repair':
        from review_credits import repair_titles, load
        names, extra = repair_titles()
        rows = source_rows(names + extra)
        english.update(pages('repair-source-*'))
        rights = load('rights-audit')
        for title in extra:
            prior[title] = ('rights', rights[title])
        require(len(pages('versions-source-*')) == 21, 'missing version records')
        require(all(original(r).is_file() for r in rows.values()), 'incomplete technical cache')
    if stage == 'external':
        from review_credits import load, filename
        from discover_english_audio import discover
        candidates, discovery = discover()
        rows = {filename(r['file']): r for r in load('external-inspect')}
        require(candidates == {t:r['term'] for t,r in rows.items()}, 'unexpected external source')
        require(all(original(r).is_file() for r in rows.values()), 'missing original files')
        english = pages('new-source-*')
        source = pages('files-source-*')
        first = {}
        prior = {t: ('external', 'English Wiktionary') for t in rows}
    counts = readings()
    current = read(BASE / 'index.json')
    hashes = {entry['originalSHA1'] for entry in current.values()}
    keys = set(current)
    additions, audit = [], []
    staging = OUT / ('approved-' + stage)
    staging.mkdir(exist_ok=True)
    for title in sorted(rows):
        row = rows[title]
        page = source[title]
        source_page = english[row['term']]
        initial = first.get(title)
        details = dict(commons_file=title, term=row['term'], previous=prior[title][1],
                       first_revision=initial['revisions'][0]['revid'] if initial else '',
                       commons_revision=page['revisions'][0]['revid'],
                       english_revision=source_page.get('revisions', [{}])[0].get('revid', ''),
                       original_sha1=row['metadata']['sha1'], embedded='', accent='',
                       license_revision='', decoded_ms='', decision='')
        try:
            word, entry, seconds, src = audit_entry(row, title, page, source_page, details, counts,
                                                     initial, grants.get(title))
            entry['supplement'] = stage
            old = current.get(word)
            if old and old.get('supplement') == stage and old['originalSHA1'] == entry['originalSHA1']:
                require(all(old[k] == v for k, v in entry.items()) and
                        hashlib.sha256((BASE / (word + '.m4a')).read_bytes()).hexdigest() == old['sha256'],
                        'different installed metadata or hash')
                details['decision'] = 'bundled'
            else:
                require(word not in keys and entry['originalSHA1'] not in hashes, 'duplicate')
                require(len(keys) + 1 < LIMIT, 'extension only')
                dst = staging / (word + '.m4a')
                entry.update(transcode(src, dst, seconds))
                additions.append((word, entry, dst.read_bytes()))
                keys.add(word)
                hashes.add(entry['originalSHA1'])
                details['decision'] = 'bundled' if apply else 'ready'
        except ValueError as exc:
            details['decision'] = str(exc)[:80]
        audit.append(details)
    decisions = {d['commons_file']: d['decision'] for d in audit}
    print(stage, len(audit), Counter(decisions.values()), flush=True)
    if apply:
        prior_keys = {k for k, info in current.items() if info.get('supplement') == stage}
        retained = {SPECIAL[d['commons_file']][0] if d['commons_file'] in SPECIAL else d['term'].lower()
                    for d in audit if d['decision'] == 'bundled'}
        require(prior_keys <= retained, 'changed evidence for existing audio')
        install(additions, read(BASE / 'manifest.json')['version'] + 1)
        save(stage + '-audit', decisions)
        if stage == 'external':
            export_audit('M3_8_15_DISCOVERY', discovery)
        export_audit({'rights':'M3_8_13_AUDIT', 'repair':'M3_8_14_AUDIT', 'external':'M3_8_15_AUDIT'}[stage], audit)
    else:
        save(stage + '-preview', audit)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--stage', choices=['rights','repair','external'], required=True)
    parser.add_argument('--install', action='store_true')
    args = parser.parse_args()
    run(args.stage, args.install)
