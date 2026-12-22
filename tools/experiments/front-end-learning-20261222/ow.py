# whole replies of one word in the Santa Barbara Corpus: word, times, whether someone else spoke just before, whether that was a question
import re,glob,json,collections
S='C:/Dev/Kokoroku-Heart-release-assets/licensed-sources/prosody/sbcsae/x/CHAT/*.cha';out=[];NT=0
def clean(t):
    t=re.sub(r'\d+_\d+',' ',t);t=re.sub(r'&=\S+|&\S+|\(\.+\)|\+\S*',' ',t);t=re.sub(r'\[[^\]]*\]',' ',t)
    e=re.findall(r'[.?!]',t);t=re.sub(r"[^A-Za-z' -]",'',t.replace('ʔ',''));return [w for w in t.split() if w.strip("-'")],(e[-1] if e else '')
for f in sorted(glob.glob(S)):
    T=[]
    for l in open(f,encoding='utf8').read().replace('\n\t',' ').split('\n'):
        m=re.match(r'\*(\w+):\s*(.*)',l)
        if not m or m[1]=='ENV':continue
        tm=re.findall(r'(\d+)_(\d+)',l);w,e=clean(re.sub('[\x15]','',m[2]))
        if tm and w:T.append((m[1],w,e,int(tm[0][0]),int(tm[-1][1])))
    NT+=len(T)
    for i,(s,w,e,a,b) in enumerate(T):
        if len(w)!=1 or w[0].endswith('-') or 'X' in w[0]:continue
        k=i-1
        prev=T[k] if k>=0 else None
        if not prev or prev[0]==s:continue
        nx=T[i+1] if i+1<len(T) else None
        out.append(dict(f=f[-7:-4],s=s,w=w[0].lower(),e=e,a=a,b=b,q=prev[2]=='?',alone=not nx or nx[0]!=s,lap=a<prev[4]-150))
json.dump(out,open('build/ow.json','w'))
c=collections.Counter(o['w'] for o in out);print(NT,'turns',len(out),'one-word replies',len(c),'words');print(' '.join('%s:%d'%x for x in c.most_common(130)))
print('after a question:',' '.join('%s:%d'%x for x in collections.Counter(o['w'] for o in out if o['q']).most_common(40)));print('said as a question:',' '.join('%s:%d'%x for x in collections.Counter(o['w'] for o in out if o['e']=='?').most_common(30)))
