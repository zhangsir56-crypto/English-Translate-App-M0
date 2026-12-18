"""Check the complete offline dictionary, including byte equality with former v3 audio."""
import json, hashlib, html, re, wave, collections
from pathlib import Path
from promote_recordings import BASE, OUT, baseline, read, require, LIMIT
from build_listening_sheet import PAGE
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
    require(total==1475+sum(x['bundled'] for x in groups.values()),'audit mismatch')
    target=OUT/'builtin'
    target.mkdir(exist_ok=True)
    items=[]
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
        items.append(f"""<section data-term="{word}"><div><small>{len(items)+1} · {label}</small> <b>{word}</b><br>
        <a href="{html.escape(info['source'])}" rel="noreferrer" target="_blank">{html.escape(info['author'])}</a> · {lic}
        <small>{tags}</small></div><audio preload="none" controls src="{word}.wav"></audio>
        <select data-word="{word}" aria-label="{word}"><option>待听</option><option>通过</option><option>读音待核</option><option>音质待核</option></select></section>""")
    for word,info in sorted(catalog.items(),key=lambda p:('originalFormat' not in p[1],p[0])):
        add(word,info,'新增内置' if 'originalFormat' in info else '原扩展包' if word in v3 else '原内置')
    add('complimentary',None,'原内置')
    page=PAGE.replace('100 词',f'全内置 · {total} 词').replace(' / 100',f' / {total}')
    page=page.replace('请用桌面版','录音转码、调整音量并保留首尾，试听为 WAV，沿用各条来源许可。请用桌面版')
    page=page.replace('</header>','<input id="find" type="search" placeholder="查找单词" aria-label="查找单词"></header>')
    page=page.replace('<!--items-->','\n'.join(items)).replace('M38-listening.json','builtin-results.json')
    page=page.replace('</script>',"""document.querySelector('#find').oninput=e=>{
      for(const s of document.querySelectorAll('section'))s.style.display=s.dataset.term.includes(e.target.value.trim().toLowerCase())?'':'none'
    };</script>""")
    (target/'index.html').write_text(page,encoding='utf8')
    print('verified',total,'v3',len(v3),'bytes',sum(p.stat().st_size for p in BASE.iterdir())+(BASE.parent/'En-us-complimentary.wav').stat().st_size)
    print(groups)


if __name__=='__main__':
    main()
