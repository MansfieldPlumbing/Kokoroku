import numpy as np,wave,subprocess,random,json
R=24000
def load(p):
    x=np.frombuffer(subprocess.run(['C:/bin/ffmpeg/bin/ffmpeg.exe','-v','error','-i',p,'-ar',str(R),'-ac','1','-f','f32le','-'],capture_output=True).stdout,'<f4').copy();i=np.flatnonzero(np.abs(x)>.004);return x[max(0,i[0]-960):i[-1]+2400]
def level(x):
    n=2400;p=np.array([np.mean(x[i:i+n]**2) for i in range(0,len(x)-n,n//2)]);p=p[p>p.max()*.01];return .07/np.sqrt(p.mean())
def save(n,X,g=None):
    y=np.concatenate([z for x in X for z in (x*(g or level(x)),np.zeros(int(.7*R)))]);print(n,round(len(y)/R,1),np.abs(y).max());assert np.abs(y).max()<1
    w=wave.open('build/lit/send/'+n+'.wav','wb');w.setnchannels(1);w.setsampwidth(2);w.setframerate(R);w.writeframes((y*32767).astype('<i2').tobytes());w.close()
import os;os.makedirs('build/lit/send',exist_ok=True);r=random.SystemRandom();key={}
v=['today','related','stock'];r.shuffle(v)
for a,k in zip('123',v): save('Dog lines '+a,[load(f'build/lit/dogs/{i}-{k}.wav') for i in(1,2,3)]);key['Dog lines '+a]=k
v=['today','related'];r.shuffle(v)
for a,k in zip('12',v): save('New lines '+a,[load(f'build/lit/dogs/{i}-{k}.wav') for i in(4,5,6)]);key['New lines '+a]=k
v=['Rise','Half','Fall'];r.shuffle(v)
for a,k in zip('123',v): save('Cigars '+a,[load(f'build/lit/cig/{k}.wav')]);key['Cigars '+a]=k
json.dump(key,open('build/lit/key.json','w'))
