# The largest value that each frequency line should have room for, at every place where lines have steps of their own: work/steps.pkl, from work/loudest-*.pkl.
#   python steps.py
# Lines differ thousands of times in level, and a quiet one's rounding comes back as loud as a loud one's after its norm. So every bit of room costs 6 dB, and a line that is
# louder than its room is cut off, which costs more. Most places get 15% above the loudest passage; songs differ most in the first and in the last layer.
import pickle,glob
from v73 import *
ROOM=1.15; MORE={'mag':1.2,'decoder.3.dconv':2,'decoder.3.conv_tr.kept':4}
if __name__=='__main__':
    b={}
    for f in sorted(glob.glob(WORK+'loudest-*.pkl')):
        for k,(_,v) in pickle.load(open(f,'rb')).items(): b[k]=np.maximum(b[k],v) if k in b and isinstance(v,np.ndarray) else v
    g=lambda k:b[k+'.lines']; m=np.pad(g('mag'),(2,6)); d={'mag':np.array([m[4*l:4*l+8].max() for l in range(512)]),'encoder.0.conv.raw':b['encoder.0.conv.raw']}      # a line of the first tensor holds eight of the spectrum
    for k in range(4):
        for n in 'encoder.%d'%k,'decoder.%d'%k:
            for q in '.dconv.in','.dconv.layers.0.0.out','.dconv.layers.1.0.out','.dconv.layers.1.0.in','.dconv.out': d[n+q]=g(n+q)
            d[n+'.conv.value']=b[n+'.conv.value']
        d.update({'encoder.%d.conv.out'%k:g('encoder.%d.conv.out'%k),'encoder.%d.end'%k:g('encoder.%d.out'%k),n+'.conv_tr.kept':g(n+'.conv_tr.out')[2:-2],n+'.mid':g(n+'.rewrite.in'),n+'.out':g(n+'.out')})
    d={k:np.asarray(v,'f8')*ROOM*max([r for q,r in MORE.items() if k.startswith(q)]+[1]) for k,v in d.items()}; pickle.dump(d,open(WORK+'steps.pkl','wb')); print(len(d),'places')
