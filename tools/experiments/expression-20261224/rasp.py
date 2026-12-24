import sys,json,numpy as np,glob,re,collections
sys.path.insert(0,'build/lit');
exec(open('build/lit/mix.py',encoding='utf8').read().split('import os')[0]) if False else None
import wave,struct
def load(p):
    b=open(p,'rb').read();i=b.find(b'data')+8;fmt=struct.unpack('<H',b[20:22])[0];bits=struct.unpack('<H',b[34:36])[0]
    return (np.frombuffer(b[i:],'<f4') if fmt==3 or bits==32 else np.frombuffer(b[i:len(b)-(len(b)-i)%2],'<i2')/32768.).astype(float)
K=['stock','ours','stockOurField','stockFidelity','stockReference','oursStockField','oursStockPitch','stockOurPitch']
def hnr(x,f0):  # harmonic to noise, dB, 40 ms windows, best lag near the given pitch
    out=[]
    for t in range(0,len(f0)):
        if f0[t]<60: continue
        c=t*300+150;w=x[max(0,c-600):c+600]
        if len(w)<1200 or np.sqrt((w**2).mean())<0.01: continue
        w=(w-w.mean())*np.hanning(1200);a=np.correlate(w,w,'full')[1199:];h=np.hanning(1200);b=np.correlate(h,h,'full')[1199:];L=int(24000/f0[t]);r=(a/b/(a[0]/b[0]))
        q=r[max(20,int(L*.85)):int(L*1.18)].max();q=min(max(q,.05),.9999);out.append(10*np.log10(q/(1-q)))
    return np.array(out)
V='AIOWYaeiouæɑɔəɛɜɪʊʌᵻ'
R=collections.defaultdict(list)
for n in range(1,6):
    J={}
    for k in K:
        try: J[k]=json.load(open(f'build/lit/rasp/{n}-{k}.json',encoding='utf8'))
        except Exception: continue
        d=J[k];x=load(f'build/lit/rasp/{n}-{k}.wav');f=np.array(d['F']);T=len(f);A=np.array(d['Field']).reshape(512,T);v=f>=60
        h=hnr(x,f);S=np.abs(np.array([np.fft.rfft(x[t*300:t*300+600]*np.hanning(600)) for t in range(T-2)]))**2;vv=v[:T-2]
        hi=10*np.log10(S[vv][:,75:200].sum(1)/S[vv].sum(1)).mean()
        L=10*np.log10(S[:, 2:200]+1e-6);fl=np.abs(np.diff(L,axis=0))[vv[1:]&vv[:-1]].mean()
        mv=np.sqrt((np.diff(A,axis=1)[:,v[1:]&v[:-1]]**2).mean());sd=A[:,v].std(1).mean()
        s=12*np.log2(f[v]/196.7);jit=np.median(np.abs(np.diff(s,2)))
        i=d['P'].find('I');at=np.concatenate([[0],np.cumsum(2*np.array(d['D']))]);q=slice(at[i+1],at[i+2]);I=A[:,q];glide=np.sqrt(((I[:,-2:].mean(1)-I[:,:2].mean(1))**2).mean()) if i>=0 else np.nan
        R[k].append((h.mean() if len(h) else np.nan,np.percentile(h,10) if len(h) else np.nan,hi,fl,mv,sd,jit,glide,s.max()-s.min()))
        if k in('stock','ours') and i>=0: print(n,k,'I: %d ms, pitch'%(25*d['D'][i+1]),np.round(12*np.log2(np.maximum(f[q],1)/196.7),1)[::2],'energy',np.round(np.array(d['E'])[q][::2],1))
    if 'stock' in J:
        a=np.array(J['stock']['Field'])
        for k in ('stockOurField','stockFidelity','stockReference'):
            if k in J: b=np.array(J[k]['Field']);print('  ',n,k,'field off stock %.0f%%'%(100*np.linalg.norm(a-b)/np.linalg.norm(a-a.reshape(512,-1).mean(1).repeat(len(a)//512))))
print('%-15s n  HNR  HNR10  high-band  flux  field-move field-sd jitter glide span'%'')
for k in K: print('%-15s'%k,len(R[k]),np.round(np.nanmean(np.array(R[k]),0),2))
