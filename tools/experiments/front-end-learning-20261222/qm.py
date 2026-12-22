# question endings as evidence: rows of real questions, what a new one is near to, and a test on readers never seen
import re,json,glob,numpy as np,pickle
src=open('build/tl.py',encoding='utf8').read().split("ss=sorted(")[0];exec(src)
KI=['yesno','wh','statement','short','tag'];rows=[]
for x in X:
    if x['md']<5:continue
    q=last(x['t']);n=len(q.split());k=kind(q);f=np.array(x['f']);lv=np.array(x['lv']);tt=np.arange(len(f))/100+.025;ok=(f>0)&(lv>-26);Z=x['W'][-n:] if n<=len(x['W']) else x['W'];P=x['P']
    c=[i for i,w in enumerate(Z) if w[2].lower() not in FN];c=c[-1] if c else len(Z)-1;w=Z[c]
    v=[p for p in P if w[0]-.01<=p[0]<w[1] and p[2][-1]=='1'] or [p for p in P if w[0]-.01<=p[0]<w[1] and p[2][-1] in '02']
    if not v or k not in KI:continue
    v=v[-1];end=P[-1][1];s=lambda a,b:(lambda z:12*(np.median(np.log2(z))-x['md']) if len(z)>=3 else np.nan)(f[ok&(tt>=a)&(tt<b)])
    m=(v[0]+v[1])/2;L=end-m
    y=[s(Z[0][0],w[0]) if c else np.nan,s(max(Z[0][0],w[0]-.18),w[0]+.02) if c else np.nan,s(v[0],m+.02),s(m+L*.25-.05,m+L*.25+.05),s(m+L*.55-.06,m+L*.55+.06),s(end-.1,end+.05)]
    syl=sum(1 for p in P if p[0]>v[0] and p[2][-1] in '012');rows.append((x['s'],KI.index(k),len(Z),len(Z)-1-c,syl,L,y,q))
Y=np.array([r[6] for r in rows],float);bad=np.isnan(Y[:,2:]).sum(1)>1;rows=[r for r,b in zip(rows,bad) if not b];Y=Y[~bad]
# fill gaps from neighbours in the contour; a question that starts on its stress has no head
for y in Y:
    for j in(3,4,2,5):
        if np.isnan(y[j]):o=[y[i] for i in(j-1,j+1) if 2<=i<6 and not np.isnan(y[i])];y[j]=np.mean(o) if o else 0
    if np.isnan(y[1]):y[1]=y[2]
    if np.isnan(y[0]):y[0]=y[1]
keep=(np.abs(Y)<20).all(1);Y=Y[keep];rows=[r for r,b in zip(rows,keep) if b]
S=np.array([r[0] for r in rows]);K=np.array([r[1] for r in rows]);F=np.array([[np.log(r[2]),min(r[3],3),min(r[4],4),np.log(max(.1,r[5]))] for r in rows])
print(len(rows),'questions',len(set(S)),'readers')
def weights(i,tr,p):
    d=p[0]*(K[tr]!=K[i])+sum(p[1+j]*(F[tr,j]-F[i,j])**2 for j in range(4));w=np.exp(-d);return w/w.sum()
def score(p,test,train_of):
    o=[]
    for i in test:
        tr=train_of(i);w=weights(i,tr,p);D=np.sqrt(((Y[tr]-Y[i])**2).sum(1));G=DD[np.ix_(tr,tr)];o.append(w@D-.5*w@G@w)
    return np.array(o)
DD=np.sqrt(((Y[:,None]-Y[None])**2).sum(2));u=sorted(set(S));rng=np.random.default_rng(2);rng.shuffle(u);A=set(u[:len(u)*2//3]);a=np.array([i for i in range(len(S)) if S[i] in A]);b=np.array([i for i in range(len(S)) if S[i] not in A])
lo=lambda i:a[S[a]!=S[i]];p=np.zeros(5);best=score(p,a,lo).mean();print('one pool, learning readers %.3f'%best)
for _ in range(3):
    for j in range(5):
        for v in(0,.1,.3,.7,1.5,3,6):
            q=p.copy();q[j]=v;s=score(q,a,lo).mean()
            if s<best-1e-4:best,p=s,q
print('learned nearness',p,'%.3f'%best);base=score(np.zeros(5),b,lambda i:a);new=score(p,b,lambda i:a);z=(base-new);print('unheard readers: one pool %.3f, learned %.3f, better by %.3f +- %.3f'%(base.mean(),new.mean(),z.mean(),z.std()/np.sqrt(len(z))))
for k in range(5):
    y=Y[K==k];print(KI[k].ljust(10),len(y),'rises %.0f%%'%(100*np.mean(y[:,5]-y[:,2:5].min(1)>3)),np.round(np.median(y,0),1),'spread',np.round((np.percentile(y,75,axis=0)-np.percentile(y,25,axis=0))/1.35,1))
pickle.dump((rows,Y,K,F,p),open('build/qm.pkl','wb'))
