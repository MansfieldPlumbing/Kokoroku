# Stock Demucs over a song, in the pieces of song.py and put together the same way: <folder>/reference.npy.   python song_reference.py <song> <folder> [seconds of it]
import sys,os,numpy as np; from reference import *
from song import pieces_of,weight
if __name__=='__main__':
    path,O=sys.argv[1:3]; x=song(path,float(sys.argv[3]) if len(sys.argv)>3 else None); n=x.shape[1]; net=model(); W=weight(); y=np.zeros((6,2,n)); t=np.zeros(n); os.makedirs(O,exist_ok=True)
    for a in pieces_of(n):
        c=np.zeros((2,L),'f4'); m=min(L,n-a); c[:,:m]=x[:,a:a+m]
        with torch.no_grad(): o=net(torch.tensor(c[None]))[0].numpy()
        y[:,:,a:a+m]+=o[:,:,:m]*W[:m]; t[a:a+m]+=W[:m]
    np.save(O+'/reference.npy',(y/t).astype('f4')); print('%.1f s'%(n/44100))
