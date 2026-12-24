import sys,pickle,time,math; sys.path.insert(0,'build/match'); from data import *
import torch,torch.nn as nn,torch.nn.functional as Fn
SYM='\0AIOWYaeiouæɑɐɒɔəɚɛɜɪʊʌᵻbdfhjklmnpstvwzðɡŋɹɾʃʒʤʧθ ˈˌ,.!?;:"“”—…()\''; SID={c:i for i,c in enumerate(SYM)}
FW=64
def pack(rs):
    B=len(rs); n=max(len(r['p']) for r in rs)+2; t=max(len(r['st']) for r in rs)
    s=np.zeros((B,n),int); A=np.zeros((B,n,29),int); C=np.zeros((B,n,16),np.float32); D=np.zeros((B,n),int); L=np.zeros((B,1),np.float32)
    ix=np.zeros((B,t),int); q=np.zeros((B,t,3),np.float32); st=np.full((B,t),np.nan,np.float32); en=np.zeros((B,t),np.float32); on=np.zeros((B,t),np.float32); m=np.zeros((B,n),np.float32); ms=np.zeros((B,n),np.float32)
    for b,r in enumerate(rs):
        k=len(r['p']); s[b,1:k+1]=[SID.get(c,0) for c in r['p']]; A[b,1:k+1]=r['A']+1; C[b,1:k+1]=(r['ctx'][:,None]>>np.arange(16))&1; D[b,:k+2]=np.minimum(r['T'],39); m[b,1:k+1]=1; ms[b,:k+2]=1; L[b]=math.log(k/80)
        o=0
        for j,d in enumerate(2*r['T']):
            ix[b,o:o+d]=j; v=np.arange(d); q[b,o:o+d,0]=(v+.5)/d; q[b,o:o+d,1]=np.minimum(v,12)/6; q[b,o:o+d,2]=np.minimum(d-1-v,12)/6; o+=d
        st[b,:o]=r['st']; en[b,:o]=r['n']; on[b,:o]=1
    T=torch.from_numpy; return T(s),T(A.clip(0,FW-1)),T(C),T(D),T(L),T(ix),T(q),T(st),T(en),T(on),T(m),T(ms)
class Conv(nn.Module):
    def __init__(s,c,k,d): super().__init__(); s.a=nn.Conv1d(c,c,k,padding=d*(k//2),dilation=d); s.b=nn.Conv1d(c,c,1)
    def forward(s,x): return x+s.b(Fn.relu(s.a(x)))
class Net(nn.Module):
    def __init__(s,c=128,h=64,sy=(1,2,4,1,2,4),ti=(1,2,4,1),drop=.1,quads=3):
        super().__init__(); s.cfg=dict(c=c,h=h,sy=sy,ti=ti,drop=drop)
        s.sym=nn.Embedding(len(SYM),c); s.fea=nn.Embedding(29*FW,c); s.ctx=nn.Linear(16,c,bias=False); s.dur=nn.Embedding(40,c); s.len=nn.Linear(1,c); nn.init.normal_(s.fea.weight,0,.1); nn.init.normal_(s.dur.weight,0,.3)
        s.symc=nn.ModuleList(Conv(c,5,d) for d in sy); s.dr=nn.Dropout(drop); s.up=nn.Linear(c,h); s.q=nn.Linear(3,h); s.qc=nn.Linear(c,3*h); s.tic=nn.ModuleList(Conv(h,5,d) for d in ti); s.out=nn.Linear(h,3); s.length=nn.Linear(c,1)
        s.register_buffer('off',torch.arange(29)*FW)
    def forward(s,sy,A,C,D,L,ix,q,*r):
        on=r[2][:,None];ms=r[4][:,None]
        x=s.sym(sy)+s.fea(A+s.off).sum(2)+s.ctx(C)+s.dur(D)+s.len(L)[:,None]
        x=s.dr(x).transpose(1,2)*ms
        for l in s.symc: x=s.dr(l(x))*ms
        x=x.transpose(1,2); g=lambda y: y.gather(1,ix[...,None].expand(-1,-1,y.shape[2]))
        w=g(s.qc(x)).view(*ix.shape,-1,3); y=g(s.up(x))+s.q(q)+(w*q[:,:,None]).sum(-1); y=y.transpose(1,2)*on
        for l in s.tic: y=l(y)*on
        return s.out(Fn.relu(y).transpose(1,2))
def curves(net,R,bs=16):
    net.eval(); out=[None]*len(R)
    with torch.no_grad():
        for a in range(0,len(R),bs):
            y=net(*pack(R[a:a+bs])).numpy()
            for b in range(len(y)): out[a+b]=y[b,:len(R[a+b]['st'])]
    return out
