import json,collections,numpy as np,glob,sys
V=set('AIOWYaeiouæɑɐɒɔəɚɛɜɪʊʌᵻ');R=collections.defaultdict(dict)
for l in open('build/lit/flat.jsonl',encoding='utf8'):
    d=json.loads(l);R[d['N']][d['K']]=d
def m(d):
    f=np.array(d['F'],float);e=np.array(d['E'],float) if d['E'] else np.full(len(f),np.nan);v=f>=40;s=12*np.log2(np.maximum(f,1)/196.7);D=d['D'];p=d['P'];at=np.concatenate([[0],np.cumsum(2*np.array(D))])
    out=dict(span=np.percentile(s[v],95)-np.percentile(s[v],5),sd=s[v].std());ph=[];a=2*D[0];b=[i for i,c in enumerate(p) if c in ',.;:!?—…'];st=[];un=[];se=[];ue=[];sl=[];ul=[];prev=0;peaks=[]
    for i in b+[len(p)-1]:
        x=s[at[prev+1]:at[i+1]];x=x[v[at[prev+1]:at[i+1]]]
        if len(x)>40: ph.append(x.std())
        prev=i+1
    out['phrase sd']=np.mean(ph) if ph else np.nan
    for i,c in enumerate(p):
        if c not in V: continue
        j=i-1
        q=slice(at[i+1],at[i+2]);w=s[q][v[q]]
        if not len(w): continue
        z=(w.mean(),e[q].mean(),D[i+1])
        (st if j>=0 and p[j]=='ˈ' else un).append(z)
        if j>=0 and p[j]=='ˈ': peaks.append(w.max())
    st,un=np.array(st),np.array(un)
    if len(st)>1 and len(un)>1:
        out.update({'stress pitch':st[:,0].mean()-un[:,0].mean(),'stress loud':st[:,1].mean()-un[:,1].mean(),'stress length':np.log(st[:,2].mean()/un[:,2].mean()),'between stressed':np.std(peaks),'length spread':np.std(np.log(st[:,2]))})
    k=v&np.isfinite(e);out['loud span']=np.percentile(e[k],95)-np.percentile(e[k],5);out['loud sd']=e[k].std()
    return out
K=['stock','ours','stockTimingOurPitch']
for name,rg in (('narration',range(1,81,2)),('dialogue',range(2,81,2))):
    ok=[n for n in rg if all(k in R[n] for k in K)];print(name,len(ok),'lines');M={k:[m(R[n][k]) for n in ok] for k in K}
    for q in ['span','sd','phrase sd','between stressed','stress pitch','stress loud','loud span','loud sd','stress length','length spread']:
        a={k:np.array([x.get(q,np.nan) for x in M[k]]) for k in K};d=a['ours']-a['stock'];g=d[np.isfinite(d)]
        print('  %-17s'%q,' '.join('%s %.2f'%(k,np.nanmedian(a[k])) for k in K),'| ours lower on %d%%'%(100*np.mean(g<0)))
    f={k:np.array([np.median(12*np.log2(np.array(R[n][k]['F'])[np.array(R[n][k]['F'])>=40]/196.7)) for n in ok]) for k in K};print('  sentence to sentence height sd',{k:round(float(v.std()),2) for k,v in f.items()},'middle',{k:round(float(np.median(v)),1) for k,v in f.items()})
