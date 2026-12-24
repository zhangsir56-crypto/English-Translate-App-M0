"""Check the complete offline dictionary, including byte equality with former v3 audio."""
import json, hashlib, html, re, wave, collections
from urllib.parse import unquote
from pathlib import Path
from promote_recordings import BASE, OUT, baseline, read, require, LIMIT
from build_listening_sheet import PAGE
from screen_readings import PAIRS
from verify_extension import make_preview


def main():
    catalog=read(BASE/'index.json')
    total=len(catalog)+1
    require(total<=LIMIT,'budget')
    v3=set()
    for word,info,data in baseline():
        require(catalog[word]==info and (BASE/(word+'.m4a')).read_bytes()==data,word)
        v3.add(word)
    groups={}
    for name,expected in [('held',1016),('remaining',2168)]:
        results=read(OUT/(name+'-audit.json'))
        require(len(results)==expected,name)
        groups[name]=collections.Counter(results.values())
    phrases=read(OUT/'phrases-audit.json')
    require(len(phrases)==342 and sum(v=='bundled' for v in phrases.values())==
            sum(not word.isalpha() and '@' not in word and 'supplement' not in info
                for word,info in catalog.items()),'phrase audit')
    groups['phrases']=collections.Counter(phrases.values())
    readings=read(OUT/'readings-audit.json')
    groups['readings']=collections.Counter(readings.values())
    require(len(readings)==833+2*len(PAIRS) and groups['readings']['bundled']==
            sum('reading' in info and 'supplement' not in info for info in catalog.values()),'reading audit')
    speakers=read(OUT/'speakers-audit.json')
    groups['speakers']=collections.Counter(speakers.values())
    require(len(speakers)==278 and groups['speakers']['bundled']==
            sum('speaker' in info for info in catalog.values()),'speaker audit')
    for stage in {v['supplement'] for v in catalog.values() if 'supplement' in v}:
        require(stage in ('rights','repair','external'), 'unknown stage')
        decisions = read(OUT/(stage+'-audit.json'))
        groups[stage] = collections.Counter(decisions.values())
        files = {unquote(v['source'].split('File:',1)[1]).replace('_',' ')
                 for v in catalog.values() if v.get('supplement') == stage}
        require(files == {t for t, state in decisions.items() if state == 'bundled'}, stage)
    require(total==1475+sum(x['bundled'] for x in groups.values()),'audit mismatch')
    target=OUT/'builtin'
    target.mkdir(exist_ok=True)
    items=[]
    phrase_items=[]
    reading_items=[]
    speaker_items=[]
    supplement_items=[]
    def add(word,info,label):
        dest=target/(word+'.wav')
        if info:
            data=(BASE/(word+'.m4a')).read_bytes()
            require(hashlib.sha256(data).hexdigest()==info['sha256'],word)
            make_preview(data,dest,info['seconds'])
        else:
            dest.write_bytes((BASE.parent/'En-us-complimentary.wav').read_bytes())
            info={'source':'https://commons.wikimedia.org/wiki/File:En-us-complimentary.ogg',
                  'author':'DroEsperanto','license':'Public domain','embedded':['Creative Commons BY']}
        lic=info['license']
        if lic.startswith('CC BY'):
            family='by-sa' if 'SA' in lic else 'by'
            lic=f'<a href="https://creativecommons.org/licenses/{family}/{lic[-3:]}/">{lic}</a>'
        tags=html.escape(', '.join(info['embedded']))
        if 'speaker' in info:
            label = '择优录音' + (' · 新英格兰' if info.get('region') else '')
        if 'reading' in info:
            label = '真人 · '+html.escape(info['readingLabel'])
        if 'supplement' in info:
            label = {'rights':'署名复核', 'repair':'技术复核', 'external':'英文词条补充'}[info['supplement']] + ' · ' + label
        items.append(f"""<section data-term="{word}"><div><small>{len(items)+1} · {label}</small> <b>{word.removesuffix('@2')}</b><br>
        <a href="{html.escape(info['source'])}" rel="noreferrer" target="_blank">{html.escape(info['author'])}</a> · {lic}
        <small>{tags}</small></div><audio preload="none" controls src="{word}.wav"></audio>
        <select data-word="{word}" aria-label="{word}"><option>待听</option><option>通过</option><option>读音待核</option><option>音质待核</option></select></section>""")
        if 'supplement' in info:
            supplement_items.append(items[-1])
        if 'reading' in info:
            reading_items.append((word.removesuffix('@2') not in PAIRS, word, items[-1]))
        elif 'speaker' in info:
            speaker_items.append(items[-1])
        elif not word.isalpha():
            phrase_items.append(items[-1])
    for word,info in sorted(catalog.items(),key=lambda p:('originalFormat' not in p[1],p[0])):
        add(word,info,'新增内置' if 'originalFormat' in info else '原扩展包' if word in v3 else '原内置')
    add('complimentary',None,'原内置')
    page=PAGE.replace('请用桌面版','录音转码、调整音量并保留首尾，试听为 WAV，沿用各条来源许可。请用桌面版')
    page=page.replace('</header>','<input id="find" type="search" placeholder="查找词条" aria-label="查找词条"></header>')
    page=page.replace('</script>',"""document.querySelector('#find').oninput=e=>{
      for(const s of document.querySelectorAll('section'))s.style.display=s.dataset.term.includes(e.target.value.trim().toLowerCase())?'':'none'
    };</script>""")
    reading_items = [row for _,_,row in sorted(reading_items)]
    for name,label,rows in [('index','全内置',items),('phrases','短语与多词',phrase_items),('readings','多读音',reading_items),('preferred','同读音择优',speaker_items),
                             ('supplements','补充内置',supplement_items)]:
        sheet=page.replace('100 词',f'{label} · {len(rows)} 条').replace(' / 100',f' / {len(rows)}')
        sheet=sheet.replace('M38-listening.json',('builtin' if name=='index' else 'preferred' if name=='preferred' else name[:-1])+'-results.json')
        sheet=sheet.replace('<!--items-->','\n'.join(rows))
        require(sheet.count('<audio ')==len(rows),name)
        (target/(name+'.html')).write_text(sheet,encoding='utf8')
    print('verified',total,'v3',len(v3),'bytes',sum(p.stat().st_size for p in BASE.iterdir())+(BASE.parent/'En-us-complimentary.wav').stat().st_size)
    print(groups)


if __name__=='__main__':
    main()
