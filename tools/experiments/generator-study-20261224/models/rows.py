import struct,glob,json
b='C:/Dev/Kokoroku-Heart-release-assets/hexagon-sound/study/'
names=['lockwait','hmx','idle/stretch(t4 at 12)','fill','combine','mean/out','input']
for d in ['pt-off/cool1','pt-off/warm1','pt-live/cool1']:
    lay=json.load(open(b+d+'/profile-layout.json')); f=glob.glob(b+d+'/device-output*.bin')[0]
    data=open(f,'rb').read(); scratch=lay['LockstepTelemetryOffset']-60928
    h=[scratch+x for x in range(64,192) if struct.unpack_from('<I',data,scratch+x)[0]==0x31554D50]
    h=h[0]-0
    print(d,[k for k in lay if 'ock' in k],lay.get('LockstepThreads'))
    for r,n in enumerate(['c128','n128','n256']):
        for t in range(6):
            v=struct.unpack_from('<8I',data,h+60928-4096*r+32*t)
            print(' ',n,t,' '.join('%s=%.2f'%(a,x/19200) for a,x in zip(['wait0','s4','s8','s12','s16','s20','s24'],v)))
