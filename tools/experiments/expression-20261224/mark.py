import subprocess,sys
W='C:/Dev/Kokoroku-Heart-release-assets/PowerShell-7.7/pwsh.exe'
want=[l.rstrip('\n').split('\t') for l in open(sys.argv[1])]
out=subprocess.run([W,'-NoProfile','-File','build/lit/feel.ps1',sys.argv[2]],capture_output=True,text=True).stdout.splitlines()
got=[o.split()[0] for o in out if o.strip()];assert len(got)==len(want),(len(got),len(want),out[:3])
bad=[(w[0],g,w[1]) for w,g in zip(want,got) if w[0]!=g];print(len(want)-len(bad),'of',len(want),'right')
for b in bad: print('  wanted %-6s got %-6s %s'%b)
