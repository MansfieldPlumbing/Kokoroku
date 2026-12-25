// Runs a schedule of V73 kernels in qemu-hexagon (user mode). No libc. argv: memory image, bytes of memory.
// With a third word, anything: the image's file is the memory itself, 64 KB longer than told, and hmx_host.c works on it too.
// Image: words 0 steps, 1 first step's offset, 2 answer's offset, 3 answer's bytes, 4 code's offset, 5 its bytes with the stubs, 6 the stubs' offset (hmx.h), 7 fast memory's offset or 0. A step is 8 words: kind, then 7 arguments; places are
// offsets into the memory. Kinds: 1 kernel (code, r0, r1, r2, r3)   5 kernel whose r2 is a number   6 copy, in place of the phone's DMA   8 matrix kernel (code, r0 .. r5; r4 a number)
//   9 kernel whose r1 and r2 are numbers   10 kernel whose r4 is a number
// QEMU has no matrix unit: hmx.h does what its instructions do. Answer: 3 counters for each step, then the answer's bytes.
#include <hexagon_types.h>
#include <hvx_hexagon_protos.h>
typedef unsigned u32; typedef unsigned char u8; typedef unsigned short u16; typedef HVX_Vector V; typedef HVX_VectorPair W;
static long sys(long n,long a,long b,long c,long d,long e,long f){register long r6 __asm__("r6")=n;register long r0 __asm__("r0")=a;register long r1 __asm__("r1")=b;register long r2 __asm__("r2")=c;register long r3 __asm__("r3")=d;register long r4 __asm__("r4")=e;register long r5 __asm__("r5")=f;__asm__ volatile("trap0(#1)":"+r"(r0):"r"(r6),"r"(r1),"r"(r2),"r"(r3),"r"(r4),"r"(r5):"memory");return r0;}
static void die(int c){for(;;)sys(94,c,0,0,0,0,0);}
static void put(const u8*p,long n){while(n>0){long g=sys(64,1,(long)p,n>(1<<20)?(1<<20):n,0,0,0);if(g<=0)die(4);p+=g;n-=g;}}
#define CTR(n,w) static u32 n(void){register u32 r __asm__("r0");__asm__ volatile(".word " #w:"=r"(r)::"memory");return r;}
CTR(pkt,0x6a14c000) CTR(ins,0x6a15c000) CTR(hvx,0x6a16c000)
#include "hmx.h"
typedef void(*k4)(void*,void*,void*,void*);
typedef void(*k6)(void*,void*,void*,void*,u32,void*);
static u8*M;
// Copies (the phone's DMA). Words: 0 from, 1 to, 2 bytes, 3 how many times, 4 and 5 bytes from one time to the next, from and to.
static void copy(u32*a){for(u32 t=0;t<a[3];t++){V*x=(V*)(M+a[0]+t*a[4]),*y=(V*)(M+a[1]+t*a[5]);for(u32 n=a[2]/128;n;n--)*y++=*x++;}}

void run(long*sp){long n=0,g;const char*s=(char*)sp[3];long size=0;while(*s)size=size*10+(*s++-'0');int shared=sp[0]>3;long f=sys(56,-100,sp[2],shared?2:0,0,0,0);if(f<0)die(3);
 long mem;if(shared){mem=sys(222,0,size+65536,3,1,f,0);if((u32)mem>0xfffff000u||(mem&65535))die(7);M=(u8*)mem;mem_=M;ring=(struct ring_*)(M+size);}
 else{mem=sys(222,0,size+65536+(1<<20),3,0x22,-1,0);M=(u8*)((mem+65535)&~65535);while((g=sys(63,f,(long)(M+n),1<<20,0,0,0))>0)n+=g;}u32*h=(u32*)M;u32*cnt=(u32*)sys(222,0,12*h[0]+65536,3,0x22,-1,0);
 fast_=h[7];hmx_patch((u32*)(M+h[4]),(h[6]-h[4])/4,(u32*)(M+h[6]));if(sys(226,(long)(M+h[4]),h[5],7,0,0,0)<0)die(5);
 for(u32 i=0;i<h[0];i++){u32*q=(u32*)(M+h[1])+8*i,a=pkt(),b=ins(),c=hvx();
  if(q[0]==1)((k4)(M+q[1]))(M+q[2],M+q[3],M+q[4],M+q[5]);else if(q[0]==5)((k4)(M+q[1]))(M+q[2],M+q[3],(void*)q[4],M+q[5]);else if(q[0]==8)((k6)(M+q[1]))(M+q[2],M+q[3],M+q[4],M+q[5],q[6],M+q[7]);else if(q[0]==10)((k6)(M+q[1]))(M+q[2],M+q[3],M+q[4],M+q[5],q[6],M);else if(q[0]==9)((k4)(M+q[1]))(M+q[2],(void*)q[3],(void*)q[4],M+q[5]);else if(q[0]==6)copy((u32*)(M+q[1]));else die(6);
  cnt[3*i]=pkt()-a;cnt[3*i+1]=ins()-b;cnt[3*i+2]=hvx()-c;}
 put((u8*)cnt,12*h[0]);put(M+h[2],h[3]);die(0);}
__asm__(".globl _start\n_start:\n{ r0 = r29 }\n{ r29 = add(r29,#-64) }\n{ r29 = and(r29,#-128) }\n{ call run }\n");
