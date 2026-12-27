# 用法: python3 nt_check.py 书名目录前缀 USFM [--fix]
import json,glob,re,sys
book,usfm=sys.argv[1],sys.argv[2]; fix='--fix' in sys.argv
norm=lambda s:re.sub(r'[，。；：、！？「」『』（）()〔〕\s“”‘’]','',s)
raw=(''.join(''.join(''.join(c) for c in json.load(open(p))['chapters']) for p in glob.glob('data/cuv/[0-9A-Z]*.json')))
chs=[norm(''.join(c))+'|'+norm(re.sub(r'〔[^〕]*〕','',''.join(c))) for c in json.load(open(f'data/cuv/{usfm}.json'))['chapters']]
all_n=norm(raw)+'|'+norm(re.sub(r'〔[^〕]*〕','',raw))
bad=0
for f in sorted(glob.glob(f'series/{book}[0-9]*/json/*.json')):
    t=open(f).read(); n=int(re.search(r'(\d+)[^/]*/json',f).group(1))
    def chk(m):
        global bad
        q=m.group(1); segs=[norm(s) for s in re.split(r'……|…',q) if len(norm(s))>=3]
        if not segs or all(s in chs[n-1] or s in all_n for s in segs): return m.group(0)
        bad+=1; print(f.split('/')[1],q[:50]); return '“'+q+'”'
    t2=re.sub(r'「([^」]*)」',chk,t)
    if fix and t2!=t: json.loads(t2); open(f,'w').write(t2)
print(book,'不符',bad)
