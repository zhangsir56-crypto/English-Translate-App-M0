"""Copy only the two named synthetic XCTest attachments into the CI artifact."""
from pathlib import Path
import json
import shutil
import sys
import tempfile

NAMES = {'m0-probe-workbook': 'probe.xlsx', 'm0-probe-expected': 'expected.json'}


def collect(source, output):
    source, output = Path(source), Path(output)
    manifest = json.loads((source / 'manifest.json').read_text(encoding='utf-8'))
    selected = {prefix: [] for prefix in NAMES}
    for test in manifest:
        for attachment in test.get('attachments', []):
            suggested = attachment['suggestedHumanReadableName']
            for prefix in NAMES:
                if suggested == prefix or suggested.startswith(prefix + '_') or suggested.startswith(prefix + '.'):
                    name = attachment['exportedFileName']
                    assert name and Path(name).name == name and name not in ('.', '..'), 'Unsafe exported filename'
                    selected[prefix].append(source / name)
    assert all(len(paths) == 1 and paths[0].is_file() for paths in selected.values()), 'Expected one of each synthetic attachment'
    output.mkdir(parents=True, exist_ok=True)
    for prefix, paths in selected.items():
        shutil.copyfile(paths[0], output / NAMES[prefix])
    print('PASS: collected only synthetic probe.xlsx and expected.json from XCTest attachments.')


def self_test():
    with tempfile.TemporaryDirectory() as directory:
        root = Path(directory)
        (root / 'workbook.data').write_bytes(b'workbook')
        (root / 'expected.data').write_bytes(b'expected')
        attachments = [
            {'suggestedHumanReadableName': 'm0-probe-workbook_1_UUID.xlsx', 'exportedFileName': 'workbook.data'},
            {'suggestedHumanReadableName': 'm0-probe-expected', 'exportedFileName': 'expected.data'},
            {'suggestedHumanReadableName': 'unrelated', 'exportedFileName': 'ignore.data'},
        ]
        manifest = root / 'manifest.json'
        manifest.write_text(json.dumps([{'attachments': attachments}]), encoding='utf-8')
        collect(root, root / 'out')
        assert (root / 'out/probe.xlsx').read_bytes() == b'workbook'
        assert (root / 'out/expected.json').read_bytes() == b'expected'
        for invalid in [attachments + [attachments[0]],
                        [dict(attachments[0], exportedFileName='../outside'), attachments[1]]]:
            manifest.write_text(json.dumps([{'attachments': invalid}]), encoding='utf-8')
            try:
                collect(root, root / 'invalid')
            except AssertionError:
                continue
            raise AssertionError('Collector accepted duplicate or unsafe attachments')
    print('PASS: attachment selection, duplicate rejection and path checks.')


if __name__ == '__main__':
    if sys.argv[1:] == ['--self-test']:
        self_test()
    else:
        assert len(sys.argv) == 3, 'Usage: collect_xlsx.py exported-attachments output-directory'
        collect(sys.argv[1], sys.argv[2])
