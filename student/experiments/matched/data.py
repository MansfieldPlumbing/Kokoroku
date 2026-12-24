# reads the recorded stock readings into arrays; pitch in semitones from 196.7 Hz, nan where unvoiced
import json,sys,struct,numpy as np
sys.path.append('C:/Dev/Kokoroku-front-end/build'); from feat import feats,PID,UNV,VOW
def read(files,limit=None):
    R=[]
    for f in files:
        for l in open(f,encoding='utf8'):
            try:d=json.loads(l)
            except Exception:continue
            if 'STicks' not in d or not d['From'] or 'hakotay' in d.get('Text',''): continue
            X,ix=feats(d); at={i:x for i,x in zip(ix,X)}; p=''.join(d['Phones'][i] for i in d['Keep'])
            f0=np.array(d['SF0']); T=np.array(d['STicks']); 
            if len(T)!=len(p)+2 or 2*T.sum()!=len(f0): continue
            # rows for every kept symbol: features, or -1 for marks and spaces
            A=np.array([at.get(i,np.full(29,-1)) for i in d['Keep']],np.int16)
            w=np.full(len(p),-1); pos={i:j for j,i in enumerate(d['Keep'])}; ctx=np.zeros(len(p),np.int64)
            for n,(a,b) in enumerate(zip(d['From'],d['To'])):
                for i in range(a,b):
                    if i in pos: w[pos[i]]=n; ctx[pos[i]]=d['Context'][n]
            R.append(dict(p=p,T=T,st=np.where(f0>=40,12*np.log2(np.maximum(f0,1)/196.7),np.nan).astype(np.float32),n=np.array(d['SN'],np.float32),A=A,w=w,ctx=ctx,text=d['Text'],words=d['Words']))
            if limit and len(R)>=limit: return R
    return R
def starts(T): return np.concatenate([[0],np.cumsum(2*T)])
def curve(Q,T):
    """Q: phones x 4 (nan = none); same as StudentMelody.Curve"""
    B=starts(T); long=2*T[1:-1]; here=(B[1:-2,None]+(np.arange(4)+.5)*long[:,None]/4-.5).ravel(); q=Q.ravel(); g=~np.isnan(q)
    if not g.any(): return np.full(B[-1],np.nan)
    h=here[g]; v=q[g]; k=np.concatenate([np.diff(h)>0,[True]]); return np.interp(np.arange(B[-1]),h[k],v[k])
def quarters(x,T,voiced=None):
    B=starts(T); out=np.full((len(T)-2,4),np.nan)
    for j in range(len(T)-2):
        a,z=B[j+1],B[j+2]; c=z-a
        if not c: continue
        for q in range(4):
            s=x[a+c*q//4:min(z,max(a+c*q//4+1,a+c*(q+1)//4))]; s=s[~np.isnan(s)]
            if len(s): out[j,q]=s.mean()
        if voiced is not None and not voiced[j]: out[j]=np.nan
        elif not np.isnan(out[j]).all(): out[j]=np.where(np.isnan(out[j]),np.nanmean(out[j]),out[j])
    return out
class Trees:
    def __init__(s,path,skip=0):
        b=open(path,'rb').read(); s.mid=struct.unpack_from('<f',b,4)[0]; o=8
        for k in range(skip+1):
            nt,nn,na,sc=struct.unpack_from('<iiif',b,o); o+=16; s.m=np.frombuffer(b,'<f4',na,o); o+=4*na; s.f=np.frombuffer(b,np.uint8,nt*nn,o).reshape(nt,nn); o+=nt*nn; s.t=np.frombuffer(b,np.uint8,nt*nn,o).reshape(nt,nn); o+=nt*nn; s.v=np.frombuffer(b,'<i2',nt*nn*na,o).reshape(nt,nn,na)*sc; o+=2*nt*nn*na
    def say(s,X):
        N=len(X); out=np.tile(s.m.astype(float),(N,1)); d=int(np.log2(s.f.shape[1]+1))-1; I=np.arange(N)
        for f,t,v in zip(s.f,s.t,s.v):
            p=np.zeros(N,int)
            for _ in range(d):
                g=f[p]; ok=g!=255; x=X[I,np.where(ok,g,0)]; p=np.where(ok,2*p+1+(x>t[p]),p)
            out+=v[p]
        return out
def edge(st):
    """steps to the nearest unvoiced step"""
    n=len(st); d=np.full(n,99); c=99
    for i in range(n): c=0 if np.isnan(st[i]) else c+1; d[i]=min(d[i],c)
    c=99
    for i in range(n-1,-1,-1): c=0 if np.isnan(st[i]) else c+1; d[i]=min(d[i],c)
    return d
def score(name,R,P):
    """R readings, P predicted curves in st, on her own lengths"""
    a=[];b=[];ta=[];tb=[];sa=[];sb=[];ea=[];eb=[];wa=[];wb=[]
    for r,p in zip(R,P):
        d=edge(r['st']); g=d>3; s=r['st']; B=starts(r['T'])
        a.append(s[g]);b.append(p[g]); e=(d>0)&(d<=3); ea.append(s[e]);eb.append(p[e])
        h=g[1:]&g[:-1]; sa.append(np.abs(np.diff(s))[h]);sb.append(np.abs(np.diff(p))[h])
        for w in range(r['w'].max()+1):
            j=np.where(r['w']==w)[0]
            if not len(j): continue
            q=slice(max(0,B[j[0]+1]-5),B[j[-1]+2]-5); z=g[q]
            if z.sum()>4: ta.append(np.ptp(s[q][z]));tb.append(np.ptp(p[q][z]));wa.append(s[q][z].mean());wb.append(p[q][z].mean())
    c=np.concatenate; a,b,ea,eb,sa,sb=map(c,(a,b,ea,eb,sa,sb)); 
    print('%-26s off by %.2f st, corr %.3f, spread %.2f/%.2f | word mean corr %.3f | travel in word %.2f/%.2f corr %.2f | step %.3f/%.3f | edges off %.2f'%(name,np.sqrt(((a-b)**2).mean()),np.corrcoef(a,b)[0,1],b.std(),a.std(),np.corrcoef(wa,wb)[0,1],np.mean(tb),np.mean(ta),np.corrcoef(ta,tb)[0,1],sb.mean(),sa.mean(),np.sqrt(((ea-eb)**2).mean())),flush=True)
FE='C:/Dev/Kokoroku-front-end/build/'
