import json,glob,numpy as np,sys,re
sys.path.insert(0,'build')
src=open('build/lr.py',encoding='utf8').read().split("X=[json.loads")[0];exec(src)
X=[json.loads(l) for f in glob.glob('build/lq.?.out') for l in open(f,encoding='utf8')]
FN=set("it him her them me you us he she they we i to of for at in on with is are was were do does did be been have has had and or that this there here then a an the by from my his your our its as so but if than up out off sir now one".split())
ss=sorted({x['s'] for x in X});H={s:i%2 for i,s in enumerate(ss)};D=[]
for x in X:
    if x['md']<5:continue
    q=last(x['t']);n=len(q.split());k=kind(q);f=np.array(x['f']);lv=np.array(x['lv']);tt=np.arange(len(f))/100+.025;ok=(f>0)&(lv>-26);Z=x['W'][-n:] if n<=len(x['W']) else x['W'];P=x['P']
    if len(Z)<3:continue
    lev=np.median(np.log2(f[ok&(tt>=Z[0][0])])) if (ok&(tt>=Z[0][0])).sum()>10 else None
    if lev is None:continue
    st=lambda a,b:(lambda z:12*(np.median(np.log2(z))-lev) if len(z)>=3 else np.nan)(f[ok&(tt>=a)&(tt<b)])
    c=[i for i,w in enumerate(Z) if w[2].lower() not in FN]
    if not c:continue
    c=c[-1];w=Z[c];v=[p for p in P if w[0]-.01<=p[0]<w[1] and p[2][-1]=='1'] or [p for p in P if w[0]-.01<=p[0]<w[1] and p[2][-1] in '02']
    if not v:continue
    v=v[-1];tail=len(Z)-1-c;end=P[-1][1]
    r=dict(k=k,s=x['s'],h=H[x['s']],tail=tail,n=len(Z),q=q,pre=[st(*Z[c-j][:2]) if c-j>=0 else np.nan for j in(3,2,1)],on=st(w[0],v[0]) ,vow=st(v[0],v[1]),aft=st(v[1],w[1]),tw=[st(a,b) for a,b,_ in Z[c+1:]],end=st(end-.09,end+.05))
    D.append(r)
g=lambda y,fn:('%+.1f'%np.nanmedian([fn(z) for z in y])) if len(y) else '-'
up=lambda r:r['end']>1.5
for h in(None,0,1):
    print('ALL' if h is None else 'half %d'%h)
    for K in(('yesno','statement','short','tag'),):
        for tl in(0,1,2,3,4):
            y=[r for r in D if r['k'] in K and (r['tail']==tl if tl<4 else r['tail']>=4) and up(r) and (h is None or r['h']==h)]
            if len(y)<5:continue
            print('  tail words',tl,'n',len(y),'| 3 2 1 before',*[g(y,lambda z,j=j:z['pre'][j]) for j in range(3)],'| onset',g(y,lambda z:z['on']),'stressed vowel',g(y,lambda z:z['vow']),'rest of it',g(y,lambda z:z['aft']),'| tail',*[g(y,lambda z,j=j:z['tw'][j] if j<len(z['tw']) else np.nan) for j in range(min(tl,4))],'| very end',g(y,lambda z:z['end']))
print('examples');[print(r['q'][-60:],r['tail'],np.round([*r['pre'],r['vow'],r['aft'],*r['tw'],r['end']],1)) for r in D if r['tail']>=2 and r['k']=='yesno'][:0]
for r in [r for r in D if r['tail']>=2 and r['k']=='yesno'][:14]:print(r['q'][-55:],'|',np.round([*r['pre'],r['vow'],r['aft'],*r['tw'],r['end']],1))
print('--- no words after: how the ramp begins')
y=[r for r in D if r['tail']==0 and up(r) and r['k']!='wh' and r['n']>=5 and not np.isnan(r['pre'][0]+r['pre'][1]+r['pre'][2])]
a=np.array([r['pre']+[np.nanmean([r['vow']])]+[r['end']] for r in y]);a=a[~np.isnan(a).any(1)]
e=np.mean((a[:,2]>a[:,1]+.5)&(a[:,3]>a[:,2]+.5));print(len(a),'climbs from two words before %.0f%%; from one before %.0f%%; stressed word is lower than the one before %.0f%%'%(100*np.mean((a[:,1]>a[:,0])&(a[:,2]>a[:,1])&(a[:,3]>a[:,2])),100*np.mean((a[:,2]>a[:,1])&(a[:,3]>a[:,2])),100*np.mean(a[:,3]<a[:,2]-.5)))
