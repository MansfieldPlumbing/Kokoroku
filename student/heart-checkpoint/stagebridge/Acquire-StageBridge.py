"""Offline coefficient acquisition only. Runtime uses existing PowerShell SIMD worker."""
from pathlib import Path
import numpy as np
import scipy.linalg as la
import csv
p=Path(__file__).resolve().parent

def capture(i):
    x,y=[np.fromfile(p/'captures'/f'{i}-{kind}.f32',dtype='<f4').reshape(256,-1).T for kind in ['input','output']]
    assert x.shape==y.shape and np.isfinite(x).all() and np.isfinite(y).all()
    return x,y

def design(x,k):
    h=k//2
    z=np.pad(x,((h,h),(0,0)))
    return np.concatenate([z[j:j+len(x)] for j in range(k)],axis=1).astype(np.float64)

# Acquisition 0..4; selection 5; independent waveform tests 8..11.
# Ridge on residual target, identity restored into central tap. No moments at execution.
rows=[]
for k in [1,5]:
    d=[];r=[]
    for i in range(5):
        x,y=capture(i);d.append(design(x,k));r.append(y-x)
    a=np.concatenate(d);r=np.concatenate(r).astype(np.float64)
    # Fit intercept and standardize features on acquisition only.
    am=a.mean(0);sc=np.maximum(a.std(0),1e-6);rm=r.mean(0);a=(a-am)/sc;r-=rm
    g=a.T@a/len(a);rhs=a.T@r/len(a)
    x,y=capture(5);v=design(x,k)
    best=None
    for alpha in [.0001,.001,.01,.1,1.]:
        w=la.solve(g+alpha*np.eye(g.shape[0]),rhs,assume_a='pos')/sc[:,None]
        b=rm-am@w
        z=x+v@w+b
        e=np.linalg.norm(z-y)/np.linalg.norm(y)
        rows.append(dict(Kernel=k,Ridge=alpha,SelectionRelativeL2=float(e),IdentityRelativeL2=float(np.linalg.norm(x-y)/np.linalg.norm(y))))
        if best is None or e<best[0]:best=(e,alpha,w,b)
    e,alpha,w,b=best;w[k//2*256:(k//2+1)*256]+=np.eye(256)
    # taps-major input x output -> output,input,tap format of existing worker
    w.reshape(k,256,256).transpose(2,1,0).astype('<f4').tofile(p/'models'/f'k{k}.weights.f32');b.astype('<f4').tofile(p/'models'/f'k{k}.bias.f32')
    print(f'k{k}: selected ridge={alpha}, relative L2 {e:.5f}, identity {rows[-1]["IdentityRelativeL2"]:.5f}',flush=True)
with open(p/'fit.csv','w') as f:
    w=csv.DictWriter(f,fieldnames=rows[0]);w.writeheader();w.writerows(rows)
