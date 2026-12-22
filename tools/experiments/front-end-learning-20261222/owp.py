# pitch of the one-word replies, against each speaker's own middle
import json,sys,glob,os,numpy as np,wave,pickle
K=int(sys.argv[1]);R=json.load(open('build/ow.json'));W='C:/Dev/Kokoroku-Heart-release-assets/licensed-sources/prosody/sbcsae/x/WAV/'
fs=sorted({r['f'] for r in R})[K::4];wv={os.path.basename(p).upper().replace('SBC','').split('.')[0][-3:]:p for p in glob.glob(W+'*')}
def track(x,sr):
    h=sr//100;n=int(.04*sr);lo,hi=int(sr/420),int(sr/70);m=max(0,(len(x)-n-hi)//h);F=np.zeros(m);E=np.zeros(m)
    for i in range(m):
        y=x[i*h:i*h+n+hi];a=y[:n]-y[:n].mean();E[i]=20*np.log10(a.std()+1e-6);N=2048
        while N<len(y)+n:N*=2
        c=np.fft.irfft(np.fft.rfft(y-y.mean(),N)*np.conj(np.fft.rfft(a,N)),N)[:hi+1];cs=np.r_[0,np.cumsum((y-y.mean())**2)];e=np.sqrt(cs[n:n+hi+1]-cs[:hi+1])*np.sqrt((a*a).sum())+1e-9;c=c/e
        q=c[lo:hi];b=q.max();k=[j for j in range(1,len(q)-1) if q[j]>=.9*b and q[j]>=q[j-1] and q[j]>=q[j+1]]
        if b>.6 and k:F[i]=sr/(k[0]+lo)
    return F,E
out=[]
for f in fs:
    if f not in wv:print('no',f);continue
    w=wave.open(wv[f]);sr=w.getframerate();ch=w.getnchannels();sw=w.getsampwidth();assert sw==2;st={}
    A=[r for r in R if r['f']==f]
    for r in A:
        w.setpos(min(w.getnframes()-1,r['a']*sr//1000));n=(r['b']-r['a'])*sr//1000
        if n<sr//12 or n>2.5*sr:continue
        x=np.frombuffer(w.readframes(n+sr//20),'<i2').reshape(-1,ch).astype(float).mean(1)/32768;s=2 if sr>=32000 else 1;x=x[:len(x)//s*s].reshape(-1,s).mean(1);F,E=track(x,sr//s)
        r['F']=F;r['E']=E;v=F>0
        if v.sum()>=6:st.setdefault(r['s'],[]).append(np.log2(F[v]))
    for r in A:
        if 'F' in r and r['s'] in st and sum(map(len,st[r['s']]))>150:r['m']=float(np.median(np.concatenate(st[r['s']])));out.append(r)
pickle.dump(out,open(f'build/owp.{K}.pkl','wb'));print(K,len(out))
