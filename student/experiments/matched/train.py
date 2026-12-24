import argparse,random; from net import *
p=argparse.ArgumentParser(); p.add_argument('out'); p.add_argument('--c',type=int,default=128); p.add_argument('--h',type=int,default=64); p.add_argument('--min',type=float,default=20); p.add_argument('--lr',type=float,default=2e-3); p.add_argument('--th',type=int,default=4); p.add_argument('--sy',default='1,2,4,1,2,4'); p.add_argument('--ti',default='1,2,4,1'); p.add_argument('--drop',type=float,default=.1); a=p.parse_args()
torch.set_num_threads(a.th); random.seed(1); torch.manual_seed(1)
R=pickle.load(open('build/match/train.pkl','rb')); H=pickle.load(open('build/match/held.pkl','rb')); dev=R[::40]; R=[r for i,r in enumerate(R) if i%40]
net=Net(a.c,a.h,sy=tuple(map(int,a.sy.split(','))),ti=tuple(map(int,a.ti.split(','))),drop=a.drop); print('weights',sum(x.numel() for x in net.parameters()),flush=True); opt=torch.optim.AdamW(net.parameters(),a.lr,weight_decay=.01); t0=time.time(); step=0; frac=0; tot=[]
def loss(y,b):
    st,en,on=b[7],b[8],b[9]; v=~torch.isnan(st); s=torch.nan_to_num(st)/3
    # the edges, where her pitch swoops, count a fifth
    e=v.float(); e=-Fn.max_pool1d(-e[:,None],7,1,3)[:,0]; w=v*(.2+.8*e)
    f=(Fn.smooth_l1_loss(y[...,0],s,reduction='none',beta=.5)*w).sum()/w.sum(); n=(((y[...,1]-en/5)**2)*on).sum()/on.sum(); u=(Fn.binary_cross_entropy_with_logits(y[...,2],v.float(),reduction='none')*on).sum()/on.sum(); return f+.5*n+.5*u,f,n,u
while frac<1:
    random.shuffle(R); C=[sorted(R[i:i+320],key=lambda r:len(r['st'])) for i in range(0,len(R),320)]; bat=[c[i:i+12] for c in C for i in range(0,len(c),12)]; random.shuffle(bat)
    for rs in bat:
        frac=min(1,(time.time()-t0)/60/a.min); 
        for g in opt.param_groups: g['lr']=a.lr*min(1,(step+1)/200)*(.5+.5*math.cos(math.pi*frac))+1e-5
        net.train(); b=pack(rs); l=loss(net(*b),b); opt.zero_grad(); l[0].backward(); nn.utils.clip_grad_norm_(net.parameters(),1); opt.step(); step+=1; tot.append([x.item() for x in l])
        if step%400==0:
            net.eval(); 
            with torch.no_grad(): d=np.mean([[x.item() for x in loss(net(*b),b)] for b in (pack(dev[i:i+16]) for i in range(0,len(dev),16))],0)
            print(step,'%.0f min'%((time.time()-t0)/60),'train',np.round(np.mean(tot,0),4),'dev',np.round(d,4),flush=True); tot=[]; torch.save((net.cfg,net.state_dict()),a.out)
        if frac>=1: break
torch.save((net.cfg,net.state_dict()),a.out); P=curves(net,H); score('net '+a.out,H,[p[:,0]*3 for p in P])
e=np.concatenate([p[:,1]*5-r['n'] for p,r in zip(P,H)]); print('energy off %.2f of %.2f; voiced right %.3f'%(np.sqrt((e**2).mean()),np.concatenate([r['n'] for r in H]).std(),np.mean(np.concatenate([(p[:,2]>0)==~np.isnan(r['st']) for p,r in zip(P,H)]))))
