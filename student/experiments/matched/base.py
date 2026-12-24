import sys; sys.path.insert(0,'build/match'); from data import *; import time
t=time.time(); H=read([FE+'helds.0']); print(len(H),'held readings',sum(len(r['p']) for r in H),'symbols',sum(len(r['st']) for r in H)/80,'s')
M=Trees('student/melody/heart.bin'); V=[np.array([c in PID and c not in UNV for c in r['p']]) for r in H]
def tree(r,v):
    X=np.concatenate([r['A'],np.minimum(15,r['T'][1:-1])[:,None]],1); q=M.say(X); q[~v]=np.nan; return curve(q,r['T'])
P=[tree(r,v) for r,v in zip(H,V)]; print('mid',M.mid)
off=12*np.log2(M.mid/196.7); score('today: trees',H,[p+off for p in P])
score('her own quarters',H,[curve(quarters(r['st'],r['T'],v),r['T']) for r,v in zip(H,V)])
score('trees x1.3',H,[1.3*p+off for p in P])
def lag(k): return [np.concatenate([p[k:],np.repeat(p[-1],k)]) if k>0 else np.concatenate([np.repeat(p[0],-k),p[:k]]) if k<0 else p for p in P]
for k in(-3,-2,-1,1,2): score('trees moved %d'%k,H,[p+off for p in lag(k)])
print(time.time()-t)
