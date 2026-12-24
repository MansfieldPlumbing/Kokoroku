# Study only: event model of a claiming stretch (hands plus a matrix thread). Times in microseconds, calibrated from the
# Dec 22 phone rows (pt-off/cool1). It predicts the schedule only, no cache or memory effects.
import heapq
def region(tiles,hands,fill,comb,conv,endjob,inflight=6,stages=6,over=0.0,rowlock=0.05):
    # conv: list of matrix time per stage (all branches). Hand job j of tile t: 0 input+fill0; j: combine(j-1)+fill(j); 6: combine5+mean/out
    fdone={}; cdone={}; jobdone={}; nextjob={}; hmxnext={}
    free=[(0.0,h) for h in range(hands)]; heapq.heapify(free); hm=0.0; busyh=0.0; busym=0.0
    started=0; finished=set(); low=0; t_end=0
    act=[]
    pend={}  # tile->time its next hand job became ready (None=waiting on matrix)
    ev=[]
    # time stepped by events
    now=0.0; import itertools
    handfree=[0.0]*hands; hmfree=0.0
    INF=1e18
    ready={}
    while len(finished)<tiles:
        while started<tiles and started-low<inflight: ready[started]=(now,0); started+=1
        # matrix choice: oldest tile whose next conv is ready
        best=None
        for t in list(hmxnext):
            s=hmxnext[t]; need=[(t-d,s) for d in(0,1,2) if t-d>=0]
            if all(n in fdone for n in need):
                r=max(max(fdone[n] for n in need),hmfree)
                k=(r,t)
                if best is None or k<best[0]: best=(k,t,s)
        # hand choice
        hb=None; h=min(range(hands),key=lambda i:handfree[i])
        for t,(r,j) in ready.items():
            rr=max(r,handfree[h])
            # residual combine at odd stage j-1 reads the previous tile's level of the pair before
            if j>=2 and (j-1)%2==1 and t>0 and (t-1,j-2) in cdone: rr=max(rr,cdone[(t-1,j-2)])
            elif j>=2 and (j-1)%2==1 and t>0 and j-2>=1: continue
            if hb is None or (rr,t)<hb[0]: hb=((rr,t),t,j)
        if best and (hb is None or best[0][0]<=hb[0][0]):
            (r,_),t,s=best; e=r+conv[s]+over; hmfree=e; busym+=conv[s]; cdt=e; del hmxnext[t]; ready[t]=(e,s+1); now=r; continue
        if hb is None: raise SystemExit('stuck')
        (r,_),t,j=hb; del ready[t]
        d=(comb if j else endjob*0.3)+(fill if j<stages else endjob*0.7)
        e=r+d+rowlock; handfree[h]=e; busyh+=d; now=r
        if j: cdone[(t,j-1)]=r+comb
        if j<stages: fdone[(t,j)]=e; hmxnext[t]=j
        else:
            finished.add(t); t_end=max(t_end,e)
            while low in finished: low+=1
    return t_end,busyh/hands,busym
K={'c128':dict(tiles=720,fill=36.4*4e3/5299/6,comb=12.9*4e3/5299/6,conv=[41.1e3/5299/6]*6,endjob=2.8*4e3/5299),
   'n128':dict(tiles=720,fill=12.7*4e3/5299/6,comb=4.5*4e3/5299/6,conv=[19.24e3/4800/6*0.98]*6,endjob=1.73*4e3/5299)}
def total(k,**o):
    a=dict(K[k]); f=o.pop('f',1);c=o.pop('c',1);h=o.pop('h',1);x=o.pop('x',0); a['fill']*=f;a['comb']*=c;a['conv']=[v*h for v in a['conv']];a['endjob']+=x; a.update(o)
    n=5299; whole,rest=divmod(n,720); t=0;bh=0;bm=0
    r=region(hands=4,**a); t+=whole*r[0];bh+=whole*r[1];bm+=whole*r[2]
    a['tiles']=rest; r=region(hands=4,**a); t+=r[0];bh+=r[1];bm+=r[2]
    return t/1e3,bh/1e3,bm/1e3
if __name__=='__main__':
    def show(n,k,**o): r=total(k,**o); print(f'{n:58s} {r[0]:6.1f} ms  hands {r[1]:5.1f}  matrix {r[2]:5.1f}')
    show('c128 today (measured 55.5)','c128'); show('c128, 8 tiles in flight','c128',inflight=8); show('c128, 12 in flight','c128',inflight=12)
    for f,c in((.97,.65),(.92,.65),(.85,.6),(.80,.5)): show(f'c128 fill x{f} combine x{c}','c128',f=f,c=c)
    T=10.8*4e3/5299
    show('c128 with the tail joined, kernels as today','c128',x=T)
    for f,c in((.97,.65),(.85,.6),(.80,.5)): show(f'c128 tail joined, fill x{f} combine x{c}','c128',f=f,c=c,x=T)
    show('c128 matrix x0.6','c128',h=.6); show('c128 matrix x0.6 fill .85 comb .6','c128',h=.6,f=.85,c=.6)
    show('n128 today (measured 22.6 for the stretch)','n128'); show('n128 fill .97 comb .65','n128',f=.97,c=.65); show('n128 fill .85 comb .6','n128',f=.85,c=.6); show('n128 matrix .6','n128',h=.6); show('n128 matrix .6 fill .85 comb .6','n128',h=.6,f=.85,c=.6)
