import sys,glob,re,os,json,numpy as np
K=int(sys.argv[1]);O=int(sys.argv[2]);L='C:/Dev/Kokoroku-Heart-release-assets/licensed-sources/prosody/'
src=open('build/yard.py',encoding='utf8').read().split("\ndef stats")[0];ns={};exec(src,ns);load,track=ns['load'],ns['track']
F=sorted(glob.glob(L+'libritts-r/*_clean/LibriTTS_R/*/*/*/*.original.txt'));S={}
for f in F:S.setdefault(os.path.basename(f).split('_')[0],[]).append(f)
def grid(p):
    t=open(p,encoding='utf8').read();o=[]
    for part in t.split('name = ')[1:]:o.append([(float(a),float(b),c) for a,b,c in re.findall(r'xmin = ([\d.]+) \s*xmax = ([\d.]+) \s*text = "([^"]*)"',part)])
    return o
out=open(f'build/lq.{K}.out','w',encoding='utf8');n=0
for si,(s,fs) in enumerate(sorted(S.items())):
    if si%O!=K:continue
    pit=[]
    Q=[]
    for f in fs:
        t=open(f,encoding='utf8').read().strip();i=os.path.basename(f)[:-13]
        g=L+'libritts-r-aligned/'+('dev/' if 'dev-clean' in f else 'test/')+i+'.TextGrid'
        q=bool(re.search(r'\?["\'”’)]*$',t))
        if not os.path.exists(g):continue
        if q:Q.append((i,t,f,g))
        elif len(pit)<12:
            lv,p=track(load(f.replace('.original.txt','.wav')),lo=65,hi=450);pit+=[np.log2(p[(p>0)&(lv>np.percentile(lv,95)-20)])]
    if not Q:continue
    md=float(np.median(np.concatenate(pit))) if pit else 0
    for i,t,f,g in Q:
        lv,p=track(load(f.replace('.original.txt','.wav')),lo=65,hi=450);W,P=grid(g)[:2];top=np.percentile(lv,95)
        out.write(json.dumps(dict(s=s,i=i,t=t,md=md,W=[w for w in W if w[2]],P=[w for w in P if w[2]],lv=[round(float(x-top),1) for x in lv],f=[round(float(x),1) for x in p]))+'\n');n+=1
print(K,n)
