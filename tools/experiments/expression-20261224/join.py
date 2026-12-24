import sys;sys.path.insert(0,'build/lit');exec(open('build/lit/mix.py').read().split('def level')[0])
for f in sys.argv[1:]:
    x=load(f);print(f.split('/')[-1],'peak %.2f'%np.abs(x).max(),'biggest step %.3f'%np.abs(np.diff(x)).max(),'level per 25 ms:',' '.join('%d'%(20*np.log10(np.sqrt((x[i:i+600]**2).mean())+1e-5)) for i in range(0,18000,600)))
