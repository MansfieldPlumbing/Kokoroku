import sys,json
p='Kokoroku.ps1';s=open(p,encoding='utf8',newline='').read()
for x,y in json.load(open('build/lit/fx.json',encoding='utf8')):
    c=s.count(x)
    if c<1: print('MISSING',x[:80]);continue
    if c>1: print(c,'times',x[:80])
    s=s.replace(x,y)
open(p,'w',encoding='utf8',newline='').write(s)
