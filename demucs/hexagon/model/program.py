# The whole model as one program: every layer of pieces.py after the other, from 16-bit sound to six 16-bit stems, in one list of steps over four memories:
#   0 what is given and only copied (weights, tables, the sound)   1 room for tensors, places used again   2 the phone's 8 MB of fast memory
#   3 records: small tables that kernels read and write themselves, through the cache
# On the phone 0 and 1 are only ever touched by its DMA, which goes round the cache, and 3 never is. build() checks that.
# python program.py build    leaves run/program.pkl     python program.py emulate    runs it in QEMU and compares with run/stems.npy
import net,pieces
from net import *
SPACE=1<<40; VT=1<<62; ALL=[]
class Tok:                                                           # stands for a tensor that an earlier layer left
    def __init__(t,n): t.n=n
    def __getitem__(t,_): return t
    def __add__(t,_): return t
class Whole(Net):
    def __init__(s):
        Net.__init__(s,'whole'); s.whole=True; s.fast=pieces.FAST; s.kept={}; s.life=[]; s.blob=[]; s.top=128; s.v0=VT; s.layers=[]; s.made=[]
    def room(s,n,al=128):
        if not hasattr(s,'life'): return 0                           # before this class is set up
        s.life.append([n,len(s.steps),None]); return len(s.life)*SPACE
    def data(s,b,al=128):
        b=bytes(b)
        if len(b)>=512 and not any(b): a=s.room(len(b)); s.number(9,'zeros',a,len(b)//128,name='fill'); return a      # sums start at nothing each time
        s.top=(s.top+al-1)//al*al; a=s.top; s.top+=len(b); s.blob.append((a,b)); return a
    def far(s,tiles,blocks,before=0,after=0,data=None):
        if isinstance(data,Tok): s.reads.add(data.n); return s.kept[data.n]
        if data is not None: return s.data(b'\0\x80'*(before*blocks*1024)+data+b'\0\x80'*(after*blocks*1024),2048)+before*blocks*2048
        a=s.room((before+tiles+after)*blocks*2048); both=[(a,before*blocks*2048),(a+(before+tiles)*blocks*2048,after*blocks*2048)]; most=max(n for _,n in both)
        if most:                                                     # blank rows are made in fast memory, where there is room just now, and copied out
            b=(s.vp+2047)//2048*2048; m=min(most,1<<19,s.v0+s.fast-b)//2048*2048; assert m>0; s.fill(b,m//2048,2048)
            for t,n in both:
                for o in range(0,n,m): s.copy(b,t+o,min(m,n-o),'go')
        return a+before*blocks*2048
    def result(s,tiles,blocks): return s.far(tiles,blocks,33,55)     # with blank lines around, as much as any reader looks at
    def copy(s,a,b,n,way,times=1,da=0,db=0): assert n%128==0 and da%128==0 and db%128==0 and times<=net.CHAIN; s.steps.append([6,None,a,b,n,times,da,db]); s.names.append({'come':'copy in','go':'copy out','weights':'weights in','kept':'line carried on'}[way]); s.moved[way]+=n*times
    def enter(s,name,ring,hold,sets): s.name=name; s.reads=set(); s.first=len(s.life); s.layers.append((name,len(s.steps))); s.layout(ring,hold,min(sets,getattr(s,'most',4))); s.part=None; return s
    def leave(s):
        end=len(s.steps); keep={v//SPACE-1 for v in s.kept.values() if not isinstance(v,tuple) and SPACE<=v<VT}
        for i in range(s.first,len(s.life)):
            if i not in keep: s.life[i][2]=end
        for n in s.reads: s.life[s.kept[n]//SPACE-1][2]=end
        print('%-26s %7d steps, given %.1f MB'%(s.name,end,s.top/2**20),flush=True)
def place(life,end):                                                 # largest first, each at the lowest place that is free for all of its life
    done=[]; at=[0]*len(life); top=0
    for i in sorted(range(len(life)),key=lambda i:-life[i][0]):
        n,a,b=life[i]; b=end if b is None else b; n=(n+2047)//2048*2048 if n>4096 else (n+127)//128*128; y=0
        for p,q,_ in sorted((p,q,0) for p,q,c,d in done if c<b and a<d):
            if y+n<=p: break
            y=max(y,q)
            if n>4096: y=(y+2047)//2048*2048
        done.append((y,y+n,a,b)); at[i]=y; top=max(top,y+n)
    return at,(top+65535)//65536*65536
def crossing(steps,layers,specs,page=PAGE):                          # matrix steps that name two tiles in different pages of fast memory, by layer: on the phone each is a crash
    ends=[a for _,a in layers]+[1<<60]; l=0; bad={}
    for k,(kind,n,a) in enumerate(steps):
        if kind!=8: continue
        while k>=ends[l+1]: l+=1
        assert a[0][0]==2 and a[1]==a[0]; f=specs[n].split(':'); T=int(f[0])*2048
        for t in net.reach(':'.join(f[4:])):
            lo=a[0][1]+t*T; assert lo>=0; edge=(lo//page+1)*page
            if edge<lo+(a[4]+1)*T: bad[layers[l][0]]=bad.get(layers[l][0],0)+1; break
    return bad
def build():
    s=Whole(); pieces.begin=lambda name,fast,ring=0,hold=64,sets=4: s.enter(name,ring,hold,sets)
    def load(n): _,t,b,step=net.load(n); return Tok(n),t,b,step
    pieces.load=load; P=pieces; todo=[(P.front,())]+[x for k in range(4) for x in((P.enc_time,(k,)),(P.enc_freq,(k,[16,4,2,1][k])))]+[(P.turn,('f',)),(P.turn,('t',))]+[(P.layer,(k,w)) for k in range(5) for w in 'ft']+[(P.back,())]+[x for k in range(4) for x in((P.dec_time,(k,)),(P.dec_freq,(k,[1,2,4,8][k])))]
    for f,a in todo:                                                 # as many sets of byte planes as fit
        n=len(s.steps),len(s.names),len(s.life),len(s.layers),dict(s.kept),dict(s.moved),s.high,len(s.made)
        for sets,s.pair,s.keep_in in[(q,r,m) for q,r in((4,2),(4,1),(3,1),(2,1),(1,1)) for m in(0,1<<18,1<<20)]:
            s.most=sets
            try:
                f(*a); bad=crossing([(q[0],q[1],[(2,v-VT) for v in q[2:4]]+q[4:]) for q in s.steps[n[0]:] if q[0]==8],s.layers[-1:],Net.specs); assert not bad,bad; break
            except AssertionError as x:
                if (sets,s.keep_in)==(1,1<<20): raise
                del s.steps[n[0]:],s.names[n[1]:],s.life[n[2]:],s.layers[n[3]:]; s.kept,s.moved,s.high=dict(n[4]),dict(n[5]),n[6]; del s.made[n[7]:]; last=x
        print('    %d sets of planes%s'%(sets,', tensors of two heads' if s.pair>1 and s.layers[-1][0][:2]=='ct' else '')+(', small tensors kept within a page' if s.keep_in else ''))
    P.sound(); s.reads=set(); s.leave()
    want=[(n,Net.specs[n]) for n in s.code if n in Net.specs and not os.path.exists(K+n+'.packed.bin')]
    if want: open(WORK+'specs-p.txt','w').write('\n'.join(n+':'+v for n,v in want)); print(emit('-Specs',WORK+'specs-p.txt')[-300:])
    pcm,n,Sa=s.kept['pcm']; PLACES={10:(0,1,2,3),1:(0,1,2,3),5:(0,1),6:(0,1),8:(0,1,2,3,5),9:(0,)}
    # Who touches what: copies, or kernels
    starts=np.array([a for a,_ in s.blob]); touched={}
    for q in s.steps:
        for i in PLACES[q[0]]:
            v=q[2+i]
            if v and v<VT: touched.setdefault(('room',v//SPACE-1) if v>=SPACE else ('given',int(np.searchsorted(starts,v,'right'))-1),set()).add(q[0]==6)
    both=[k for k,v in touched.items() if len(v)>1]; assert not both,(len(both),[(k,s.life[k[1]] if k[0]=='room' else len(s.blob[k[1]][1])) for k in both[:8]])
    small=[i for i in range(len(s.life)) if touched.get(('room',i))=={False}]; first=pcm//SPACE-1; ahead=(n+4095)//4096*4096; large=[i for i in range(len(s.life)) if i not in set(small) and i!=first]; put={first:0}; sizes=[]
    given=bytearray(128); record=bytearray(128); home={}
    for i,(a,b) in enumerate(s.blob):
        kind=touched.get(('given',i),{False}); to=given if kind=={True} else record; al=2048 if kind=={True} else 128; to.extend(bytes(-len(to)%al)); home[i]=(0 if kind=={True} else 3,len(to)); to.extend(b)
    record.extend(bytes(-len(record)%2048)); given.extend(bytes(-len(given)%2048))
    for group in large,small:
        at,room=place([s.life[i] for i in group],len(s.steps)); sizes.append(room); at=[a+(ahead if group is large else 0) for a in at]; put.update({g:a for g,a in zip(group,at)})     # the answer comes first
    def where(a):
        if a==0: return None
        if a>=VT: return 2,a-VT
        if a>=SPACE: i=a//SPACE-1; return (3,len(record)+put[i]+a%SPACE) if i in tiny else (1,put[i]+a%SPACE)
        i=int(np.searchsorted(starts,a,'right'))-1; return home[i][0],home[i][1]+a-s.blob[i][0]
    tiny=set(small); steps=[]
    for q in s.steps: steps.append((q[0],q[1],[where(v) if i in PLACES[q[0]] else int(v) for i,v in enumerate(q[2:8])]))
    bad=crossing(steps,s.layers,Net.specs); assert not bad,('matrix steps across a page',bad)
    print('%d steps, %d kernels, given %.1f MB, records %.1f MB and room for %.2f MB more, room for tensors %.1f MB, fast %.2f MB'%(len(steps),len(s.code),len(given)/2**20,len(record)/2**20,sizes[1]/2**20,(sizes[0]+ahead)/2**20,s.high/2**20))
    pickle.dump(dict(steps=steps,names=s.names,given=bytes(given),record=bytes(record),more=sizes[1],room=sizes[0]+ahead,fast=s.fast,high=s.high,pcm=where(pcm),bytes=n,step=Sa,layers=s.layers,specs=dict(Net.specs),moved=s.moved,made=[(l,k,where(a),n,s.life[a//SPACE-1][2]) for l,k,a,n in s.made]),open(DIR+'program.pkl','wb'),protocol=4)
def emulate(upto=None,since=0):                                              # upto: only so many layers, and what the last of them made, compared with run/
    p=pickle.load(open(DIR+'program.pkl','rb')); name=os.environ.get('IMG','whole')
    if os.environ.get('SOUND'):                                      # another passage in the same program (song.py): (place, bytes) of each copy of the sound
        g=bytearray(p['given']); [g.__setitem__(slice(a,a+len(b)),b) for a,b in pickle.load(open(os.environ['SOUND'],'rb'))]; p['given']=bytes(g)
    if upto: cut=([a for _,a in p['layers']]+[len(p['steps'])])[upto]; first=p['layers'][since][1]; p['steps']=p['steps'][first:cut]; ready=[(a_,net.load(k_)[0]) for l_,k_,a_,n_,e_ in p['made'] if l_<=since and (e_ is None or e_>first)] if since else []; mine=[v for v in p['made'] if v[0]==upto]; lo=min(v[2][1] for v in mine); p['pcm']=(1,lo); p['bytes']=max(v[2][1]+v[3] for v in mine)-lo
    if os.environ.get('MIX'):                                        # the steps in another order that parallel.py's waits allow: 'last' takes the latest that may start, a number picks at random
        import parallel,heapq,random; g=parallel.graph(p); wait=[len(x) for x in g]; after=[[] for _ in g]; R=random.Random(os.environ['MIX']); key=(lambda i:-i) if os.environ['MIX']=='last' else (lambda i:R.random()); heap=[]; o=[]
        for i,x in enumerate(g): [after[j].append(i) for j in x]
        [heapq.heappush(heap,(key(i),i)) for i,w in enumerate(wait) if not w]
        while heap:
            _,i=heapq.heappop(heap); o.append(i)
            for j in after[i]:
                wait[j]-=1
                if not wait[j]: heapq.heappush(heap,(key(j),j))
        assert len(o)==len(g); p['steps']=[p['steps'][i] for i in o]; p['names']=[p['names'][i] for i in o] if len(p['names'])==len(o) else p['names']; print('mixed: a step moved by %.0f places on average'%np.mean([abs(i-k) for k,i in enumerate(o)]))
    base=[0,len(p['given']),0,0]; base[2]=(base[1]+p['room']+(1<<20)-1)>>20<<20; base[3]=base[2]+p['fast']; top=base[3]+len(p['record'])+p['more']; top=(top+65535)//65536*65536; codebase=top; at={}; blob=[]
    for n in dict.fromkeys(q[1] for q in p['steps'] if q[1]): b=open(K+n+'.packed.bin','rb').read(); at[n]=top; blob.append((top,b)); top+=(len(b)+127)//128*128
    stub=top; top+=1<<19; end=top; W=np.zeros((len(p['steps']),8),'<u4')
    for i,(kind,n,a) in enumerate(p['steps']):
        v=[0 if x is None else base[x[0]]+x[1] if isinstance(x,tuple) else x&0xffffffff for x in a]
        W[i]=[6,0,*v] if kind==6 else [kind,at[n]]+v
    extra=[]; copies=[i for i in range(len(W)) if W[i,0]==6]; rec=top; W[copies,1]=rec+128*np.arange(len(copies)); R=np.zeros((len(copies),32),'<u4'); R[:,:6]=W[copies][:,2:8]; W[copies,2:]=0; blob.append((rec,R.tobytes())); top+=R.nbytes
    st=(top+65535)//65536*65536; blob.append((st,W.tobytes())); top=st+W.nbytes; size=(top+65535)//65536*65536+4096; m,o=p['pcm']; head=struct.pack('<8I',len(W),st,base[m]+o,p['bytes'],codebase,(end-codebase+65535)//65536*65536,stub,base[2]); img=bytearray(size); print('image %.0f MB'%(size/2**20))
    # The first 128 bytes of the given part hold the runner's header; nothing else is there
    if since: img[base[1]:base[1]+p['room']]=b'\0\x80'*(p['room']//2)     # the blank lines around what earlier layers left
    for a,b in [(0,p['given']),(base[3],p['record'])]+blob+([(base[1]+a_[1],b_) for a_,b_ in ready] if upto else []): img[a:a+len(b)]=b
    img[:32]=head; t=time.time(); o=qemu(img,WORK+'runner',name); assert o.returncode==0,(o.returncode,o.stderr[-300:]); n=len(W)
    if upto:
        for _,k,(_,at_),size_,_ in mine: got=o.stdout[12*n+at_-lo:12*n+at_-lo+size_]; ref=net.load(k)[0]; os.environ.get('LEFT') and open(DIR+'got-'+k,'wb').write(got); print('%d layers, %.0f s: %s %s'%(upto,time.time()-t,k,'the same' if got==ref else 'DIFFERENT, first at %d of %d'%(next(i for i in range(0,len(ref),2) if got[i:i+2]!=ref[i:i+2]),len(ref)))); 
        return
    cnt=np.frombuffer(o.stdout[:12*n],'<u4').reshape(n,3); open(os.environ.get('PCM',DIR+'whole.pcm'),'wb').write(o.stdout[12*n:]); t2={}
    if os.environ.get('SOUND'): print('%.0f s'%(time.time()-t)); return
    for nm,c in zip(p['names'],cnt): v=t2.setdefault('matrix' if nm.startswith('matrix') else nm,[0,0]); v[0]+=int(c[0]); v[1]+=1
    pickle.dump((t2,cnt),open(DIR+'whole-count.pkl','wb')); y=np.frombuffer(o.stdout[12*n:],'<i2').reshape(6,-1,2)[:,:343980].transpose(0,2,1)*2*p['step']; w=np.load(DIR+'stems.npy'); print('%.0f s; %s'%(time.time()-t,'the same six stems, sample for sample' if (y.astype('f4')==w).all() else 'DIFFERENT in %d samples'%(y.astype('f4')!=w).sum()))
def pack():                                                         # for New-WholeTest.ps1: weights.bin = what is given, the records, the steps; program.json = where things are
    import json; p=pickle.load(open(DIR+'program.pkl','rb')); O=os.environ['OUT']; os.makedirs(O,exist_ok=True); names=list(dict.fromkeys(q[1] for q in p['steps'] if q[1])); at={n:i for i,n in enumerate(names)}; W=np.zeros((len(p['steps']),8),'<u4')
    for i,(kind,n,a) in enumerate(p['steps']):                       # word 0: for each of six arguments 3 bits, 0 a number, 1 given, 2 tensors, 3 fast memory, 4 records; word 1: kernel + 1, or 0 for a copy
        W[i,0]=sum((x[0]+1)<<(3*k) for k,x in enumerate(a) if isinstance(x,tuple)); W[i,1]=at[n]+1 if n else 0; W[i,2:]=[0 if x is None else x[1] if isinstance(x,tuple) else x&0xffffffff for x in a]
    given=p['given']+bytes(-len(p['given'])%4096); rec=p['record']+bytes(-len(p['record'])%4096); starts=[a for _,a in p['layers']]+[len(W)]; open(O+'/weights.bin','wb').write(given+rec+W.tobytes()+bytes(4*len(p['layers']))+bytes(-(W.nbytes+4*len(p['layers']))%4096))
    m,o=p['pcm']; assert (m,o)==(1,0); json.dump(dict(Given=len(given),Records=len(rec),More=p['more'],Room=p['room'],Fast=p['fast'],Pcm=p['bytes'],Step=2*float(p['step']),Steps=len(W),Kernels=[dict(Name=n,Spec=p['specs'].get(n)) for n in names],Layers=[dict(Name=n,Steps=b-a) for (n,a),b in zip(p['layers'],starts[1:])]),open(O+'/program.json','w'),indent=1)
if __name__=='__main__': [globals()[a.split(':')[0]](*[int(v) for v in a.split(':')[1:]]) for a in sys.argv[1:]]
