# Study only: event model of the 256 main section. Matrix convolutions, one DMA queue, three hands, optional fourth context.
# Convolution times: 9.4 cycles a pair plus a store cost, scaled to the measured 28.39 ms. Hand times: cycles per row pair.
import itertools
CLK=1478.4
def conv_us(K,scale): return (32*K*8*9.4+8*32*16)/CLK*scale
def run(order=(11,7,3),rate=38.0,hc=47.0,blocks=111,resident=(),scale=None,extra_dma=0.0,extra_hmx=0.0,over=0.12,gap=2):
    raw=sum(conv_us(K,1) for K in order)*6*blocks/1e3; sc=scale or 28.39/raw
    seq=[K for st in range(6) for K in order]
    hands=(3,3,2); now=0.0; hmx=0.0; convdone=[]; ph=[[0.0]*0 for _ in hands]; handfree=[0.0]*3; phase=[[] for _ in hands]
    ready=[0.0]*3; dmafree=0.0; wd=wh=0.0; busy=[0.0]*3; N=18*blocks
    slotready={i:0.0 for i in range(3)}
    for i in range(N):
        K=seq[i%18]; b=i%3
        gate=max(phase[h][i-gap] for h in range(3)) if i>=gap else 0.0
        t0=hmx; t1=max(t0,gate); wh+=t1-t0
        t2=max(t1,slotready[b]); wd+=t2-t1
        e=t2+conv_us(K,sc)+over+extra_hmx/N*1e3; hmx=e; convdone.append(e)
        if K not in resident:
            size=K*65536; s=max(e,dmafree)
            if i%18 in(2,8): s+=131072/rate/1e3+0.2+extra_dma/(2*blocks)/rate*1e3
            dmafree=s+size/rate/1e3+0.2; slotready[b]=dmafree
        else: slotready[b]=0.0
        for h,n in enumerate(hands):
            s=max(e,phase[h][-1] if phase[h] else 0.0); d=n*128*hc/CLK+(1.5 if h==2 else 0)+0.1; busy[h]+=d; phase[h].append(s+d)
    return hmx/1e3,wd/1e3,wh/1e3,[x/1e3 for x in busy]
def show(n,**o):
    t,wd,wh,b=run(**o); print(f'{n:64s} {t:6.2f} ms  wait weights {wd:5.2f}  wait hands {wh:5.2f}  hands {b[0]:.1f} {b[1]:.1f} {b[2]:.1f}')
if __name__=='__main__':
    print('measured: about 33.6 ms of the run, weights 2.44 + tensors 0.87, hands 1.02')
    for r in(28,30,32,34,36,40,48): show(f'rate {r} GB/s',rate=r)
    for r in(30,32,34):
        for o in itertools.permutations((11,7,3)): show(f'rate {r} order {o}',rate=r,order=o)
        show(f'rate {r} kernel 3 resident',rate=r,resident=(3,)); show(f'rate {r}, source har tensors (72 MB) too',rate=r,extra_dma=72e6/1e6); 
    for hc in(35,47,55,65): show(f'hands {hc} cycles a row pair, rate 32',hc=hc,rate=32)
