import pickle,re,sys
sys.stdout.reconfigure(encoding='utf8');rows,Y,K,F,p=pickle.load(open('build/qm.pkl','rb'))
import numpy as np;S=[r[0] for r in rows];u=sorted(set(S));rng=np.random.default_rng(2);rng.shuffle(u);A=set(u[:len(u)*2//3])
b=[i for i in range(len(S)) if S[i] not in A];open('build/qo.txt','w',encoding='utf8').write(''.join('%d\t%s\n'%(i,rows[i][7].strip(' "“”\'')) for i in b));print(len(b))
