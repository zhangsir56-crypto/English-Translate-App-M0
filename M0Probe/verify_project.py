"""Check local project references/configuration; does NOT compile Swift or run XCTest."""
from pathlib import Path
import json
import hashlib
from urllib.parse import unquote
import plistlib
from screen_speakers import WORDS
from screen_readings import reading_label, BUNDLED_PAIRS as PAIRS, SINGLES, HOLD
import sqlite3
import wave
import re
import xml.etree.ElementTree as ET

root = Path(__file__).resolve().parent
project = (root / 'M0Probe.xcodeproj/project.pbxproj').read_text(encoding='utf-8')
objects = re.findall(r'(?m)^([A-F0-9]{24}) = \{', project)
assert len(objects) == len(set(objects)), 'Duplicate PBX object ID'
assert set(re.findall(r'\b[A-F0-9]{24}\b', project)) == set(objects), 'Unresolved PBX object'
source_refs = dict(re.findall(
    r'([A-F0-9]{24}) = \{ isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = "([^"]+)";', project))
actual = {p.relative_to(root).as_posix() for folder in ('App', 'Core', 'Tests', 'UITests') for p in (root / folder).glob('*.swift')}
assert set(source_refs.values()) == actual, 'Swift source set differs from project'
assert len(source_refs) == len(actual), 'Duplicate source reference'
build_refs = dict(re.findall(r'([A-F0-9]{24}) = \{ isa = PBXBuildFile; fileRef = ([A-F0-9]{24});', project))
phases = re.findall(r'isa = PBXSourcesBuildPhase;.*?files = \((.*?)\);', project)
assert len(phases) == 3, 'Expected app, hosted and UI test source phases'
phase_paths = [{source_refs[build_refs[ref]] for ref in re.findall(r'[A-F0-9]{24}', phase)} for phase in phases]
assert {frozenset(paths) for paths in phase_paths} == {
    frozenset(p for p in actual if p.startswith(('App/', 'Core/'))),
    frozenset(p for p in actual if p.startswith('Tests/')),
    frozenset(p for p in actual if p.startswith('UITests/'))
}, 'Incorrect app/test source membership'
resource_refs = dict(re.findall(r'([A-F0-9]{24}) = \{ isa = PBXFileReference; lastKnownFileType = (?:audio\.mp3|image\.pdf|file); path = "([^"]+)";', project))
expected_fixtures = {'Fixtures/englishpod_C0010pb.mp3', 'Fixtures/010 - Driving Sales.pdf', 'Fixtures/englishpod_C0010pb.generated.mp4'}
assert set(resource_refs.values()) == expected_fixtures
for path in expected_fixtures:
    assert (root / path).is_file(), f'Missing private fixture: {path}'
resource_phases = re.findall(r'isa = PBXResourcesBuildPhase;.*?files = \((.*?)\);', project)
assert len(resource_phases) == 3
assert not re.findall(r'[A-F0-9]{24}', resource_phases[2])
icon_ref = re.search(r'([A-F0-9]{24}) = \{ isa = PBXFileReference; lastKnownFileType = folder.assetcatalog; path = App/Assets\.xcassets;', project)[1]
pack_ref = re.search(r'([A-F0-9]{24}) = \{ isa = PBXFileReference; lastKnownFileType = file.sqlite; path = "Core/English\.sqlite";', project)[1]
ipa_ref = re.search(r'([A-F0-9]{24}) = \{ isa = PBXFileReference; lastKnownFileType = file.sqlite; path = "Core/CMUdict\.sqlite";', project)[1]
audio_ref = re.search(r'([A-F0-9]{24}) = \{ isa = PBXFileReference; lastKnownFileType = audio.wav; path = "App/En-us-complimentary\.wav";', project)[1]
folder_ref = re.search(r'([A-F0-9]{24}) = \{ isa = PBXFileReference; lastKnownFileType = folder; path = "App/USRecordings";', project)[1]
license_ref = re.search(r'([A-F0-9]{24}) = \{ isa = PBXFileReference; lastKnownFileType = text; path = "ThirdPartyNotices/libxlsxwriter-v1\.2\.4-License\.txt";', project)[1]
assert [build_refs[ref] for ref in re.findall(r'[A-F0-9]{24}', resource_phases[0])] == [icon_ref, pack_ref, ipa_ref, audio_ref, folder_ref, license_ref]
audio_dir = root / 'App/USRecordings'
catalog = json.loads((audio_dir / 'index.json').read_text(encoding='utf8'))
manifest = json.loads((audio_dir / 'manifest.json').read_bytes())
assert (audio_dir / 'extension.pub').stat().st_size == 32
assert manifest['version'] >= 11 and 3601 <= manifest['count'] <= 4999
assert hashlib.sha256((audio_dir/'index.json').read_bytes().replace(b'\r\n',b'\n')).hexdigest() == manifest['sha256']
assert len(catalog) == len({item['originalSHA1'] for item in catalog.values()}) == manifest['count']
assert set(catalog).isdisjoint({'potassium', 'complimentary', 'lead'})
assert {'work', 'algorithm', 'magazine', 'thumb', 'subtle', 'interruption'} <= set(catalog)
assert {p.name for p in audio_dir.iterdir() if not p.name.startswith('.')} == {'index.json','extension.pub','manifest.json'} | {w+'.m4a' for w in catalog}
assert {"don't", "figure out", "good night", "part-time", "a world of"} <= catalog.keys()
assert catalog['ice cream']['articleMatch'] and catalog['phone number']['articleMatch']
assert not catalog['figure out'].get('articleMatch')
reading_heads = set()
speaker_heads = set()
for head in PAIRS:
    assert catalog[head]['sha256'] != catalog[head+'@2']['sha256']
    assert (catalog[head]['reading'], catalog[head+'@2']['reading']) == PAIRS[head]
for word, item in catalog.items():
    head = word.removesuffix('@2')
    kind = item.get('reading')
    if 'speaker' in item:
        assert head == word and head in WORDS and head+'@2' not in catalog and not kind
        assert item['speaker'] in item['author']
        speaker_heads.add(head)
    elif kind:
        reading_heads.add(head)
        assert head.isascii() and head.isalpha() and head.islower() and 2 <= len(head) <= 20
        assert not item.get('articleMatch')
        if head in PAIRS:
            assert kind == PAIRS[head][int(word != head)]
        elif head == 'read':
            assert word == head and kind == 'present' and item['supplement'] == 'external'
        else:
            assert word == head and kind == SINGLES.get(head,'sample')
            assert head not in HOLD or head in SINGLES
        assert item['readingLabel'] == reading_label(head, kind)
    else:
        assert head == word and 'readingLabel' not in item
    assert len(head)<=64 and re.fullmatch(r"[a-z]{2,20}|[a-z]+(?:[ '-][a-z]+)+", head)
    if 'supplement' in item:
        assert item['supplement'] in ('rights', 'repair', 'external') and item['wiktionaryRevision'] > 0
        if item['supplement'] == 'rights':
            assert item['firstRevision'] > 0 and item['grantRevision'] > 0
    if item.get('articleMatch'):
        assert ' ' in word and item['articleMatch'] is True
    assert item['author'] and 'assumed' not in item['author'].lower()
    title = unquote(item['source']).replace('_',' ')
    assert title.startswith('https://commons.wikimedia.org/wiki/File:')
    stem = title.split('File:',1)[1].rsplit('.',1)[0].lower()
    if 'speaker' in item:
        assert stem in ('en-us-'+head,'en-us-'+head+'-2','en-us-ne-'+head) or (
            stem.startswith('ll-q1860 (eng)-'+item['speaker'].lower()) and stem.endswith('-'+head))
        assert item.get('region') == ('新英格兰' if stem=='en-us-ne-'+head else None)
    elif word == 'read':
        assert stem == 'en-us-read' and kind == 'present'
    elif kind and kind != 'sample':
        assert stem == 'en-us-'+head+'-'+kind
    else:
        assert stem=='en-us-'+word or (stem.startswith('ll-q1860 (eng)-') and stem.endswith('-'+word))
    assert item['revision'] > 0 and item['license'] in ('Public domain', 'CC0','CC BY-SA 3.0','CC BY-SA 4.0','CC BY 4.0','CC BY 2.5')
    assert item['codec'] in ('aac', 'alac') and 0.25 < item['seconds'] < 5.25
    data = (audio_dir / (word + '.m4a')).read_bytes()
    assert data[4:8] == b'ftyp' and hashlib.sha256(data).hexdigest() == item['sha256'], word
def verify_supplement_audits():
    import csv
    docs = root.parent / 'docs'
    reviewed = set()
    for stage, number, count in [('rights', 13, 288), ('repair', 14, 73), ('external', 15, 185)]:
        with (docs / f'M3_8_{number}_AUDIT.csv').open(encoding='utf-8-sig', newline='') as f:
            rows = list(csv.DictReader(f))
        assert len({r['commons_file'] for r in rows}) == len(rows) == count
        evidence = {r['original_sha1']:r for r in rows if r['decision'] == 'bundled'}
        assert len(evidence) == sum(r['decision'] == 'bundled' for r in rows)
        installed = {x['originalSHA1']: x for x in catalog.values() if x.get('supplement') == stage}
        assert evidence.keys() == installed.keys()
        for digest, item in installed.items():
            row = evidence[digest]
            assert item['revision'] == int(row['commons_revision'])
            assert item['wiktionaryRevision'] == int(row['english_revision'])
            assert unquote(item['source'].split('File:',1)[1]).replace('_',' ') == row['commons_file']
            assert abs(item['seconds'] - .25 - int(row['decoded_ms']) / 1000) < .002
            assert digest not in reviewed
            reviewed.add(digest)
    with (docs / 'M3_8_15_DISCOVERY.csv').open(encoding='utf-8-sig', newline='') as f:
        discovery = list(csv.DictReader(f))
    assert len({r['term'] for r in discovery}) == len(discovery) == 578
    assert {(r['term'], r['file']) for r in discovery if r['decision'] == 'inspect'} == {
        (row['term'], row['commons_file']) for row in rows}
    print('AUDIO AUDIT', len(reviewed), 'supplements verified against source records')


verify_supplement_audits()
print('COMMONS', len(catalog), 'M4A files, credits and hashes verified')
recording = root / 'App/En-us-complimentary.wav'
assert hashlib.sha256(recording.read_bytes()).hexdigest() == 'b8c0515b248311fb86dde1bb6df20e9a5dff4b7610e670ae0024f66edaed387c'
with wave.open(str(recording)) as wav:
    assert wav.getparams()[:4] == (1, 2, 44100, 66150)
    assert len(wav.readframes(66150)) == 132300
print('COMMONS complimentary 44100 Hz mono 1.5 s verified')
ipa_path = root / 'Core/CMUdict.sqlite'
ipa_db = sqlite3.connect(ipa_path.as_uri() + '?mode=ro', uri=True)
try:
    assert ipa_db.execute('PRAGMA integrity_check').fetchone() == ('ok',)
    license_text, source = ipa_db.execute('SELECT license, source_sha256 FROM attribution').fetchone()
    assert hashlib.sha256(license_text.encode()).hexdigest() == 'bd4ce8e44170a5f9f481310ca85c51de3c4f851a65e679b40e603b143bd3542a'
    assert source == '81917843c7f44ce2b094ac63873c2c7a4cf802040792c455ba3ca406891c3d22'
    words = variants = multiple = 0
    multi_heads = set()
    single_heads = set()
    for key, values, raw in ipa_db.execute('SELECT word, ipa, phones FROM pronunciation'):
        ipa = json.loads(values)
        assert key and ipa and len(ipa) == len(set(ipa)) and all(value.strip() for value in ipa)
        words += 1
        variants += len(raw.splitlines())
        multiple += len(ipa) > 1
        if len(ipa) > 1:
            multi_heads.add(key)
        else:
            single_heads.add(key)
    assert reading_heads <= multi_heads
    assert speaker_heads <= single_heads and len(speaker_heads) >= 29
    assert (words, variants, multiple) == (126052, 135166, 8445)
    print(f'CMUDICT words={words} variants={variants} multiple={multiple} sha256={hashlib.sha256(ipa_path.read_bytes()).hexdigest()}')
finally:
    ipa_db.close()
pack = json.loads((root / 'Core/Wiktionary.json').read_text(encoding='utf-8'))
assert pack and all(key == key.strip() and item['revision'] > 0 and item['senses'] for key, item in pack.items())
db_path = root / 'Core/English.sqlite'
assert db_path.is_file() and db_path.stat().st_size < 32 * 1024 * 1024
db = sqlite3.connect(db_path.as_uri() + '?mode=ro', uri=True)
try:
    assert db.execute('PRAGMA integrity_check').fetchone() == ('ok',)
    total = 0
    for word, encoded in db.execute('SELECT word, senses FROM entry'):
        senses = json.loads(encoded)
        assert word and isinstance(senses, list) and senses and all(isinstance(s, str) and s.strip() for s in senses)
        total += 1
    assert total > 10000
    forms = db.execute('SELECT count(*) FROM form').fetchone()[0]
    print(f'OFFLINE_PACK entries={total} forms={forms} sha256={hashlib.sha256(db_path.read_bytes()).hexdigest()}')
    assert not db.execute('SELECT 1 FROM form f LEFT JOIN entry e ON f.lemma=e.word WHERE e.word IS NULL').fetchone()
    assert not db.execute('SELECT 1 FROM form f JOIN entry e ON f.word=e.word').fetchone()
    for word, item in pack.items():
        senses, ipa, rev = db.execute('SELECT senses,ipa,revision FROM entry WHERE word=?', (word,)).fetchone()
        assert json.loads(senses) == item['senses'] and ipa == item.get('usIPA') and rev == item['revision']
finally:
    db.close()
icon_dir = root / 'App/Assets.xcassets/AppIcon.appiconset'
icon = json.loads((icon_dir / 'Contents.json').read_text())['images'][0]
png = (icon_dir / icon['filename']).read_bytes()
assert png[:8] == bytes.fromhex('89504e470d0a1a0a') and png[16:26] == bytes.fromhex('00000400000004000802')
assert {resource_refs[build_refs[ref]] for ref in re.findall(r'[A-F0-9]{24}', resource_phases[1])} == expected_fixtures
assert project.count('isa = XCRemoteSwiftPackageReference;') == 1
assert 'kind = exactVersion; version = 1.2.4;' in project
app_target = re.search(r'E5A566A298025F1BB343ADD4 = \{ isa = PBXNativeTarget;.*', project)[0]
assert 'packageProductDependencies = (6BE5770E8D4F5EA6AD2E5F8C);' in app_target
assert project.count('packageProductDependencies') == 1
assert 'C325BC5523215C268329A005 = { isa = PBXBuildFile; productRef = 6BE5770E8D4F5EA6AD2E5F8C;' in project
frameworks = re.findall(r'isa = PBXFrameworksBuildPhase;.*?files = \((.*?)\);', project)
assert frameworks == ['C325BC5523215C268329A005', '', '']
pins = json.loads((root / 'M0Probe.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved').read_text())['pins']
assert len(pins) == 1 and pins[0]['identity'] == 'libxlsxwriter'
assert pins[0]['state'] == {'revision': '2894634d65cee6021901a165bfc2bb0fad6da193', 'version': '1.2.4'}
license_bytes = (root / 'ThirdPartyNotices/libxlsxwriter-v1.2.4-License.txt').read_bytes()
assert hashlib.sha1(b'blob ' + str(len(license_bytes)).encode() + b'\0' + license_bytes).hexdigest() == '50010a345abea9e3082f3c7fd89cf7bcf5f9c1ef'
assert project.count('IPHONEOS_DEPLOYMENT_TARGET = 18.0;') == 2
assert 'ENABLE_TESTABILITY = YES' in project
debug_config = re.search(r'D91913B8039A54DA811E39DE = \{ isa = XCBuildConfiguration;.*', project)[0]
assert 'ONLY_ACTIVE_ARCH = YES;' in debug_config, 'Debug and SwiftPM must use the same destination architecture'
assert '$(BUILT_PRODUCTS_DIR)/M0Probe.app/M0Probe' in project
entitlement = plistlib.loads((root / 'App/M0Probe.entitlements').read_bytes())
assert entitlement == {'aps-environment': '$(APS_ENVIRONMENT)'}, 'Expected only the APNs entitlement'
for environment in ('development', 'production'):
    assert f'CODE_SIGN_ENTITLEMENTS = App/M0Probe.entitlements; APS_ENVIRONMENT = {environment};' in project
info = plistlib.loads((root / 'App/Info.plist').read_bytes())
assert info['UIBackgroundModes'] == ['audio']
assert info['UIApplicationSceneManifest']['UIApplicationSupportsMultipleScenes'] is False
assert not any('UsageDescription' in key for key in info), 'Unexpected privacy permission'
scheme = ET.parse(root / 'M0Probe.xcodeproj/xcshareddata/xcschemes/M0Probe.xcscheme')
assert len(scheme.findall('.//TestableReference')) == 2
for ref in scheme.findall('.//BuildableReference'):
    assert ref.attrib['BlueprintIdentifier'] in objects
for relative in actual | {'Package.swift', 'App/Info.plist', 'README.md'}:
    text = (root / relative).read_text(encoding='utf-8-sig')
    assert '\ufffd' not in text, f'Encoding error in {relative}'
    assert not any(line.rstrip() != line for line in text.splitlines()), f'Trailing whitespace in {relative}'
assert len(re.findall(r'func test\w+\(', (root / 'Tests/TimelineTests.swift').read_text())) >= 3
print(f'PASS: {len(objects)} PBX objects, {len(actual)} Swift references, app/test source membership.')
print('PASS: iOS18 configuration, hosted test path, plist, shared scheme and UTF-8 files.')
print('NOT VERIFIED: Swift syntax/types, XCTest execution, simulator, device or real APIs.')
