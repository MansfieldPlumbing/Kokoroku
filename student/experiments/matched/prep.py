import sys; sys.path.insert(0,'build/match'); from data import *; import pickle
for n,f in (('train',[FE+'bigs.%d'%i for i in range(3)]),('held',[FE+'helds.0'])):
    R=read(f); pickle.dump(R,open('build/match/%s.pkl'%n,'wb')); print(n,len(R),sum(len(r['st']) for r in R)/80/3600,'h'); 
    if n=='train': print(sorted(set(''.join(r['p'] for r in R))))
