from net import *
import time
def enc_time(k):
    n='tencoder.%d'%k; b,ti,bi,sx=load('t%d'%k if k else 'tin'); C=48<<k; B=up(C); R0=[343980,85995,21499,5375][k]; R=-(-R0//4); tl=up(R); s=Net(n); y=s.tensor(tl,B); w,bias=W(n+'.conv.weight'),W(n+'.conv.bias')
    a,e=residual_steps(n,1); e=int(e[0]); si=2.0**(e-11)
    if k==0:
        x=s.tensor(tl,1,data=b); mu,sd=cal('mix.stat'); wk=np.zeros((1,32,C)); mask=np.zeros(32,'<i4')
        for c in 0,1:
            for j in range(8): v=8*c+4*((j>>1)&1)+2*(j>>2)+(j&1); wk[0,v]=w[:,c,j]; mask[v]=-(2<=j<6)
        total=w.sum((1,2)); s0=HI*(abs(cal(n+'.conv.each')).max()+abs(bias).max())*sd/32767; m=s.moments(x,tl,1); s.conv(x,1,y,tl,wk,np.zeros(C),sx,s0,'line:1:1:0','conv, stride 4')
        q=s.applynorm(y,y,tl,B,m,2*R0,0.,s.normconst(np.full(C,s0/sx/si),bias/si,total/si,B),mask.tobytes()); s.want(q,256)
    else:
        P=s.tensor(tl+1,4*bi); x=s.tensor(ti+4,bi,before=2,data=b+b'\0\x80'*(4*bi*1024)); Ci=C//2; wk=np.zeros((2,4*bi*32,C))
        for q in range(bi): s.k('splitphases',x+q*2048,P+q*2048,s.data(I(tl+1 if (tl+1)*4<=ti+4 else tl,bi*2048,4*bi*2048,bi*2048)),name='rows to phases')
        for v in 0,1:
            for p in range(4): wk[v,p*bi*32:p*bi*32+Ci]=w[:,:,4*v+p].T
        s.conv(P,4*bi,y,tl,wk,bias,sx,si,'line:2:1:0','conv, stride 4')
    s.blank(y,R,tl,B); s.gelu(y,tl*B,e); y,sy=s.dconv(y,C,1,tl,R,n,a[0],a[1:]); sy=sy[0]
    so=scale_of(n+'.out','tdecoder.%d.in'%(3-k)); out=s.tensor(tl,B); s.fill(out,tl*B,2048); s.rewrite(y,out,C,tl,W(n+'.rewrite.weight').transpose(2,1,0),W(n+'.rewrite.bias'),sy,so,'line:1:1:0','rewrite',cal(n+'.rewrite.each')); s.blank(out,R,tl,B)
    s.want(y,tl*B*2048); s.want(out,tl*B*2048); s.go(); z=s.bytes(out,tl*B*2048); save('t%d'%(k+1),z,tl,B,so)
    if k==0: open(DIR+'tstat','wb').write(s.bytes(q,256))
    print('%s: residual layers %.1f dB, end %.1f dB'%(n,snr(uncrouton(s.bytes(y,tl*B*2048),R,B*32)[:,:C].T*sy,test(n+'.dconv.out')[0]),snr(uncrouton(z,R,B*32)[:,:C].T*so,test(n+'.out')[0]))); finish(s,0)
def enc_freq(k):
    n='encoder.%d'%k; b,ti,bi,sx=load('f%d'%k if k else 'fin'); C=48<<k; B=up(C); L=512>>(2*k); tl=L*H; s=Net(n); y=s.tensor(tl,B,H,H); w,bias=W(n+'.conv.weight')[...,0],W(n+'.conv.bias')
    a,e=residual_steps(n,L); si=2.0**(e-11)
    if k==0:
        x=s.tensor(tl,1,data=b); mu,sd=cal('mag.stat'); wk=w.transpose(2,1,0).reshape(1,32,C); mask=np.zeros(32,'<i4'); mask[8:24]=-1
        s0=peak(n+'.conv.raw'); s0=np.maximum(np.exp2(np.ceil(np.log2(HI*s0/32767))),finest(sx,wk)); top=sx.max(); m=s.data(bytes(512*L))
        for l in range(L): d=int(np.log2(top/sx[l])); s.number(5,'moments1',x+l*H*2048,m+l*512,H,name='mean and variance'); d and s.number(9,'shiftrecord',m+l*512,d,2*d,name='mean and variance')
        s.conv(x,1,y,tl,wk,np.zeros(C),sx,s0[:,None],'line:1:1:0','conv, stride 4'); q=None
        for l in range(L):
            v=y+l*H*B*2048; con=s.normconst(np.full(C,s0[l]/top/si[l]),bias/si[l],w.sum((1,2))/si[l],B); r=s.applynorm(v,v,H,B,(m,L) if l==0 else (q,0),4*2048*T,0.,con,mask.tobytes()); q=q or r
        s.want(q,256)
    else: x=s.tensor(ti,bi,3*H,5*H,data=b); s.conv(x+H*bi*2048,bi,y,tl,w.transpose(2,1,0),bias,np.pad(sx,2,mode='edge')[np.arange(L)[:,None]*4+np.arange(8)] if np.ndim(sx) else np.full(L,sx),si[:,None],'image:8:1:%d'%H,'conv, stride 4',[(4*l*H*bi*2048,l*H*B*2048) for l in range(L)])
    s.blank(y,T,H,B,L); s.gelulines(y,L,H*B,e); y,sy=s.dconv(y,C,L,H,T,n,a[0],a[1:])
    so=scale_of(n+'.out','decoder.%d.in'%(3-k)); out=s.tensor(tl,B)
    if k==0:
        so=pow2(grouped(peak(n+'.end')+abs(W('freq_emb.embedding.weight')*2).max(1)/HI,4)); emb=np.zeros((512,64)); emb[:,:48]=np.round(W('freq_emb.embedding.weight')*2/so[:,None])
        for l in range(L):
            for q2 in range(B): s.fill(out+(l*H*B+q2)*2048,H,B*2048,emb[l,q2*32:q2*32+32])
    else: s.fill(out,tl*B,2048)
    s.rewrite(y,out,C,tl,W(n+'.rewrite.weight')[...,0].transpose(2,1,0),W(n+'.rewrite.bias'),sy,so,'line:1:1:0','rewrite',cal(n+'.rewrite.each'),n+'.conv.value'); s.blank(out,T,H,B,L); so=np.broadcast_to(so,(L,)) if k==0 else so
    s.want(y,tl*B*2048); s.want(out,tl*B*2048); s.go(); z=s.bytes(out,tl*B*2048); save('f%d'%(k+1),z,tl,B,so)
    if k==0: open(DIR+'fstat','wb').write(s.bytes(q,256))
    r=test(n+'.out')[0].transpose(1,2,0); r=r+(W('freq_emb.embedding.weight')*2)[:,None] if k==0 else r; g=lines(s.bytes(y,tl*B*2048),L,B,C)*sy[:,None,None]; t=test(n+'.dconv.out').transpose(0,2,1)
    print('%s: residual layers %.1f dB, end %.1f dB; by line'%(n,snr(g,t),snr(lines(z,L,B,C)*np.reshape(so,(-1,1,1)),r)),[round(snr(g[l],t[l])) for l in range(0,L,max(1,L//16))]); finish(s,0)
def front():
    s=Net('front'); x=np.load(SONG)[0].astype('f8'); S=HI*cal('mix')/32767; q=np.round(x/S).clip(-32768,32767).astype('<i2'); N=q.shape[1]
    pad=np.pad(q,((0,0),(1536,1620)),mode='reflect'); pad=np.pad(pad,((0,0),(64,16384+4096))).astype('<i2')              # the mirrored ends are plain copies of samples
    a=[s.data(v.tobytes()) for v in pad]; tl=up(85995); t=s.tensor(tl,1); z=np.pad(q,((0,0),(64,512))).astype('<i2'); c=[s.data(v.tobytes()) for v in z]
    s.k('soundin',c[0]+128,c[1]+128,s.data(I(tl)),t,name='sound to tiles'); s.blank(t,85995,tl,1)
    win=s.data(np.round(.5*(1-np.cos(2*np.pi*np.arange(4096)/4096))*16384).astype('<i2').tobytes()); fr=s.room(4096*128); tab=s.data(open(K+'rfft4096.tables.bin','rb').read()); nb=2053; X=[s.room(nb*256) for _ in(0,1)]; f=s.tensor(512*H,1); Sf=HI*peak('mag')/32767; Sf=np.exp2(np.ceil(np.log2(np.maximum(Sf,32*S/16384*1.01)))); G=32*S/16384/Sf
    lr=[s.data(I(1,H*2048,round(v*2**31))) for v in G]
    for v in X: s.number(9,'zeros',v,4,name='fill')
    for g in range(H):
        for ch in 0,1:
            s.k('framesin',a[ch]+128+g*32*2048,fr,win,name='frames and window'); s.k('rfft4096',fr,X[ch]+512,tab,name='forward FFT'); s.number(9,'zeros',X[ch]+512+2048*256,6,name='fill')
        for l in range(512): s.k('linesin',X[0]+l*1024,X[1]+l*1024,lr[l],f+(l*H+g)*2048,name='spectrum to tiles')
    s.blank(f,T,H,1,512); s.want(t,tl*2048); s.want(f,512*H*2048); s.go(); save('tin',s.bytes(t,tl*2048),tl,1,S); save('fin',s.bytes(f,512*H*2048),512*H,1,Sf)
    g=lines(s.bytes(f,512*H*2048),512,1,32)*Sf[:,None,None]; r=test('mag')[0]; e=r.transpose(1,2,0).reshape(512,4,T,4); a=g[:,:,8:24].reshape(512,T,4,4).transpose(0,2,1,3); print('    spectrum by line',[round(snr(a[l],e[l])) for l in range(0,512,32)])
    print('front: spectrum %.1f dB, sound %.1f dB'%(snr(g[:,:,8:24].reshape(512,T,4,4).transpose(0,2,1,3),e),snr(uncrouton(s.bytes(t,tl*2048),85995,32)[1:,4]*S,x[0,4::4][:85994]))); finish(s,0)
if __name__=='__main__':
    for a in sys.argv[1:]: n=a.split(':'); globals()[n[0]](*[int(v) for v in n[1:]])
