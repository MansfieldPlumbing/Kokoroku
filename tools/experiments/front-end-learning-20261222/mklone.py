import pickle,numpy as np,collections
S,C,a,M=pickle.load(open('build/owa.pkl','rb'));N=['level','rises','lifts','eases','drops','arches']
K=collections.OrderedDict(agree="yeah yes yep yup sure right okay ok alright exactly absolutely definitely certainly indeed totally true agreed probably mhm uh-huh",refuse="no nope nah never nothing none nobody nowhere uh-uh",surprise="oh wow whoa really gosh geez jeez what huh ooh goodness heavens honestly seriously",doubt="maybe perhaps possibly well um uh hm hmm mm kinda eventually sometimes",giving="fine whatever anyway enough please thanks sorry")
M2={'unhunh':'agree','hunh-unh':'refuse','m-m':'refuse','hm-m':'refuse','mm-mm':'refuse','unh-unh':'refuse','hunh':'surprise','mm-kay':'agree','god':'surprise','boy':'surprise'}
W={w:k for k,v in K.items() for w in v.split()};W.update(M2);a=np.array(a);pool=np.bincount(a,minlength=6)/len(a)
o=["# How people say a whole reply of one word. Six shapes hold 63% of the movement in 1,890 clear replies from 60 conversations: semitones around the",
"# word's own middle at nine places. Each kind of reply has its odds, pulled toward everybody's where few were heard, how long it is against",
"# its usual length at the short and the long end, and how far its height wanders. Measured on the Santa Barbara Corpus; no recording or text of it is here."]
for n,m in zip(N,M):o.append('shape %s %s'%(n,' '.join('%.1f'%x for x in m)))
for k in ['other']+list(K):
    ix=np.arange(len(a)) if k=='other' else np.array([i for i,r in enumerate(S) if W.get(r['w'])==k]);n=len(ix);p=(np.bincount(a[ix],minlength=6)+30*pool)/(n+30) if n else pool
    d=np.array([S[i]['d'] for i in ix]) if n>20 else np.array([r['d'] for r in S]);m=np.median(d)
    o.append('kind %s %s short %.2f long %.2f height %.1f%s'%(k,' '.join('%.2f'%x for x in p),np.percentile(d,20)/m,np.percentile(d,80)/m,C[ix].mean(1).std() if n>20 else C.mean(1).std(),' : '+K[k] if k in K else ''));print(k,n,o[-1][:110])
open('student/lone-replies.txt','w',encoding='utf8',newline='\n').write('\n'.join(o)+'\n')
