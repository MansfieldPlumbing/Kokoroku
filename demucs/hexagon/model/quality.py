# How far the six stems are off: all together, and each against the loudness of the song.   python quality.py <run> <passage-stems.npy>
import numpy as np,sys
r=np.load(sys.argv[2]); r=r.reshape(6,2,-1); y=np.load(sys.argv[1]+'/stems.npy'); m=(r.sum(0)**2).mean(); e=((y-r)**2).mean((1,2)); print('all six %.1f dB; under the mix:'%(10*np.log10((r**2).sum()/((y-r)**2).sum())),' '.join('%s %.1f'%(n,10*np.log10(m/v)) for n,v in zip('drums bass other vocals guitar piano'.split(),e)))
