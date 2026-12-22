# Learns how questions end. Evidence: readers (build/qm.pkl) and what Scott said of lines he heard (student/heard.tsv). Writes student/question-endings.txt.
import sys;sys.path.insert(0,'build')
from qc import *
import json,re
KI=['yesno','wh','statement','short','tag'];H=[l.rstrip('\n').split('\t') for l in open('student/heard.tsv',encoding='utf8') if l[0]!='#'];C=[]
AUX=set("is are am was were do does did can could will would shall should may might must have has had isn't aren't don't didn't won't".split());WH=set('what where when why who whom whose which how'.split())
def fx(y):return [1,max(0,y[5]-min(y[2:5]))/5,max(0,max(y)-4)/4,float(y[5]<min(y[0],y[2])-2)]
for h in H:
    if h[0]!='question':continue
    C.append((h[1],float(h[2]),KI.index(h[3]),int(h[4]),int(h[5]),np.array([float(v) for v in h[6].split()])))
Z=np.array([fx(c[5]) for c in C]);g=np.array([c[1] for c in C]);b=np.zeros(4)
sg=lambda t:1/(1+np.exp(-t))
for _ in range(60):
    q=sg(Z@b);R=np.diag([.05,.5,.5,.5]);b+=np.linalg.solve(Z.T@(Z*(q*(1-q))[:,None])+R,Z.T@(g-q)-R@b)
print('said good',g.mean(),'ear',np.round(b,2));like=sg(np.array([fx(y) for y in Y])@b);like=(like/like.max())**3  # the ear outranks the average
G0=[c for c in C if c[1]>=1];ok=(np.abs(Y)<=11).all(1)&(np.abs(np.diff(Y,axis=1))<=9).all(1);Y0,K0,F0,S0=Y,K,F,S;print('kept',ok.sum(),'of',len(ok));ix=np.where(ok)[0];mp={j:i for i,j in enumerate(ix)};a=np.array([mp[j] for j in a if j in mp]);S=S[ok];Y=Y[ok];K=K[ok];F=F[ok];like=like[ok];n0=len(Y);YY=np.vstack([Y]+[c[5][None] for c in G0]);KK=np.r_[K,[c[2] for c in G0]].astype(int);FF=np.vstack([F[:,:2]]+[np.array([[np.log(c[3]),min(c[4],3)]]) for c in G0])
def w(k,f,tr,L):
    d=p[0]*(KK[tr]!=k)+p[1]*(FF[tr,0]-f[0])**2+p[2]*(FF[tr,1]-f[1])**2;v=np.exp(-d)*L[tr];return v/v.sum()
def es(X,W,y):
    return W@np.sqrt(((X-y)**2).sum(1))-.5*W@np.sqrt(((X[:,None]-X[None])**2).sum(2))@W/(1-(W**2).sum())
# The ear says how far a rise may go, not how often questions rise. How often comes from every reader's question, also those left out as too uneven to copy.
up=lambda y:(y[5]>0)&(y[5]-min(y[2:5])>2.5)
U0=np.array([up(y) for y in Y0]);U=np.array([up(y) for y in Y]);allup=U0.mean()
for k in range(5):
    share=(U0[K0==k].sum()+5*allup)/((K0==k).sum()+5);m=K==k
    for side,part in((True,share),(False,1-share)):
        z=m&(U==side)
        if z.any():like[z]*=part*m.sum()/like[z].sum()
    print(KI[k],'rises',round(share,2))
like/=np.percentile(like,95);like=np.minimum(like,1.5)
LL=np.r_[like,np.ones(len(G0))];one=np.ones(len(YY));B=[i for i in range(n0) if i not in set(a)][::2]
for nm,tr,L in(('readers only',a,one),('and the ear',np.r_[a,np.arange(n0,len(YY))],LL)):
    for mix in(1,.8,.6):
        r=[]
        for i in B:
            v=w(K[i],F[i],tr,L);X=YY[tr];X=mix*X+(1-mix)*(v@X);r.append(es(X,v,Y[i]))
        print(nm,'own share',mix,'%.3f'%np.mean(r))
O=collections.defaultdict(list)
for f in glob.glob('build/qo.?.out'):
    for l in open(f,encoding='utf8'):
        x=json.loads(l)
        if x['Q']:
            k=knots(x)
            if k:O[x['I']].append(k[0])
tr=np.r_[a,np.arange(n0,len(YY))];r=[]
for i,o in O.items():
    if len(o)<2:continue
    v=w(K0[i],F0[i],tr,LL);nn=np.linalg.norm;r.append((es(YY[tr],v,Y0[i]),np.mean([nn(z-Y0[i]) for z in o])-.5*nn(o[0]-o[1])))
r=np.array(r);d=r[:,1]-r[:,0];print('FINAL on %d questions of unheard readers: learned %.2f rules %.2f, better by %.2f +- %.2f'%(len(r),*r.mean(0),d.mean(),d.std()/len(d)**.5))
top=[YY[i].max() for i in range(len(YY))];v=w(0,[np.log(5),0],np.arange(len(YY)),LL);print('yesno top over 7:',round(float(v@(np.array(top)>7)),2),'over 8.5:',round(float(v@(np.array(top)>8.5)),2))
# what a new line gets
for k,n,t in((0,5,0),(0,5,1),(2,1,0),(2,2,0),(1,6,0)):
    f=[np.log(n),t];v=w(k,f,np.arange(len(YY)),LL);m=v@YY;print(KI[k],n,t,'middle',np.round(m,1),'spread',np.round(np.sqrt(v@(YY-m)**2),1),'near to %.0f'%(1/(v**2).sum()))
o=["# How questions are said, as evidence and not as rules: %d questions by %d readers of LibriTTS-R (CC BY 4.0), and %d lines a listener called good."%(n0,len(set(S)),len(G0)),
"# A new question goes with those it is near to. How much each fact counts for nearness was found on two thirds of the readers. Each row has its kind, words,",
"# words after the one that carries the sense, how well the ear takes to it (from student/heard.tsv), and semitones from the voice's middle at six places:",
"# the words before, just before, the stressed vowel, a quarter and half of the way on, and the end. Written by the learner, not by hand.",
"near %.2f %.2f %.2f"%tuple(p[:3])]
for i in range(len(YY)):o.append('%s %d %d %.2f %s'%(KI[KK[i]],round(np.exp(FF[i,0])),FF[i,1],LL[i],' '.join('%.1f'%v for v in YY[i])))
open('student/question-endings.txt','w',encoding='utf8',newline='\n').write('\n'.join(o)+'\n')
