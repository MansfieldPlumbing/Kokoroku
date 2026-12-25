# The job as an engine for an app, which writes a piece of its own sound into weights.bin before every call.
#   python engine.py <folder that New-PhoneJob.ps1 wrote> [sound.npy, 2 x 343,980 | made] [gain, instead of the loudest that fits]
# Puts that sound into the folder's weights.bin, and leaves input.json (where the sound goes and in what form, and how to read the answer) and input.pcm (the sound itself, left and right
# in turn). "made": sound that was computed here, for a package that carries nobody's music.
import sys,json,pickle,numpy as np
from net import *; from song import copies,L,STEP
def made():                                                          # drums, bass, chords, a voice-like tone and noise, from a fixed seed
    t=np.arange(L)/44100; R=np.random.default_rng(6); y=np.zeros((2,L)); beat=t%.5; bar=(t//2).astype(int)%4; root=np.array([55.,73.42,82.41,65.41])[bar]; phase=np.cumsum(root)/44100*2*np.pi
    y+=.9*np.sin(2*np.pi*(50*beat+18*(1-np.exp(-beat*30))/30*6))*np.exp(-beat*9); snare=(t+.5)%1; y+=.5*R.standard_normal((2,L))*np.exp(-snare*18); hat=t%.25; y+=.12*np.diff(R.standard_normal((2,L+1)))*np.exp(-hat*40)
    y+=.45*sum(np.sin(k*phase)/k for k in range(1,9)); y+=np.array([[.16],[.1]])*sum(np.sin(m*phase*4+k)*np.exp(-(t%1)*2) for k,m in enumerate((1,1.25,1.5,2.0)))
    f=np.cumsum(220*2**(np.array([0,3,7,5,10,7,3,0])[(t//1).astype(int)%8]/12)*(1+.006*np.sin(2*np.pi*5.5*t)))/44100*2*np.pi; y+=.3*sum(np.sin(k*f)*np.exp(-((k*2.2-7)/4)**2) for k in range(1,16))*np.minimum(1,(t%1)*12)
    return y
if __name__=='__main__':
    F,what=sys.argv[1],sys.argv[2] if len(sys.argv)>2 else 'made'; p=pickle.load(open(DIR+'program.pkl','rb')); M=json.load(open(F+'/layers.json')); Sm=HI*cal('mix')/32767; places=[]; at=0
    for b in copies(np.round(np.load(SONG)[0].astype('f8')/Sm).clip(-32768,32767).astype('<i2')): at=p['given'].index(b,at); places.append((at,len(b))); at+=len(b)
    x=made() if what=='made' else np.load(what).reshape(2,-1).astype('f8'); assert x.shape==(2,L); g=float(sys.argv[3]) if len(sys.argv)>3 else min(1/x.std(),32767*Sm/abs(x).max()); q=np.round(x*g/Sm).clip(-32768,32767).astype('<i2')
    with open(F+'/weights.bin','r+b') as w:
        for (a,n),b in zip(places,copies(q)): assert len(b)==n; w.seek(a); w.write(b)
    q.T.tofile(F+'/input.pcm'); z=lambda a,n,left,right,before,after,ch: dict(Channel=ch,Offset=a,Bytes=n,ZerosBefore=before,MirroredBefore=left,Samples=L,MirroredAfter=right,ZerosAfter=after)
    json.dump(dict(SampleRate=44100,Samples=L,Hop=STEP,Format='int16, little-endian, each channel by itself',InputStep=float(Sm),
        Places=[z(*places[0],1536,1620,64,20480,'left'),z(*places[1],1536,1620,64,20480,'right'),z(*places[2],0,0,64,4608,'left'),z(*places[3],0,0,64,4608,'right')],
        Answer=dict(Done=44,Offset=M['Head'],Bytes=M['Pcm'],Stems=['drums','bass','other','vocals','guitar','piano'],Frames=M['Pcm']//24,Valid=L,Format='int16, little-endian, left and right in turn, one stem after the other',Step=M['Step'])),open(F+'/input.json','w'),indent=1)
    print('places',places,'gain %.4f'%g)
