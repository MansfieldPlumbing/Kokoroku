# the same sentences said by us: list them, then compare each with what its reader did
import pickle,sys,json,collections,numpy as np
sys.path.insert(0,'build/lit');from clause import *
R=pickle.load(open('build/lit/clause.pkl','rb'))
if sys.argv[1]=='list':
    seen=set();o=open('build/lit/clause.txt','w',encoding='utf8')
    for s,k,f,rows in R:
        for r in rows:
            if r[10] in seen or 'hakotay' in r[10] or (r[0].startswith('and') and hash(r[10])%3): continue
            seen.add(r[10]);o.write(r[10].replace('\n',' ')+'\n')
    print(len(seen))
else:
    V=collections.defaultdict(list)
    for s,k,f,_ in R: V[s].append(f)
    mid={s:np.median(np.concatenate(v)) for s,v in V.items()};real={}
    for s,k,f,rows in R:
        for r in rows: real[(r[10].replace('\n',' '),r[0])]=(r[2]-mid[s],r[3]-mid[s],r[3]-r[2],r[5]-r[4],r[6]-mid[s],r[7]-mid[s],r[8],r[9])
    O=[json.loads(l) for l in open(sys.argv[2],encoding='utf8')];allp=[];K=collections.defaultdict(list)
    for d in O: f=np.array(d['F']);allp.append(f[f>=40])
    M=12*np.log2(np.median(np.concatenate(allp))/100);nz=lambda q:q[np.isfinite(q)]
    for d in O:
        t=d['T'];toks=[(m.group(),m.start(),m.end()) for m in re.finditer(r"[A-Za-z]+(?:['’][A-Za-z]+)*",t)]
        if [N(x[0]) for x in toks]!=[N(x) for x in d['W']]: continue
        f=np.array(d['F'],float);lf=np.where(f>=40,12*np.log2(np.maximum(f,1)/100),np.nan);iv=list(zip(d['A'],d['Z']))
        for kind,a,m,e in cut(t,toks,0):
            if (t,kind) not in real: continue
            P=lambda x,y:nz(lf[int(x):int(max(x+1,y))]);A=P(iv[a][0],iv[m][1]);Z=P(iv[m+1][0],iv[e][1]);E=P(iv[m][1]-14,iv[m][1]);H=P(iv[m+1][0],iv[min(m+4,e)][1])
            if len(A)<9 or len(Z)<9 or len(E)<3 or len(H)<4: continue
            ch=lambda i,j:sum(len(x) for x in d['W'][i:j+1]);du=lambda i,j:sum(iv[q][1]-iv[q][0] for q in range(i,j+1))
            K[kind].append((real[(t,kind)],(np.median(A)-M,np.median(Z)-M,np.median(Z)-np.median(A),np.std(Z)-np.std(A),E[-5:].mean()-M,np.percentile(H,90)-M,np.log((ch(m+1,e)/du(m+1,e))/(ch(a,m)/du(a,m))),12.5*(iv[m+1][0]-iv[m][1]))))
    print('%-20s %4s         first second change reach  end1 start2 pace  rest'%('','n'))
    for k,v in sorted(K.items(),key=lambda x:-len(x[1])):
        if len(v)<12: continue
        a=np.array(v,float);m=np.nanmedian(a,0)
        for q,name in enumerate(('reader','ours')): print('%-20s %4d %-6s %5.2f %5.2f %5.2f %5.2f %5.2f %5.2f %5.2f %4.0f'%(k if q==0 else '',len(v),name,*m[q][:6],np.exp(m[q][6]),m[q][7]))
