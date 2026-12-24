import re,bisect
L=[l.rstrip('\n').split('\t') for l in open('C:/Dev/tmp/live-state/i-all.tsv',encoding='utf-8')]
lab=[(int(a[0]),dict(k.split('=',1) for k in a[2].split() if '=' in k)['Name']) for a in L if a[1]=='label']
P=[x for x in lab if re.match(r'(in|out|sim)_(start|end)|body_|hvx|hmx|span|hist',x[1])]
prev=None
for i,(pc,n) in enumerate(P):
    e=P[i+1][0] if i+1<len(P) else int(L[-1][0])
    if e-pc>9000: print(pc,e-pc,n)
print('total',L[-1][0])
