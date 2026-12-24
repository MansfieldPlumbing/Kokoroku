# the net alone on the 60 lines: on stock's own lengths and on ours, before any other rule
from net import *; import json
cfg,sd=torch.load('build/match/a.pt'); net=Net(**cfg); net.load_state_dict(sd)
S=[json.loads(l) for l in open('build/match/stock60.jsonl',encoding='utf8')]; O=[json.loads(l) for l in open('build/match/said-pitch.jsonl',encoding='utf-8-sig')]
def keep(p):
    k=[];o=False
    for i,c in enumerate(p):
        if c==' ':
            nx=p[i+1] if i+1<len(p) else '.'; pv=p[i-1] if i else ''
            if nx in ',.!?;:' or o and '"' in (nx,pv): continue
        if c=='"': o=not o
        k.append(i)
    return k
def rec(s,o,D,F,N,full=False):
    p=s['Phones']; d=dict(Phones=p,From=s['From'],To=[t+1 for t in s['To']],Context=o['Types']); X,ix=feats(d); at={i:x for i,x in zip(ix,X)}; K=list(range(len(p))) if full else keep(p); T=[D[0]];ov=0;kk=0
    for i in range(len(p)):
        if kk<len(K) and K[kk]==i: T.append(D[i+1]+ov);ov=0;kk+=1
        else: ov+=D[i+1]
    T.append(D[-1]+ov); w=np.full(len(K),-1);ctx=np.zeros(len(K),np.int64);pos={i:j for j,i in enumerate(K)}
    for n,(a,b) in enumerate(zip(d['From'],d['To'])):
        for i in range(a,b):
            if i in pos: w[pos[i]]=n;ctx[pos[i]]=d['Context'][n]
    f=np.array(F); return dict(p=''.join(p[i] for i in K),T=np.array(T),st=np.where(f>=40,12*np.log2(np.maximum(f,1)/196.7),np.nan).astype(np.float32),n=np.array(N,np.float32),A=np.array([at.get(i,np.full(29,-1)) for i in K],np.int16),w=w,ctx=ctx)
P=[json.load(open(f'build/why/pairs/{i}.json',encoding='utf-8-sig')) for i in range(60)]
a=[rec(s,o,s['D'],s['F0'],s['N']) for s,o in zip(S,O)]; score('net, stock lengths',a,[c[:,0]*3 for c in curves(net,a)])
b=[rec(s,o,j['OursD'],j['MixF0'],j['MixN']) for s,o,j in zip(S,O,P)]; score('net, our lengths',b,[c[:,0]*3 for c in curves(net,b)])
