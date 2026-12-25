# A song of any length through the one program: pieces of 7.8 s, 5.85 s apart, each as loud as the model likes it, and the stems put together again.
#   python song.py <song> <folder for the stems> [pieces at a time] [seconds of it]      a piece takes two minutes in the simulator; also says how far off the stems are if
#   song_reference.py was there before
# The model divides by loudness itself, so a piece may come in at any: here each one fills the 16 bits of the program's fixed input step equally well.
import sys,os,pickle,subprocess,time,numpy as np
from concurrent.futures import ThreadPoolExecutor
import net; from net import *
L=343980; STEP=257985                                                # samples in a piece, and from one to the next: 3/4 of it, as Demucs has it
def copies(q):                                                       # the places where front() keeps the sound: with mirrored ends for the FFT, and plain
    pad=np.pad(q,((0,0),(1536,1620)),mode='reflect'); pad=np.pad(pad,((0,0),(64,16384+4096))).astype('<i2'); z=np.pad(q,((0,0),(64,4096+512))).astype('<i2'); return [v.tobytes() for v in list(pad)+list(z)]
def pieces_of(n): return list(range(0,max(n-L,0)+STEP,STEP)) if n>L else [0]
def weight():                                                        # Demucs' triangle: up to the middle and down again
    w=np.r_[np.arange(1,L//2+1),np.arange(L-L//2,0,-1)].astype('f8'); return w/w.max()
def run(x,at,Sm,places,S,tag):
    c=np.zeros((2,L)); m=min(L,x.shape[1]-at); c[:,:m]=x[:,at:at+m]; loud=c.std(); peak=abs(c).max()
    if peak<1e-5: return np.zeros((6,2,L))                            # silence stays silence
    g=min(1/max(loud,1e-9),32767*Sm/peak); q=np.round(c*g/Sm).clip(-32768,32767).astype('<i2'); f=WORK+'song-%s'%tag
    pickle.dump(list(zip(places,copies(q))),open(f+'.pkl','wb')); e=dict(os.environ,SOUND=f+'.pkl',PCM=f+'.pcm',IMG='song'+tag); o=subprocess.run([sys.executable,'program.py','emulate'],env=e,capture_output=True,text=True); assert o.returncode==0,o.stderr[-500:]
    y=np.fromfile(f+'.pcm','<i2').reshape(6,-1,2)[:,:L].transpose(0,2,1)*2*S/g; os.remove(f+'.pkl'); os.remove(f+'.pcm'); return y
if __name__=='__main__':
    import reference,soundfile as sf
    path,O=sys.argv[1:3]; many=int(sys.argv[3]) if len(sys.argv)>3 else 2; x=reference.song(path,float(sys.argv[4]) if len(sys.argv)>4 else None).astype('f8'); n=x.shape[1]; os.makedirs(O,exist_ok=True)
    p=pickle.load(open(DIR+'program.pkl','rb')); Sm=HI*cal('mix')/32767; first=copies(np.round(np.load(SONG)[0].astype('f8')/Sm).clip(-32768,32767).astype('<i2')); at=0; places=[]
    for b in first: at=p['given'].index(b,at); places.append(at); at+=len(b)
    S=p['step']; del p; T=pieces_of(n); W=weight(); y=np.zeros((6,2,n)); total=np.zeros(n); t=time.time(); print('%.1f s, %d pieces'%(n/44100,len(T)),flush=True)
    with ThreadPoolExecutor(many) as pool:
        for a,z in zip(T,pool.map(lambda k:run(x,T[k],Sm,places,S,'%d-%d'%(os.getpid(),k)),range(len(T)))): m=min(L,n-a); y[:,:,a:a+m]+=z[:,:,:m]*W[:m]; total[a:a+m]+=W[:m]; print('piece at %.2f s, %.0f s'%(a/44100,time.time()-t),flush=True)
    y/=total; top=max(1,abs(y).max()*.25/.99)
    for q,s in enumerate(reference.STEMS): sf.write(O+'/%s.wav'%s,(y[q]*.25/top).T.astype('f4'),44100)
    if os.path.exists(O+'/reference.npy'):
        r=np.load(O+'/reference.npy'); e=((y-r)**2).mean((1,2)); mix=(r.sum(0)**2).mean(); print('against stock Demucs, same pieces: all six %.1f dB; under the mix:'%(10*np.log10((r**2).sum()/((y-r)**2).sum())),' '.join('%s %.1f'%(a,10*np.log10(mix/v)) for a,v in zip(reference.STEMS,e)))
