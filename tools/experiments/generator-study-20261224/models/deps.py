import re,os,subprocess
files=[f for f in subprocess.check_output(['git','ls-files'],text=True).split() if f.endswith(('.ps1','.psm1'))]
base={}
for f in files: base.setdefault(os.path.basename(f),[]).append(f)
seen={}
def go(f,via):
    if f in seen: return
    seen[f]=via; t=open(f,encoding='utf8',errors='replace').read()
    for b in set(re.findall(r"[\w.\-]+\.psm?1\b",'\n'.join(l for l in t.split('\n') if not l.lstrip().startswith('#')))):
        for g in base.get(b,[]): go(g,f)
for r in ['src/jobs/Kokoro.Generator60x16Run.ps1','tools/Export-LiveGenerator.ps1','tools/Invoke-GeneratorTailProbe.ps1','tools/experiments/generator-throughput-20261119/Export-ExperimentGenerator.ps1','tools/experiments/generator-throughput-20261119/New-GeneratorSpeechInput.ps1','tools/experiments/generator-throughput-20261119/New-ManagedGeneratorAssembly.ps1']: go(r,'root')
for f in sorted(seen): print(f,'<-',seen[f])
