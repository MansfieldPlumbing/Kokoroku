# The decoder: skip connections, 3 by 3 or 3 convolutions, residual layers and transposed convolutions; then both branches back to sound.
from net import *
def dec_time(k):
    n='tdecoder.%d'%k; C=384>>k; B=up(C); R=[1344,5375,21499,85995][k]; Ro=[5375,21499,85995,343980][k]; Co=C//2 if k<3 else 12; Bo=up(Co); tl=up(R); s=Net(n)
    b,ti,_,sx=load('td%d'%k); x=s.tensor(tl,B,data=b[:tl*B*2048]); b,_,_,ss=load('t%d'%(4-k)); sk=s.tensor(tl,B,data=b); sm=scale_of(n+'.rewrite.in'); m=s.tensor(tl,B); s.scaleadd(x,sk,m,tl,C,sx/sm,ss/sm,name='skip connection')
    a,_=residual_steps(n,1,None); y=s.tensor(tl,B); s.fill(y,tl*B,2048); s.rewrite(m,y,C,tl,W(n+'.rewrite.weight').transpose(2,1,0),W(n+'.rewrite.bias'),sm,a[0][0],'line:3:1:0','rewrite',cal(n+'.rewrite.each')); s.blank(y,R,tl,B)
    y,sy=s.dconv(y,C,1,tl,R,n,a[0],a[1:]); sy=sy[0]; s.want(y,tl*B*2048); w=W(n+'.conv_tr.weight'); bias=W(n+'.conv_tr.bias'); h2=up(R+1); y2=y
    if k<3:
        e=0
        while HI*max(cal(n+'.conv_tr.out')/16,cal(n+'.out')/8)>2**e: e+=1
        so=2.0**(e-11); wt=np.zeros((2,C,4*Bo*32)); bb=np.zeros(4*Bo*32)
        for p in range(4): wt[0,:,p*Bo*32:p*Bo*32+Co]=w[:,:,p+4]; wt[1,:,p*Bo*32:p*Bo*32+Co]=w[:,:,p]; bb[p*Bo*32:p*Bo*32+Co]=bias
        ph=s.tensor(h2,4*Bo); s.conv(y,B,ph,h2,wt,bb,sy,so,'line:2:1:1','transposed conv'); to=4*h2; out=s.tensor(to,Bo)
        for q in range(Bo): s.k('joinphases',ph+q*2048,out+q*2048,s.data(I(h2,4*Bo*2048,Bo*2048,Bo*2048)),name='phases to rows')
        s.blank(out,Ro,to,Bo); s.gelu(out,to*Bo,e); so/=2; s.want(out,to*Bo*2048)
    else:
        so=HI*cal(n+'.out')/32767; wt=np.zeros((2,C,64)); bb=np.zeros(64); out=s.tensor(h2,2)
        for q in range(12):
            for p in range(4): wt[0,:,4*q+p]=w[:,q,p+4]; wt[1,:,4*q+p]=w[:,q,p]; bb[4*q+p]=bias[q]
        s.conv(y,B,out,h2,wt,bb,sy,so,'line:2:1:1','transposed conv'); s.want(out,h2*4096)
    s.go(); r=test(n+'.out')[0]
    if k<3: z=s.bytes(out,to*Bo*2048); save('td%d'%(k+1),z,to,Bo,so); g=uncrouton(z,Ro,Bo*32)[:,:Co].T*so
    else: z=s.bytes(out,h2*4096); save('tout',z,h2,2,so); g=uncrouton(z,R+1,64)[:,:48].reshape(R+1,12,4).transpose(1,0,2).reshape(12,-1)[:,2:2+Ro]*so
    print('%s: residual layers %.1f dB, end %.1f dB'%(n,snr(uncrouton(s.bytes(y,tl*B*2048),R,B*32)[:,:C].T*sy,test(n+'.dconv.out')[0]),snr(g,r))); finish(s,0)
def dec_freq(k):
    n='decoder.%d'%k; C=384>>k; B=up(C); L=8<<(2*k); Co=C//2 if k<3 else 24; Bo=up(Co); tl=L*H; s=Net(n)
    b,_,_,sx=load('fd%d'%k); x=s.tensor(tl,B,data=b); b,_,_,ss=load('f%d'%(4-k)); sk=s.tensor(tl,B,data=b); sm=scale_of(n+'.rewrite.in'); m=s.tensor(tl,B,H+1,H+1); s.want(m,tl*B*2048)
    if np.ndim(sx):
        if np.ndim(ss): sm=pow2(grouped(peak(n+'.mid'),4))
        sm=np.broadcast_to(sm,(L,)); ss=np.broadcast_to(ss,(L,))
        for l in range(L): s.scaleadd(x+l*H*B*2048,sk+l*H*B*2048,m+l*H*B*2048,H,C,sx[l]/sm[l],ss[l]/sm[l],name='skip connection')
        sm=sm[0] if (sm==sm[0]).all() else np.pad(sm,1,mode='edge')[np.arange(L)[:,None]+np.repeat(np.arange(3),3)]
    else: s.scaleadd(x,sk,m,tl,C,sx/sm,ss/sm,name='skip connection')
    a,_=residual_steps(n,L,None); y=s.tensor(tl,B,H,H); s.fill(y,tl*B,2048); s.rewrite(m,y,C,tl,W(n+'.rewrite.weight').transpose(2,3,1,0).reshape(9,C,2*C),W(n+'.rewrite.bias'),sm,a[0],'image:3:3:%d'%H,'rewrite, 3 by 3',cal(n+'.rewrite.each'),n+'.conv.value'); s.blank(y,T,H,B,L)
    y,sy=s.dconv(y,C,L,H,T,n,a[0],a[1:]); s.want(y,tl*B*2048); w=W(n+'.conv_tr.weight')[...,0]; bias=W(n+'.conv_tr.bias'); Lo=4*L; out=s.tensor(Lo*H,Bo)
    top=peak(n+'.conv_tr.kept'); e=np.ceil(np.log2(HI*(top/16 if k==3 else np.maximum(top/16,peak(n+'.out')/8)))).astype(int); sp=np.r_[sy[0],sy,sy[-1]]
    for i in range(Lo): l,p=divmod(i+2,4); e[i]=max(e[i],int(np.ceil(np.log2(abs(w).max()*max(sp[l],sp[l+1])/31)))+11)          # no finer than the matrix step can make
    so=2.0**(e-11)
    for p in range(4):
        ls=[l for l in range(L+1) if 0<=4*l+p-2<Lo]; s.conv(y,B,out,len(ls)*H,np.stack([w[:,:,p+4],w[:,:,p]]),bias,np.array([[sp[l],sp[l+1]] for l in ls]),so[[4*l+p-2 for l in ls]][:,None],'image:2:1:%d'%H,'transposed conv',[((l-1)*H*B*2048,(4*l+p-2)*H*Bo*2048) for l in ls])
    s.blank(out,T,H,Bo,Lo)
    if k<3: s.gelulines(out,Lo,H*Bo,e); so=so/2
    s.want(out,Lo*H*Bo*2048); s.go(); z=s.bytes(out,Lo*H*Bo*2048); save('fd%d'%(k+1) if k<3 else 'fout',z,Lo*H,Bo,so); g=lines(z,Lo,Bo,Co)*so[:,None,None]; r=test(n+'.out')[0].transpose(1,2,0)
    print('%s: residual layers %.1f dB, end %.1f dB; by line'%(n,snr(lines(s.bytes(y,tl*B*2048),L,B,C)*sy[:,None,None],test(n+'.dconv.out').transpose(0,2,1)),snr(g,r)),[round(snr(g[l],r[l])) for l in range(0,Lo,Lo//16)]); finish(s,0)
def sound():
    s=Net('sound'); b,tf,_,sf=load('fout'); f=s.data(b); b,tt,_,st=load('tout'); t=s.data(b); _,_,_,S=load('tin'); _,_,_,fin=load('fin'); topf=fin.max(); fs=s.data(open(DIR+'fstat','rb').read()); ts=s.data(open(DIR+'tstat','rb').read())
    Sx=spectrum_step(); Sa=HI*cal('out')/32767; X=s.room(12*H*2056*256); SB=H*2056*256; one={}
    s.number(9,'zeros',X,12*H*2056*2)
    for g in range(H):
        for ch in range(12): pass
    ln=s.data(I(SB,12))
    for l in range(2048):
        if sf[l] not in one: r=s.data(bytes(128)); s.k('backnumbers',fs,r,s.data(f32(sf[l]*topf/Sx,topf/Sx)),name='norm numbers'); one[sf[l]]=r
        for g in range(H): s.k('lineout',f+(l*H+g)*2048,X+(g*2056+l)*256,one[sf[l]],ln,name='tiles to spectrum')
    win=.5*(1-np.cos(2*np.pi*np.arange(4096)/4096))/1.5*64*Sx/Sa; assert win.max()<1; win=s.data(np.round(win*2**31).astype('<i4').tobytes()); tab=s.data(open(K+'irfft4096.tables.bin','rb').read()); fr=s.room(4096*128+256); N=(H*32*1024+4096)*4; acc=s.room(12*N); s.blob.append((acc,bytes(12*N)))
    for ch in range(12):
        for g in range(H): a=X+ch*SB+g*2056*256; s.number(9,'zeros',a+128,1); s.k('irfft4096',a,fr,tab,name='inverse FFT'); s.k('framesout',fr,acc+ch*N+g*32*4096,win,name='window, overlap, add')
    r=s.data(bytes(128)); s.k('backnumbers',ts,r,s.data(f32(st*S/Sa,S/Sa)),name='norm numbers'); TB=(tt*128+64)*4; time=s.room(12*TB); s.k('soundout8',t,time,r,s.data(I(tt,4096,TB)),name='tiles to sound'); s.k('soundout4',t+2048,time+8*TB,r,s.data(I(tt,4096,TB)),name='tiles to sound')
    n=up(343980); pcm=s.room(6*n*128)
    for q in range(6): L=acc+2*q*N+1536*4; s.k('pcm',L,L+N,s.data(I(n,1,time+2*q*TB-L,time+(2*q+1)*TB-L-N)),pcm+q*n*128,name='PCM')
    s.want(pcm,6*n*128); s.go(); y=np.frombuffer(s.bytes(pcm,6*n*128),'<i2').reshape(6,n*32,2)[:,:343980].transpose(0,2,1)*2*Sa; np.save(DIR+'stems.npy',y.astype('f4')); r=test('out')[0]; r0=np.load(REF).reshape(r.shape)
    for q,nm in enumerate(('drums','bass','other','vocals','guitar','piano')): print('  %-7s %5.1f dB   (%5.1f dB against the model on unrounded sound), level %.4f'%(nm,snr(y[q],r[q]),snr(y[q],r0[q]),r[q].std()))
    print('all six: %.1f dB'%snr(y,r)); finish(s,0)
if __name__=='__main__':
    for a in sys.argv[1:]: n=a.split(':'); globals()[n[0]](*[int(v) for v in n[1:]])
