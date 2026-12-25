# The transformer: ten layers, five on the spectrum (2,688 rows: 8 lines of 336 frames) and five on the sound (1,344). Order of rows does not matter to it, only the position numbers do.
from net import *
import sys; os.environ.get('DEMUCS_SOURCE') and sys.path.insert(0,os.environ['DEMUCS_SOURCE'])
C=384
def rows(which): return (2688,84) if which=='f' else (1344,42)
def layernorm(s,x,y,h,sx,n,sy):
    w,b=W(n+'.weight'),W(n+'.bias'); G,O,k=fix(w/1024/sy,b/sy); t=np.zeros((12,2,32),'<i4'); t[:,0]=pairs(block(G,12)); t[:,1]=block(O,12)
    for a,c in s.parts(h,6900):
        b=struct.pack('<2I2fI',c,12,1/C,1e-5/sx**2,k).ljust(256,b'\0')+t.tobytes(); s.many=(getattr(s,'many',0)+1)%8      # it keeps its sums in the record
        s.k('layernorm',x+a*12*2048,y+a*12*2048,s.small(b,s.many) if s.fast else s.data(b),name='layer norm')
def start():
    from demucs.transformer import create_2d_sin_embedding,create_sin_embedding
    for which in 'ft':
        R,h=rows(which); b,ti,bi,sx=load(which+'4'); n='crosstransformer.norm_in'+('_t' if which=='t' else ''); s=Net('in'+which); x=s.tensor(ti,12,data=b)
        if which=='f':
            z=s.tensor(h,12)
            for l in range(8):
                for q in range(12): s.k('movehalves',x+(l*H*12+q)*2048,z+(l*21//2*12+q)*2048,s.data(I(21,12*2048,12*2048,0,l%2)),name='lines together')
            x=z; pos=create_2d_sin_embedding(C,8,336,'cpu',10000.)[0].numpy().reshape(C,-1).T
        else: pos=create_sin_embedding(1344,C,shift=0,device='cpu',max_period=10000.)[:,0].numpy()
        sl=scale_of(n+'.out'); layernorm(s,x,x,h,sx,n,sl); sp=1.0001/32767; so=HI*(cal(n+'.out')+1)/32767; p=s.tensor(h,12,data=crouton(np.round(pos/sp).astype('i4')).tobytes()); y=s.tensor(h,12); s.scaleadd(x,p,y,h,C,sl/so,sp/so,name='positions'); s.want(y,h*12*2048); s.go(); z=s.bytes(y,h*12*2048); save(which+'5',z,h,12,so)
        import torch
        a=test('ct.x' if which=='f' else 'ct.xt')[0].reshape(C,-1).T; r=torch.nn.functional.layer_norm(torch.tensor(a.astype('f8')),(C,),torch.tensor(W(n+'.weight')),torch.tensor(W(n+'.bias')),1e-5).numpy()+pos; print('into the transformer, %s: %.1f dB'%(which,snr(uncrouton(z,R,C)*so,r))); finish(s,0)
def layer(k,which):
    R,h=rows(which); other='t' if which=='f' else 'f'; cross=k%2; n='crosstransformer.layers%s.%d'%('_t' if which=='t' else '',k); b,_,_,sx=load(which+str(5+k)); s=Net('ct%d%s'%(k,which)); x=s.tensor(h,12,data=b); at=n+('.cross_attn' if cross else '.self_attn')
    sq=scale_of(n+'.norm1.out'); xq=s.tensor(h,12); layernorm(s,x,xq,h,sx,n+'.norm1',sq); Rk,hk,xk,sk=R,h,xq,sq
    if cross: Rk,hk=rows(other); b2,_,_,s2=load(other+str(5+k)); x2=s.tensor(hk,12,data=b2); sk=scale_of(n+'.norm2.out'); xk=s.tensor(hk,12); layernorm(s,x2,xk,hk,s2,n+'.norm2',sk)
    heads=cal(at+'.heads'); Sq,Sk,Sv=[HI*heads[i]/32767 for i in range(3)]; P,B=W(at+'.in_proj_weight'),W(at+'.in_proj_bias')
    def project(x,hh,sx,parts):                                      # each head on 64 channels of its own, each a tensor two blocks wide
        out=[]; w=np.zeros((1,C,512*len(parts))); bb=np.zeros(512*len(parts)); st=np.ones(512*len(parts)); place=[]
        for i,(p,S) in enumerate(parts):
            for g in range(8): a=i*512+g*64; w[0,:,a:a+48]=P[p*C+g*48:p*C+g*48+48].T; bb[a:a+48]=B[p*C+g*48:p*C+g*48+48]; st[a:a+64]=S[g]; t=s.tensor(hh,2); out.append(t); place+=[(t,4096),(t+2048,4096)]
        s.conv(x,12,place,hh,w,bb,sx,st,'line:1:1:0','linear'); return out
    if cross: Q=project(xq,h,sq,[(0,Sq)]); KV=project(xk,hk,sk,[(1,Sk),(2,Sv)]); Ks,Vs=KV[:8],KV[8:]
    else: z=project(xq,h,sq,[(0,Sq),(1,Sk),(2,Sv)]); Q,Ks,Vs=z[:8],z[8:16],z[16:]
    av=s.tensor(h,16); QT=s.tensor(2,h); VT=s.tensor(2,hk); AT=s.tensor(2,h); score=[s.tensor(hk,1) for _ in(0,1)]; W1=s.room(2*2*2048,2048); W2=s.room(2*hk*2048,2048); sums=[s.room(256) for _ in(0,1)]; tab=s.room(12*256,256); share=[s.room(256) for _ in(0,1)]
    tq=s.data(I(h,2,4096,2048,2048,h*2048)); tv=s.data(I(hk,2,4096,2048,2048,hk*2048)); tb=s.data(I(2,h,h*2048,2048,2048,16*2048)); flip=-0x7fff8000; lw=s.data(I(2,h*2048,2*2048,flip)); lp=s.data(I(hk,2048,hk*2048,0)); sm=s.data(struct.pack('<If',hk,16384.).ljust(256,b'\0')); recs=[s.ratiorecord(2,4096,h*2048) for _ in(0,1)]
    for g in range(8):
        s.k('transpose',Q[g],QT,tq); s.k('transpose',Vs[g],VT,tv); j=0
        while True:                                                  # scores in steps of 2^j / 512, so that the largest fit
            m=Sq[g]*Sk[g]/48**.5/np.log(2)*512*65536/2**j; L=int(np.clip(np.floor(-np.log2(m)),-6,7))
            if heads[3][g]*1.3*512/2**j<32767*m*2.0**L or j==2: break
            j+=1
        Lv=s.data(lanes(np.full(32,L))); rr=[s.ratiorecord(1,4096,2048,m*2.0**L)]; rr=s.data(I(hk,STRIDE,4096,2048).ljust(128,b'\0')+np.full(32,min(32767,round(m*2.0**L*32768))*65537,'<u4').tobytes())
        for q in range(0,h,2):
            for o in 0,1: s.k('liveweights',QT+(q+o)*2048,W1+o*1024,lw,sums[o],name='live weights'); s.k('livetables',sums[o],tab+o*1536,Lv,name='live weights')
            s.matrix(Ks[g],2,hk,W1,tab,'queries by keys')
            for o in 0,1: s.k('joinscale',s.planes+o*2048,score[o],rr,name='planes to 16 bits'); s.k('softmaxdown%d'%j,score[o],score[o],sm,share[o],name='softmax'); s.k('sharenumbers',share[o],recs[o],name='live weights'); s.k('liveweights',score[o],W2+o*1024,lp,sums[o],name='live weights'); s.k('livetables',sums[o],tab+o*1536,recs[o]+256,name='live weights')
            s.matrix(VT,hk,2,W2,tab,'attention by values')
            for o in 0,1: s.k('joinscale',s.planes+o*2048,AT+(q+o)*2048,recs[o],name='planes to 16 bits')
        s.k('transpose',AT,av+2*g*2048,tb)
    w=np.zeros((1,512,C)); O=W(at+'.out_proj.weight')
    for g in range(8): w[0,g*64:g*64+48]=(O[:,g*48:g*48+48].T)*(Sv[g]/Sv.max())
    so=scale_of(at+'.out'); attn=s.tensor(h,12); s.conv(av,16,attn,h,w,W(at+'.out_proj.bias'),Sv.max(),so,'line:1:1:0','linear')
    ln=n+('.norm3' if cross else '.norm2'); sm1=scale_of(ln+'.in'); mid=s.tensor(h,12); s.scaleadd(attn,x,mid,h,C,W(n+'.gamma_1.scale')*so/sm1,sx/sm1,name='layer scale and add')
    sl=scale_of(ln+'.out'); y=s.tensor(h,12); layernorm(s,mid,y,h,sm1,ln,sl); e=0
    while HI*cal(n+'.linear1.out')/16>2**e: e+=1
    f1=s.tensor(h,48); s.conv(y,12,f1,h,W(n+'.linear1.weight').T[None],W(n+'.linear1.bias'),sl,2.0**(e-11),'line:1:1:0','linear'); s.gelu(f1,h*48,e); sf=scale_of(n+'.linear2.out'); f2=s.tensor(h,12); s.conv(f1,48,f2,h,W(n+'.linear2.weight').T[None],W(n+'.linear2.bias'),2.0**(e-12),sf,'line:1:1:0','linear')
    se=scale_of(n+'.norm_out.in'); s.scaleadd(f2,mid,f2,h,C,W(n+'.gamma_2.scale')*sf/se,sm1/se,name='layer scale and add'); so=scale_of(n+'.norm_out.out'); out=s.tensor(h,12); nw,nb=W(n+'.norm_out.weight'),W(n+'.norm_out.bias'); s.applynorm(f2,out,h,12,s.moments(f2,h,12),R*C,1e-5/se**2,s.normconst(nw/so,nb/so,nw/so,12))
    for a in attn,mid,av,out: s.want(a,h*2048*(16 if a==av else 12))
    s.go(); z=s.bytes(out,h*12*2048); save(which+str(6+k),z,h,12,so); r=test(n+'.out')[0]; ra=test(at+'.out')[0]
    if which=='f': p=lambda v:v.reshape(336,8,C).transpose(1,0,2).reshape(-1,C); r,ra=p(r),p(ra)
    print('%s: attention %.1f dB, end %.1f dB'%(n,snr(uncrouton(s.bytes(attn,h*12*2048),R,C)*scale_of(at+'.out'),ra),snr(uncrouton(z,R,C)*so,r))); finish(s,0)
def back():                                                          # to the decoder's lines again
    b,_,_,sx=load('f10'); s=Net('outf'); x=s.tensor(84,12,data=b); y=s.tensor(8*H,12); s.fill(y,8*H*12,2048)
    for l in range(8):
        for q in range(12): s.k('movehalves',x+(l*21//2*12+q)*2048,y+(l*H*12+q)*2048,s.data(I(21,12*2048,12*2048,l%2,0)),name='lines together')
    s.want(y,8*H*12*2048); s.go(); z=s.bytes(y,8*H*12*2048); save('fd0',z,8*H,12,sx); b,_,_,st=load('t10'); save('td0',b,42,12,st)
    print('out of the transformer: %.1f dB and %.1f dB'%(snr(lines(z,8,12,C)*sx,test('ct.outx')[0].transpose(1,2,0)),snr(uncrouton(b,1344,C)*st,test('ct.outxt')[0].T))); finish(s,0)
if __name__=='__main__':
    for a in sys.argv[1:]: n=a.split(':'); globals()[n[0]](*[int(v) if v.isdigit() else v for v in n[1:]])
