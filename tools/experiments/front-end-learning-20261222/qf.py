# what marks a question that does not rise: against statements of the same readers
import json,glob,re,numpy as np,collections
Q=[json.loads(l) for f in glob.glob('build/lq.?.out') for l in open(f,encoding='utf8')];M=[json.loads(l) for f in glob.glob('build/mv.?.out') for l in open(f,encoding='utf8')]
md={q['s']:q['md'] for q in Q if q['md']}
WH=set('who what when where why how which whose whom'.split());AUX=set('is are was were do does did have has had can could will would shall should may might must am isn\'t don\'t didn\'t won\'t'.split())
def fromq(q):
    f=np.array(q['f']);o=[]
    for a,b,w in q['W']:
        i,j=int(a*100),int(b*100);p=f[i:j];p=p[p>0];lv=np.array(q['lv'][i:j]);o.append([w,b-a]+([*np.percentile(p,[10,50,90])] if len(p)>2 else [0,0,0])+[float(np.percentile(lv,80)) if len(lv) else -60, float(np.median(p[-4:])) if len(p)>3 else 0,float(np.median(p[:4])) if len(p)>3 else 0])
    return o
def feat(w,m,e=None):
    v=[x for x in w if x[3]>0]
    if len(v)<max(2,.6*len(w)) or w[-1][3]==0:return None
    s=lambda h:12*(np.log2(h)-m);d=sum(x[1] for x in w);let=sum(len(re.sub('[^a-z]','',x[0])) for x in w)
    return [np.median([s(x[3]) for x in v]),max(s(x[4]) for x in v),s(w[-1][2]),s(w[-1][4]),np.mean([s(x[3]) for x in v[:max(1,len(v)//3)]]),w[-1][1]/max(1,len(w[-1][0])),d/let,w[-1][5]-np.median([x[5] for x in v]),s(w[-1][4])-np.median([s(x[3]) for x in v])]
N=['level','highest','low of last word','high of last word','first third','last word s/letter','s/letter','last word dB','last high over level']
C=collections.defaultdict(list)
for q in Q:
    if not q['md'] or not q['W']:continue
    w=fromq(q);x=feat(w,q['md'])
    if x is None:continue
    f=w[0][0].lower();k='wh' if f in WH else 'yesno' if f in AUX else 'plain'
    e=w[-1];up=e[6] and 12*np.log2(e[6]/e[2])>3 and 12*np.log2(e[6]/(2**q['md']))>1;b='short' if len(w)<=4 else 'long'
    C[k,'rises' if up else 'flat',b].append(x)
for m in M:
    if m['s'] not in md:continue
    x=feat(m['w'],md[m['s']])
    if x:C['told','quoted' if m['k']=='q' else 'told','short' if len(m['w'])<=4 else 'long'].append(x)
print('where'.ljust(26),' | '.join(N))
for k,v in sorted(C.items()):print(' '.join(k).ljust(22),'%4d'%len(v),' '.join('%7.2f'%x for x in np.median(v,axis=0)))
