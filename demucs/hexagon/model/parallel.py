# Which steps of program.py's list wait for which, from the memory each one reads and writes, and a schedule for one matrix thread, some vector threads and a DMA queue.
import pickle,struct,numpy as np,os,sys,heapq
from net import K
CELL=256                                                             # bytes that are watched together
def ranges(p):
    rec=p['record']; giv=p['given']; word=lambda a,n,f='<%di':struct.unpack_from(f%n,rec if a[0]==3 else giv,a[1])
    specs=p['specs']; T=2048
    def at(a,o): return (a[0],a[1]+o)
    def strided(a,n,step,size): return [(at(a,i*step),size) for i in range(n)] if step!=size else [(a,n*size)]
    def touch(kind,n,a):                                             # -> reads, writes: lists of ((memory, offset), bytes)
        if kind==6: return strided(a[0],a[3],a[4],a[2]),strided(a[1],a[3],a[5],a[2])
        if kind==8:
            ib,g,h,stride,shape,*r=specs[n].split(':'); ib,g,h,stride=int(ib),int(g),int(h),int(stride); r=[int(v) for v in r]; c=a[4]; oe=2*g; rows=[]
            if shape=='line': lo,hi=1,1; lo,hi=(0,0) if r[0]==1 else (1,1); taps=[(-lo,c+lo+hi)]
            else: H=r[2]; taps=[]; [taps.append((d*H-(r[1]>1),c+2*(r[1]>1))) for d in range(-(r[0]//2),r[0])]    # generous: kernels of lines reach either way
            return [(at(a[0],t*ib*T),m*ib*T) for t,m in taps]+[(a[2],2*(r[0]*(r[1] if shape=='image' else 1))*ib*g*T),(a[3],1536*(oe if h==2 else 1))],strided(a[5],6,stride,c*oe*T)
        b=n.rstrip('0123456789'); num=int(n[len(b):] or 0)
        if n=='copyvectors': return [],[(a[0],a[2]*128)]
        if n=='fill': t,s=word(a[2],2); return [(a[1],128),(a[2],128)],strided(a[0],t,s,T)
        if n=='blanklines': L,s,bl,_=word(a[2],4); w=[(at(a[0],i*s),bl*T) for i in range(L)]; return w+[(a[2],128)],w
        if n=='blankodd': w=strided(a[0],a[1],T,128); return w,w
        if n=='zeros': return [],[(a[0],a[1]*128)]
        if n=='soundin': t=word(a[2],1)[0]; return [(at(a[0],-128),t*256+256),(at(a[1],-128),t*256+256),(a[2],128)],[(a[3],t*T)]
        if n=='framesin': return [(a[0],35*T),(a[2],8192)],[(a[1],4096*128)]
        if n=='rfft4096': return [(a[0],4096*128),(a[2],os.path.getsize(K+n+'.tables.bin'))],[(a[0],4096*128),(a[1],2049*256)]
        if n in('rfft4096','irfft4096'): return [(a[0],2049*256),(a[2],os.path.getsize(K+n+'.tables.bin'))],[(a[0],2049*256),(a[1],2049*256)]
        if n=='linesin': return [(a[0],2048),(a[1],2048),(a[2],128)],[(a[3],T)]
        if b=='moments': return [(a[0],a[2]*num*T),(a[1],512*num)],[(a[1],512*num)]
        if n=='shiftrecord': return [(a[0],512)],[(a[0],512)]
        if n in('join','joinall','joinscale'): r=a[2]; c,s,i,o=word(r,4); return [(at(a[0],p_*s+q*i),T) for p_ in range(6) for q in range(c)]+[(r,384 if n=='joinscale' else 128)],strided(a[1],c,o,T)
        if n in('normnumbers','normagain'):
            m,_,_,out,step,off,sh=struct.unpack_from('<I2f3Ii',rec,a[2][1]); return [(a[0],m*512 if n=='normnumbers' else 256),(a[2],384),(a[3],384*out)],[(a[2],384),(at(a[1],min(0,sh)),out*step+max(0,-sh))]
        if n in('scaleadd','partadd'): t,bl=word(a[2],2); t=a[4] if n=='partadd' else t; return [(a[0],t*bl*T),(a[1],t*bl*T),(a[2],128+512*bl)],[(a[3],t*bl*T)]
        if n=='geluscaled': t=word(a[2],1)[0]; return [(a[0],t*T),(a[2],384)],[(a[1],t*T)]
        if b in('normglu','partglu'): t=a[4] if b=='partglu' else word(a[2],1)[0]; return [(a[0],t*2*num*T),(a[1],t*num*T),(a[2],384+512*num)],[(a[1],t*num*T)]
        if b=='softmaxdown': t=word(a[2],1)[0]; return [(a[0],t*T),(a[2],256)],[(a[1],t*T),(at(a[2],128),128),(a[3],256)]
        if n=='transpose': t,bl=word(a[2],2); return [(a[0],t*bl*T),(a[2],128)],[(a[1],t*bl*T)]
        if n=='liveweights': t,s,d,_=word(a[2],4); return strided(a[0],t,s,T)+[(a[2],128)],[(at(a[1],i*T+o),1024) for o in(0,d) for i in range(t)]+[(a[3],256)]
        if n=='livetables': return [(a[0],256),(a[2],128)],[(a[1],1536)]
        if n=='sharenumbers': return [(a[0],128)],[(at(a[1],128),256)]
        if n=='layernorm': t,bl=word(a[2],2); return [(a[0],t*bl*T),(a[2],256+256*bl)],[(a[1],t*bl*T)]
        if n=='movehalves': t,x,y,i,o=word(a[2],5); m=t//2+1; w=strided(a[1],m,y,T); return strided(a[0],m,x,T)+w+[(a[2],128)],w
        if n=='splitphases': t,x,y,d=word(a[2],4); return strided(at(a[0],-x),4*t+2,x,T)+[(a[2],128)],[(at(a[1],q*d+i*y),T) for q in range(4) for i in range(t)]
        if n=='joinphases': t,x,y,d=word(a[2],4); return [(at(a[0],q*d+i*x),T) for q in range(4) for i in range(t)]+[(a[2],128),(at(a[1],-y),T)],strided(at(a[1],-y),4*t+1,y,T)
        if n=='backnumbers': return [(a[0],256),(a[2],128)],[(a[1],128)]
        if n=='linesdown': c=word(a[2],1)[0]; return [(a[0],c*1024+1024),(a[1],c*1024+1024),(a[2],128+4*c)],[(a[3],c*T)]
        if b=='linesout': s,c=word(a[3],2); w=(a[3][0],a[3][1]+128); return [(a[0],c*T),(a[2],max(word(w,c))+128),(a[3],128+4*c)],strided(a[1],4,s,c*256)
        if n=='framesout': return [(a[0],4096*128),(a[1],36864*4),(a[2],16384)],[(a[1],36864*4)]
        if b=='soundout': t,x,y=word(a[3],3); return strided(a[0],t,x,T)+[(a[2],128),(a[3],128)],strided(a[1],num,y,t*512)
        if n=='pcm': t,_,l,r=word(a[2],4); return [(a[0],t*128),(a[1],t*128),(at(a[0],l),t*128+128),(at(a[1],r),t*128+128),(a[2],128)],[(a[3],t*128)]
        raise KeyError(n)
    return touch
SLOTS=12                                                             # readers of a place that are kept apart; one more takes the place of the oldest, and waits for it
def graph(p,first=0,last=None):                                      # for each step the earlier ones that it must wait for
    touch=ranges(p); size=[1,p['room'],p['fast']+(1<<20),len(p['record'])+p['more']+4096]; wrote=[np.full(v//CELL+64,-1,'i4') for v in size]; read=[np.full((SLOTS,v//CELL+64),-1,'i4') for v in size]; out=[]
    for i,(kind,n,a) in enumerate(p['steps'][first:last]):
        need=set(); R,V=touch(kind,n,a)
        for (m,o),b in R:
            if m and b>0:
                u,v=max(0,o//CELL),(o+b-1)//CELL+1; need.update(set(wrote[m][u:v].tolist())); z=read[m][:,u:v]; r=z[int(z.max(1).argmin())]; need.update(set(r.tolist())); r[:]=i
        for (m,o),b in V:
            assert m,('writes what is given',n); u,v=max(0,o//CELL),(o+b-1)//CELL+1; need.update(set(wrote[m][u:v].tolist())); r=read[m][:,u:v]; need.update(np.unique(r).tolist()); r[:]=-1; wrote[m][u:v]=i
        need.discard(-1); need.discard(i); out.append(sorted(need))
    return out
def cost(p,cnt):                                                # clocks of 1.48 GHz: a vector thread's packets at its share of 1.65 a clock over four, 9.4 for a matrix product, copies at 20 GB/s
    c=np.zeros(len(p['steps'])); pair={}
    for i,(kind,n,a) in enumerate(p['steps']):
        if kind==6: c[i]=a[2]*a[3]/20e9*1.48e9+1500+200*(a[3]-1)      # each copy by itself costs a microsecond
        elif kind==8:
            if n not in pair: ib,g,h,_,s,*r=p['specs'][n].split(':'); pair[n]=int(ib)*int(g)*2*(int(r[0])*int(r[1]) if s=='image' else int(r[0]))
            c[i]=a[4]*pair[n]*9.4+100
        else: c[i]=cnt[i]/.41+40
    return c
def schedule(p,need,c,workers=4,look=400):                           # greedy: whoever is free takes the earliest step that can start, no further ahead than look steps
    n=len(need); kind=np.array([0 if q[0]==8 else 1 if q[0]==6 else 2 for q in p['steps'][:n]]); end=np.full(n,np.inf); who=np.zeros(n,'i4'); after=[[] for _ in range(n)]; wait=np.array([len(x) for x in need]); start=np.zeros(n)
    for i,x in enumerate(need):
        for j in x: after[j].append(i)
    ready=[[],[],[]]; busy=[]; free=[1,1,workers]; idle=[[0],[0],list(range(workers))]; now=0.; low=0; done=np.zeros(n,bool); order=[]
    for i in range(n):
        if wait[i]==0: heapq.heappush(ready[kind[i]],i)
    while True:
        for k in 0,1,2:
            while idle[k] and ready[k] and ready[k][0]<low+look: i=heapq.heappop(ready[k]); w=idle[k].pop(); who[i]=w; start[i]=now; order.append(i); heapq.heappush(busy,(now+c[i],i,k,w))
        if not busy: break
        now,i,k,w=heapq.heappop(busy); end[i]=now; done[i]=True; idle[k].append(w)
        while low<n and done[low]: low+=1
        for j in after[i]:
            wait[j]-=1
            if wait[j]==0: heapq.heappush(ready[kind[j]],j)
    assert done.all(); return start,end,who,order
