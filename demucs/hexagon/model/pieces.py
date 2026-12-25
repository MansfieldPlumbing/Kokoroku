# The layers of net.py again, cut into pieces that fit the phone's 8 MB of fast memory. Same sums, so the same bytes as the whole layer.
from net import *
import layers
FAST=int(float(os.environ.get('FAST','8'))*2**20)-(1<<19)            # half a megabyte stays free for records, stacks and tables
def begin(*a,**k): return Net(*a,**k)
def end(s,*made):                                                    # made: (label, where, bytes, name in run/)
    if s.whole:
        for _,a,n,key in made: s.kept[key]=a; s.made.append((len(s.layers),key,a,n))
        if made[0][3]=='fd0': s.kept['td0']=s.kept['t10']
        s.leave(); return True
    for _,a,n,_ in made: s.want(a,n)
    s.go(); ok=all([same(label,s.bytes(a,n),load(key)[0]) for label,a,n,key in made]); finish(s,0); return ok
def stat(s,n): return s.kept[n] if s.whole else s.data(open(DIR+n,'rb').read())
def same(n,got,ref):
    open(n+'.got','wb').write(got) if got!=ref else None
    ok=got==ref; print('    %s: %s'%(n,'the same bytes as the whole layer' if ok else 'DIFFERENT: %d of %d values'%((np.frombuffer(got,'<u2')!=np.frombuffer(ref,'<u2')).sum(),len(ref)//2))); return ok
def enc_freq(k,G):                                                   # G lines at a time, from the spectrum's or the last layer's lines to this layer's end
    n='encoder.%d'%k; b,ti,bi,sx=load('f%d'%k if k else 'fin'); C=48<<k; B=up(C); L=512>>(2*k); LB=H*B*2048; s=begin(n,FAST,ring=[1<<19,1<<20,1<<21,2<<20][k],hold=[44,66,132,132][k]); w,bias=W(n+'.conv.weight')[...,0],W(n+'.conv.bias')
    a,e=residual_steps(n,L); si=2.0**(e-11); so=scale_of(n+'.out','decoder.%d.in'%(3-k)); done=s.result(L*H,B)
    if k==0:
        X=s.far(L*H,1,data=b); mu,sd=cal('mag.stat'); wk=w.transpose(2,1,0).reshape(1,32,C); mask=np.zeros(32,'<i4'); mask[8:24]=-1; s0=peak(n+'.conv.raw'); s0=np.maximum(np.exp2(np.ceil(np.log2(HI*s0/32767))),finest(sx,wk)); top=sx.max(); m=s.data(bytes(512*L)); q=None
        so=pow2(grouped(peak(n+'.end')+abs(W('freq_emb.embedding.weight')*2).max(1)/HI,4)); emb=np.zeros((512,64)); emb[:,:48]=np.round(W('freq_emb.embedding.weight')*2/so[:,None])
        for g in range(0,L,64):                                      # the spectrum's mean and spread (the pass that makes the spectrum can take them along)
            with s.scope():
                x=s.tensor(64*H,1,0,0); s.come(X+g*H*2048,x,64*H*2048)
                for l in range(g,g+64): d=int(np.log2(top/sx[l])); s.number(5,'moments1',x+(l-g)*H*2048,m+l*512,H,name='mean and variance'); d and s.number(9,'shiftrecord',m+l*512,d,2*d,name='mean and variance')
    else: X=s.far(ti,bi,3*H,5*H,data=b); Lb=H*bi*2048; taps=np.pad(sx,2,mode='edge')[np.arange(L)[:,None]*4+np.arange(8)] if np.ndim(sx) else np.full(L,sx)
    xs=[s.vroom((G if k==0 else 4*G+4)*H*(1 if k==0 else bi)*2048) for _ in(0,1)]; outs=[s.vroom(G*LB) for _ in(0,1)]     # two of each: one is copied while the other is worked on
    for g in range(0,L,G):
        P=s.part=slice(g,g+G); x,out=xs[g//G%2],outs[g//G%2]; tl=G*H
        with s.scope():
            y=s.tensor(tl,B)
            if k==0:
                s.come(X+g*H*2048,x,G*H*2048); s.conv(x,1,y,tl,wk,np.zeros(C),sx[P],s0[P][:,None],'line:1:1:0','conv, stride 4')
                for i in range(G):
                    l=g+i; v=y+i*LB; con=s.normconst(np.full(C,s0[l]/top/si[l]),bias/si[l],w.sum((1,2))/si[l],B); r=s.applynorm(v,v,H,B,(m,L) if l==0 else (q,0),4*2048*T,0.,con,mask.tobytes()); q=q or r; s.kept['fstat']=q
            else: s.come(X+(4*g-2)*Lb,x,(4*G+4)*Lb); s.conv(x+3*Lb,bi,y,tl,w.transpose(2,1,0),bias,taps[P],si[P][:,None],'image:8:1:%d'%H,'conv, stride 4',[(4*i*Lb,i*LB) for i in range(G)])
            s.blank(y,T,H,B,G); s.gelulines(y,G,H*B,e[P]); y,sy=s.dconv(y,C,G,H,T,n,a[0][P],[v[P] for v in a[1:]])
            if k==0:
                for i in range(G):
                    for j in range(B): s.fill(out+(i*H*B+j)*2048,H,B*2048,emb[g+i,j*32:j*32+32])
            else: s.fill(out,tl*B,2048)
            s.rewrite(y,out,C,tl,W(n+'.rewrite.weight')[...,0].transpose(2,1,0),W(n+'.rewrite.bias'),sy,so[P] if k==0 else so,'line:1:1:0','rewrite',cal(n+'.rewrite.each'),n+'.conv.value',a[2].max()); s.blank(out,T,H,B,G); s.go_out(out,done+g*LB,G*LB)
    return end(s,(n,done,L*LB,'f%d'%(k+1)))
def dec_freq(k,G):                                                   # G lines at a time. Each output line comes from two lines, so the last one done is carried to the next piece
    n='decoder.%d'%k; C=384>>k; B=up(C); L=8<<(2*k); Co=C//2 if k<3 else 24; Bo=up(Co); LB=H*B*2048; Lo=4*L; OB=H*Bo*2048; s=begin(n,FAST,ring=[1<<20,5<<18,1<<20,1<<19][k],hold=[66,66,66,44][k])
    b,_,_,sx=load('fd%d'%k); X=s.far(L*H,B,H,H,data=b); b,_,_,ss=load('f%d'%(4-k)); K=s.far(L*H,B,H,H,data=b); sm=scale_of(n+'.rewrite.in')
    if np.ndim(sx) and np.ndim(ss): sm=pow2(grouped(peak(n+'.mid'),4))
    line=lambda v:np.pad(np.broadcast_to(v,(L,)),1,mode='edge'); px,ps,pm=line(sx),line(ss),line(sm); flat=(pm==pm[0]).all()                     # line l at l+1
    a,_=residual_steps(n,L,None); w=W(n+'.conv_tr.weight')[...,0]; bias=W(n+'.conv_tr.bias'); sy=a[2]; sp=np.r_[sy[0],sy,sy[-1]]; done=s.result(Lo*H,Bo)
    top=peak(n+'.conv_tr.kept'); e=np.ceil(np.log2(HI*(top/16 if k==3 else np.maximum(top/16,peak(n+'.out')/8)))).astype(int)
    for i in range(Lo): l,p=divmod(i+2,4); e[i]=max(e[i],int(np.ceil(np.log2(abs(w).max()*max(sp[l],sp[l+1])/31)))+11)
    so=2.0**(e-11); xs=[[s.vroom((G+2)*LB) for _ in 'xk'] for _ in range(1 if k==0 else 2)]; xs=(xs*2)[:2]; outs=[s.vroom((4*G+2)*OB) for _ in(0,1)]; carry=s.vroom(LB); s.fill(carry,H*B,2048)
    for g in range(0,L,G):
        P=slice(g,g+G); s.part=P; (x,sk),out=xs[g//G%2],outs[g//G%2]; tl=G*H; last=g+G==L; s.come(X+(g-1)*LB,x,(G+2)*LB); s.come(K+(g-1)*LB,sk,(G+2)*LB)
        with s.scope():
            m=s.tensor((G+2)*H,B); y=s.tensor(tl,B,H,H); q=s.vp
            if np.ndim(sx):
                for i in range(G+2): j=g+i; s.scaleadd(x+i*LB,sk+i*LB,m+i*LB,H,C,px[j]/pm[j],ps[j]/pm[j],name='skip connection')
            else: s.scaleadd(x,sk,m,(G+2)*H,C,sx/sm,ss/sm,name='skip connection')
            s.fill(y,tl*B,2048); s.rewrite(m+LB,y,C,tl,W(n+'.rewrite.weight').transpose(2,3,1,0).reshape(9,C,2*C),W(n+'.rewrite.bias'),pm[0] if flat else pm[np.arange(g,g+G)[:,None]+np.repeat(np.arange(3),3)],a[0][P],'image:3:3:%d'%H,'rewrite, 3 by 3',cal(n+'.rewrite.each'),n+'.conv.value',pm.max())
            s.vp=q; s.blank(y,T,H,B,G); y,_=s.dconv(y,C,G,H,T,n,a[0][P],[v[P] for v in a[1:]],edge=H); s.copy(carry,y-LB,LB,'kept'); s.copy(y+(G-1)*LB,carry,LB,'kept'); O=[i for i in range(4*g-2,4*(g+G)-2+(2 if last else 0)) if i>=0]; at=lambda i:(i-O[0])*OB
            for p in range(4):
                ls=[l for l in range(g,g+G+last) if 0<=4*l+p-2<Lo]
                if ls: s.conv(y,B,out,len(ls)*H,np.stack([w[:,:,p+4],w[:,:,p]]),bias,np.array([[sp[l],sp[l+1]] for l in ls]),so[[4*l+p-2 for l in ls]][:,None],'image:2:1:%d'%H,'transposed conv',[((l-1-g)*LB,at(4*l+p-2)) for l in ls])
            s.blank(out,T,H,Bo,len(O)); k<3 and s.gelulines(out,len(O),H*Bo,e[O]); s.go_out(out,done+O[0]*OB,len(O)*OB)
    return end(s,(n,done,Lo*OB,'fd%d'%(k+1) if k<3 else 'fout'))
# ---- the transformer: rows in pieces of N tiles for everything that works row by row, one head at a time for attention
def layer(k,which,N=7):
    import transformer as X; C=384; R,h=X.rows(which); other='t' if which=='f' else 'f'; cross=k%2; n='crosstransformer.layers%s.%d'%('_t' if which=='t' else '',k); at=n+('.cross_attn' if cross else '.self_attn'); N=int(N)
    s=begin('ct%d%s'%(k,which),FAST,ring=5<<18,hold=64,sets=1); b,_,_,sx=load(which+str(5+k)); x0=s.far(h,12,data=b); sq=scale_of(n+'.norm1.out'); Rk,hk,sk=R,h,sq
    if cross: Rk,hk=X.rows(other); b2,_,_,s2=load(other+str(5+k)); x2=s.far(hk,12,data=b2); sk=scale_of(n+'.norm2.out')
    heads=cal(at+'.heads'); Sq,Sk,Sv=[HI*heads[i]/32767 for i in range(3)]; P,B=W(at+'.in_proj_weight'),W(at+'.in_proj_bias'); T2=12*2048
    def project(src,hh,ss,nm,sn,parts):                              # to ordinary memory: each head's share by itself, two blocks wide
        far=[s.far(hh,2) for _ in range(8*len(parts))]; w=np.zeros((1,C,512*len(parts))); bb=np.zeros(512*len(parts)); st=np.ones(512*len(parts))
        for i,(p,S) in enumerate(parts):
            for g in range(8): a=i*512+g*64; w[0,:,a:a+48]=P[p*C+g*48:p*C+g*48+48].T; bb[a:a+48]=B[p*C+g*48:p*C+g*48+48]; st[a:a+64]=S[g]
        with s.scope():
            xs=[s.vroom(N*T2) for _ in(0,1)]; ys=[s.vroom(N*4096*len(far)) for _ in(0,1)]; zs=[s.vroom(N*T2) for _ in(0,1)]
            for t in range(0,hh,N):
                x,y,z=xs[t//N%2],ys[t//N%2],zs[t//N%2]; s.come(src+t*T2,x,N*T2); X.layernorm(s,x,z,N,ss,nm,sn); s.conv(z,12,[(y+j*N*4096+o*2048,4096) for j in range(len(far)) for o in(0,1)],N,w,bb,sn,st,'line:1:1:0','linear')
                for j,f in enumerate(far): s.go_out(y+j*N*4096,f+t*4096,N*4096)
        return far
    if cross: Q=project(x0,h,sx,n+'.norm1',sq,[(0,Sq)]); KV=project(x2,hk,s2,n+'.norm2',sk,[(1,Sk),(2,Sv)]); Ks,Vs=KV[:8],KV[8:]
    else: z=project(x0,h,sx,n+'.norm1',sq,[(0,Sq),(1,Sk),(2,Sv)]); Q,Ks,Vs=z[:8],z[8:16],z[16:]
    SETS=getattr(s,'most',2); half=(hk+1)//2; s.layout(0,2*half,SETS); av=s.far(h,16); turns=[([s.vroom(4096*v) for v in(h,hk,hk)],s.vroom(4096*h),s.vroom(4096*h),s.vroom(4096*hk),s.vroom(4096*h)) for _ in range(getattr(s,'pair',1))]
    flip=-0x7fff8000; lw=s.data(I(2,h*2048,2*2048,flip)); lp=s.data(I(hk,2048,hk*2048,0)); big=s.sets; tiny=[s.vroom(6*4*2048) for _ in range(SETS)]                      # the second product's planes are small
    U=[dict(score=[s.vroom(2048*hk) for _ in(0,1)],W1=s.vroom(4*2048),W2=s.vroom(2*hk*2048),tab=s.vroom(12*256),tab2=s.vroom(12*256),sums=[s.room(256) for _ in range(4)],share=[s.room(256) for _ in(0,1)],sm=[s.data(struct.pack('<If',hk,16384.).ljust(256,b'\0')) for _ in(0,1)],recs=[s.data(I(2,4*2048,4096,h*2048).ljust(384,b'\0')) for _ in(0,1)]) for _ in range(SETS)]
    tq=s.data(I(h,2,4096,2048,2048,h*2048)); tv=s.data(I(hk,2,4096,2048,2048,hk*2048)); tb=s.data(I(2,h,h*2048,2048,2048,4096)); two='m%dx1h2_line_1_1_0s4'%hk; Net.specs[two]='%d:1:2:%d:line:1:1:0'%(hk,4*2048)
    for g in range(8):
        q3,an,QT,VT,AT=turns[g%len(turns)]
        for f,v,c in zip((Q[g],Ks[g],Vs[g]),q3,(h,hk,hk)): s.come(f,v,4096*c)
        s.k('transpose',q3[0],QT,tq); s.k('transpose',q3[2],VT,tv); j=0
        while True:
            m=Sq[g]*Sk[g]/48**.5/np.log(2)*512*65536/2**j; L=int(np.clip(np.floor(-np.log2(m)),-6,7))
            if heads[3][g]*1.3*512/2**j<32767*m*2.0**L or j==2: break
            j+=1
        Lv=s.data(lanes(np.full(32,L))); parts=[(t,min(half,hk-t)) for t in range(0,hk,half)]; rr=[s.data(I(c,s.stride,4096,2048).ljust(128,b'\0')+np.full(32,min(32767,round(m*2.0**L*32768))*65537,'<u4').tobytes()) for _,c in parts]
        for q in range(0,h,2):
            u=U[q//2%SETS]; score,W1,W2,tab,tab2,sums,share,sm,recs=[u[v] for v in('score','W1','W2','tab','tab2','sums','share','sm','recs')]
            for o in 0,1: s.k('liveweights',QT+(q+o)*2048,W1+o*1024,lw,sums[o],name='live weights'); s.k('livetables',sums[o],tab+o*1536,Lv,name='live weights')
            for (t,c),rc in zip(parts,rr):
                s.matrix(q3[1]+t*4096,2,c,W1,tab,'queries by keys')
                for o in 0,1: s.k('joinscale',s.planes+o*2048,score[o]+t*2048,rc,name='planes to 16 bits')
            for o in 0,1: s.k('softmaxdown%d'%j,score[o],score[o],sm[o],share[o],name='softmax'); s.k('sharenumbers',share[o],recs[o],name='live weights'); s.k('liveweights',score[o],W2+o*1024,lp,sums[2+o],name='live weights'); s.k('livetables',sums[2+o],tab2+o*1536,recs[o]+256,name='live weights')
            pl=tiny[q//2%SETS]; s.code.setdefault(two,None); s.steps.append([8,two,VT,VT,W2,tab2,2,pl]); s.names.append('matrix: attention by values')
            for o in 0,1: s.k('joinscale',pl+o*2048,AT+(q+o)*2048,recs[o],name='planes to 16 bits')
        s.k('transpose',AT,an,tb); s.go_out(an,av+g*h*4096,h*4096)
    s.layout(12<<18,48); w=np.zeros((1,512,C)); O=W(at+'.out_proj.weight')
    for g in range(8): w[0,g*64:g*64+48]=(O[:,g*48:g*48+48].T)*(Sv[g]/Sv.max())
    so=scale_of(at+'.out'); ln=n+('.norm3' if cross else '.norm2'); sm1=scale_of(ln+'.in'); sl=scale_of(ln+'.out'); sf=scale_of(n+'.linear2.out'); se=scale_of(n+'.norm_out.in'); e=0; f0=s.far(h,12); moms=s.data(bytes(h//N*12*512*PARTS)); done=s.result(h,12)
    while HI*cal(n+'.linear1.out')/16>2**e: e+=1
    with s.scope():
        a16,z16,x,f=s.vroom(N*8192*4),s.vroom(N*8192*4),s.vroom(N*T2),s.vroom(N*T2)
        for t in range(0,h,N):
            for g in range(8): s.come(av+(g*h+t)*4096,a16+g*N*4096,N*4096)
            s.come(x0+t*T2,x,N*T2)
            with s.scope():
                attn=s.tensor(N,12,0,0)                               # the heads come one after the other; the product wants them side by side
                for g in range(8):
                    for i in range(N): s.copy(a16+(g*N+i)*4096,z16+(i*8+g)*4096,4096,'kept')
                s.conv(z16,16,attn,N,w,W(at+'.out_proj.bias'),Sv.max(),so,'line:1:1:0','linear'); mid=s.tensor(N,12,0,0); s.scaleadd(attn,x,mid,N,C,W(n+'.gamma_1.scale')*so/sm1,sx/sm1,name='layer scale and add')
                y=attn; X.layernorm(s,mid,y,N,sm1,ln,sl); f1=s.tensor(N,48,0,0); s.conv(y,12,f1,N,W(n+'.linear1.weight').T[None],W(n+'.linear1.bias'),sl,2.0**(e-11),'line:1:1:0','linear'); s.gelu(f1,N*48,e)
                s.conv(f1,48,f,N,W(n+'.linear2.weight').T[None],W(n+'.linear2.bias'),2.0**(e-12),sf,'line:1:1:0','linear'); s.scaleadd(f,mid,f,N,C,W(n+'.gamma_2.scale')*sf/se,sm1/se,name='layer scale and add')
            moment(s,f,moms+t//N*12*512*PARTS,N,12); s.go_out(f,f0+t*T2,N*T2)
    so=scale_of(n+'.norm_out.out'); nw,nb=W(n+'.norm_out.weight'),W(n+'.norm_out.bias'); r=s.data(I(N,12,0).ljust(128,b'\0')+bytes(512*12)); s.norm((moms,h//N*12*PARTS),R*C,1e-5/se**2,s.normconst(nw/so,nb/so,nw/so,12),12,r+128,256,512,r+8)
    fs=[s.vroom(N*T2) for _ in(0,1)]
    for t in range(0,h,N): f=fs[t//N%2]; s.come(f0+t*T2,f,N*T2); s.adds(f,f,r,f,N,12,'norm apply'); s.go_out(f,done+t*T2,N*T2)
    return end(s,(n,done,h*T2,which+str(6+k)))
# ---- the sound's branch. A norm covers the whole length, so the narrow tensor stays, the wide one is made twice, for its sums and for its gate, and is never kept
def moment(s,x,at,c,blocks):                                         # a piece's sums, in parts: every piece has PARTS records
    for i,(a,n) in enumerate(s.parts(c,105*blocks)): s.number(5,'moments%d'%blocks,x+a*blocks*2048,at+i*blocks*512,n,name='mean and variance')
def endblank(s,a,start,N,R,blocks):
    r=R-32*start
    if r<32*N: s.blank(a,max(r,0),N,blocks)
def residuals(s,Y,tl,R,C,n,step,after,N,M):                          # Y: ordinary memory, a blank tile at each end. N tiles at a time where the wide tensor is made, M where the narrow one is
    B=up(C); hc=C//8; hb=up(hc); TB=B*2048; HB=hb*2048; top_s=s.vp
    for i in 0,1:
        q=n+'.dconv.layers.%d.'%i; e=0; sx,sy=step,after[i]; s.vp=top_s
        while HI*max(cal(q+'1.out')/16,cal(q+'2.out')/8)>2**e: e+=1
        sn=HI*cal(q+'0.out')/32767; sw=HI*cal(q+'3.out')/32767; sg=2.0**(e-12); si=2.0**(e-11); d=i+1; nar=s.vroom(tl*HB); m1=s.data(bytes(-(-tl//M)*hb*512*PARTS)); m2=s.data(bytes(-(-tl//N)*2*B*512*PARTS))
        with s.scope():
            xs=[s.vroom((M+2)*TB) for _ in(0,1)]
            for t in range(0,tl,M): c=min(M,tl-t); x=xs[t//M%2]; s.come(Y+(t-1)*TB,x,(c+2)*TB); a=nar+t*HB; s.conv(x+TB,B,a,c,W(q+'0.weight').transpose(2,1,0),W(q+'0.bias'),sx,sn,'line:3:%d:0'%d,'conv, kernel 3'); endblank(s,a,t,c,R,hb); moment(s,a,m1+t//M*hb*512*PARTS,c,hb)
        con=s.normconst(W(q+'1.weight')/si,W(q+'1.bias')/si,W(q+'1.weight')/si,hb); rr={}
        for c in {min(N,tl-t) for t in range(0,tl,N)}: r=rr[c]=s.data(I(c,hb,0).ljust(128,b'\0')+bytes(512*hb)); s.norm((m1,-(-tl//M)*hb*PARTS),R*hc,1e-5/sn**2,con,hb,r+128,256,512,r+8)
        w=W(q+'3.weight')[:,:,0].T; w2=np.zeros((1,hc,2*B*32)); b=np.zeros(2*B*32); w2[0,:,:C]=w[:,:C]; w2[0,:,B*32:B*32+C]=w[:,C:]; b[:C]=W(q+'3.bias')[:C]; b[B*32:B*32+C]=W(q+'3.bias')[C:]; wide=s.vroom(N*2*TB)
        def widen(t,c): s.conv(nar+t*HB,hb,wide,c,w2,b,sg,sw,'line:1:1:0','conv, kernel 1'); endblank(s,wide,t,c,R,2*B)
        for t in range(0,tl,N):
            c=min(N,tl-t); a=nar+t*HB
            s.adds(a,a,rr[c],a,c,hb,'norm apply'); s.gelu(a,c*hb,e); widen(t,c); moment(s,wide,m2+t//N*2*B*512*PARTS,c,2*B)
        ls=W(q+'6.scale'); top=(cal(q+'5.each')[:C]*abs(ls)).max(); w_,o=W(q+'4.weight'),W(q+'4.bias'); ev=int(np.clip(np.ceil(np.log2(HI*top/(32767*sy))),0,8)); st=sy*2**ev; g=s.normconst(w_[C:]*4096,o[C:]*4096,w_[C:]*4096,B); v=s.normconst(w_[:C]*ls/st,o[:C]*ls/st,w_[:C]*ls/st,B)
        rec=[s.glurecord(c,B,ev) for c in sorted({min(N,tl-t) for t in range(0,tl,N)},reverse=True)]; mm=(m2,-(-tl//N)*2*B*PARTS)
        for r2 in rec: s.norm(mm,R*2*C,1e-5/sw**2,v,B,r2+384,128,512,r2+4); s.norm(mm,R*2*C,1e-5/sw**2,g,B,r2+640,128,512,r2+8)
        ys=[s.vroom(N*TB) for _ in(0,1)]
        for t in range(0,tl,N):
            c=min(N,tl-t); y=ys[t//N%2]; s.come(Y+t*TB,y,c*TB); widen(t,c)
            if sx!=sy: s.scaleadd(y,y,y,c,C,sx/sy,0.,name='steps')
            s.glu(wide,y,rec[0 if c==min(N,tl) else -1],c,B,'norm, GLU, scale, add'); endblank(s,y,t,c,R,B); s.go_out(y,Y+t*TB,c*TB)
        step=sy
    s.vp=top_s; return step
SIZES={0:(96,16,8),1:(48,24,24),2:(24,16,24),3:(8,8,48)}               # by level: tiles in a piece where the narrow tensor is made, where the wide one is; blocks in a byte plane
def enc_time(k):
    n='tencoder.%d'%k; b,ti,bi,sx=load('t%d'%k if k else 'tin'); C=48<<k; B=up(C); R0=[343980,85995,21499,5375][k]; R=-(-R0//4); tl=up(R); M,N,hold=SIZES[k]; TB=B*2048; s=begin(n,FAST,ring=[1<<17,1<<19,3<<19,3<<20][k],hold=hold); w,bias=W(n+'.conv.weight'),W(n+'.conv.bias')
    a,e=residual_steps(n,1); e=int(e[0]); si=2.0**(e-11); Y=s.far(tl,B,1,1)
    if k==0:
        X=s.far(tl,1,data=b); mu,sd=cal('mix.stat'); wk=np.zeros((1,32,C)); mask=np.zeros(32,'<i4')
        for c in 0,1:
            for j in range(8): v=8*c+4*((j>>1)&1)+2*(j>>2)+(j&1); wk[0,v]=w[:,c,j]; mask[v]=-(2<=j<6)
        total=w.sum((1,2)); s0=HI*(abs(cal(n+'.conv.each')).max()+abs(bias).max())*sd/32767; m=s.data(bytes(-(-tl//128)*512*PARTS))
        with s.scope():
            xs=[s.vroom(128*2048) for _ in(0,1)]
            for t in range(0,tl,128): x=xs[t//128%2]; c=min(128,tl-t); s.come(X+t*2048,x,c*2048); moment(s,x,m+t//128*512*PARTS,c,1)
        con=s.normconst(np.full(C,s0/sx/si),bias/si,total/si,B); q=None
    else: X=s.far(ti+8,bi,before=2,data=b+b'\0\x80'*(8*bi*1024))
    with s.scope():
        xs=[s.vroom(N*2048 if k==0 else (4*N+8)*bi*2048) for _ in(0,1)]; ys=[s.vroom(N*TB) for _ in(0,1)]; Ci=C//2
        if k: P=s.vroom((N+1)*4*bi*2048); wk=np.zeros((2,4*bi*32,C))
        if k:
            for v in 0,1:
                for p in range(4): wk[v,p*bi*32:p*bi*32+Ci]=w[:,:,4*v+p].T
        for t in range(0,tl,N):
            c=min(N,tl-t); x,y=xs[t//N%2],ys[t//N%2]
            if k==0:
                s.come(X+t*2048,x,c*2048); s.conv(x,1,y,c,wk,np.zeros(C),sx,s0,'line:1:1:0','conv, stride 4')
                r=s.data(I(c,B,0).ljust(128,b'\0')+bytes(512*B)); z=s.norm((m,-(-tl//128)*PARTS) if q is None else (q,0),2*R0,0.,con,B,r+128,256,512,r+8,mask.tobytes()); q=q or z; s.kept['tstat']=q; s.adds(y,y,r,y,c,B,'norm apply')
            else:
                j=min(4*c+8,ti+8-4*t+1); s.come(X+(4*t-1)*bi*2048,x,j*bi*2048)
                for q2 in range(bi): s.k('splitphases',x+(bi+q2)*2048,P+q2*2048,s.data(I(c+1,bi*2048,4*bi*2048,bi*2048)),name='rows to phases')
                s.conv(P,4*bi,y,c,wk,bias,sx,si,'line:2:1:0','conv, stride 4')
            endblank(s,y,t,c,R,B); s.gelu(y,c*B,e); s.go_out(y,Y+t*TB,c*TB)
    sy=residuals(s,Y,tl,R,C,n,a[0][0],[a[1][0],a[2][0]],N,M); so=scale_of(n+'.out','tdecoder.%d.in'%(3-k)); done=s.result(tl,B); last_gate(s,n,Y,done,C,tl,R,N,sy,so,'line:1:1:0',0)
    return end(s,(n,done,tl*TB,'t%d'%(k+1)))
def last_gate(s,n,Y,done,C,tl,R,N,sy,so,shape,halo,skip=None):       # the convolution to twice the channels and its gate. skip: (tensor, its step, the sum's step)
    B=up(C); TB=B*2048; w=W(n+'.rewrite.weight').transpose(2,1,0); b=W(n+'.rewrite.bias')
    with s.scope():
        xs=[[s.vroom((N+2*halo)*TB) for _ in range(2 if skip else 1)] for _ in(0,1)]; os_=[s.vroom(N*TB) for _ in(0,1)]
        for t in range(0,tl,N):
            c=min(N,tl-t); x,out=xs[t//N%2],os_[t//N%2]; s.come(Y+(t-halo)*TB,x[0],(c+2*halo)*TB)
            if skip: s.come(skip[0]+(t-halo)*TB,x[1],(c+2*halo)*TB); s.scaleadd(x[0],x[1],x[0],c+2*halo,C,skip[3]/skip[2],skip[1]/skip[2],name='skip connection')
            with s.scope(): s.fill(out,c*B,2048); s.rewrite(x[0]+halo*TB,out,C,c,w,b,skip[2] if skip else sy,so,shape,'rewrite',cal(n+'.rewrite.each'))
            endblank(s,out,t,c,R,B); s.go_out(out,done+t*TB,c*TB)
def dec_time(k):
    n='tdecoder.%d'%k; C=384>>k; B=up(C); R=[1344,5375,21499,85995][k]; Ro=[5375,21499,85995,343980][k]; Co=C//2 if k<3 else 12; Bo=up(Co); tl=up(R); TB=B*2048; M,N,hold=SIZES[3-k]; s=begin(n,FAST,ring=[3<<20,3<<19,1<<19,1<<17][k],hold=hold)
    b,ti,_,sx=load('td%d'%k); X=s.far(tl,B,1,1,data=b[:tl*TB]); b,_,_,ss=load('t%d'%(4-k)); K=s.far(tl,B,1,1,data=b); sm=scale_of(n+'.rewrite.in'); a,_=residual_steps(n,1,None); Y=s.far(tl,B,1,1)
    last_gate(s,n,X,Y,C,tl,R,N,None,a[0][0],'line:3:1:0',1,(K,ss,sm,sx)); sy=residuals(s,Y,tl,R,C,n,a[0][0],[a[1][0],a[2][0]],N,M); w=W(n+'.conv_tr.weight'); bias=W(n+'.conv_tr.bias'); h2=up(R+1); e=0
    if k<3:
        while HI*max(cal(n+'.conv_tr.out')/16,cal(n+'.out')/8)>2**e: e+=1
        so=2.0**(e-11); O=4*Bo; wt=np.zeros((2,C,O*32)); bb=np.zeros(O*32)
        for p in range(4): wt[0,:,p*Bo*32:p*Bo*32+Co]=w[:,:,p+4]; wt[1,:,p*Bo*32:p*Bo*32+Co]=w[:,:,p]; bb[p*Bo*32:p*Bo*32+Co]=bias
    else:
        so=HI*cal(n+'.out')/32767; O=2; wt=np.zeros((2,C,64)); bb=np.zeros(64)
        for q in range(12):
            for p in range(4): wt[0,:,4*q+p]=w[:,q,p+4]; wt[1,:,4*q+p]=w[:,q,p]; bb[4*q+p]=bias[q]
    done=s.result(4*h2 if k<3 else h2,Bo if k<3 else 2); OB=O*2048; ys=[s.vroom((N+2)*TB) for _ in(0,1)]; os_=[s.vroom((N+2)*OB)+OB for _ in(0,1)]; ph=s.vroom((N+1)*OB)      # phases become rows two rows early, so the last two of a piece come from the next tile
    for t in range(0,h2,N):
        c=min(N,h2-t); y,out=ys[t//N%2],os_[t//N%2]; d=min(c+(k<3),h2-t); s.come(Y+(t-1)*TB,y,min(d+1,tl+2-t)*TB); s.conv(y+TB,B,ph if k<3 else out,d,wt,bb,sy,so,'line:2:1:1','transposed conv')
        if k<3:
            for q in range(Bo): s.k('joinphases',ph+q*2048,out+q*2048,s.data(I(d,4*Bo*2048,Bo*2048,Bo*2048)),name='phases to rows')
            endblank(s,out,4*t,4*c,Ro,Bo); s.gelu(out,4*c*Bo,e)
        s.go_out(out,done+t*OB,c*OB)
    return end(s,(n,done,h2*OB,'td%d'%(k+1) if k<3 else 'tout'))
# ---- sound in and out, and the two turns around the transformer
def front():
    x=np.load(SONG)[0].astype('f8'); Sm=HI*cal('mix')/32767; q=np.round(x/Sm).clip(-32768,32767).astype('<i2'); s=begin('front',FAST,0,1); tl=up(85995)
    pad=np.pad(q,((0,0),(1536,1620)),mode='reflect'); pad=np.pad(pad,((0,0),(64,16384+4096))).astype('<i2'); a=[s.data(v.tobytes()) for v in pad]; z=np.pad(q,((0,0),(64,4096+512))).astype('<i2'); c=[s.data(v.tobytes()) for v in z]; to=s.result(tl,1); f=s.result(512*H,1)
    Sf=load('fin')[3]; G=32*Sm/16384/Sf; N=128
    with s.scope():
        ins=[[s.vroom(N*256+256) for _ in(0,1)] for _ in(0,1)]; ts=[s.vroom(N*2048) for _ in(0,1)]
        for t in range(0,tl,N):
            n=min(N,tl-t); b,y=ins[t//N%2],ts[t//N%2]
            for ch in 0,1: s.come(c[ch]+t*256,b[ch],n*256+256)
            s.k('soundin',b[0]+128,b[1]+128,s.data(I(n)),y,name='sound to tiles'); endblank(s,y,t,n,85995,1); s.go_out(y,to+t*2048,n*2048)
    win=s.data(np.round(.5*(1-np.cos(2*np.pi*np.arange(4096)/4096))*16384).astype('<i2').tobytes()); td=s.data(open(K+'rfft4096.tables.bin','rb').read()); frs=[s.vroom(4096*128) for _ in range(4)]; tab=s.vroom(-(-os.path.getsize(K+'rfft4096.tables.bin')//2048)*2048); s.copy(td,tab,-(-os.path.getsize(K+'rfft4096.tables.bin')//128)*128,'weights')
    Xs=[s.vroom(2056*256) for _ in range(4)]; pss=[s.vroom(35*2048) for _ in range(4)]; fs=[s.vroom(512*2048) for _ in(0,1)]; lr=[s.data(I(N,2048).ljust(128,b'\0')+np.round(G[l:l+N]*2**31).astype('<i4').tobytes()) for l in range(0,512,N)]     # N lines at a time from here on, each with its gain
    for v in Xs: s.number(9,'zeros',v,4,name='fill')
    for g in range(H):
        y=fs[g%2]; X,ps=Xs[g%2*2:][:2],pss[g%2*2:][:2]
        for ch in 0,1: fr=frs[g%2*2+ch]; s.come(a[ch]+128+g*32*2048,ps[ch],35*2048); s.k('framesin',ps[ch],fr,win,name='frames and window'); s.k('rfft4096',fr,X[ch]+512,tab,name='forward FFT'); s.number(9,'zeros',X[ch]+512+2048*256,6,name='fill')
        for l in range(0,512,N): s.k('linesdown',X[0]+l*1024,X[1]+l*1024,lr[l//N],y+l*2048,name='spectrum to tiles')
        if g==H-1: s.k('blanklines',y,0,s.data(I(512,2048,1,T%32)),name='blank rows')
        for l in range(0,512,N): s.go_out(y+l*2048,f+(l*H+g)*2048,2048,N,2048,H*2048)
    return end(s,('sound to tiles',to,tl*2048,'tin'),('spectrum',f,512*H*2048,'fin'))
def turn(which):                                                     # into the transformer
    import transformer as X; from demucs.transformer import create_2d_sin_embedding,create_sin_embedding
    C=384; R,h=X.rows(which); b,ti,bi,sx=load(which+'4'); n='crosstransformer.norm_in'+('_t' if which=='t' else ''); s=begin('in'+which,FAST,0,1); x=s.far(ti,12,data=b); done=s.result(h,12); T2=12*2048; N=21
    pos=create_2d_sin_embedding(C,8,336,'cpu',10000.)[0].numpy().reshape(C,-1).T if which=='f' else create_sin_embedding(1344,C,shift=0,device='cpu',max_period=10000.)[:,0].numpy(); sl=scale_of(n+'.out'); sp=1.0001/32767; so=HI*(cal(n+'.out')+1)/32767; p=s.far(h,12,data=crouton(np.round(pos/sp).astype('i4')).tobytes())
    xs=[s.vroom(2*H*T2) for _ in(0,1)]; z,pv,y=[s.vroom(N*T2) for _ in range(3)]
    for i in range(h//N):
        a=xs[i%2]
        if which=='f':                                               # two lines of ten and a half tiles become 21 tiles
            s.come(x+2*i*H*T2,a,2*H*T2)
            for l in 0,1:
                for q in range(12): s.k('movehalves',a+(l*H*12+q)*2048,z+(l*21//2*12+q)*2048,s.data(I(21,T2,T2,0,l)),name='lines together')
        else: s.come(x+i*N*T2,z,N*T2)
        X.layernorm(s,z,z,N,sx,n,sl); s.come(p+i*N*T2,pv,N*T2); s.scaleadd(z,pv,y,N,C,sl/so,sp/so,name='positions'); s.go_out(y,done+i*N*T2,N*T2)
    return end(s,('into the transformer, '+which,done,h*T2,which+'5'))
def back():
    b,_,_,sx=load('f10'); s=begin('outf',FAST,0,1); x=s.far(84,12,data=b); done=s.result(8*H,12); T2=12*2048; z,y=s.vroom(21*T2),s.vroom(2*H*T2)
    for i in range(4):
        s.come(x+i*21*T2,z,21*T2); s.fill(y,2*H*12,2048)
        for l in 0,1:
            for q in range(12): s.k('movehalves',z+(l*21//2*12+q)*2048,y+(l*H*12+q)*2048,s.data(I(21,T2,T2,l,0)),name='lines together')
        s.go_out(y,done+2*i*H*T2,2*H*T2)
    return end(s,('out of the transformer',done,8*H*T2,'fd0'))
def sound():
    s=begin('sound',FAST,0,1); b,tf,_,sf=load('fout'); f=s.far(tf,1,data=b); b,tt,_,st=load('tout'); t=s.far(tt,2,data=b); Sm=load('tin')[3]; topf=load('fin')[3].max(); fs,ts=stat(s,'fstat'),stat(s,'tstat')
    Sx=spectrum_step(); Sa=HI*cal('out')/32767; TB=(tt*128+64)*4; time=s.room(12*TB); r=s.data(bytes(128)); s.k('backnumbers',ts,r,s.data(f32(st*Sm/Sa,Sm/Sa)),name='norm numbers'); N=64
    with s.scope():                                                  # the time branch's sound
        xs=[s.vroom(N*4096) for _ in(0,1)]; Y=N*512+256; ys=[s.vroom(12*Y) for _ in(0,1)]
        for a in range(0,tt,N):
            c=min(N,tt-a); x,y=xs[a//N%2],ys[a//N%2]; s.come(t+a*4096,x,c*4096)
            for q,name in((0,'soundout8'),(8,'soundout4')): s.k(name,x+(2048 if q else 0),y+q*Y,r,s.data(I(c,4096,Y)),name='tiles to sound')
            for q in range(12): s.go_out(y+q*Y,time+q*TB+a*512,c*512)
    A=(H*32*1024+4096)*4; acc=s.room(12*A)
    with s.scope():                                                  # the spectrum's: 32 frames, four signals at a time
        win=.5*(1-np.cos(2*np.pi*np.arange(4096)/4096))/1.5*64*Sx/Sa; win=s.data(np.round(win*2**31).astype('<i4').tobytes()); raw=open(K+'irfft4096.tables.bin','rb').read(); td=s.data(raw); tab=s.vroom(len(raw)+2047); s.copy(td,tab,-(-len(raw)//128)*128,'weights')
        P=128; ts=[s.vroom(P*2048) for _ in(0,1)]; SB=2056*256; Xs=[s.vroom(4*SB) for _ in(0,1)]; frs=[s.vroom(4096*128+256) for _ in range(4)]; ovs=[s.vroom(36864*4) for _ in range(4)]; each=sorted(set(sf[:2048])); nums=s.data(bytes(128*max(4,len(each)))); at=[128*each.index(v) for v in sf[:2048]]; lns=[s.data(I(SB,P).ljust(128,b'\0')+I(*at[l:l+P])) for l in range(0,2048,P)]
        for X in Xs: s.number(9,'zeros',X,4*2056*2,name='fill')
        for i,v in enumerate(each): s.k('backnumbers',fs,nums+128*i,s.data(f32(v*topf/Sx,topf/Sx)),name='norm numbers')
        for g in range(H):                                           # the tiles come in once for each four signals: all lines at once would take the room of the next four's transforms
            for p in 0,4,8:
                X=Xs[(3*g+p//4)%2]
                for l0 in range(0,2048,P):
                    y=ts[l0//P%2]
                    s.come(f+(l0*H+g)*2048,y,2048,P,H*2048,2048); s.k('linesout%d'%p,y,X+l0*256,nums,lns[l0//P],name='tiles to spectrum')
                for i in range(4):
                    v=X+i*SB; fr,ov=frs[i],ovs[i]; o=acc+(p+i)*A+g*32*4096; s.number(9,'zeros',v+128,1); s.k('irfft4096',v,fr,tab,name='inverse FFT')
                    if g: s.come(o,ov,4096*4); s.number(9,'zeros',ov+4096*4,32*1024*4//128)
                    else: s.number(9,'zeros',ov,36864*4//128)
                    s.k('framesout',fr,ov,win,name='window, overlap, add'); s.go_out(ov,o,36864*4)
    n=up(343980); pcm=s.room(6*n*128); M=1024; bufs=[[s.vroom(M*128+256) for _ in range(4)]+[s.vroom(M*128)] for _ in range(4)]; turn_=0
    for q in range(6):
        for a in range(0,n,M):
            c=min(M,n-a); La,Ra,Lt,Rt,y=bufs[turn_%4]; turn_+=1
            for src,v,extra in((acc+2*q*A+1536*4,La,0),(acc+(2*q+1)*A+1536*4,Ra,0),(time+2*q*TB,Lt,128),(time+(2*q+1)*TB,Rt,128)): s.come(src+a*128,v,c*128+extra)
            s.k('pcm',La,Ra,s.data(I(c,1,Lt-La,Rt-Ra)),y,name='PCM'); s.go_out(y,pcm+(q*n+a)*128,c*128)
    if s.whole: s.kept['pcm']=(pcm,6*n*128,Sa); return
    s.want(pcm,6*n*128); s.go(); y=np.frombuffer(s.bytes(pcm,6*n*128),'<i2').reshape(6,n*32,2)[:,:343980].transpose(0,2,1)*2*Sa; w=np.load(DIR+'stems.npy'); ok=(y.astype('f4')==w).all(); print('    the six stems: %s'%('the same samples as the whole layers' if ok else 'DIFFERENT, %d samples'%(y.astype('f4')!=w).sum())); finish(s,0); return ok
if __name__=='__main__':
    for a in sys.argv[1:]: n=a.split(':'); globals()[n[0]](*[int(v) if v.isdigit() else v for v in n[1:]])
