# compares readings with stock's on the same sounds, word by word, each word stretched to the same length
import json,sys,glob,math,numpy as np
S=[json.loads(l) for l in open(sys.argv[1],encoding='utf-8-sig')]
def st(f): f=np.array(f); return np.where(f>=40,12*np.log2(np.maximum(f,1)/196.7),np.nan)
def words(d,f,n,F,T):
    B=np.concatenate([[0],np.cumsum(2*np.array(d))]); f=st(f); n=np.array(n); g=np.isnan(f); e=np.convolve(g,np.ones(5),'same')>0; f=np.where(e,np.nan,f); out=[]
    for a,b in zip(F,T):
        x=np.linspace(B[a+1]-5,B[b+2]-6,16).round().astype(int).clip(0,len(f)-1); out.append((B[b+2]-B[a+1],f[x],n[x],np.nanmax(f[B[a+1]-5:B[b+2]-5])-np.nanmin(f[B[a+1]-5:B[b+2]-5]) if (~np.isnan(f[B[a+1]-5:B[b+2]-5])).sum()>3 else np.nan, 0 if a==0 else 0))
    return out
import warnings; warnings.filterwarnings('ignore')
def cor(a,b): g=~np.isnan(a)&~np.isnan(b); return np.corrcoef(a[g],b[g])[0,1],np.sqrt(np.mean((a[g]-b[g])**2))
for nm in sys.argv[2:]:
    R=[json.loads(l) for l in open('build/match/said-%s.jsonl'%nm,encoding='utf-8-sig')]; A=[];O=[];n=0;tt=[0,0];rr=[[],[]]
    for s,r in zip(S,R):
        if not s or not r or s['Phones']!=r['Phones']: continue
        n+=1; A+=words(s['D'],s['F0'],s['N'],s['From'],s['To']); O+=words(r['D'],r['F0'],r['N'],s['From'],s['To']); 
        for k,z in enumerate((s,r)):
            B=np.concatenate([[0],np.cumsum(25*np.array(z['D']))]); tt[k]+=B[s['To'][-1]+2]-B[s['From'][0]+1]; rr[k]+=[B[b+1]-B[a+2] for a,b in zip(s['To'],s['From'][1:])]
    P=[np.array([w[i] for w in A]) for i in (0,1,2,3)];Q=[np.array([w[i] for w in O]) for i in (0,1,2,3)]
    c,o=cor(P[1].ravel(),Q[1].ravel()); cm,om=cor(np.nanmean(P[1],1),np.nanmean(Q[1],1)); a=P[1]-np.nanmean(P[1],1)[:,None]; b=Q[1]-np.nanmean(Q[1],1)[:,None]; ci,oi=cor(a.ravel(),b.ravel()); ce,oe=cor(P[2].ravel(),Q[2].ravel()); cd,od=cor(P[0].astype(float),Q[0].astype(float)); ra,rb=map(np.array,rr); big=np.maximum(ra,rb)>=125
    print('%-14s %d lines %d words | pitch follows %.2f off %.2f st | word to word %.2f | inside words %.2f, travel %.1f of %.1f | loudness %.2f off %.2f | word length %.2f off %.0f ms | rests off %.0f ms, mean %.0f of %.0f | speech %+.1f%%'%(nm,n,len(A),c,o,cm,ci,np.nanmean(Q[3]),np.nanmean(P[3]),ce,oe,cd,12.5*od,np.sqrt(np.mean((ra-rb)[big]**2.0)),rb[big].mean(),ra[big].mean(),100*(tt[1]/tt[0]-1)))
