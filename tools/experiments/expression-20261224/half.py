import sys;sys.path.insert(0,'build/lit')
import pickle,collections,numpy as np
from clause import *
R=pickle.load(open('build/lit/clause.pkl','rb'));test={os.path.basename(p)[:-9] for p in glob.glob(B+'libritts-r-aligned/test/**/*.TextGrid',recursive=True)}
V=collections.defaultdict(list)
for s,k,f,_ in R:V[s].append(f)
mid={s:np.median(np.concatenate(v)) for s,v in V.items()}
for part in(0,1):
    K=collections.defaultdict(list)
    for s,k,f,rows in R:
        if (k in test)!=part: continue
        for r in rows:
            g='if/unless first' if r[0] in('if first','unless first') else 'when/as/while/after.. first' if r[0].endswith('first') else 'and/but after comma' if r[0] in('and after comma','but after comma') else None
            if g: K[g].append((s,r[2]-mid[s],r[3]-mid[s],r[6]-mid[s],r[4],r[5],r[9]))
    print('dev' if not part else 'test')
    for g,v in K.items():
        a=np.array([x[1:] for x in v],float);q=lambda c,p:np.nanpercentile(a[:,c],p);print('  %-28s n %3d readers %2d first %.2f second %.2f | end of first: quarter %.1f middle %.1f three quarters %.1f | rest %.0f'%(g,len(v),len({x[0] for x in v}),q(0,50),q(1,50),q(2,25),q(2,50),q(2,75),q(5,50)))
