# Each layer's result against stock Demucs, from what chain.sh left, and the lines with most of the error.   PASSAGE=.. RUN=.. python by_layer.py
from net import *
for k in range(4):
    for f,n,L in (('f%d'%(k+1),'encoder.%d'%k,512>>2*k),('fd%d'%(k+1) if k<3 else 'fout','decoder.%d'%k,8<<2*(k+1))):
        b,t,B,s=load(f); r=test(n+'.out')[0].transpose(1,2,0); z=uncrouton(b,t*32,B*32).reshape(L,t*32//L,B*32)[:,:r.shape[1],:r.shape[2]]*np.broadcast_to(np.asarray(s,'f8'),(L,))[:,None,None]; z=z*(1 if z.shape==r.shape else 1); e=((z-r)**2).sum((1,2)); w=e.argsort()[::-1][:6]; print('%-10s %.1f dB; most of the error in lines'%(n,snr(z,r)),[(int(l),'%.0f%%'%(100*e[l]/e.sum()),round(snr(z[l],r[l]),1)) for l in w])
from glob import glob
for k in range(4):
    for f,n in(('t%d'%(k+1),'tencoder.%d'%k),('td%d'%(k+1) if k<3 else 'tout','tdecoder.%d'%k)):
        if not os.path.exists(DIR+f+'.pkl'): print(f,'missing'); continue
        b,t,B,s=load(f); r=test(n+'.out')[0].T; z=uncrouton(b,t*32,B*32)[:r.shape[0],:r.shape[1]]*np.asarray(s,'f8'); m=min(len(z),len(r)); e=((z[:m]-r[:m])**2).sum(0); c=e.argsort()[::-1][:4]; u=abs(uncrouton(b,t*32,B*32)[:m,:r.shape[1]]).max(0); print('%-10s %.1f dB'%(n,snr(z[:m],r[:m])),[(int(q),'%.0f%%'%(100*e[q]/e.sum()),'clipped' if u[q]>=32767 else '') for q in c])
