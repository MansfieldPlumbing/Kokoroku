# Stock Demucs v4 with six stems, and hooks that keep what passes at every place that the V73 model is checked at or takes its steps from.
import os,sys,pickle,numpy as np
WORK=os.environ.get('DEMUCS_WORK','work')+'/'; os.environ.get('DEMUCS_SOURCE') and sys.path.insert(0,os.environ['DEMUCS_SOURCE'])
import torch,torch.nn.functional as F
from demucs.htdemucs import HTDemucs
STEMS=('drums','bass','other','vocals','guitar','piano'); L=343980; STEP=257985      # samples in a piece, and from one to the next
def model():
    net=HTDemucs(sources=list(STEMS),bottom_channels=0,dconv_mode=3,t_layers=5,t_hidden_scale=4.0,t_heads=8,segment=7.8).eval(); w=np.load(WORK+'weights.npz'); net.load_state_dict({k:torch.tensor(np.ascontiguousarray(w[k])) for k in w.files}); return net
def song(path,seconds=None):                                         # 2 x samples at 44,100, as loud as Demucs makes every song: mean 0, deviation 1
    import soundfile as sf,julius
    z,sr=sf.read(path,dtype='float32',always_2d=True); z=z.T if z.shape[1]>1 else np.repeat(z.T,2,0); z=z if sr==44100 else julius.resample_frac(torch.tensor(z),sr,44100).numpy(); z=z[:,:int(seconds*44100)] if seconds else z; m=z.mean(0); return (z-m.mean())/m.std()
class Values:                                                        # out: name -> (the tensor or None, its largest value or the largest of each line or channel)
    def __init__(s,net,tensors):                                     # tensors: keep whole tensors at the layers' ends; else only the largest values
        s.net=net; s.whole=tensors; s.out={}; s.gone=[]
        for n,m in net.named_modules():
            k=type(m).__name__
            if k in('Conv1d','Conv2d','ConvTranspose1d','ConvTranspose2d','GroupNorm','GLU','GELU','LayerNorm','DConv','MyGroupNorm','LayerScale','Linear','HEncLayer','HDecLayer','MyTransformerEncoderLayer','CrossTransformerEncoderLayer'): m.register_forward_hook(lambda m,i,o,n=n,k=k:s.layer(n,k,i,o))
            if k=='MultiheadAttention': m.register_forward_hook(lambda m,a,kw,o,n=n:s.heads(m,a,o,n),with_kwargs=True)
        ct,mag,spec=net.crosstransformer.forward,net._magnitude,net._ispec
        def cross(x,xt): s.keep('ct.x',x); s.keep('ct.xt',xt); a,b=ct(x,xt); s.keep('ct.outx',a); s.keep('ct.outxt',b); return a,b
        def magnitude(z):
            r=mag(z); s.keep('mag',r); s.out['mag.lines']=(None,r.abs().amax((0,1,3)).numpy()); s.out['mag.stat']=(None,(float(r.mean()),float(r.std())))
            if not s.whole: c=net.encoder[0].conv; s.out['encoder.0.conv.raw']=(None,F.conv2d(r,c.weight,None,(4,1),(2,0)).abs().amax((0,1,3)).numpy())      # before the mean is taken out
            return r
        def inverse(z,l,scale=0): s.keep('zout',torch.view_as_real(z)); r=spec(z,l); s.keep('ispec',r); return r
        net.crosstransformer.forward=cross; net._magnitude=magnitude; net._ispec=inverse
    def keep(s,n,v): s.out[n]=(v.detach().numpy().astype('f4') if s.whole else None,float(v.abs().max()))
    def layer(s,n,k,i,o):
        o=o[0] if isinstance(o,tuple) else o
        if not s.whole:
            if 'encoder' in n or 'decoder' in n:
                for nm,v in(('.in',i[0]),('.out',o)):
                    if v.dim()==4: s.out[n+nm+'.lines']=(None,v.abs().amax((0,1,3)).numpy())
                    elif v.dim()==3 and v.shape[0]>1: s.out[n+nm+'.lines']=(None,v.abs().amax((1,2)).numpy())
            if n.endswith('.rewrite') and o.dim()==4: s.out[n[:-8]+'.conv.value']=(None,o[:,:o.shape[1]//2].abs().amax((0,1,3)).numpy())      # the value half, each line's largest
            if k=='GLU': s.out[n+'.each']=(None,i[0].abs().transpose(0,1).flatten(1).amax(1).numpy())
            if k in('Conv1d','ConvTranspose1d','ConvTranspose2d','Conv2d'): s.out[n+'.each']=(None,o.abs().transpose(0,1).flatten(1).amax(1).numpy())
        if not s.whole or k in('DConv','HEncLayer','HDecLayer','MyTransformerEncoderLayer','CrossTransformerEncoderLayer'): s.keep(n+'.out',o)
        if not s.whole or k=='HDecLayer': s.keep(n+'.in',i[0])
    def heads(s,m,a,o,n):                                            # queries, keys, values and scores (base-2 logarithms), each head's largest
        W=m.in_proj_weight.chunk(3); B=m.in_proj_bias.chunk(3); h=[(x@w.T+b)[0].reshape(x.shape[1],8,48) for x,w,b in zip(a,W,B)]
        s.out[n+'.heads']=(None,[t.abs().amax((0,2)).numpy() for t in h]+[torch.stack([(h[0][:,i]@h[1][:,i].T/48**.5/np.log(2)).abs().max() for i in range(8)]).numpy()]); s.keep(n+'.out',o[0])
    def run(s,x):                                                    # one piece, 2 x L -> what was kept, with the stems and the sound itself
        s.out={}; x=torch.tensor(x[None]).to(next(s.net.parameters()).dtype)
        with torch.no_grad(): y=s.net(x)
        s.keep('out',y); s.keep('mix',x); s.out['mix.stat']=(None,(float(x.mean()),float(x.std()))); return s.out
