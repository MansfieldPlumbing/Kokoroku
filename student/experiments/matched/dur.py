import argparse,random; from net import *
# lengths in ticks of 25 ms for each symbol, from the symbols and what stands around them
class Len(nn.Module):
    def __init__(s,c=96,sy=(1,2,4,1,2,4),drop=.1):
        super().__init__(); s.cfg=dict(c=c,sy=sy,drop=drop); s.sym=nn.Embedding(len(SYM),c); s.fea=nn.Embedding(29*FW,c); s.ctx=nn.Linear(16,c,bias=False); s.len=nn.Linear(1,c); nn.init.normal_(s.fea.weight,0,.1)
        s.symc=nn.ModuleList(Conv(c,5,d) for d in sy); s.dr=nn.Dropout(drop); s.out=nn.Linear(c,1); s.register_buffer('off',torch.arange(29)*FW)
    def forward(s,sy,A,C,D,L,*r):
        ms=r[6][:,None]
        x=s.dr(s.sym(sy)+s.fea(A+s.off).sum(2)+s.ctx(C)+s.len(L)[:,None]).transpose(1,2)*ms
        for l in s.symc: x=s.dr(l(x))*ms
        return Fn.softplus(s.out(Fn.relu(x).transpose(1,2)))[...,0]*2
def lengths(net,R):
    net.eval(); out=[]
    with torch.no_grad():
        for a in range(0,len(R),16):
            y=net(*pack(R[a:a+16])).numpy(); out+=[y[b,1:len(R[a+b]['p'])+1] for b in range(len(y))]
    return out
def whole(r,p):
    # as Set-StudentMatchedTime: a word gets the ticks nearest to its sum
    o=np.maximum(1,np.floor(p)); w=np.where(r['w']>=0,r['w'],-1-np.arange(len(p)))
    for k in dict.fromkeys(w.tolist()):
        g=np.where(w==k)[0]; short=int(np.round(p[g].sum())-o[g].sum())
        for _ in range(max(0,short)): j=g[np.argmax(p[g]-o[g])]; o[j]+=1
    return o
def rep(nm,R,P):
    print('sums before rounding %+.1f%%'%(100*(sum(p.sum() for p in P)/sum(r['T'][1:-1].sum() for r in R)-1))); P=[whole(r,p) for r,p in zip(R,P)]
    a=np.concatenate([r['T'][1:-1] for r in R]); b=np.concatenate(P); s=''.join(r['p'] for r in R); m=np.array([c in ',.!?;:' for c in s]); i=np.round(b); wa=[];wb=[]
    for r,p in zip(R,P):
        for w in range(r['w'].max()+1): g=r['w']==w; wa.append(r['T'][1:-1][g].sum());wb.append(np.round(p)[g].sum())
    wa,wb=np.array(wa),np.array(wb); print('%s sounds: off %.0f ms, same tick %.1f%%, corr %.3f; marks: off %.0f ms corr %.2f mean %.0f/%.0f; words: off %.0f ms corr %.3f; total %+.1f%%'%(nm,25*np.sqrt(((i-a)[~m]**2).mean()),100*(i==a)[~m].mean(),np.corrcoef(a[~m],i[~m])[0,1],25*np.sqrt(((i-a)[m]**2).mean()),np.corrcoef(a[m],i[m])[0,1],25*i[m].mean(),25*a[m].mean(),25*np.sqrt(((wa-wb)**2).mean()),np.corrcoef(wa,wb)[0,1],100*(i.sum()/a.sum()-1)),flush=True)
if __name__=='__main__':
    p=argparse.ArgumentParser(); p.add_argument('out'); p.add_argument('--c',type=int,default=96); p.add_argument('--min',type=float,default=10); p.add_argument('--th',type=int,default=3); a=p.parse_args(); torch.set_num_threads(a.th); random.seed(1); torch.manual_seed(1)
    R=pickle.load(open('build/match/train.pkl','rb')); H=pickle.load(open('build/match/held.pkl','rb')); dev=R[::40]; R=[r for i,r in enumerate(R) if i%40]; net=Len(a.c); opt=torch.optim.AdamW(net.parameters(),3e-3,weight_decay=.01); t0=time.time(); step=0; frac=0
    while frac<1:
        random.shuffle(R); C=[sorted(R[i:i+320],key=lambda r:len(r['p'])) for i in range(0,len(R),320)]; bat=[c[i:i+16] for c in C for i in range(0,len(c),16)]; random.shuffle(bat)
        for rs in bat:
            frac=min(1,(time.time()-t0)/60/a.min)
            for g in opt.param_groups: g['lr']=3e-3*min(1,(step+1)/200)*(.5+.5*math.cos(math.pi*frac))+1e-5
            net.train(); b=pack(rs); y=net(*b); m=b[10]; d=b[3].float(); l=(((y-d)**2/(1+y.detach()))*m).sum()/m.sum(); opt.zero_grad(); l.backward(); nn.utils.clip_grad_norm_(net.parameters(),1); opt.step(); step+=1
            if step%1500==0: rep('%d dev'%step,dev,lengths(net,dev)); torch.save((net.cfg,net.state_dict()),a.out)
            if frac>=1: break
    torch.save((net.cfg,net.state_dict()),a.out); rep('held',H,lengths(net,H))
