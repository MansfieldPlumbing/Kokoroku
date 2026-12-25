# One piece of a song to build and check the program with, and what stock Demucs makes of it at every layer.
#   python passage.py <song> <name> <start, seconds>      leaves work/<name>.npy, the piece; work/<name>-stems.npy, the answer; work/<name>-values.pkl, everything in between
# The V73 model hears 16-bit samples, so the values in between are of those.
import sys,pickle,glob,numpy as np
from reference import *
if __name__=='__main__':
    path,name,start=sys.argv[1:4]; a=int(float(start)*44100); x=song(path)[:,a:a+L].astype('f8'); assert x.shape[1]==L,'the song ends before the piece does'; np.save(WORK+name+'.npy',x[None]); torch.set_num_threads(4)
    peak=max(pickle.load(open(f,'rb'))['mix'][1] for f in glob.glob(WORK+'loudest-*.pkl')); S=1.25*peak/32767; q=np.round(x/S).clip(-32768,32767)*S; v=Values(model().double(),True)
    np.save(WORK+name+'-stems.npy',v.run(x)['out'][0]); pickle.dump({'test':v.run(q),'cal':{}},open(WORK+name+'-values.pkl','wb'),protocol=4)
