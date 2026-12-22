# one measure for any recording: rests, pitch and level from the sound; words from the recognizer
import numpy as np,struct,json,re
def load(f):
    b=open(f,'rb').read();i=b.index(b'fmt ')+8;fmt,ch,sr=struct.unpack_from('<HHI',b,i);bits=struct.unpack_from('<H',b,i+14)[0];j=b.index(b'data');a=np.frombuffer(b[j+8:j+8+(len(b)-j-8)//(bits//8)*(bits//8)],'<i2' if bits==16 else '<f4').astype(np.float32);a=a/32768 if bits==16 else a
    if sr==24000: # to 16k by band limited interpolation
        n=len(a)//3*3;F=np.fft.rfft(a[:n]);m=n*2//3;a=np.fft.irfft(F[:m//2+1],m).astype(np.float32)*2/3
    return a
def track(a,sr=16000,hop=160,W=800,lo=60,hi=400):
    n=(len(a)-W)//hop;lv=np.zeros(n);f0=np.zeros(n);w=np.hanning(W).astype(np.float32);ac0=np.fft.irfft(np.abs(np.fft.rfft(w,2048))**2)[:W]
    for s in range(0,n,2000):
        k=np.arange(s,min(n,s+2000));X=a[k[:,None]*hop+np.arange(W)]*w;lv[k]=10*np.log10((X**2).mean(1)+1e-9);R=np.fft.irfft(np.abs(np.fft.rfft(X-X.mean(1,keepdims=True),2048,axis=1))**2,axis=1)[:,:W//2+1];R=R/(R[:,:1]+1e-9)/(ac0[:W//2+1]/ac0[0])
        A,B=sr//hi,min(sr//lo,W//2);q=R[:,A:B]; peak=q.max(1); first=(q>.9*peak[:,None]);lag=np.array([next((i for i in range(1,q.shape[1]-1) if r[i] and v[i]>=v[i-1] and v[i]>=v[i+1]),int(v.argmax())) for r,v in zip(first,q)]);f0[k]=np.where(peak>.6,sr/(lag+A),0)
    return lv,f0
def stats(a):
    lv,f=track(a);top=np.percentile(lv,95);q=lv<top-30
    # rests: runs of quiet of at least 100 ms (frames are 10 ms)
    e=np.flatnonzero(np.diff(np.r_[0,q.astype(int),0]));r=[(x,y) for x,y in e.reshape(-1,2) if y-x>=10 and x>0 and y<len(q)];rest=np.array([10*(y-x) for x,y in r]);f[lv<top-25]=0
    v=f>0;md=np.median(f[v]);st=np.where(v,12*np.log2(np.maximum(f,1)/md),np.nan);st[np.abs(st)>14]=np.nan
    return dict(sec=len(lv)/100,rests=r,rest=rest,md=md,st=st,lv=lv,top=top)
