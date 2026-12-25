# Runs the emulated job in QEMU, with hmx.h for the matrix unit, and keeps the six stems that the phone must leave: expected.pcm.
#   python expect.py <emulated folder> <where to> [stems.npy to compare with]
import sys,json,os,numpy as np
import v73; E,O=sys.argv[1:3]; v73.K=E+'/'
L=json.load(open(E+'/runner-layout.json')); M=json.load(open(E+'/layers.json')); p=v73.Prog(); p.v0=vt=p.room(L['VtcmBytes'],1<<22); p.fast=L['VtcmBytes']; w=p.data(open(E+'/weights.bin','rb').read(),4096); y=p.room(L['OutputBytes'],4096)
p.kernel('job',vt,w,0,0); p.steps[-1][0]=8; p.steps[-1][6]=1; p.steps[-1][7]=y; n=2*L['Samples']; p.want(y,n); p.run(tag='wholejob'); r=p.ans; print('%.0f s, done %d'%(p.sec,int.from_bytes(r[44:48],'little')))
T=M['Threads']; H=M['Head']; names=M['Layers']; rows=[np.frombuffer(r[M['Ticks']+(M['Turns']-1)*T*M['Row']+t*M['Row']:][:8*(len(names)+1)],'<u8').astype('i8') for t in range(T)]; d=[np.diff(x)&0xffffffff for x in rows]
json.dump([dict(zip(names,x.tolist())) for x in d],open(O+'/packets.json','w'),indent=1); print('M packets a thread:',['%.1f'%(x.sum()/1e6) for x in d])
open(O+'/answer.bin','wb').write(r); pcm=r[H:]; open(O+'/expected.pcm','wb').write(pcm)
if len(sys.argv)>3: s=np.frombuffer(pcm,'<i2').reshape(6,-1,2)[:,:343980].transpose(0,2,1)*M['Step']; b=np.load(sys.argv[3]); print('the same six stems' if (s.astype('f4')==b).all() else 'DIFFERENT in %d of %d samples, by at most %.2g'%((s.astype('f4')!=b).sum(),b.size,abs(s-b).max()))
