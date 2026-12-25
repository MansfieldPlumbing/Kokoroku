# Demucs v4 (six stems) as schedules of V73 kernels, layer by layer. Every number that a layer hands on was made in the simulator; nothing of the
# reference goes in. Steps come from many passages of music (loudest.py, steps.py); the passage's own values are only compared with.
from v73 import *
import pickle,sys,os,subprocess,contextlib,glob
HERE=os.path.dirname(os.path.abspath(__file__)); W0=np.load(WORK+'weights.npz'); W=lambda k:W0[k].astype('f8')
def emit(*a): o=subprocess.run(['pwsh','-NoProfile','-File',HERE+'/Export-Kernels.ps1','-Out',os.path.abspath(K),*a],capture_output=True,text=True); return o.stdout+o.stderr
_t=None
def taps():
    global _t
    if _t is None:
        _t=pickle.load(open(WORK+PASSAGE+'-values.pkl','rb'))
        for f in sorted(glob.glob(WORK+'loudest-*.pkl')):                # the largest values over many passages (loudest.py)
            m=pickle.load(open(f,'rb')); big=lambda a,b: np.maximum(a,b) if isinstance(a,np.ndarray) else max(a,b) if not isinstance(a,(list,tuple)) else type(a)(big(x,y) for x,y in zip(a,b))
            for k,v in m.items(): _t['cal'][k]=(None,big(_t['cal'][k][1],v[1]) if k in _t['cal'] else v[1])
    return _t
cal=lambda k:taps()['cal'][k][1]; test=lambda k:taps()['test'][k][0]
snr=lambda a,b:10*np.log10((b.astype('f8')**2).sum()/((a.astype('f8')-b)**2).sum())
CHAIN=128; PAGE=4<<20; MOST=48*2048                                          # pieces in one copy; fast memory's pages, as New-PhoneJob.ps1 asks for them; the largest tile
STRIDE=256*2048; H=11; T=336                                         # bytes between planes; tiles and rows of one line
I=lambda *w:struct.pack('<%di'%len(w),*[int(v) for v in w])
def split(w): hi=(w+128)>>8; return hi,w-256*hi
def panels(w):                                                       # taps, in, out -> W and V planes: group of 64, tap, input block, 2 KB
    K,J,O=w.shape; G=-(-O//64); B=-(-J//32); z=np.zeros((K,B*32,G*64),'i4'); z[:,:J,:O]=w; hi,lo=split(z); r=[]
    for q in(hi,lo): r.append(q.reshape(K,B,8,4,G,2,32).transpose(4,0,1,5,2,6,3).astype('i1').tobytes())
    return r[0]+r[1],hi.sum((0,1)),lo.sum((0,1))
def tables(sw,sv,L,b):                                               # L and b (steps of y) of each output
    O=len(sw); t=np.zeros((O//32,6,2,32),'<i4'); L=L.astype('i8'); p=2.0**L
    A=np.round(-128*sw+sw/2+p*32768+p/2-.25+b*p).astype('i8'); B=np.round(-128*sw+p*128).astype('i8'); C=np.round(-128*sv+sv/2+p*128).astype('i8')
    for n,(e,o) in enumerate(((16,A),(24,A),(8,B),(16,B),(8,C),(16,C))): t[:,n,0]=((e-L)*1024).reshape(-1,32); t[:,n,1]=o.reshape(-1,32)
    return t.tobytes()
up=lambda n:-(-n//32)
def reach(shape):                                                    # which tiles before and after its own a matrix kernel names, each with the one after it (PSC's [HexagonTap]::Line and ::Image)
    f=shape.split(':'); v=[int(q) for q in f[1:]]; return sorted({(v[1]*(i-(v[0]-1)//2)-v[2])//32 for i in range(v[0])} if f[0]=='line' else {(32*(y-(v[0]-1)//2)*v[2]+i-(v[1]-1)//2)//32 for y in range(v[0]) for i in range(v[1])})
class Net(Prog):
    specs={}
    # fast: bytes of the phone's fast memory (VTCM). With it every tensor, weight and plane that a kernel touches lives inside that much room, used again and again,
    # and everything else is copied in and out (the phone's DMA). ring: room for weights, brought in when they are not there. hold: tile blocks in a byte plane.
    def __init__(s,name,fast=None,ring=0,hold=64,sets=2):
        super().__init__(); s.keep_in=1<<18; s.whole=False; s.kept={}; s.name=name; s.fast=fast; s.stride=STRIDE if not fast else hold*2048; s.joins={}; s.fourth=False; s.fits={}; s.part=None; s.memo={}; s.size={}; s.moved=dict(come=0,go=0,weights=0,kept=0); s.high=0
        if fast: s.v0=s.room(fast,1<<20); s.layout(ring,hold,sets)
        else: s.planes=s.room(6*STRIDE,2048)
    def layout(s,ring,hold,sets=1): s.paged=False; s.stride=hold*2048; s.vp=s.v0; s.ring=ring; s.r0=s.vroom(ring); s.rp=0; s.held={}; s.sets=[s.vroom(6*s.stride) for _ in range(sets)]; s.planes=s.sets[0]; s.joins={k:v for k,v in s.joins.items() if k[0]=='gelu'}; s.paged=True      # fast memory laid out anew for the next pass
    def turn(s):                                                     # the next matrix step's planes, so that the last one's can still be read
        if s.fast: s.sets=s.sets[1:]+s.sets[:1]; s.planes=s.sets[0]
    def vroom(s,n,al=2048):
        a=(s.vp+al-1)//al*al; at=a-s.v0; edge=(at//PAGE+1)*PAGE
        if s.paged and n<=s.keep_in and at+n+min(n,MOST)>edge: a=s.v0+edge          # no small tensor lies across two pages; inpage() sees to the large ones
        s.vp=a+n; s.high=max(s.high,s.vp-s.v0); assert s.high<=s.fast,(s.name,'%.2f MB of fast memory'%(s.high/2**20)); return a
    @contextlib.contextmanager
    def scope(s):                                                    # what is placed inside is given back at the end
        p=s.vp if s.fast else 0
        yield
        if s.fast: s.vp=p
    def copy(s,a,b,n,way,times=1,da=0,db=0): assert n%128==0 and a%128==0 and b%128==0 and da%128==0 and db%128==0 and times<=CHAIN; s.other(6,[a,b,n,times,da,db],{'come':'copy in','go':'copy out','weights':'weights in','kept':'line carried on'}[way]); s.moved[way]+=n*times      # times pieces of n bytes, da and db apart
    def come(s,a,b,n,*more): s.copy(a,b,n,'come',*more)
    def go_out(s,a,b,n,*more): s.copy(a,b,n,'go',*more)
    def near(s,a):                                                   # weights in fast memory: there already, or brought in over the oldest
        if not s.fast: return a
        if a in s.held: return s.held[a][0]
        n=(s.size[a]+2047)//2048*2048; assert n<=s.ring*3//4,(s.name,'weights of %d bytes'%n); p=0 if s.rp+n>s.ring else s.rp
        s.held={k:v for k,v in s.held.items() if v[0]+v[1]<=s.r0+p or v[0]>=s.r0+p+n}; s.held[a]=(s.r0+p,n); s.rp=p+n; s.copy(a,s.r0+p,(s.size[a]+127)//128*128,'weights'); return s.r0+p
    def both(s,a,b):                                                 # bringing in the second can push out the first
        while True:
            x,y=s.near(a),s.near(b)
            if not s.fast or (a in s.held and b in s.held): return x,y
    def pk(s,key): v=peak(key); return v if s.part is None else v[s.part]
    # Every place that a kernel gets is in fast memory, or a small table or record that goes through the cache
    def check(s):
        if not s.fast: return
        far={}; inside=lambda a:s.v0<=a<s.v0+s.fast; blobs=dict((a,len(b)) for a,b in s.blob)
        for q,nm in zip(s.steps,s.names):
            args=q[2:6] if q[0]==1 else q[2:6]+[q[7]] if q[0]==8 else q[2:3] if q[0]==9 else []
            if q[0]==8: assert all(inside(a) for a in args if a),nm
            for a in args:
                if a and not inside(a): b=max((x for x in blobs if x<=a),default=None) if a not in blobs else a; far[nm]=max(far.get(nm,0),blobs[b])
        big={k:v for k,v in far.items() if v>8192}; print('    fast memory %.2f MB; in %.1f MB, out %.1f MB, weights %.1f MB; tables read through the cache, largest %d bytes %s'%((s.high/2**20,)+tuple(s.moved[k]/2**20 for k in('come','go','weights'))+(max(far.values(),default=0),big or '')))
    def number(s,kind,n,a,b=0,c=0,d=0,name=None): s.code.setdefault(n,None); s.steps.append([kind,n,a,b,c,d,0,0]); s.names.append(name or n)
    def k(s,n,*r,name=None): s.code.setdefault(n,None); s.steps.append([1,n]+list(r)+[0]*(6-len(r))); s.names.append(name or n)
    # A tensor's tiles in parts for the vector threads: no more than PARTS, each worth at least about LEAST packets
    def parts(s,n,per):
        k=max(1,min(PARTS,n,round(n*per/LEAST))) if s.fast else 1; e=[n*i//k for i in range(k+1)]; return [(a,b-a) for a,b in zip(e,e[1:])]
    def share(s,n,x,y,r,to,count,name): s.code.setdefault(n,None); s.steps.append([10,n,x,y,r,to,count,0]); s.names.append(name)     # r4 says how many tiles
    def small(s,b,k=0):                                              # a record that never changes once; k: another of the same, for kernels that write into theirs
        if ('small',b,k) not in s.memo: s.memo['small',b,k]=s.data(b)
        return s.memo['small',b,k]
    def pairs_of(s):                                                 # multiplies of the matrix unit: 32 rows, 32 inputs, 64 outputs, bytes by bytes
        t=0
        for q in s.steps:
            if q[0]==8: ib,g,h,_,kind,*r=Net.specs[q[1]].split(':'); t+=q[6]*int(ib)*int(g)*2*(int(r[0])*int(r[1]) if kind=='image' else int(r[0]))
        return t
    def go(s,tag=None):
        if os.environ.get('DRY'): open(DIR+'pairs-'+s.name,'w').write(str(s.pairs_of())); print(s.name,s.pairs_of(),'memory %.0f MB'%(s.top/2**20)); sys.exit()
        want=[(n,Net.specs[n]) for n in s.code if n in Net.specs and not os.path.exists(K+n+'.packed.bin')]
        if want:
            f=WORK+'specs-%d.txt'%os.getpid(); open(f,'w').write('\n'.join(n+':'+v for n,v in want)); o=emit('-Specs',os.path.abspath(f)); os.remove(f)
            assert all(os.path.exists(K+n+'.packed.bin') for n,_ in want),o
        for n in s.code: s.code[n]=open(K+n+'.packed.bin','rb').read()
        s.check(); s.run(tag=tag or 'net-'+s.name); return s
    def bytes(s,a,n): return s.ans[a-s.lo:a-s.lo+n]
    # ---- tensors: tiles * blocks * 2,048 bytes with blank room around, for the matrix unit's reads past the ends
    def tensor(s,tiles,blocks,before=1,after=1,data=None):
        if s.fast:
            assert data is None; a=s.vroom((before+tiles+after)*blocks*2048)+before*blocks*2048
            if before: s.fill(a-before*blocks*2048,before*blocks,2048)
            if after: s.fill(a+tiles*blocks*2048,after*blocks,2048)
            return a
        return s.far(tiles,blocks,before,after,data)
    def result(s,tiles,blocks): return s.far(tiles,blocks)           # what a later layer reads (program.py keeps it)
    def far(s,tiles,blocks,before=0,after=0,data=None):              # in ordinary memory
        if data is None: s.blob.append((s.room(before*blocks*2048,2048),b'\0\x80'*(before*blocks*1024))); a=s.room(tiles*blocks*2048); s.blob.append((s.room(after*blocks*2048),b'\0\x80'*(after*blocks*1024))); return a
        assert len(data)==tiles*blocks*2048,(len(data),tiles,blocks); return s.data(b'\0\x80'*(before*blocks*1024)+data+b'\0\x80'*(after*blocks*1024),2048)+before*blocks*2048
    def fill(s,a,tiles,stride,v=0): s.k('fill',a,s.data(((np.broadcast_to(np.asarray(v),(32,)).astype('i8')+32768)*65537).astype('<u4').tobytes()),s.data(I(tiles,stride)),name='fill')
    # Rows from R on back to zero in each of L lines of h tiles
    def blank(s,a,R,h,blocks,L=1):
        e=(R+1)//2*2; t=e//32; st=blocks*2048
        if e%32: s.k('blanklines',a+t*st,0,s.data(I(L,h*st,blocks,e%32)),name='blank rows'); t+=1
        if t<h and L==1: s.fill(a+t*st,(h-t)*blocks,2048)
        if R%2: assert L==1; s.number(9,'blankodd',a+(R//32)*st+(R%32//2)*128,blocks,name='blank rows')
    # ---- matrix steps. x: address of the first row under tap 0's place, contiguous tiles of Ib blocks; w: taps, in, out; y: address, or one (address, bytes a tile) for each block
    # With sx or sy of more than one row, one for each line of h tiles: every line gets weights and tables of its own, shared where they are the same.
    def fourthfits(s,q,e): v=q-256*np.floor((q+128)/256); return np.maximum(4.5*73.9*np.sqrt((v*v).sum((0,1))),128*abs(v.sum((0,1))))<32000*2.0**(e+8)     # whether the low bytes' product may be added, for each output (PSC's FourthFits)
    def scaled(s,w,a,c,name=''): m=w*(a/c); big=abs(m).max((0,1))*65536; e=np.floor(np.log2(32639/np.where(big==0,1e-9,big))).clip(-6,7).astype('i8'); q=np.round(m*65536*2.0**e); assert abs(q).max()<=32640,(name,abs(q).max()); return q,e
    def mixed(s,w,sx,sy):                                            # the answer has to be the same for a whole layer and for its pieces, so every 64 outputs decide for themselves
        O=w.shape[2]; wk=hash(w.tobytes()); L=max(len(sx) if sx.ndim else 1,sy.shape[0] if sy.ndim==2 else 1)
        for l in range(L):
            a=(sx[l] if sx.ndim==1 else sx[l][:,None,None]) if sx.ndim else sx; c=np.broadcast_to(sy[l] if sy.ndim==2 else sy,(O,)); key=('mixed',wk,np.asarray(a).tobytes(),c.tobytes())
            if key not in s.memo: f=s.fourthfits(*s.scaled(w,a,c)); g=[f[i:i+64].all() for i in range(0,O,64)]; s.memo[key]=len(set(g))>1
            if s.memo[key]: return True
        return False
    def conv(s,x,Ib,y,tiles,w,b,sx,sy,shape,name,calls=None):
        Kt,J,O=w.shape; Ob=up(O); G=-(-Ob//2); sx,sy=np.asarray(sx,'f8'),np.asarray(sy,'f8')
        if G>1 and (s.fast and 2*Kt*up(J)*32*G*64>s.ring//2 or s.mixed(w,sx,sy)):         # too many weights to hold, or low bytes that fit for some outputs only: 64 outputs at a time
            if isinstance(y,int): y=[(y+o*2048,Ob*2048) for o in range(Ob)]
            L=max(len(sx) if sx.ndim else 1,sy.shape[0] if sy.ndim==2 else 1); calls=calls or (None if L==1 else [(l*(tiles//L)*Ib*2048,l*(tiles//L)*Ob*2048) for l in range(L)])     # a line lies as far on as all outputs take
            for g in range(G): q=slice(64*g,min(64*g+64,O)); s.conv(x,Ib,y[2*g:2*g+2],tiles,w[:,:,q],b[q],sx,sy[...,q] if sy.ndim and sy.shape[-1]==O and O>1 else sy,shape,name,calls)
            return
        pad=lambda v,z: np.r_[v,np.full(G*64-O,z)]; L=max(len(sx) if sx.ndim else 1,sy.shape[0] if sy.ndim==2 else 1); wk=hash(w.tobytes()+np.asarray(b,'f8').tobytes())
        for l in range(L):
            a=(sx[l] if sx.ndim==1 else sx[l][:,None,None]) if sx.ndim else sx; c=np.broadcast_to(sy[l] if sy.ndim==2 else sy,(O,)); key=(wk,np.asarray(a).tobytes(),c.tobytes())
            if key not in s.memo:
                q,e=s.scaled(w,a,c,name); k=(q.shape,q.astype('i2').tobytes())
                if k not in s.memo: wb,sw,sv=panels(q.astype('i4')); s.memo[k]=(s.data(wb,2048),sw,sv); s.size[s.memo[k][0]]=len(wb)
                wa,sw,sv=s.memo[k]; tb=tables(sw,sv,pad(e,0),pad(b/c,0.)); fits=bool(s.fourthfits(q,e).all())
                if tb not in s.memo: s.memo[tb]=s.data(tb,256); s.size[s.memo[tb]]=len(tb)
                s.memo[key]=(wa,s.memo[tb],fits)
            wa,ta,s.fourth=s.memo[key]; s.fits[s.fourth]=s.fits.get(s.fourth,0)+1
            if L==1: s.apply(x,Ib,y,tiles,wa,ta,shape,Ob,name,calls)
            else: h=tiles//L; s.apply(x,Ib,y,h,wa,ta,shape,Ob,name,[calls[l]] if calls else [(l*h*Ib*2048,l*h*Ob*2048)])
    def inpage(s,x,c,T,shape):                                       # gives (first tile, tiles, where they are). The matrix unit names a tile and the next one, and both must lie in one page of
        if not s.fast: yield 0,c,x; return                           # fast memory. Where they don't, that output tile's input is copied to a place where they do, right before it is used
        r=reach(shape); at=0
        for i in range(c):
            if all((x-s.v0+(i+v)*T)//PAGE==(x-s.v0+(i+v+2)*T-1)//PAGE for v in r): continue
            if i>at: yield at,i-at,x+at*T
            n=(r[-1]-r[0]+2)*T; q=s.vp; y=s.vroom(n); s.vp=q; s.copy(x+(i+r[0])*T,y,n,'kept'); yield i,1,y-r[0]*T; at=i+1
        if c>at: yield at,c-at,x+at*T
    def apply(s,x,Ib,y,tiles,wa,ta,shape,Ob,name,calls=None,ratio=None):
        G=-(-Ob//2); half=1 if Ob==1 else 2; Oe=2*G; n='m%dx%dh%d_'%(Ib,G,half)+shape.replace(':','_')+('s%d'%(s.stride//2048) if s.fast else ''); Net.specs[n]='%d:%d:%d:%d:%s'%(Ib,G,half,s.stride,shape); wa,ta=s.both(wa,ta)
        if isinstance(y,int): y=[(y+o*2048,Ob*2048) for o in range(Ob)]
        N=s.stride//2048//Oe
        for dx,dy in calls or [(0,0)]:
            for t in range(0,tiles,N):
                c=min(N,tiles-t); s.turn(); s.code.setdefault(n,None); a=x+dx+t*Ib*2048
                for i,m,at in s.inpage(a,c,Ib*2048,shape): s.steps.append([8,n,at,at,wa,ta,m,s.planes+i*Oe*2048]); s.names.append('matrix: '+name)
                if Oe==Ob and all(y[o]==(y[0][0]+o*2048,Ob*2048) for o in range(Ob)) and ratio is None: s.join(c*Ob,2048,2048,s.planes,y[0][0]+dy+t*Ob*2048)
                else:
                    for o in range(Ob): s.join(c,Oe*2048,y[o][1],s.planes+o*2048,y[o][0]+dy+t*y[o][1],None if ratio is None else ratio[o])
    def matrix(s,x,Ib,tiles,wa,ta,name):                             # one group of 64 outputs, planes left as they are
        n='m%dx1h2_line_1_1_0'%Ib+('s%d'%(s.stride//2048) if s.fast else ''); Net.specs[n]='%d:1:2:%d:line:1:1:0'%(Ib,s.stride); s.turn(); s.code.setdefault(n,None); s.steps.append([8,n,x,x,wa,ta,tiles,s.planes]); s.names.append('matrix: '+name)
    def join(s,n,i,o,a,y,ratio=None):
        k=(n,i,o)
        if ratio is not None: s.k('joinscale',a,y,ratio,name='planes to 16 bits'); return
        for t,c in s.parts(n,130):
            k=(c,i,o)
            if k not in s.joins: s.joins[k]=s.data(I(c,s.stride,i,o))
            s.k('joinall' if s.fourth else 'join',a+t*i,y+t*o,s.joins[k],name='planes to 16 bits')
    def ratiorecord(s,n,i,o,r=None): return s.data(I(n,s.stride,i,o).ljust(128,b'\0')+(b'\0'*128 if r is None else np.full(32,round(r*32768)*65537,'<u4').tobytes())+bytes(128))
    # ---- norms. Numbers of x over every row (values of them) and all blocks, into gains and offsets
    def moments(s,x,tiles,blocks):
        p=[(a+i,min(240,c-i)) for a,c in s.parts(tiles,105*blocks) for i in range(0,c,240)]; n=len(p); m=s.data(bytes(n*blocks*512))
        for i,(a,c) in enumerate(p): s.number(5,'moments%d'%blocks,x+a*blocks*2048,m+i*blocks*512,c,name='mean and variance')
        return m,n*blocks
    ones=np.full(32,-1,'<i4').tobytes()
    def normconst(s,w,o,m,blocks):                                   # in blocks of 32, padded with zeros
        z=np.zeros((3,blocks*32)); top=[]
        for i,v in enumerate((w,o,m)): t=max(abs(v).max(),1e-30); top.append(t); z[i,:len(v)]=np.round(v/t*2**30)
        return s.data(z.reshape(3,blocks,32).transpose(1,0,2).astype('<i4').tobytes()),top
    def norm(s,mom,values,eps,con,blocks,gain,offset,step,shift,mask=None):
        r=s.data((struct.pack('<I2f4I3f',mom[1],1/values,eps,blocks,step,offset,(shift-gain)&0xffffffff,*con[1])).ljust(256,b'\0')+(mask or s.ones)); s.k('normnumbers' if mom[1] else 'normagain',mom[0],gain,r,con[0],name='norm numbers'); return r
    def applynorm(s,x,y,tiles,blocks,mom,values,eps,con,mask=None):  # y = x gain + offset
        r=s.data(I(tiles,blocks,0).ljust(128,b'\0')+bytes(512*blocks)); q=s.norm(mom,values,eps,con,blocks,r+128,256,512,r+8,mask); s.adds(x,x,r,y,tiles,blocks,'norm apply'); return q
    def adds(s,x,r,rec,y,tiles,B,name):
        p=s.parts(tiles,204*B)
        if len(p)==1: s.k('scaleadd',x,r,rec,y,name=name)
        else:
            for a,c in p: o=a*B*2048; s.share('partadd',x+o,r+o,rec,y+o,c,name)
    def glu(s,x,y,rec,tiles,B,name):
        p=s.parts(tiles,430*B)
        if len(p)==1: s.k('normglu%d'%B,x,y,rec,name=name)
        else:
            for a,c in p: s.share('partglu%d'%B,x+a*2*B*2048,y+a*B*2048,rec,0,c,name)
    def scaleadd(s,x,r,y,tiles,C,gx,gr,o=0.,name='add'):
        B=up(C); z=np.concatenate([np.broadcast_to(gx,(C,)),np.broadcast_to(gr,(C,))]).astype('f8'); o=np.broadcast_to(o,(C,)); k=min(14-int(np.ceil(np.log2(abs(z).max()*1.0001))),28-int(np.floor(np.log2(abs(o).max()+1e-9))),30); assert k>=1,k
        t=np.zeros((B,4,32),'<i4'); p=lambda v:np.r_[v,np.zeros(B*32-C)].reshape(B,32); t[:,0]=pairs(p(np.round(z[:C]*2.0**k))); t[:,1]=pairs(p(np.round(z[C:]*2.0**k))); t[:,2]=np.round(p(o)*2.0**k+2**(k-1)); s.adds(x,r,s.data(I(tiles,B,k).ljust(128,b'\0')+t.tobytes()),y,tiles,B,name)
    def gelu(s,x,blocks,e,y=None):                                   # x in steps of 2^(e-11), y of 2^(e-12)
        if ('gelu',e) not in s.joins: s.joins['gelu',e]=open(K+'gelu.bin','rb').read()
        for a,c in s.parts(blocks,232): s.k('geluscaled',x+a*2048,(y or x)+a*2048,s.small(I(c,max(e,0),max(-e,0),8191>>e if e>=0 else min(32767,(8192<<-e)-1)).ljust(128,b'\0')+s.joins['gelu',e]),name='GELU')
    def gelulines(s,x,L,blocks,e):                                    # neighbours with the same step go together
        l=0
        while l<L:
            m=l
            while m<L and e[m]==e[l]: m+=1
            s.gelu(x+l*blocks*2048,(m-l)*blocks,int(e[l])); l=m
    def glurecord(s,tiles,B,e,gains=None):
        t=np.zeros((B,4,32),'<i4')
        if gains is not None: t[:,0]=t[:,2]=pairs(np.full(32,16384)); t[:,1]=8192; t[:,3]=8192>>gains
        return s.data(I(tiles,14 if gains is not None else 0,14-gains if gains is not None else 0,15-e,1<<(14-e)).ljust(128,b'\0')+open(K+'sigmoid.bin','rb').read()+t.tobytes())
    # ---- Demucs' parts. L lines of h tiles, R rows used in each
    def dconv(s,z,C,L,h,R,name,step,after,edge=1):                          # z in steps of step, after: the steps after each residual layer, all for each line. A tensor is written anew where they change
        B=up(C); tl=L*h; hc=C//8; hb=up(hc); by=L>1 or s.part is not None; cl=lambda n: s.pk(n) if by else np.array([cal(n)])
        wide_as=lambda v: np.array(np.broadcast_to(v,(L,)),'f8'); step=wide_as(step); after=[wide_as(v) for v in after]
        for i in 0,1:
            q=name+'.dconv.layers.%d.'%i; e=0; x,sx,sy=z,step,after[i]; y=x if (sx==sy).all() else s.tensor(tl,B,edge if s.fast else h,edge if s.fast else h)
            while HI*max(cal(q+'1.out')/16,cal(q+'2.out')/8)>2**e: e+=1
            sn=HI*cl(q+'0.out')/32767; sn=np.maximum(np.exp2(np.ceil(np.log2(sn))),finest(step,W(q+'0.weight'))) if by else sn; sw=HI*cal(q+'3.out')/32767; sg=2.0**(e-12); si=2.0**(e-11); d=i+1; p=s.vp if s.fast else 0; nar=s.tensor(tl,hb,0,0); wide=s.tensor(tl,2*B,0,0)
            s.conv(x,B,nar,tl,W(q+'0.weight').transpose(2,1,0),W(q+'0.bias'),sx if L>1 else sx[0],sn[:,None] if L>1 else sn[0],'line:3:%d:0'%d,'conv, kernel 3'); s.blank(nar,R,h,hb,L); con=s.normconst(W(q+'1.weight')/si,W(q+'1.bias')/si,W(q+'1.weight')/si,hb)
            for l in range(L): a=nar+l*h*hb*2048; s.applynorm(a,a,h,hb,s.moments(a,h,hb),R*hc,1e-5/sn[l]**2,con)
            s.gelu(nar,tl*hb,e)
            w=W(q+'3.weight')[:,:,0].T; w2=np.zeros((1,hc,2*B*32)); b=np.zeros(2*B*32); w2[0,:,:C]=w[:,:C]; w2[0,:,B*32:B*32+C]=w[:,C:]; b[:C]=W(q+'3.bias')[:C]; b[B*32:B*32+C]=W(q+'3.bias')[C:]
            s.conv(nar,hb,wide,tl,w2,b,sg,sw,'line:1:1:0','conv, kernel 1'); s.blank(wide,R,h,2*B,L)
            if y!=x:
                for l in range(L): s.scaleadd(x+l*h*B*2048,x+l*h*B*2048,y+l*h*B*2048,h,C,sx[l]/sy[l],0.,name='steps')
            z,step=y,sy; ls=W(q+'6.scale'); top=(cal(q+'5.each')[:C]*abs(ls)).max(); w,o=W(q+'4.weight'),W(q+'4.bias'); g=s.normconst(w[C:]*4096,o[C:]*4096,w[C:]*4096,B); vs={}
            for l in range(L):
                ev=int(np.clip(np.ceil(np.log2(HI*top/(32767*sy[l]))),0,8)); t=sy[l]*2**ev
                if t not in vs: vs[t]=s.normconst(w[:C]*ls/t,o[:C]*ls/t,w[:C]*ls/t,B)
                a=wide+l*h*2*B*2048; m=s.moments(a,h,2*B); r=s.glurecord(h,B,ev); s.norm(m,R*2*C,1e-5/sw**2,vs[t],B,r+384,128,512,r+4); s.norm(m,R*2*C,1e-5/sw**2,g,B,r+640,128,512,r+8); s.glu(a,y+l*h*B*2048,r,h,B,'norm, GLU, scale, add')
            s.blank(y,R,h if L>1 or by else tl,B,L)                    # the offsets land in the rows past the end too, and the next convolution would read them
            if s.fast: s.vp=p
        return z,step
    def rewrite(s,x,y,C,tl,w,b,sx,sy,shape,name,each,key=None,widest=None):               # convolution to twice the channels, then GLU into y; steps for each line where sx or sy has them
        B=up(C); wide=s.tensor(tl,2*B,0,0); gx=0; sx=np.asarray(sx,'f8'); sy=np.asarray(sy,'f8'); L=max(len(sx) if sx.ndim else 1,sy.size); v=np.broadcast_to(sy,(L,))
        wide_as=s.pk(key) if key else np.full(L,each[:C].max())     # the value half, each line's largest
        ev=np.clip(np.ceil(np.log2(np.maximum(HI*wide_as/32767,finest(sx.reshape(L,-1).max(1) if sx.ndim else sx,w[:,:,:C]))/v)),0,12).astype(int)
        while abs(w[:,:,C:]*(widest or sx.max())*4096).max()>31*2**gx: gx+=1
        w2=np.zeros(w.shape[:2]+(2*B*32,)); b2=np.zeros(2*B*32); w2[:,:,:C]=w[:,:,:C]; w2[:,:,B*32:B*32+C]=w[:,:,C:]; b2[:C]=b[:C]; b2[B*32:B*32+C]=b[C:]
        st=np.concatenate([np.repeat((v*2.0**ev)[:,None],B*32,1),np.full((L,B*32),2.0**(gx-12))],1); same=(ev==ev[0]).all()
        s.conv(x,B,wide,tl,w2,b2,sx if sx.ndim==2 else np.broadcast_to(sx,(L,)) if L>1 else sx,st if L>1 else st[0],shape,name); h=tl//L
        s.dbg=(wide,st,ev,gx); os.environ.get('DBG') and s.want(wide,tl*2*B*2048)
        for l in range(1 if same else L): n_=tl if same else h; s.glu(wide+l*h*2*B*2048,y+l*h*B*2048,s.glurecord(n_,B,int(ev[l]),gx),n_,B,'GLU')
    def report(s):
        t={}
        for n,c in zip(s.names,s.cnt.astype('i8')): v=t.setdefault(n.split(':')[0] if n.startswith('matrix') else n,[0,0]); v[0]+=c[0]*(not n.startswith('matrix')); v[1]+=1
        return t
# How many vector threads share a long call, and the packets that a part of one should have at least
PARTS=int(os.environ.get('PARTS','4')); LEAST=int(os.environ.get('LEAST','2000'))
PASSAGE=os.environ.get('PASSAGE','passage'); SONG=WORK+PASSAGE+'.npy'; REF=WORK+PASSAGE+'-stems.npy'
# Lines in groups of n share a step: a product that reads several lines mostly finds one step in them.
grouped=lambda v,n:np.repeat(np.asarray(v).reshape(-1,n).max(1),n)
pow2=lambda v:np.exp2(np.ceil(np.log2(HI*v/32768)))
finest=lambda sx,w:np.exp2(np.ceil(np.log2(np.asarray(sx)*abs(w).max()/31)))                     # no finer steps than the matrix step can make from x's
STEPS=pickle.load(open(WORK+'steps.pkl','rb')) if os.path.exists(WORK+'steps.pkl') else {}      # each line's largest value over many passages, with some room (steps.py)
def peak(k): return STEPS[k]*1.02/HI
# Steps (powers of two) of the values after GELU, between and after the residual layers, for each line. Neighbours less than 8 apart become one tensor.
def residual_steps(n,L,pre='.conv.out',start='.dconv.in'):
    top=lambda m: peak(n+m) if L>1 else np.array([cal(n+m)]); f=lambda v: np.exp2(np.ceil(np.log2(HI*v/32768)))
    z,m,o=[f(top(v)) for v in(start,'.dconv.layers.1.0.in','.dconv.out')]; a=[np.maximum(z,f(top(pre)/2) if pre else 0),np.maximum(m,z),np.maximum(o,m)]     # what a layer adds can take away most of what was there, and both must fit
    near=lambda x,y:max((x/y).max(),(y/x).max())<8
    if near(a[1],a[2]): a[1]=a[2]=np.maximum(a[1],a[2])
    if near(a[0],a[1]): a[0]=np.maximum(a[0],a[1]); a[2]=np.maximum(a[0],a[1]) if (a[1]==a[2]).all() else a[2]; a[1]=a[0]
    return a,(np.log2(a[0])+12).astype(int)
# The inverse FFT's input, 32 bits with 8 times room. It sums 2,049 bins, and a frame's samples come out 64 times as large as they will be: a drum's click fills far more than any bin.
def spectrum_step(): return max(1.4*cal('zout'),64*cal('ispec'))/2**28
def scale_of(*names,more=0): return HI*max([cal(n) for n in names]+[more])/32767
# ---- between layers: name -> (bytes of the tiles, tiles, blocks, step)
DIR=os.environ.get('RUN',WORK+'run')+'/'
def save(n,b,tiles,blocks,step): os.makedirs(DIR,exist_ok=True); pickle.dump((b,tiles,blocks,step),open(DIR+n+'.pkl','wb'))
def load(n): return pickle.load(open(DIR+n+'.pkl','rb'))
def lines(b,L,blocks,C): return uncrouton(b,L*H*32,blocks*32).reshape(L,H*32,blocks*32)[:,:T,:C]                      # line, frame, channel
def finish(s,t0):
    r=s.report(); pickle.dump((r,s.moved,s.high,s.pairs_of()) if s.fast else r,open(DIR+('pieces-' if s.fast else 'count-')+s.name+'.pkl','wb')); print('    %.0f s, %.2f M vector packets, %d matrix calls'%(s.sec,sum(v[0] for v in r.values())/1e6,r.get('matrix',[0,0])[1]),flush=True)
