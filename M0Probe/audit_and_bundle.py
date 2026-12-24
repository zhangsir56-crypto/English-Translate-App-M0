"""Audit prior holds and remaining Commons references; bundle only verified additions."""
import argparse, json, hashlib, re, collections
from pathlib import Path
from urllib.parse import unquote
from review_recordings import filename
from promote_recordings import BASE, read, install, valid_key
from expand_recordings import transcode
from build_recording_pack import require, OUT
from build_listening_sheet import verify

STAGE=OUT/'approved'
def cached(name):
    return read(OUT/name)

def comments(data):
    if data[:4]!=b'OggS':
        require(not re.search(rb'(?i)(artist|copyright|license)=',data[:4096]),'embedded fields')
        return {}
    start=data.index(b'\x03vorbis')+7
    def number():
        nonlocal start
        value=int.from_bytes(data[start:start+4],'little')
        start+=4
        return value
    def field():
        nonlocal start
        size=number()
        start+=size
        require(start<=len(data),'bad tags')
        return data[start-size:start].decode('utf8')
    field()
    fields={}
    count=number()
    require(count<256,'bad tag count')
    for _ in range(count):
        k,_,v=field().partition('=')
        if re.search('ARTIST|LICENSE|COPYRIGHT|SPEAK_NAME',k,re.I):
            require(k.upper() not in fields,'repeated tags')
            fields[k.upper()]=v
    return fields


def voice_evidence(body, term):
    # A category sort key names the pronounced word, not the speaker.
    description = body.lower().replace('[[category:u.s. english pronunciation|'+term.lower()+']]', '')
    return not re.search(r'\b(synthetic|tts|synthesized|espeak|robot)\b', description)


def provenance(r,page,data,*,allow_recorder=False,recording_history=None):
    m=r['metadata']
    title=filename(r['file'])
    info=page['imageinfo'][0]
    rev=page['revisions'][0]
    body=rev['slots']['main']['content'].lower()
    require(info['sha1']==m['sha1']==hashlib.sha1(data).hexdigest() and len(data)==m['size'],'changed')
    require(page['title']=='File:'+title and unquote(m['source']).replace('_',' ')==
            'https://commons.wikimedia.org/wiki/File:'+title,'source link')
    author=m['author'].removeprefix('recorded by ').rstrip('.')
    lic=m['license']
    checked_grant = None
    if recording_history is not None:
        from review_credits import explicit_recorder
        original, initial, later = recording_history
        checked, checked_grant = explicit_recorder(title, original, page, initial, later)
        require(checked == r, 'recording credit changed')
    require(not m['restrictions'] and author and ('assumed' not in body or checked_grant)
            and 'assumed' not in author.lower(),'author review')
    require(voice_evidence(body,r['term']),'voice review')
    if title.startswith('LL-Q1860'):
        speaker=author.removeprefix('Speaker: ').split(' Recorder: ')[0]
        direct=title=='LL-Q1860 (eng)-'+speaker+'-'+r['term']+'.wav'
        # Lingua Libre may include the recorder's account in parentheses.
        recorder=author.partition(' Recorder: ')[2]
        alias=(allow_recorder and recorder and info['user']==recorder
               and title==f"LL-Q1860 (eng)-{speaker} ({recorder})-{r['term']}.wav"
               and re.search(r'(?m)^[ \t]*\|\s*speaker\s*=\s*'+re.escape(speaker.lower())+r'\s*$',body)
               and re.search(r'(?m)^[ \t]*\|\s*transcription\s*=\s*'+re.escape(r['term'].lower())+r'\s*$',body)
               and '[[user:'+recorder.lower()+'|' in body)
        require(r['tagged'] and 'lingua libre record' in body and (direct or alias),'speaker')
    else:
        require(author.lower() in body,'credit')
    evidence={'Public domain':'pd-self|pd-user','CC0':'cc-zero|cc0',
              'CC BY-SA 3.0':r'cc-by-sa-3\.0|migration=relicense|cc-by-sa-all',
              'CC BY-SA 4.0':r'cc-by-sa-4\.0|cc-by-sa-all','CC BY 4.0':r'cc-by-4\.0','CC BY 2.5':r'cc-by-2\.5'}
    if title=='En-us-shark.ogg' and 'migration=complete' in body:
        evidence['CC BY-SA 3.0']+='|migration=complete'
    require(lic in evidence and re.search(evidence[lic],body),'license evidence')
    tags=comments(data)
    speaker=tags.get('SWAC_SPEAK_NAME',tags.get('ARTIST',''))
    extra=sorted(set(v for k,v in tags.items() if 'LICENSE' in k))
    if speaker=='Betsy Megas' and author=='Dvortygirl':
        require(info['user']=='Dvortybot' and 'dual licensed' in body and 'shtooka' in body
                and 'cc-by-sa-3.0-migrated' in body and lic=='CC BY-SA 3.0'
                and extra==['Creative Commons BY-CA'],'unresolved alternate credit')
        # Preserve both source credits. The grant is the Commons license, not BY-CA.
        author+=' · '+speaker
    else:
        require(not speaker or speaker.lower().removeprefix('user:')==author.lower(),'speaker mismatch')
        require(not extra or (extra==['Creative Commons BY'] and speaker==author)
                or (lic=='CC0' and all('CC0' in v for v in extra)),'embedded license')
    if tags.get('COPYRIGHT'):
        author+=' © '+tags['COPYRIGHT']
    return dict(author=author,license=lic,source=m['source'],revision=rev['revid'],
                originalSHA1=m['sha1'],embedded=extra,originalFormat=title.rsplit('.',1)[1].upper())


def main():
    parser=argparse.ArgumentParser()
    parser.add_argument('--group',choices=['held','remaining','phrases'],required=True)
    parser.add_argument('--install',action='store_true')
    args=parser.parse_args()
    held=args.group=='held'
    pattern='extended-rights-*' if held else 'remaining-rights-*'
    pages={p['title'][5:]:p for f in OUT.glob(pattern+'.json') for p in read(f)}
    original=cached('held.json')
    phrases=args.group=='phrases'
    if phrases:
        from screen_phrases import eligible
        rows=cached('phrase-inspect.json')
        decisions={title:'outside scope or source mismatch' for title,value in cached('remaining-audit.json').items()
                   if value=='not a single supported word'}
        require(len(decisions)==342 and all(filename(r['file']) in decisions and eligible(r) for r in rows),'phrase screen')
    elif held:
        rows=[r for r in cached('queue.json') if r['term'] in original]
        require(len(rows)==1016,'held baseline')
        decisions={}
    else:
        rows=cached('inspect.json')
        decisions=cached('screen.json')
        require(len(decisions)==2168 and set(decisions)<=set(pages),'missing pages')
        for title in decisions:
            if not pages[title].get('imageinfo') or not pages[title].get('revisions'):
                decisions[title]='page unavailable'
    existing=read(BASE/'index.json')
    hashes={r['originalSHA1'] for r in existing.values()}
    additions=[]
    STAGE.mkdir(exist_ok=True)
    for r in rows:
        w=r['term'].lower()
        m=r['metadata']
        title=filename(r['file'])
        src=OUT/'extended'/(w+'.ogg') if held else OUT/'originals'/(m['sha1']+'.audio')
        try:
            if phrases:
                require(not re.search(r'\b(synthetic|tts|generated|synthesized|robot|espeak|ai)\b',m['description'],re.I),'voice review')
                require(unquote(m['url'].split('/')[-1]).replace('_',' ')==title,'file reference')
            require(valid_key(w) and w not in ('potassium','complimentary'),'key')
            require(src.is_file(),'missing original')
            entry=provenance(r,pages[title],src.read_bytes())
            if phrases and ' ' in w and 'noun' in r['part']:
                entry['articleMatch']=True
            if w in existing and existing[w]['originalSHA1']==m['sha1']:
                decisions[title]='bundled'
                continue
            require(w not in existing and m['sha1'] not in hashes,'duplicate')
            if held:
                length=verify(dict(r,status='listen'),OUT/'extended')
            else:
                import av
                with av.open(str(src)) as f:
                    require(len(f.streams.audio)==1,'stream')
                    track=f.streams.audio[0]
                    length=float(track.duration*track.time_base)
                    require(.30<=length<=(4.95 if phrases else 3.5),'duration')
            dst=STAGE/(w+'.m4a')
            entry.update(transcode(src,dst,length))
            additions.append((w,entry,dst.read_bytes()))
            hashes.add(m['sha1'])
            decisions[title]='bundled' if args.install else 'ready'
        except (ValueError,KeyError,IndexError,OSError,TypeError) as e:
            decisions[title]=str(e)[:100]
    if args.install:
        install(additions,read(BASE/'manifest.json')['version']+1)
    (OUT/(args.group+'-audit.json')).write_text(json.dumps(decisions,indent=2,ensure_ascii=False),encoding='utf8')
    print(args.group,len(decisions),collections.Counter(decisions.values()).most_common(20))


if __name__=='__main__':
    main()
