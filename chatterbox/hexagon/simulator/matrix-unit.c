// The matrix unit's stand-in outside QEMU: maps the runner's memory (a file) and does what hmx.h puts in the ring, the same whole-number sums as there.
//   gcc -O3 -march=native matrix-unit.c -o matrix-unit      ./matrix-unit <file> <bytes of memory, the ring after them>
#include <stdint.h>
#include <stdlib.h>
#include <stdio.h>
#include <string.h>
#include <fcntl.h>
#include <unistd.h>
#include <sys/mman.h>
#include <sys/prctl.h>
#include <signal.h>
#include <immintrin.h>
typedef uint32_t u32; typedef uint8_t u8; struct ring{volatile u32 put,done,quit,pad[29];volatile u32 op[1024][4];};
static __m512i acc[64][4]; static u32 scale[32]; static int32_t bias[32]; static u32 half;
static void mac(const u8*M,u32 s,u32 t,u32 u){const u8*base=M+(s&~2047u);u32 row=((s>>7)&15)*2+((s>>1)&1);int32_t dy=(int32_t)(t&~2047u);const __m512i*w=(const __m512i*)(M+(u&~2047u));
 for(u32 m=0;m<32;m++){u32 r=m+row;const u8*p=base+(int64_t)(r>>5)*dy+((r&31)>>1)*128+(r&1)*2;__m512i v0=_mm512_loadu_si512(p),v1=_mm512_loadu_si512(p+64);
  for(u32 b=0;b<2;b++){__m128i i0=_mm512_cvtepi32_epi8(b?_mm512_srli_epi32(v0,8):v0),i1=_mm512_cvtepi32_epi8(b?_mm512_srli_epi32(v1,8):v1);u32 x[8];_mm_storeu_si128((__m128i*)x,i0);_mm_storeu_si128((__m128i*)(x+4),i1);
   __m512i*a=acc[2*m+b],a0=a[0],a1=a[1],a2=a[2],a3=a[3];
   for(u32 k=0;k<8;k++){if(!x[k])continue;__m512i v=_mm512_set1_epi32((int)x[k]);a0=_mm512_dpbusd_epi32(a0,v,w[2*k]);a1=_mm512_dpbusd_epi32(a1,v,w[2*k+1]);a2=_mm512_dpbusd_epi32(a2,v,w[16+2*k]);a3=_mm512_dpbusd_epi32(a3,v,w[17+2*k]);}
   a[0]=a0;a[1]=a1;a[2]=a2;a[3]=a3;}}}
static void leave(u8*o,int sat,int keep){__m512i sh[2],bi[2],top=_mm512_set1_epi32(255),zero=_mm512_setzero_si512();
 for(int c=0;c<32;c++)if((scale[c]&0x3ff)||scale[c]<0x400||scale[c]>0x7800){fprintf(stderr,"scale %x\n",scale[c]);exit(21);}
 for(int q=0;q<2;q++){sh[q]=_mm512_sub_epi32(_mm512_set1_epi32(24),_mm512_srli_epi32(_mm512_loadu_si512(scale+16*q),10));bi[q]=_mm512_loadu_si512(bias+16*q);}
 for(u32 m=0;m<32;m+=2)for(int q=0;q<2;q++){__m512i d=zero;for(u32 h=0;h<2;h++)for(u32 b=0;b<2;b++){__m512i a=_mm512_add_epi32(acc[2*(m+h)+b][2*half+q],bi[q]);a=_mm512_sllv_epi32(_mm512_srav_epi32(a,_mm512_max_epi32(sh[q],zero)),_mm512_max_epi32(_mm512_sub_epi32(zero,sh[q]),zero));     // below nothing: to the left
   if(sat){a=_mm512_max_epi32(a,zero);a=_mm512_min_epi32(a,top);}else a=_mm512_and_si512(a,top);d=_mm512_or_si512(d,_mm512_slli_epi32(a,16*h+8*b));}
  _mm512_storeu_si512(o+64*m+64*q,d);}
 if(!keep)half^=1;}
int main(int n,char**a){prctl(PR_SET_PDEATHSIG,SIGKILL);long size=atol(a[2]);int f=open(a[1],O_RDWR);u8*M=mmap(0,size+65536,PROT_READ|PROT_WRITE,MAP_SHARED,f,0);if(M==MAP_FAILED)return 1;struct ring*R=(struct ring*)(M+size);u32 at=0;long idle=0;
 for(;;){if(R->put==at){if(++idle>20000){usleep(50);}else _mm_pause();continue;}idle=0;volatile u32*q=R->op[at&1023];
  switch(q[0]){case 1:memset(acc,0,sizeof acc);half=0;break;case 2:memcpy(scale,M+q[1],128);memcpy(bias,M+q[1]+128,128);break;case 3:mac(M,q[1],q[2],q[3]);break;case 4:leave(M+q[1],q[2],q[3]);break;default:return 2;}
  __asm__ volatile("":::"memory");R->done=++at;}}
