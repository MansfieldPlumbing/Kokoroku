# Study only: three independent ceilings, each resource alone, per 35.325 s. Inputs: emitted counts and measured rates.
A=35.325e3; CLK=1478.4e3 # cycles per ms
T128,T256=5299,884
pairs={'Main256':T256*18*7*32,'Main128':T128*18*7*8,'Noise128':T128*6*11*8,'Noise256':T256*6*7*32,'Tail':T128*144}
stores={'Main256':T256*18*32,'Main128':T128*18*8,'Noise128':T128*6*8,'Noise256':T256*6*16,'Tail':T128*24}
meas={'Main256':28.39,'Main128':41.13,'Noise128':19.24,'Noise256':8.14}
fronts=2.86+1.30+2.15+4.93
tot=0
for k in pairs:
    p=pairs[k]*9.4/CLK; m=meas.get(k); tot+=p
    print(f'{k:9s} pairs {pairs[k]/1e6:6.3f} M  at 9.4 cycles {p:5.1f} ms', f'measured {m:5.1f} ms, {(m*CLK-pairs[k]*9.4)/stores[k]:.1f} cycles a store left' if m else '')
tm=sum(meas.values())+fronts+pairs['Tail']*9.4/CLK+T128*24*15/CLK
print(f'matrix: as emitted {tm:.1f} ms = {A/tm:.0f}x;  pairs only {tot+fronts:.1f} ms = {A/(tot+fronts):.0f}x')
half=(pairs['Main128']+pairs['Noise128'])/2*9.4/CLK
print(f'matrix with two tiles a crouton in both 128 sections: -{half:.1f} ms -> {tm-half:.1f} ms = {A/(tm-half):.0f}x')
rp={'Main128':T128*18*64,'Noise128':T128*6*64,'Main256':T256*18*128,'Noise256':T256*6*128}; R=sum(rp.values())
print('row pairs',{k:round(v/1e6,2) for k,v in rp.items()},round(R/1e6,2))
other=(2.8+1.73+.4)+4.7+7.5+7  # mean and copies, tail, source and har layout, front and noise combines: ms on four hands
for n,c in (('unit floor: fill 10, combine 2.5 packets',12.5*2/4),('today scheduled: fill 12.67, combine 4.75',17.42*2/4),('new scheduled: 12.67 and 2.85',15.52*2/4)):
    v=R*c/CLK; print(f'vector, {n}: {v:.1f} + {other:.1f} other = {v+other:.1f} ms = {A/(v+other):.0f}x')
hands=52.1+18.9+6.3+R*0+rp['Main256']*47/CLK/4+other-4.93+0.0
print(f'vector, at today\'s measured cycles: {hands:.1f} ms = {A/hands:.0f}x')
for r in (28,37,55): print(f'DDR 1964 MB at {r} GB/s: {1964/r:.1f} ms = {A/(1964/r):.0f}x; with live-only state 1807 MB {1807/r:.1f} ms')
print('DMA state', 7*2*(5.472+2.458+3.473+5.243),'MB; live-only',7*(1.70+9.17))
