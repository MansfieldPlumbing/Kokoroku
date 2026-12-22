import pickle,json,glob,collections,numpy as np
rows,Y,K,F,p=pickle.load(open('build/qm.pkl','rb'));S=np.array([r[0] for r in rows]);u=sorted(set(S));rng=np.random.default_rng(2);rng.shuffle(u);A=set(u[:len(u)*2//3]);a=np.array([i for i in range(len(S)) if S[i] in A])
FN=set("it him her them me you us he she they we i to of for at in on with is are was were do does did be been have has had and or that this there here then a an the by from my his your our its as so but if than up out off sir now one".split());VO='AIOWYaeiouæɑɐɒɔəɚɛɜɪʊʌᵻ'
def knots(x,which=-1):
    P,D=x['P'],x['D'];f=np.array(x['F']);N=np.array(x['N']);s=[max(0,2*D[0]-5)]
    for d in D[1:]:s.append(s[-1]+2*d)
    q=x['Q'][which];o=q['B']
    while o>0 and P[o-1] not in '.!?':o-=1
    W=[i for i in range(len(x['A'])) if x['A'][i]>=o and x['B'][i]<=q['B']]
    if not W:return None
    c=[i for i in W if x['W'][i].lower() not in FN];c=c[-1] if c else W[-1];g=[i for i in range(x['A'][c],x['B'][c]+1) if P[i]=='ˈ'];v=[i for i in range(g[-1] if g else x['A'][c],x['B'][c]+1) if P[i] in VO]
    if not v:return None
    v=v[0];e0=s[x['A'][W[0]]];w0=s[x['A'][c]];lastv=max(i for i in range(q['B']+1) if P[i] in VO)
    ok=(f>60)&(N>1);t=[i for i in range(s[v],min(len(f),s[q['B']+1])) if ok[i]]
    if not t:return None
    end=t[-1]+1;m=(s[v]+s[v+1])/2;L=max(2,end-m);h=lambda a,b:(lambda z:12*np.log2(np.median(z)/196.7) if len(z)>=1 else np.nan)([f[i] for i in range(max(0,int(round(a))),min(len(f),int(round(b)))) if ok[i]])
    y=[h(e0,w0) if c!=W[0] else np.nan,h(max(e0,w0-14),w0+2) if c!=W[0] else np.nan,h(s[v],m+2),h(m+L*.25-4,m+L*.25+4),h(m+L*.55-5,m+L*.55+5),h(end-6,end)]
    for j in(3,4,2,5):
        if np.isnan(y[j]):r=[y[i] for i in(j-1,j+1) if 2<=i<6 and not np.isnan(y[i])];y[j]=np.mean(r) if r else 0
    if np.isnan(y[1]):y[1]=y[2]
    if np.isnan(y[0]):y[0]=y[1]
    hold=12.5*max(0,sum(1 for i in range(s[lastv+1],s[q['B']+1]) if i<len(N) and N[i]>4 and f[i]>60))
    return np.array(y),hold,' '.join(x['W'][i] for i in W),q['E'],len(W),len(W)-1-W.index(c)
if __name__=='__main__':
    O=collections.defaultdict(list)
    for f in glob.glob('build/qo.?.out'):
        for l in open(f,encoding='utf8'):
            x=json.loads(l)
            if x['Q']:
                k=knots(x)
                if k:O[x['I']].append(k[0])
    r=[]
    for i,o in O.items():
        if len(o)<2:continue
        d=p[0]*(K[a]!=K[i])+sum(p[1+j]*(F[a,j]-F[i,j])**2 for j in range(4));w=np.exp(-d);w/=w.sum();E=np.sqrt(((Y[a]-Y[i])**2).sum(1));G=np.sqrt(((Y[a][:,None]-Y[a][None])**2).sum(2))
        n=lambda x,y:np.linalg.norm(x-y);o=np.array(o)
        r.append([w@E-.5*w@G@w/(1-(w**2).sum()),*[np.mean([n(z*c,Y[i]) for z in o])-.5*n(o[0]*c,o[1]*c) for c in(1,1.3,1.6)],K[i],*np.abs(w@Y[a]-Y[i]),*np.abs(o.mean(0)-Y[i])])
    r=np.array(r);print(len(r),'learned %.3f rules %.3f, rules larger x1.3 %.3f x1.6 %.3f'%tuple(r[:,:4].mean(0)));d=r[:,1]-r[:,0];print('rules minus learned %.3f +- %.3f'%(d.mean(),d.std()/len(d)**.5))
    for k in range(5):
        q=r[r[:,4]==k];print(k,len(q),np.round(q[:,:2].mean(0),2))
    print('typical miss at the six places, learned',np.round(r[:,5:11].mean(0),1),'rules',np.round(r[:,11:17].mean(0),1))
    for h in('h2','h3','h4'):
        for l in open(f'build/{h}.out',encoding='utf8'):
            x=json.loads(l)
            for j in range(len(x['Q'])):
                k=knots(x,j)
                if k:print(h,k[3][:5],np.round(k[0],1),'hold %d'%k[1],k[2][-50:])
