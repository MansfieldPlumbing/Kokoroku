# The largest value of every line at every place over many passages, to take the model's fixed steps from.
#   python loudest.py <song> <name> [<song> <name> ...]        leaves work/loudest-<name>.pkl
# Each song is heard as it is and at six other speeds, so that its notes also fall on lines where it has none: a song that the steps never saw plays other notes. Every passage
# comes in as loud as a song. More kinds of music make better steps.
import sys,time,pickle,numpy as np
from reference import *
SPEEDS=((1,1),(4,5),(8,9),(9,8),(5,4),(3,2),(2,3)); MOST=45              # passages at the song's own speed; five at each of the others
def most(a,b): return np.maximum(a,b) if isinstance(a,np.ndarray) else max(a,b) if not isinstance(a,(list,tuple)) else type(a)(most(x,y) for x,y in zip(a,b))
if __name__=='__main__':
    import julius; v=Values(model(),False)
    for path,name in zip(sys.argv[1::2],sys.argv[2::2]):
        q=song(path); best={}; t=time.time(); clips=[]
        for u,d in SPEEDS:
            z=q if u==d else julius.resample_frac(torch.tensor(q),u,d).numpy(); n=max(1,(z.shape[1]-L)//(STEP if u==d else L)+1); m=min(n,MOST if u==d else 5)
            for a in np.unique(np.linspace(0,max(0,z.shape[1]-L),m).astype(int)): c=z[:,a:a+L]; c=np.pad(c,((0,0),(0,L-c.shape[1]))); clips.append(c/max(c.std(),1e-3))
        for i,c in enumerate(clips):
            for k,(_,w) in v.run(c).items(): best[k]=(None,most(best[k][1],w) if k in best else w)
            print(name,i+1,'of',len(clips),'%.0f s'%(time.time()-t),flush=True)
        pickle.dump(best,open(WORK+'loudest-%s.pkl'%name,'wb'),protocol=4)
