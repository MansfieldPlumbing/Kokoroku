import re,glob,collections,numpy as np
B='C:/Dev/Kokoroku-Heart-release-assets/licensed-sources/prosody/libritts-r-aligned/'
D=collections.defaultdict(list);seen=0
for p in glob.glob(B+'**/*.TextGrid',recursive=True):
    s=open(p,encoding='utf8').read()
    if 'name = "phones"' not in s: continue
    a,b=s.split('name = "phones"')[:2];iv=[(float(x),float(y),w) for x,y,w in re.findall(r'xmin = ([\d.]+)\s+xmax = ([\d.]+)\s+text = "(.*?)"',b)];W={round(float(x),3) for x,y,w in re.findall(r'xmin = ([\d.]+)\s+xmax = ([\d.]+)\s+text = "(.*?)"',a) if w}
    for i in range(1,len(iv)-1):
        q=iv[i][2]
        if q not in('W','HW','M','N','L','Y','R','w','m','n','l','j','ɹ'): continue
        first=round(iv[i][0],3) in W;pv=iv[i-1][2];d=1000*(iv[i][1]-iv[i][0]);nx=iv[i+1][2]
        k='after a rest' if pv in('','sil','sp','spn') else 'after a vowel' if pv[-1:].isdigit() else 'after a consonant'
        if first and nx[-1:] in '12': D[(q,k)].append(d)
print(len(D));[print(k,len(v),'quarter %.0f middle %.0f three quarters %.0f'%tuple(np.percentile(v,[25,50,75]))) for k,v in sorted(D.items()) if len(v)>30]
