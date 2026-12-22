import json,glob,re,numpy as np,collections,pickle
W=r"(who|whom|whose|what|what's|where|where's|when|why|how|which|who's|how's)\b";A=r"(is|are|am|was|were|do|does|did|have|has|had|can|could|will|would|shall|should|may|might|must|isn't|aren't|don't|doesn't|didn't|won't|wouldn't|can't|couldn't|haven't|hasn't|hadn't|ain't|wasn't|weren't|shouldn't|mustn't)\b"
def last(t):
    t=t.replace('’',"'");t=re.sub(r'["“”]','',t).strip();return re.split(r'(?<=[.!?;:])\s+',t)[-1]
def kind(t):
    l=re.sub(r"^(so|and|but|well|okay|oh|now|then|yeah|ah|'),? ",'',t.lower().strip("' "))
    if re.search(r", "+A+r"( not)? \w+\?",l) or re.search(r", (right|eh|huh|yes|no|then|sir|madam)\?",l) and len(l.split())<3:return 'tag'
    if re.match(W,l):return 'wh'
    if re.match(A,l):return 'choice' if re.search(r'\bor\b',l) else 'yesno'
    if len(l.split())<=2:return 'short'
    if re.search(r", "+W,l):return 'late wh'
    if re.search(r", "+A,l):return 'yesno'
    return 'statement'
X=[json.loads(l) for f in glob.glob('build/lq.?.out') for l in open(f,encoding='utf8')]
R=[]
for x in X:
    q=last(x['t']);k=kind(q);P=x['P'];f=np.array(x['f']);lv=np.array(x['lv']);f[(lv<-28)]=0
    if x['md']<5:continue
    v=[i for i,p in enumerate(P) if p[2][-1:] in '012'];s=[i for i in v if P[i][2][-1]=='1'] or v
    if not v:continue
    # the last word group's stressed vowel, but not a lone weak word at the end: use the last word with a 1-stressed vowel that is not a function word
    FN=set("it him her them me you us he she they we i to of for at in on with is are was were do does did be been have has had and or that this there then a an the".split())
    ws=x['W'];cand=[w for w in ws if w[2].lower() not in FN] or ws;w=cand[-1];n=[i for i in s if w[0]-.01<=P[i][0]<w[1]]
    if not n:continue
    n=n[-1];on=P[n][0];end=P[-1][1];y=[(i/100+.025,12*(np.log2(f[i])-x['md'])) for i in range(len(f)) if f[i]>0 and on-.02<=i/100+.025<=end+.05]
    if len(y)<8:continue
    t=np.array([a for a,_ in y]);z=np.array([b for _,b in y]);ok=np.abs(z)<16;t,z=t[ok],z[ok]
    if len(z)<8:continue
    z=np.array([np.median(z[max(0,i-2):i+3]) for i in range(len(z))]);e=np.median(z[-4:]);lo=int(z.argmin());mn=z[:max(1,len(z)-2)].min();lo=int(z[:max(1,len(z)-2)].argmin())
    sf=f[(np.arange(len(f))/100>x['W'][0][0])&(f>0)];lev=12*(np.log2(np.median(sf))-x['md']) if len(sf) else 0
    R.append(dict(s=x['s'],k=k,q=q,on=on,end=end,t=t-on,z=z,e=e,low=mn,lowt=t[lo]-on,rise=e-mn,ms=1000*(t[-1]-t[lo]),lev=lev,n=len(q.split()),weak=sum(1 for i in v if i>n),lastp=P[-1][2],nd=end-on,vowel=P[n][1]-on))
pickle.dump(R,open('build/lr.pkl','wb'))
if __name__=='__main__':
    print(len(X),len(R),'questions,',len({r['s'] for r in R}),'readers')
    for k in('yesno','short','statement','tag','wh','late wh','choice'):
        r=[x for x in R if x['k']==k]
        if len(r)<5:continue
        up=np.array([x['rise']>3 and x['e']>0 for x in r]);q=[x for x,u in zip(r,up) if u];g=lambda a,q=q:'%.1f (%.1f..%.1f)'%(np.median([x[a] for x in q]),*np.percentile([x[a] for x in q],[20,80])) if q else '-'
        print(k.ljust(9),len(r),'rise %.0f%%'%(100*up.mean()),'| end',g('e'),'| low',g('low'),'at s',g('lowt'),'| rise',g('rise'),'in ms',g('ms'),'| from stressed vowel to end s',g('nd'))
    q=[x for x in R if x['k'] in('yesno','statement','short','tag') and x['rise']>3 and x['e']>0]
    for nm,c in(('0 after',lambda x:x['weak']==0),('1 after',lambda x:x['weak']==1),('2+ after',lambda x:x['weak']>1)):
        y=[x for x in q if c(x)];C=np.array([np.interp(np.linspace(0,1,11),(x['t']-x['t'][0])/(x['t'][-1]-x['t'][0]),x['z']-x['e']) for x in y]);print(nm,len(y),'shape, against the end:',' '.join('%+.1f'%a for a in np.median(C,0)),'dur %.2f'%np.median([x['nd'] for x in y]))
