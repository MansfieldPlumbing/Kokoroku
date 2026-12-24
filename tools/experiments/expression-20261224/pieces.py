# PROTOTYPE. A percept is a word stock Heart once said: its length, pitch, loudness and voicing from one moment, kept whole.
# Which one comes up is graded activation: every relation it shares with the place it is wanted for adds its weight.
import sys,json,pickle,collections,numpy as np,time
sys.stdout.reconfigure(encoding='utf8')
FE='C:/Dev/Kokoroku-front-end/build/';V=set('AIOWYaeiouæɑɐɒɔəɚɛɜɪʊʌᵻ')
def cls(c):
    if c in V: return 'V'
    for k,s in dict(n='mnŋ',l='lɹwj',b='bdɡɾ',z='vzðʒʤ',t='ptk',s='fθsʃʧh').items():
        if c in s: return k
    return c if c in '.,!?;:—…' else ' '
def words(p):
    out=[];i=0
    while i<len(p):
        if p[i].isalpha() or p[i] in 'ˈˌ':
            j=i
            while j<len(p) and (p[j].isalpha() or p[j] in 'ˈˌ'): j+=1
            out.append((i,j));i=j
        else: i+=1
    return out
MK='.,!?;:—…'
def place(p,W,k):
    """what stands around word k, as named facts"""
    a,b=W[k];pre=p[(W[k-1][1] if k else 0):a];post=p[b:(W[k+1][0] if k+1<len(W) else len(p))]
    ma=next((c for c in pre[::-1] if c in MK),'^' if k==0 else '');mb=next((c for c in post if c in MK),'$' if k+1==len(W) else '')
    f=dict(before=ma,after=mb,first=k==0 or ma in '.!?' and ma!='',opens=ma!='',closes=mb!='')
    e=next((p[i] for i in range(a,len(p)) if p[i] in '.!?'),'.');f['ends']=e
    s=p[:a];st=max((s.rfind(c) for c in '.!?'),default=-1);f['since']=min(6,sum(1 for x,y in W[:k] if x>st));nx=[i for i in range(b,len(p)) if p[i] in '.!?'];en=nx[0] if nx else len(p);f['left']=min(6,sum(1 for x,y in W[k+1:] if x<en))
    f['prev']=p[W[k-1][0]:W[k-1][1]] if k else '';f['next']=p[W[k+1][0]:W[k+1][1]] if k+1<len(W) else ''
    f['quoted']=(p[:a].count('"')+p[:a].count('“')-0)%2==1
    return f
def same(a,b): return a==b
REL=[('same sounds just before',1.0,lambda t,c:bool(t['prev']) and t['prev'][-1]==(c['prev'] or ' ')[-1]),('same sounds just after',1.0,lambda t,c:bool(t['next']) and t['next'].strip('ˈˌ')[0]==((c['next'] or ' ').strip('ˈˌ') or ' ')[0]),
('same word before',1.5,lambda t,c:t['prev']==c['prev']),('same word after',1.5,lambda t,c:t['next']==c['next']),
('mark before',2.5,lambda t,c:t['before']==c['before']),('mark after',3.0,lambda t,c:t['after']==c['after']),('phrase ends here',2.0,lambda t,c:t['closes']==c['closes']),('phrase starts here',1.5,lambda t,c:t['opens']==c['opens']),
('sentence asks, cries or tells',1.5,lambda t,c:t['ends']==c['ends']),('starts the sentence',1.0,lambda t,c:t['first']==c['first'])]
def act(t,c):
    g=[(n,w) for n,w,f in REL if f(t,c)];d=[('place in sentence',1.5*np.exp(-abs(t['since']-c['since'])/2)),('words still to come',1.5*np.exp(-abs(t['left']-c['left'])/2))]
    return g+d
if __name__=='__main__':
    t0=time.time();C=[]
    for q in ('bigs.0','bigs.1','bigs.2'):
        for l in open(FE+q,encoding='utf8'):
            try:d=json.loads(l)
            except Exception: continue
            if 'STicks' not in d or 'hakotay' in d.get('Text',''): continue
            K=d['Keep'];p=''.join(d['Phones'][i] for i in K);T=np.array(d['STicks']);f=np.array(d['SF0'],np.float32);n=np.array(d['SN'],np.float32)
            if len(T)!=len(p)+2 or 2*T.sum()!=len(f): continue
            C.append((p,T,f,n,d['Text']))
    I=collections.defaultdict(list);S=collections.defaultdict(list);nw=0
    for r,(p,T,f,n,x) in enumerate(C):
        W=words(p)
        for k,(a,b) in enumerate(W): I[p[a:b]].append((r,k));S[''.join(cls(c) if c not in 'ˈˌ' else c for c in p[a:b])].append((r,k));nw+=1
    pickle.dump((C,dict(I),dict(S)),open('build/lit/pieces.pkl','wb'));print(len(C),'readings',nw,'words',len(I),'kinds','%.1f h'%(sum(len(c[2]) for c in C)/80/3600),'%.0f s'%(time.time()-t0))
    for w in ('wˈI','wˈʌt','ə','səɹpɹˈIz','wˈAt','fɔɹ','wˈɔlt','wˈIt','wi','wɜɹ','wɪð','hɪm','ɪn','mI','mˈInd'): print(w,len(I.get(w,[])),end='; ')
    for r,k in I['wˈI'][:400]:
        p=C[r][0];a,b=words(p)[k]
        if p[b:b+3].strip()[:1] in (',','?','!'): print(p[max(0,a-12):b+14],'|',end=' ')
