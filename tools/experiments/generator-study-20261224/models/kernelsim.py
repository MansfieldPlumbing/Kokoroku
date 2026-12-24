# Runs dumped kernels packet by packet on random and extreme data (V73 HVX semantics; a packet reads before it writes) and compares memory.
import json,sys,numpy as np
A=json.load(open(sys.argv[1])); M32=0xffffffff
def sat32(x): return np.clip(x,-2**31,2**31-1)
def h(v): return v.view(np.int16)
def w(v): return v.view(np.int32)
def rint(x): return x
class S:
    def __init__(s,steps,mem,regs,seed,opaque=None):
        s.st=steps; s.mem=mem; g=np.random.default_rng(seed); s.r=[int(x) for x in g.integers(0,2**32,32)]; s.v=[g.integers(0,256,128,dtype=np.uint8) for _ in range(32)]
        for k,x in regs.items(): s.r[k]=x
        s.keep=s.r[16:29]; s.lab={x['Name']:i for i,x in enumerate(steps) if x['Op']=='label'}; s.packets=0; s.loop=None; s.wrote=set(); s.read=set()
    def run(s,at=None):
        ip=s.lab[at] if at else 0
        while True:
            while s.st[ip]['Op']=='label': ip+=1
            r=s.r[:]; v=s.v[:]; tmp={}; out={}; rout={}; p=getattr(s,'p',False); mems=[]; jump=None; end=False; n=0
            pk=[]
            while True:
                x=s.st[ip]; pk.append(x); ip+=1
                if x.get('Pack')==2: end=True
                if not x.get('Pack'): break
            assert len(pk)<=4,pk
            for x in pk:       # loads for .tmp first
                if x['Op'].startswith('vload-tmp'): 
                    a=r[x['s']]+x.get('Offset',0); assert a%128==0; tmp[x['d']]=s.mem[a:a+128].copy(); s.read.add(a)
            V=lambda k: tmp[k] if k in tmp else v[k]
            for x in pk:
                o=x['Op']; d=x.get('d')
                def setv(k,val):
                    assert k not in out and k not in tmp,('double write',pk); out[k]=val.view(np.uint8).copy()
                def setr(k,val): assert k not in rout,('double scalar',pk); rout[k]=int(val)&M32
                if o=='lo': setr(x['x'],(r[x['x']]&0xffff0000)|(x['i']&0xffff))
                elif o=='hi': setr(x['x'],(r[x['x']]&0xffff)|((x['i']&0xffff)<<16))
                elif o=='imm': setr(d,x['i'])
                elif o=='addi': setr(d,r[x['s']]+x['i'])
                elif o=='add': setr(d,r[x['s']]+r[x['t']])
                elif o=='gtu': s.p=r[x['s']]>r[x['t']]
                elif o=='jump-p': jump=x['Label'] if p else None
                elif o=='loop0-r': s.loop=[x['Label'],r[x['s']]]
                elif o=='return': 
                    assert s.r[16:29]==s.keep; return
                elif o.startswith('vload-tmp'):
                    if 'post' in o: setr(x['s'],r[x['s']]+128*x['i'])
                elif o.startswith('vload'):
                    a=r[x['s']]+x.get('Offset',0); assert a%128==0; s.read.add(a); setv(d,s.mem[a:a+128])
                    if 'post' in o: setr(x['s'],r[x['s']]+128*x['i'])
                elif o.startswith('vstore'):
                    a=r[x['s']]+x.get('Offset',0); assert a%128==0; mems.append((a,V(x['t']).copy()))
                    if 'post' in o: setr(x['s'],r[x['s']]+128*x['i'])
                elif o=='vsplat': setv(d,np.full(32,r[x['s']],np.uint32))
                else:
                    a=V(x['s']); b=V(x['t']) if 't' in x and o not in('vasr-w-acc','vasl-w','vlsr-uw') else None; L=np.int64
                    if o=='vxor': q=a^b
                    elif o=='vor': q=a|b
                    elif o=='vand': q=a&b
                    elif o=='vadd-h': q=(h(a).astype(L)+h(b)).astype(np.int16)
                    elif o=='vsub-h': q=(h(a).astype(L)-h(b)).astype(np.int16)
                    elif o=='vadd-h-sat': q=np.clip(h(a).astype(L)+h(b),-32768,32767).astype(np.int16)
                    elif o=='vadd-w': q=(w(a).astype(L)+w(b)).astype(np.int32)
                    elif o=='vabs-h-sat': q=np.minimum(np.abs(h(a).astype(L)),32767).astype(np.int16)
                    elif o=='vmpy-h-rnd-sat': q=np.clip((2*h(a).astype(L)*h(b)+0x8000)>>16,-32768,32767).astype(np.int16)
                    elif o=='vmpyo-w-h-rnd': q=sat32(((w(a).astype(L)*h(b)[1::2]>>14)+1)>>1).astype(np.int32)
                    elif o=='vmpye-w-uh': q=((w(a).astype(L)*b.view(np.uint16)[0::2].astype(L))>>16).astype(np.int32)
                    elif o=='vmpyo-acc-w-h-rnd-sat-shift': q=sat32((((w(v[d]).astype(L)+w(a).astype(L)*h(b)[1::2])>>14)+1)>>1).astype(np.int32)
                    elif o=='vasr-w-acc': q=(w(v[d]).astype(L)+(w(a)>>(r[x['t']]&31))).astype(np.int32)
                    elif o=='vasl-w': q=(w(a).astype(L)<<(r[x['t']]&31)).astype(np.int32)
                    elif o=='vlsr-uw': q=a.view(np.uint32)>>np.uint32(r[x['t']]&31)
                    elif o=='vsat-h-w': q=np.empty(64,np.int16); q[0::2]=np.clip(w(b),-32768,32767); q[1::2]=np.clip(w(a),-32768,32767)
                    elif o=='phase-pack': q=np.empty(64,np.int16); q[0::2]=(w(b)>>(r[x['r']]&31)).astype(np.int16); q[1::2]=(w(a)>>(r[x['r']]&31)).astype(np.int16)
                    elif o=='vshuffe-h': q=np.empty(64,np.int16); q[0::2]=h(b)[0::2]; q[1::2]=h(a)[0::2]
                    elif o=='vshuffo-b': q=np.empty(128,np.uint8); q[0::2]=b[1::2]; q[1::2]=a[1::2]
                    elif o=='vmpy-ww-h-h':
                        m=h(a).astype(L)*h(b); assert d%2==0; setv(d+1,m[1::2].astype(np.int32)); q=m[0::2].astype(np.int32)
                    else: raise Exception(o)
                    setv(d,q)
            for a,q in mems: s.mem[a:a+128]=q; s.wrote.add(a)
            for k,q in out.items(): s.v[k]=q
            for k,q in rout.items(): s.r[k]=q
            s.packets+=1
            if end and s.loop[1]>1: s.loop[1]-=1; ip=s.lab[s.loop[0]]
            if jump: ip=s.lab[jump]
bad=0
for c in (128,256):
    tb=64*c; S0=65536 if c==128 else 131072
    for mode in ('conv','resid'):
        for tiles in (1,3):
            for seed in range(3):
                g=np.random.default_rng(100*seed+c+tiles); base=0x20000
                mem=g.integers(0,256,0x100000,dtype=np.uint8)
                if seed==2: mem[:]=g.choice(np.array([0,255,127,128],np.uint8),mem.size)
                rec=0x90000; P=0x20000; O=0xA0000; R=0xC0000
                mem[rec:rec+4*c].view(np.int32)[:]=g.integers(-32768,32768,c)
                res=[]
                for kind in ('old','new'):
                    m=mem.copy(); s=S(A[f'{kind}-{mode}-{c}'],m,{0:P,1:O,2:rec,3:tiles,5:R},7*seed+(kind=='new')); s.run(); res.append((m,s))
                same=np.array_equal(res[0][0],res[1][0]) and res[0][1].wrote==res[1][1].wrote and len(res[1][1].wrote)==tiles*tb//128 and res[0][1].read==res[1][1].read; bad+=not same
                if seed==0: print(mode,c,'tiles',tiles,'same' if same else 'DIFFERENT','packets',res[0][1].packets,'->',res[1][1].packets)
for c in (128,256):
    for kind in ('fill','fillmirror'):
        g=np.random.default_rng(c); mem=g.integers(0,256,0x180000,dtype=np.uint8)
        for a in (0x90000,0x92000,0x94000):
            for part,(lo,hi) in enumerate([(-2**24,2**24),(-2**24,2**24),(0,2**31-1)]): mem[a+4*c*part:a+4*c*(part+1)].view(np.int32)[:]=g.integers(lo,hi,c)
        args=lambda b:{0:0x20000+b*0x8000,1:0xB0000+b*0x20000,2:0,3:0x90000+0x2000*b,4:1}
        old=mem.copy(); po=0
        for b in range(3): s=S(A[f'{kind}-{c}'],old,args(b),b); s.run(); po+=s.packets
        new=mem.copy(); s=S(A[f'{kind}next-{c}'],new,args(0),9); s.run(); first=s.packets
        for b in (1,2):
            s.r[0:5]=[args(b)[k] for k in range(5)]
            for k in (5,8,10,11,12,13,14,15): s.r[k]=0xdeadbeef   # the wrapper promises none of these
            s.keep=s.r[16:29]; s.run('nx')
        same=np.array_equal(old,new) and not np.array_equal(old,mem); bad+=not same
        print(kind,c,'three branches','same' if same else 'DIFFERENT','packets',po,'->',s.packets)
print('mismatches',bad)
