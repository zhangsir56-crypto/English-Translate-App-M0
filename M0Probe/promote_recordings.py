"""Promote the signed v3 baseline and approved additions to bundled resources."""
import hashlib, json, re
from pathlib import Path
from build_recording_pack import ROOT, OUT, require

BASE = ROOT/'App/USRecordings'
LIMIT = 5000


def read(path):
    return json.loads(path.read_bytes())


def use_bundle(m4a_count):
    # The original complimentary WAV occupies one of the 5,000 places.
    return m4a_count + 1 < LIMIT


def valid_key(word):
    return len(word)<=64 and re.fullmatch(r"[a-z]{2,20}|[a-z]+(?:[ '-][a-z]+)+",word) is not None


def install(items, version):
    from screen_readings import PAIRS
    from screen_speakers import WORDS, valid_pair
    current=read(BASE/'index.json')
    hashes={info['originalSHA1'] for info in current.values()}
    additions={}
    for word, info, audio in items:
        if word.endswith('@2'):
            head=word[:-2]
            if 'speaker' in info:
                require(head in WORDS,word)
            else:
                require(head in PAIRS and info.get('reading')==PAIRS[head][1],word)
        else:
            require(valid_key(word),word)
        require(word not in ('potassium','complimentary'),word)
        require(hashlib.sha256(audio).hexdigest()==info['sha256'] and audio[4:8]==b'ftyp',word)
        if word in current:
            require(current[word]==info and (BASE/(word+'.m4a')).read_bytes()==audio,word)
            continue
        require(word not in additions and info['originalSHA1'] not in hashes,word)
        hashes.add(info['originalSHA1'])
        additions[word]=(info,audio)
    for key in additions:
        if 'speaker' in additions[key][0]:
            head=key.removesuffix('@2')
            require(head in additions and head+'@2' in additions and
                    valid_pair(head, additions[head][0], additions[head+'@2'][0]),key)
        elif key.endswith('@2'):
            head=key[:-2]
            primary=current.get(head) or additions.get(head,({},None))[0]
            require(primary.get('reading')==PAIRS[head][0],key)
    require(len(current)+len(additions)+1<=LIMIT,'over 5000, split excess first')
    if not additions:
        return
    require(version>read(BASE/'manifest.json')['version'],'increment bundle version')
    for word,(info,audio) in additions.items():
        dest=BASE/(word+'.m4a')
        if dest.exists():
            require(dest.read_bytes()==audio,word)
        else:
            dest.write_bytes(audio)
        current[word]=info
    index=(json.dumps(current,sort_keys=True,indent=2)+'\n').encode()
    (BASE/'index.json').write_bytes(index)
    (BASE/'manifest.json').write_bytes((json.dumps(dict(version=version,count=len(current),
        sha256=hashlib.sha256(index).hexdigest()))+'\n').encode())
    print('added',len(additions),'total incl WAV',len(current)+1)


def baseline():
    from recording_signature import PUBLIC, check
    data=(OUT/'American-English-3.uspack').read_bytes()
    require(hashlib.sha256(data).hexdigest()=='16b686b2f1452f82c70a6344fe50c23a07c7fa8a9a43090279932bb2bef61281','v3 hash')
    header=check(data,PUBLIC.read_bytes())
    require(header['version']==3 and len(header['entries'])==1229,'v3')
    pos=72+int.from_bytes(data[68:72],'big')
    for item in header['entries']:
        size=item.pop('size')
        yield item.pop('word'),item,data[pos:pos+size]
        pos+=size


if __name__=='__main__':
    install(baseline(),3)
