import pickle,collections,numpy as np
R=pickle.load(open('build/lit/clause.pkl','rb'));V=collections.defaultdict(list)
for s,k,f,_ in R: V[s].append(f)
mid={s:np.median(np.concatenate(v)) for s,v in V.items()};K=collections.defaultdict(list)
for s,k,f,rows in R:
    for r in rows: K[r[0]].append((s,r[2]-mid[s],r[3]-mid[s],r[3]-r[2],r[5]-r[4],r[6]-mid[s],r[7]-mid[s],r[8],r[9],r[10]))
print(len(mid),'readers');print('%-22s %4s %4s | first  second  change(±)      reach   end of 1  start of 2  pace     rest ms'%('','n','rdrs'))
for k,v in sorted(K.items(),key=lambda x:(x[0].split(' ',1)[1],-len(x[1]))):
    if len(v)<15: continue
    a=np.array([x[1:9] for x in v],float);m=np.nanmedian(a,0);d=a[:,2];b=[np.median(np.random.default_rng(i).choice(d,len(d))) for i in range(300)]
    print('%-22s %4d %4d | %5.2f  %5.2f   %5.2f ±%.2f   %5.2f   %5.2f     %5.2f     %5.2f   %4.0f'%(k,len(v),len({x[0] for x in v}),m[0],m[1],m[2],np.std(b),m[3],m[4],m[5],np.exp(m[6]),m[7]))
