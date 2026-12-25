# A memory image, a list of steps over it, and QEMU to run them (runner.c). Net in net.py builds on Prog.
import numpy as np,subprocess,os,struct,time
WORK=os.environ.get('DEMUCS_WORK',os.path.join(os.path.dirname(os.path.abspath(__file__)),'work'))+'/'; K=os.environ.get('KERNELS',WORK+'kernels/'); HI=1.25          # everything that is made goes under WORK; a step leaves a quarter of room
def crouton(q):                                   # rows, channels int16 -> tiles of biased u16
    R,C=q.shape; T=-(-R//32); B=-(-C//32); z=np.zeros((T*32,B*32),'i4'); z[:R,:C]=q
    return (z+32768).astype('<u2').reshape(T,16,2,B,32).transpose(0,3,1,4,2).copy()     # tile, block, pair, ch, parity
def uncrouton(b,R,C):
    B=-(-C//32); return np.frombuffer(b,'<u2').reshape(-1,B,16,32,2).transpose(0,2,4,1,3).reshape(-1,B*32)[:R,:C].astype('i4')-32768
def tiles(R): return -(-R//32)
ZERO=np.full(1,32768,'<u2').tobytes()
def lanes(q,n=32): z=np.zeros(n,'<i4'); q=np.asarray(q); z[:len(q)]=q; return z.tobytes()
def f32(*x): return struct.pack('<%df'%len(x),*x)
HOST=os.environ.get('HOST',WORK+'hmx_host')
def qemu(img,exe,tag):                                               # the memory image through the runner; with hmx_host the matrix unit's sums are done outside QEMU
    size=len(img)
    if not os.path.exists(HOST) or HOST=='none':
        f=WORK+os.path.basename(tag)+'.img'; open(f,'wb').write(img); return subprocess.run(['qemu-hexagon','-cpu','v73',exe,f,str(size)],capture_output=True)
    f='/dev/shm/%d-%s.mem'%(os.getpid(),os.path.basename(tag)); h=None
    try:
        with open(f,'wb') as o: o.write(img); o.truncate(size+65536)
        h=subprocess.Popen([HOST,f,str(size)]); return subprocess.run(['qemu-hexagon','-cpu','v73',exe,f,str(size),'shared'],capture_output=True)
    finally:
        if h: h.kill(); h.wait()
        os.remove(f)
class Prog:
    def __init__(s): s.m=bytearray(128); s.steps=[]; s.names=[]; s.code={}; s.keep=[]; s.top=128; s.blob=[]
    def room(s,n,al=128): s.top=(s.top+al-1)//al*al; a=s.top; s.top+=n; return a
    def data(s,b,al=128): b=bytes(b); a=s.room(len(b),al); s.blob.append((a,b)); return a
    def tensor(s,R,C): return s.room(tiles(R)*-(-C//32)*2048)
    def kernel(s,n,*r,name=None,raw=0): s.code.setdefault(n,open(K+n+'.packed.bin','rb').read()); s.steps.append([5 if raw else 1,n]+list(r)+[0]*(6-len(r))); s.names.append(name or n)
    def other(s,kind,words,name): s.steps.append([kind,s.data(struct.pack('<%dI'%len(words),*words))]+[0]*6); s.names.append(name)
    def want(s,a,n): s.keep.append((a,n))
    def run(s,exe=WORK+'runner',tag='p'):
        tag+=os.environ.get('TAG','')
        s.top=(s.top+65535)//65536*65536; base=s.top; at={}
        for n,b in s.code.items(): at[n]=s.top; s.blob.append((s.top,b)); s.top+=(len(b)+127)//128*128
        stub=s.top=(s.top+127)//128*128; s.top+=1<<19; end=s.top; st=b''.join(struct.pack('<8I',q[0],at[q[1]] if q[0] in(1,5,8,9,10) else q[1],*q[2:]) for q in s.steps); p=s.data(st,65536)
        # answers side by side: the runner writes one range, so ask for the whole span
        lo=min(a for a,_ in s.keep); hi=max(a+n for a,n in s.keep); size=s.top+4096
        img=bytearray(size)
        if getattr(s,'fast',None): img[s.v0:s.v0+s.fast]=np.random.default_rng(1).integers(0,256,s.fast,'u1').tobytes()     # nothing may count on what fast memory held before
        for a,b in s.blob: img[a:a+len(b)]=b
        img[:32]=struct.pack('<8I',len(s.steps),p,lo,hi-lo,base,(end-base+65535)//65536*65536,stub,s.v0 if getattr(s,'fast',None) else 0)
        t=time.time(); o=qemu(img,exe,tag); s.sec=time.time()-t
        assert o.returncode==0,(o.returncode,o.stderr[-300:]); n=len(s.steps); s.cnt=np.frombuffer(o.stdout[:12*n],'<u4').reshape(n,3); s.ans=o.stdout[12*n:]; s.lo=lo
        assert len(s.ans)==hi-lo; return s
    def get(s,a,R,C): return uncrouton(s.ans[a-s.lo:a-s.lo+tiles(R)*-(-C//32)*2048],R,C)
def pairs(z): z=np.asarray(z).astype('i8'); return ((z&0xffff)*65537).astype('<u4').view('<i4')
def fix(g,o,low=0,top=15):                               # one shift: gains fill 16 bits, offsets (with half a unit) stay inside 2^29
    k=min(14-int(np.floor(np.log2(abs(g).max()*1.0001))),28-int(np.floor(np.log2(abs(o).max()+1e-9))),30); assert k>=1
    return np.round(g*2.0**k).astype('i8').clip(-32768,32767),np.round(o*2.0**k+2**(k-1)).astype('i8'),k
def block(z,B): return np.concatenate([z,np.zeros(B*32-len(z),z.dtype)]).reshape(B,32)
