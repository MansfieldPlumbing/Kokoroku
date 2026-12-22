import pickle,numpy as np,collections
R=[r for k in range(4) for r in pickle.load(open(f'build/owp.{k}.pkl','rb')) if not r['lap']]
KIND={'agree':'yeah yes yep yup sure right okay exactly absolutely definitely alright mhm unhunh uh-huh true totally mm-kay kay nkay certainly probably'.split(),'refuse':'no nope nah hm-m hunh-unh unh-unh m-m mm-mm never nothing none'.split(),'surprise':'oh wow whoa really gosh geez jeez god what boy man huh hunh oo woo'.split(),'doubt':'maybe well um uh hm hmm mm kinda'.split(),'good':'good great cool nice'.split()}
W2={w:k for k,v in KIND.items() for w in v};S=[]
for r in R:
    F,E=r['F'],r['E'];g=np.where((F>0)&(E>E.max()-22))[0]
    if len(g)<8:continue
    p=12*(np.log2(F[g])-r['m'])
    p=np.array([np.median(p[max(0,i-2):i+3]) for i in range(len(p))])
    if np.abs(np.diff(p)).max()>5 or np.abs(p).max()>16:continue
    c=np.interp(np.linspace(0,1,9),np.linspace(0,1,len(p)),p);r['c']=c;r['d']=(g[-1]-g[0]+1)*10;S.append(r)
print(len(R),'clear',len(S))
C=np.array([r['c'] for r in S]);X=C-C.mean(1,keepdims=True);rng=np.random.default_rng(1);k=6
best=None
for _ in range(12):
    M=X[rng.choice(len(X),k,False)]
    for _ in range(40):
        a=((X[:,None]-M[None])**2).sum(2).argmin(1);M=np.array([X[a==j].mean(0) if (a==j).any() else M[j] for j in range(k)])
    e=((X-M[a])**2).sum()
    if best is None or e<best[0]:best=(e,M,a)
e,M,a=best;print('explains %.2f'%(1-e/(X**2).sum()))
for j in range(k):print(j,'%.0f%%'%(100*(a==j).mean()),np.round(M[j],1),'len %d'%np.median([S[i]['d'] for i in np.where(a==j)[0]]))
def row(n,ix):
    c=C[ix];d=np.array([S[i]['d'] for i in ix]);print(n.ljust(22),'n %4d len %3d (%d-%d) start %5.1f top %5.1f end %5.1f move %4.1f spread %.1f |'%(len(ix),np.median(d),*np.percentile(d,[20,80]),np.median(c[:,0]),np.median(c.max(1)),np.median(c[:,-1]),np.median(np.ptp(c,axis=1)),c.mean(1).std()),' '.join('%2.0f'%(100*(a[ix]==j).mean()) for j in range(k)))
for n in KIND:row(n,np.array([i for i,r in enumerate(S) if W2.get(r['w'])==n]))
for w in 'yeah yes yep okay right sure exactly alright no nope oh wow really what well good hm mhm why maybe absolutely'.split():
    ix=np.array([i for i,r in enumerate(S) if r['w']==w])
    if len(ix)>=8:row(w,ix)
for w in 'yeah no yes okay oh right'.split():
    for q in(True,False):
        for al in(True,False):
            ix=np.array([i for i,r in enumerate(S) if r['w']==w and r['q']==q and r['alone']==al and r['e']!='?'])
            if len(ix)>=10:row(w+(' answer' if q else ' reply')+(' alone' if al else ' goes on'),ix)
# does the same speaker vary
sp=collections.defaultdict(list)
for i,r in enumerate(S):
    if r['w'] in('yeah','okay','no','right'):sp[r['f'],r['s'],r['w']].append(i)
v=[i for i in sp.values() if len(i)>=6];print('one person, one word:',len(v),'groups; shapes used',np.mean([len(set(a[i])) for i in v]),'move sd %.1f level sd %.1f'%(np.mean([np.ptp(C[i],axis=1).std() for i in v]),np.mean([C[i].mean(1).std() for i in v])))
pickle.dump((S,C,a,M),open('build/owa.pkl','wb'))
