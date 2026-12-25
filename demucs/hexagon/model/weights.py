# The weights of the public six-stem model as named arrays.   python weights.py <checkpoint, 5c90dfd2-34c22ccb.th>       leaves work/weights.npz
# The checkpoint is Meta's, from the Demucs project. Read its terms before you pass any of this on: they are not this repository's.
import sys; from reference import *
if __name__=='__main__': p=torch.load(sys.argv[1],map_location='cpu',weights_only=False); np.savez(WORK+'weights.npz',**{k:v.float().numpy() for k,v in p['state'].items()})
