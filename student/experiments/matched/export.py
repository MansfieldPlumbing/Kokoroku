# python export.py net.pt out.bin [length]   writes the file StudentMatch.Load reads
import struct; from net import *; from dur import Len
KEEP='AIOWYaeiouæɑɐɒɔəɚɛɜɪʊʌᵻbdfhjklmnpstvwzðɡŋɹɾʃʒʤʧθ ˈˌ,.!?;:"'
def export(path,out,long=130):
    cfg,sd=torch.load(path); f={k:v.numpy().astype(np.float64) for k,v in sd.items()}; tick='ti' in cfg; c=cfg['c']; h=cfg.get('h',0); P=[]
    P.append(np.concatenate([f['sym.weight'][:1]]+[f['sym.weight'][SID[x]][None] for x in KEEP]))
    R=pickle.load(open('build/match/train.pkl','rb')); most=np.max([r['A'].max(0) for r in R],0)+2; most=np.minimum(most,FW); rows=np.concatenate([[0],np.cumsum(most)]).astype(int)
    P.append(np.concatenate([f['fea.weight'][q*FW:q*FW+most[q]] for q in range(29)])); P.append(f['ctx.weight'].T); P.append(f['dur.weight'] if tick else np.zeros(1)); L=math.log(long/80); P.append(f['len.weight'][:,0]*L+f['len.bias'])
    def lay(n,k): P.extend([f[f'{n}.{k}.a.weight'].transpose(2,1,0),f[f'{n}.{k}.a.bias'],f[f'{n}.{k}.b.weight'].transpose(2,1,0),f[f'{n}.{k}.b.bias']])
    for k in range(len(cfg['sy'])): lay('symc',k)
    if tick:
        w=np.zeros((c,4*h)); b=np.zeros(4*h); w[:,:h]=f['up.weight'].T; b[:h]=f['up.bias']+f['q.bias']; qw=f['qc.weight'].reshape(h,3,c); qb=f['qc.bias'].reshape(h,3)
        for j in range(3): w[:,(j+1)*h:(j+2)*h]=qw[:,j].T; b[(j+1)*h:(j+2)*h]=qb[:,j]+f['q.weight'][:,j]
        P+= [w,b]
        for k in range(len(cfg['ti'])): lay('tic',k)
    P+=[f['out.weight'].T,f['out.bias']]
    ti=cfg.get('ti',()); o=struct.pack('<4siiiiif',b'MAT1',c,h,len(cfg['sy']),len(ti),len(P),long)+np.array(list(cfg['sy'])+list(ti)+list(rows),'<i4').tobytes()
    for p in P: s=max(np.abs(p).max(),1e-9)/32767; o+=struct.pack('<if',p.size,s)+np.round(p.ravel()/s).astype('<i2').tobytes()
    open(out,'wb').write(o); print(out,len(o),'bytes')
if __name__=='__main__': export(sys.argv[1],sys.argv[2],float(sys.argv[3]) if len(sys.argv)>3 else 130)
