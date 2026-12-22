import re,numpy as np,pickle,sys,json,glob
src=open('build/humfit.py',encoding='utf8').read();i=src.index("for ch,name in(");pre=src[:i]
exec(pre)
if __name__=='__main__':
    y=T[2];m=T[3]*0
    M=fit(y,T[0],T[1],terms,4,15);p=pred(M,E[0],E[1],terms);e=E[2];v=e.var();print('explained %.3f, n %d; sd true %.2f, foretold %.2f, left %.2f'%(1-((e-p)**2).mean()/v,len(y),e.std(),p.std(),(e-p).std()),'mean %.2f'%M[0])
    import collections
    c=collections.Counter(T[0]);print({k:sum(v>=k for v in c.values()) for k in(5,10,20,50)})
    for k in(10,20,40):
        u={w:a for w,a in M[1].items() if c[w]>=k};
        # unseen words: mean of rare ones
        rare=np.average([M[1][w] for w in M[1] if c[w]<k],weights=[c[w] for w in M[1] if c[w]<k]);q=M[0]+np.array([u.get(w,rare) for w in E[0]])+design(E[1],terms)@M[2];print(k,len(u),'rare %.2f'%rare,'explained %.3f'%(1-((e-q)**2).mean()/v))
    pickle.dump((M,terms,c),open('build/lm.pkl','wb'))
    r=e-p
    for a,b in((-9,.2),(.2,.6),(.6,1),(1,1.4),(1.4,9)):
        k=(p>=a)&(p<b);print('foretold %.1f..%.1f n %d mean %.2f, spread %.2f, 10/50/90: '%(a,b,k.sum(),e[k].mean(),e[k].std()),np.round(np.percentile(e[k],[10,25,50,75,90]),2))
    s=sorted(M[1].items(),key=lambda a:-a[1]);print([w for w,_ in s if c[w]>60][:50]);print([w for w,_ in s if c[w]>60][-40:])
