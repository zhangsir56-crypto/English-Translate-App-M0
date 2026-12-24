"""Prepare a smaller offline index in a disposable Actions checkout."""
import argparse
import hashlib
import json
import os
from pathlib import Path

ROOT = Path(__file__).resolve().parent
AUDIO = ROOT / 'App/USRecordings'
BACKUP = ROOT / 'build/recording-originals'
FIELDS = {'author', 'source', 'license', 'embedded', 'codec', 'originalFormat',
          'repair', 'articleMatch', 'readingLabel', 'reading'}


def compact():
    catalog = json.loads((AUDIO / 'index.json').read_bytes())
    manifest = json.loads((AUDIO / 'manifest.json').read_bytes())
    assets = {}
    index = {}
    redundant = []
    for key, entry in sorted(catalog.items()):
        credit = {k: v for k, v in entry.items() if k in FIELDS}
        path = AUDIO / (key + '.m4a')
        digest = hashlib.sha256(path.read_bytes()).hexdigest()
        if digest != entry['sha256']:
            raise ValueError(key)
        asset = assets.setdefault(digest, key)
        if asset != key:
            if path.read_bytes() != (AUDIO / (asset + '.m4a')).read_bytes():
                raise ValueError(key)
            credit['asset'] = asset
            redundant.append(path)
        index[key] = credit
    if len(catalog) != manifest['count']:
        raise ValueError('recording count')
    data = json.dumps(index, ensure_ascii=False, separators=(',', ':')).encode()
    manifest.update(sha256=hashlib.sha256(data).hexdigest(), assets=len(assets))
    outputs = {'index.json': data, 'manifest.json': json.dumps(manifest).encode()}
    saved = sum((AUDIO / name).stat().st_size - len(content) for name, content in outputs.items())
    saved += sum(p.stat().st_size for p in redundant)
    print(len(index), 'entries,', len(assets), 'assets,', saved, 'bytes saved')
    return outputs, redundant


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('mode', choices=['check', 'prepare', 'restore'])
    mode = parser.parse_args().mode
    if mode == 'check':
        compact()
        return
    if os.environ.get('GITHUB_ACTIONS') != 'true':
        raise ValueError('Build preparation requires an Actions checkout')
    if mode == 'restore':
        for source in BACKUP.iterdir():
            source.replace(AUDIO / source.name)
        BACKUP.rmdir()
        return
    outputs, redundant = compact()
    BACKUP.mkdir(parents=True, exist_ok=False)
    for path in redundant + [AUDIO / name for name in outputs]:
        path.rename(BACKUP / path.name)
    for name, content in outputs.items():
        (AUDIO / name).write_bytes(content)


if __name__ == '__main__':
    main()
