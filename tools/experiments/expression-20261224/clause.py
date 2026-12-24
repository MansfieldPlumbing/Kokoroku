# How readers say a clause that hangs on another. Pitch, reach and pace of each side, the end of the first, and the rest between, against ", and".
import warnings;warnings.filterwarnings("ignore")
import glob,os,re,sys,pickle,numpy as np;sys.path.insert(0,'tools/experiments/front-end-learning-20261222');from yard import load,track
from multiprocessing import Pool
B='C:/Dev/Kokoroku-Heart-release-assets/licensed-sources/prosody/'
N=lambda w:re.sub(r"[^a-z']",'',w.lower().replace('’',"'")).strip("'")
F='although though if when while because since unless until after before as'.split();M='but and so then for yet or'.split()
def cut(t,toks,off):
    w=[N(x[0]) for x in toks];n=len(w);gap=[t[toks[i][2]:toks[i+1][1]] for i in range(n-1)];res=[]
    if '"' in t or '“' in t: return res
    # sentences
    ends=[i for i in range(n-1) if re.search(r'[.!?;:]',gap[i])]+[n-1];a=0
    for e in ends:
        c=[i for i in range(a,e) if ',' in gap[i]]
        if e-a>=7:
            if len(c)==1 and w[a] in F and c[0]-a>=3 and e-c[0]>=3: res.append((w[a]+' first',a,c[0],e))
            elif len(c)==1 and c[0]-a>=3 and e-c[0]>=4 and w[c[0]+1] in F+M: res.append((w[c[0]+1]+' after comma',a,c[0],e))
            elif not c:
                for i in range(a+3,e-3):
                    if w[i] in ('because','if','although','though','while','unless'): res.append((w[i]+' after none',a,i-1,e));break
        a=e+1
    return res
def one(j):
    k,wav,grid,txt=j
    t=open(txt,encoding='utf8').read().strip();toks=[(m.group(),m.start(),m.end()) for m in re.finditer(r"[A-Za-z]+(?:['’][A-Za-z]+)*",t)]
    g=open(grid,encoding='utf8').read().split('name = "phones"')[0];iv=[(float(a),float(b),w) for a,b,w in re.findall(r'xmin = ([\d.]+)\s+xmax = ([\d.]+)\s+text = "(.*?)"',g) if w]
    if [N(x[0]) for x in toks]!=[N(x[2]) for x in iv]: return None
    c=cut(t,toks,0);import hashlib
    if not c and int(hashlib.md5(k.encode()).hexdigest(),16)%6: return None
    _,f=track(load(wav));f=np.r_[0,0,f,np.zeros(8)];s=k.split('_')[0]
    lf=np.where(f>0,12*np.log2(np.maximum(f,1)/100),np.nan);rows=[]
    P=lambda a,b:lf[int(a*100):max(int(a*100)+1,int(b*100))]
    for kind,a,m,e in c:
        A=P(iv[a][0],iv[m][1]);Z=P(iv[m+1][0],iv[e][1]);end=P(iv[m][1]-.18,iv[m][1]);word=P(iv[m][0],iv[m][1])
        if min(np.isfinite(q).sum() for q in (A,Z))<20: continue
        nz=lambda q:q[np.isfinite(q)];ch=lambda i,j:sum(len(w[2]) for w in iv[i:j+1]);du=lambda i,j:sum(w[1]-w[0] for w in iv[i:j+1])
        E=nz(end);head=P(iv[m+1][0],iv[min(m+4,e)][1]);H=nz(head)
        rows.append((kind,s,np.median(nz(A)),np.median(nz(Z)),np.std(nz(A)),np.std(nz(Z)),E[-6:].mean() if len(E)>5 else np.nan,np.percentile(H,90) if len(H)>8 else np.nan,np.log((ch(m+1,e)/du(m+1,e))/(ch(a,m)/du(a,m))),1000*(iv[m+1][0]-iv[m][1]),t))
    return s,k,lf[np.isfinite(lf)][::4],rows
if __name__=='__main__':
    grid={os.path.basename(p)[:-9]:p for p in glob.glob(B+'libritts-r-aligned/**/*.TextGrid',recursive=True)};J=[]
    for p in glob.glob(B+'libritts-r/**/*.normalized.txt',recursive=True):
        k=os.path.basename(p)[:-15]
        if k in grid and os.path.exists(p.replace('.normalized.txt','.wav')): J.append((k,p.replace('.normalized.txt','.wav'),grid[k],p))
    print(len(J),'recordings',flush=True)
    with Pool(4) as q: R=[r for r in q.imap_unordered(one,J,chunksize=16) if r]
    pickle.dump(R,open('build/lit/clause.pkl','wb'));print(sum(len(r[3]) for r in R),'sentences of two clauses')
