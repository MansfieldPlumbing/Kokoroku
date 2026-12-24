import glob,os,re,random
B='C:/Dev/Kokoroku-Heart-release-assets/licensed-sources/prosody/libritts-r/';r=random.Random(7);N=[];D=[]
for p in sorted(glob.glob(B+'**/*.normalized.txt',recursive=True)):
    t=open(p,encoding='utf8').read().strip();w=len(t.split())
    if not 8<=w<=28 or 'hakotay' in t or not t[0].isupper() and t[0] not in '"“' or t[-1] not in '.!?"”': continue
    (D if re.search('["“”]',t) and t.count('"')%2==0 else N if not re.search('["“”]',t) else []).append(t)
open('build/lit/flat.txt','w',encoding='utf8').write('\n'.join(r.sample(N,40)+r.sample(D,40))+'\n');print(len(N),len(D))
