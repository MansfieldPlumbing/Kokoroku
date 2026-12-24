# livecheck.py <steps.tsv> : for every section and span, the VTCM a run reads before it writes it must have been brought
# back by the restore before the run, and what the restore brings must be what the last save sent, or what no run writes.
# The restore and save transfers are read from the emitted code; the runs are the thread simulators' (pullsim, banksim2).
import sys,json,collections,random
Z='C:/Users/Scott/AppData/Local/Temp/claude/s/861943806184/scratchpad'; sys.path.insert(0,Z)
f=sys.argv[1]; only=sys.argv[2] if len(sys.argv)>2 else ''; info=json.load(open(f+'.info.json',encoding='utf-8-sig')); joined='all' in f
M=0xffffffff; V=0x10000000; G=1024
import pullsim, banksim2 as B
from pullsim import Th,Mach,simulate,Err
U=2048
def transfers(st,a,b,W):
    r={18:V,25:W,24:0x50000000,20:0x70000000}; m={}; out=[]
    for op,g in st[a:b]:
        if op=='lo': r[g['x']]=(r.get(g['x'],0)&0xffff0000)|(g['i']&0xffff)
        elif op=='hi': r[g['x']]=(r.get(g['x'],0)&0xffff)|((g['i']&0xffff)<<16)
        elif op=='add': r[g['d']]=(r[g['s']]+r[g['t']])&M
        elif op=='sub': r[g['d']]=(r[g['s']]-r[g['t']])&M
        elif op=='addi': r[g['d']]=(r[g['s']]+g['i'])&M
        elif op=='imm': r[g['d']]=g['i']&M
        elif op=='or': r[g['d']]=r[g['s']]|r[g['t']]
        elif op=='lsr-i': r[g['d']]=r[g['s']]>>g['i']
        elif op=='store': m[(r[g['s']]+g['Offset'])&M]=r[g['t']]
        elif op in('dmstart','dmlink'):
            d=r[g['s'] if op=='dmstart' else g['t']]; out.append((m[d+8],m[d+12],m[d+4]&0xffffff))
        elif op=='dmwait': r[g['d']]=0
        elif op in('release-at','label','syncht','barrier','isync'): pass
        else: raise SystemExit(f'transfer code has {op} {g}')
    return out
st,lab=pullsim.load(f); W=0x20000000
units=lambda a,n:range(a//128,(a+n+127)//128)
state={}   # per section: list of (kind, span, j, {vtcm unit: slot unit})
for n,i in lab.items():
    k=n.split('_')
    if n.startswith('in_start_') or n.startswith('out_start_'):
        e=lab[n.replace('start','end',1)]; t=transfers(st,i,e,W); sf='_'+k[3]; mp={}
        for s,d,L in t:
            v,w=(d,s) if k[0]=='in' else (s,d)
            assert V<=v<V+(8<<20) and w>=W and v%64==0 and L%64==0,(hex(v),hex(w),L)
            for q in range(0,L,64): mp[(v+q-V)//64]=(w+q-W)//64
        state.setdefault(sf,[]).append((i,k[0],int(k[4]),int(k[-1]),mp,len(t),sum(x[2] for x in t)))
def garbage(sf,inn,salt):
    I=info[sf]; a,b=I['statefrom'],I['statefrom']+I['statebytes']; got=set(inn[4]) if inn else set(range(a//64,b//64))
    return {V+x:('garbage',salt,x) for x in range(a,b,2048) if any(x//64+q not in got for q in range(32)) and not any(x//64+q in got for q in range(32))}
def sim_backward(sf,run,start,count,seed,j0=0,inn=None,salt=None):
    # tiles and words read first, tiles written, in VTCM bytes/64
    first=set(); wrote=set(); pullsim.SFX=sf; pullsim.NB=1 if sf[1]=='n' else 3; pullsim.HOLD=0; T=info[sf]['tile']; pullsim.T=T
    I=info[sf]; prog=(6*(start if start is not None else j0))&M
    class Mem(dict):
        def get(s,a,d=0):
            if V<=a<V+(8<<20):
                if not dict.__contains__(s,a) : first.add((a-V)//64)
                return dict.get(s,a,prog)
            return dict.get(s,a,d)
        def __setitem__(s,a,v):
            if V<=a<V+(8<<20): wrote.add((a-V)//64)
            dict.__setitem__(s,a,v)
    class Mach2(Mach):
        def __init__(s,*a): super().__init__(*a); s.mem=Mem(); s.tag.update({k:v for k,v in junk.items()})
    junk=garbage(sf,inn,salt) if salt is not None else {}
    pullsim.Mach=Mach2; ob,oc,ost=Th.begin,Th.call,Th.step; jn=joined and sf=='_c128' and run.endswith('_su')
    def begin(s,nm,reads,writes,make,cost):
        size=T
        for a in reads:
            if V<=a<V+(8<<20) and (a not in s.m.tag or type(s.m.tag[a]) is tuple): first.update(range((a-V)//64,(a-V+(T if a-V>=I['planes']*pullsim.NB else 2048))//64))
        for a in writes:
            if V<=a<V+(8<<20): wrote.update(range((a-V)//64,(a-V+(T if a-V>=I['planes']*pullsim.NB else 2048))//64))
        return ob(s,nm,reads,writes,make,cost)
    def call(s,to):
        if to and '_lv' in to: to=to.replace('_lv','')
        return oc(s,to)
    def step(t):
        if jn and t.m.st[t.ip][0]=='add-pc':
            t.r[t.m.st[t.ip][1]['d']]=0x7e000000|lab['body_matrix_c128_j']; t.ip+=4; return
        ost(t)
    Th.begin,Th.call,Th.step=begin,call,step
    try:
        k=lab[f'body_lockstep_t0{run}']
        while not(st[k][0]=='lo' and st[k][1]['x']==26): k+=1
        sr={'planes':I['planes'],'list':st[k][1]['i']|st[k+1][1]['i']<<16}
        m,sp=simulate(st,lab,sr,[run],{run:(start,count)} if start is not None else {},seed,None,True)
    finally: Th.begin,Th.call,Th.step=ob,oc,ost
    return first,wrote,dict(m.tag),dict(m.other)
bad=0
def depends(sf,name,A,B,out,unit):
    # A, B: every tag after the same run on two kinds of garbage. Nothing in main memory and nothing the next save sends may differ.
    global bad
    ddr=[u for u in set(A)|set(B) if u*unit>=V+(8<<20) and A.get(u)!=B.get(u)]; keep=set(out[4]) if out else set()
    st_=[u for u in set(A)|set(B) if V<=u*unit<V+(8<<20) and A.get(u)!=B.get(u) and ((u*unit-V)//64 in keep)]
    held=[u for u in set(A) if u*unit>=V+(8<<20)]; bad+=bool(ddr or st_ or not held)
    print(f'   garbage test {name}: outputs {len(held)}, depending on garbage {len(ddr)}; next saved state depending on garbage {len(st_)}',flush=True)
def judge(sf,name,first,wrote,inn):
    global bad
    I=info[sf]; a,b=I['statefrom']//64,(I['statefrom']+I['statebytes'])//64
    need={u for u in first if a<=u<b}; miss=need-set(inn[4])
    print(f'{sf[1:]} span {inn[3]} step {inn[2]} run {name}: reads {len(need)*64} bytes of the state first, restored {inn[6]} in {inn[5]//2} transfers, read but not restored {len(miss)*64}',flush=True)
    if miss: print('   not restored: tiles',sorted({(u*64-I['input'])//I['tile'] for u in miss})[:20],[hex(u*64) for u in sorted(miss)[:4]])
    return need,{u for u in wrote if a<=u<b}
for sf,parts in state.items():
    if only and sf!=only: continue
    parts.sort(key=lambda q:(q[3],q[1]!='in')); I=info[sf]; W_all=set(); a,b=I['statefrom']//64,(I['statefrom']+I['statebytes'])//64; results=[]
    ins={(p[3]):p for p in parts if p[1]=='in'}; outs={p[3]:p for p in parts if p[1]=='out'}
    if sf=='_c256':
        P=B.load(f) if False else None
        s2=[(o,g) for o,g in st]; pcs=[int(l.split('\t',1)[0]) for l in open(f,encoding='utf-8')]; P=(s2,lab,pcs,I)
        for n in [x for x in lab if x.startswith('sim_start') and x.endswith(sf)]:
            sp=int(n.split('_')[2]); first=set(); wrote=set()
            for seed in (1,2):
                S=B.Sim(P,n,seed,0,None,None); og=S.begin; seen=set()
                def begin(who,R,X,og=og,S=S):
                    for u in R:
                        if u*U<V+(8<<20) and u*U>=V and u not in S.tag: first.update(range((u*U-V)//64,(u*U-V+U)//64))
                    for u in X:
                        if V<=u*U<V+(8<<20): wrote.update(range((u*U-V)//64,(u*U-V+U)//64))
                    return og(who,R,X)
                S.begin=begin; S.T[0].r[16]=sp; S.run()
            W_all|={u for u in wrote if a<=u<b}
            if sp in ins:
                judge(sf,n,first,wrote,ins[sp]); AB=[]
                for salt in (1,2):
                    S=B.Sim(P,n,3,0,None,None); S.T[0].r[16]=sp; S.tag.update({k//U:v for k,v in garbage(sf,ins[sp],salt).items()}); S.run(); AB.append(dict(S.tag))
                depends(sf,n,AB[0],AB[1],outs.get(sp),U)
    else:
        runs=[x[len('body_lockstep_t0'):] for x in lab if x.startswith('body_lockstep_t0'+sf) and not x.startswith('body_lockstep_t0'+sf+'_j')]
        print(sf,'runs',runs)
        loopspan=json.load(open(f+'.loop.json',encoding='utf-8-sig'))['First']
        for r in runs:
            t=r[len(sf):].lstrip('_s')
            if t=='u':
                p=ins[loopspan]; per=180 if sf!='_n256' else 30; res=[]
                for seed in (1,2): 
                    F,X,n,o=sim_backward(sf,r,p[2]%2,24 if sf!='_n256' else per,seed)
                    judge(sf,f'{r} seed {seed}',F,X,p); W_all|={u for u in X if a<=u<b}
                steps_=24 if sf!='_n256' else per
                AB=[sim_backward(sf,r,p[2]%2,steps_,3,0,p,salt)[2] for salt in (1,2)]; depends(sf,r,AB[0],AB[1],outs.get(loopspan),1)
            else:
                sp=int(t); p=ins.get(sp); F,X,n,o=sim_backward(sf,r,None,0,1,p[2] if p else 0); W_all|={u for u in X if a<=u<b}
                if p:
                    judge(sf,r,F,X,p); AB=[sim_backward(sf,r,None,0,3,p[2],p,salt)[2] for salt in (1,2)]; depends(sf,r,AB[0],AB[1],outs.get(sp),1)
    # the slot: what each restore brings is the last save's, or a place no run writes
    saved=set(); full=None
    for p in parts:
        if p[1]=='out':
            if full is None: full=set(p[4])
            assert all(v-a==w-I['slot']//64 for v,w in p[4].items()),'slot place'
            saved=set(p[4])
        else:
            assert all(v-a==w-I['slot']//64 for v,w in p[4].items()),'slot place'
            stale={u for u in p[4] if u not in saved}; dirty=stale&W_all; un=stale-full; bad+=bool(dirty or un)
            print(f'   {sf[1:]} span {p[3]}: last save {len(saved)*64} bytes; {len(stale)*64} restored from the first save, of these written by a run {len(dirty)*64}, never saved {len(un)*64}')
print('BAD' if bad else 'ALL GOOD'); sys.exit(bool(bad))
