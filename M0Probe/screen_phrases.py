import json, re
from review_recordings import OUT, filename


def eligible(r):
    term=r['term']
    title=filename(r['file'])
    m=r['metadata']
    return (re.fullmatch(r"[A-Za-z]+(?:[ '-][A-Za-z]+)+",term) and len(term)<=64
            and m['license'] not in ('FAL','GFDL') and 0<m['size']<=500000
            and ((r['tagged'] and title.startswith('LL-Q1860') and title.endswith('-'+term+'.wav'))
                 or title.lower().rsplit('.',1)[0]=='en-us-'+term.lower()))


def main():
    audit=json.loads((OUT/'remaining-audit.json').read_bytes())
    rows=[r for r in json.loads((OUT/'review.json').read_bytes())
          if audit.get(filename(r['file']))=='not a single supported word']
    selected=[r for r in rows if eligible(r)]
    if len(rows)!=342 or len({filename(r['file']) for r in rows})!=342:
        raise ValueError('unexpected phrase baseline')
    print('eligible',len(selected),'of',len(rows))
    (OUT/'phrase-inspect.json').write_bytes(json.dumps(selected,ensure_ascii=False).encode())


if __name__=='__main__':
    main()
