# The job for the phone: weights.bin = what is given, the records as they start, two sets of step lists (one thread; six: the matrix unit, four vector threads,
# the copies); program.json = where things are.   OUT=<folder> python threads.py, after program.py emulate
import pickle,os,json,sys,numpy as np
import parallel; from net import DIR
STEP=np.dtype([('w','<u4',8)]); BOOK=['copy','wait','tell','mark']           # steps that are not kernels: the job's own small routines
def whole():                                                         # the program, with the records' first copy as steps of its own
    p=pickle.load(open(DIR+'program.pkl','rb')); n=len(p['record']); each=256*1024; pre=[[1,'copyvectors',[(3,a),(0,len(p['given'])+a),(min(each,n-a)+127)//128,None,None,None]] for a in range(0,n,each)]
    p['steps']=pre+[list(q) for q in p['steps']]; p['layers']=[('records',0)]+[(n_,a+len(pre)) for n_,a in p['layers']]; return p,len(pre)
def lists(p,c,workers=4,look=400):                                   # -> for each thread its steps, waits and marks among them
    g=parallel.graph(p); start,end,who,order=parallel.schedule(p,g,c,workers,look); n=len(g); kind=np.array([0 if q[0]==8 else 1 if q[0]==6 else 2 for q in p['steps']]); T=workers+2
    th=np.where(kind==0,0,np.where(kind==1,T-1,who+1)); rank=np.empty(n,'i8'); rank[order]=np.arange(n)+1; layer=np.searchsorted([a for _,a in p['layers']],np.arange(n),'right')-1
    out=[[] for _ in range(T)]; know=np.zeros((T,T),'i8'); at=[-1]*T; told=np.zeros(n,bool); waits=0; asked=[]
    for i in order:                                                  # only the waits that nothing earlier in the thread covers
        t=th[i]; need={}
        for j in g[i]:
            if th[j]!=t and rank[j]>max(know[t,th[j]],need.get(th[j],0)): need[int(th[j])]=int(rank[j]); 
        for u,r in need.items(): know[t,u]=r; asked.append((u,r)); waits+=1
        while at[t]<layer[i]: at[t]+=1; out[t].append(('mark',at[t]))
        out[t]+=[('wait',u,r) for u,r in need.items()]; out[t].append(('step',int(i),int(rank[i])))
    asked=set(asked)
    for t in range(T):
        l=[]
        for q in out[t]:
            l.append(q)
            if q[0]=='step' and (t,q[2]) in asked: l.append(('tell',t,q[2]))
        while at[t]<len(p['layers'])-1: at[t]+=1; l.append(('mark',at[t]))
        l.append(('tell',t,n+1)); l+=[('wait',u,n+1) for u in range(T) if u!=t]; l.append(('mark',len(p['layers']))); out[t]=l
    return out,end.max(),waits
def words(p,l,names):                                                # word 0: for each of six arguments 3 bits, 0 a number, 1 given, 2 tensors, 3 fast memory, 4 records, 5 the job's own page; word 1: which routine
    W=np.zeros((len(l),8),'<u4')
    for k,q in enumerate(l):
        if q[0]=='step': _,n,a=p['steps'][q[1]]; n=n or 'copy'; a=list(a)[:6]; a=[a[1],a[0],*a[2:]] if n=='copy' else a
        elif q[0]=='mark': n='mark'; a=[q[1]*8]
        elif q[0]=='wait': n='wait'; a=[(4,128*(q[1]+1)),q[2]]
        else: n='tell'; a=[(4,128*(q[1]+1)),q[2]]
        W[k,0]=sum((x[0]+1)<<(3*i) for i,x in enumerate(a) if isinstance(x,tuple)); W[k,1]=names[n]; W[k,2:2+len(a)]=[0 if x is None else x[1] if isinstance(x,tuple) else x&0xffffffff for x in a]
    return W
if __name__=='__main__':
    p,pre=whole(); O=os.environ['OUT']; os.makedirs(O,exist_ok=True)
    cnt=np.concatenate([np.full(pre,4096.),pickle.load(open(DIR+'whole-count.pkl','rb'))[1][:,0].astype('f8')])       # packets of every step, from program.py emulate
    c=parallel.cost(p,cnt); six,end,waits=lists(p,c); names=BOOK+list(dict.fromkeys(q[1] for q in p['steps'] if q[1])); no={n:i for i,n in enumerate(names)}
    one=[]; ends=dict((a,k) for k,(_,a) in enumerate(p['layers']))
    for i in range(len(p['steps'])): one+=([('mark',ends[i])] if i in ends else [])+[('step',i,0)]
    one.append(('mark',len(p['layers']))); pad=lambda b: b+bytes(-len(b)%4096); given=pad(p['given']); rec=pad(p['record']); blob=[]; at=len(given)+len(rec); L=[]
    # copyvectors reads the records right after what is given
    for q in p['steps'][:pre]: q[2][1]=(0,q[2][1][1]-len(p['given'])+len(given))
    for l in [one]+six: b=words(p,l,no).tobytes(); L.append(dict(At=at,Steps=len(l))); blob.append(b); at+=len(b)
    open(O+'/weights.bin','wb').write(pad(given+rec+b''.join(blob))); m,o=p['pcm']; assert (m,o)==(1,0)
    json.dump(dict(Given=len(given),Records=len(rec),More=p['more'],Room=p['room'],Fast=p['fast'],Pcm=p['bytes'],Step=2*float(p['step']),Count=len(p['steps'])+1,Routines=[dict(Name=n,Spec=p['specs'].get(n)) for n in names],One=L[0],Six=L[1:],Layers=[n for n,_ in p['layers']]),open(O+'/program.json','w'),indent=1)
    print('%d steps; six threads: %s steps, %d waits; %.0f ms by the cost model, %.0f one after the other'%(len(p['steps']),[x['Steps'] for x in L[1:]],waits,end/1.48e6,c.sum()/1.48e6))
