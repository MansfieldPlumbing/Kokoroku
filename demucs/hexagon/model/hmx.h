// The matrix unit's integer instructions for QEMU, which has none. Each such packet in the code is replaced by a jump to a stub, and the stub calls
// hmx_do() with the caller's registers in save_. What they do is taken from the voice generator's kernels, whose results on the phone are on record: a tile is 64
// positions (32 rows, low and high byte of each halfword) by 32 channels; a multiply adds 32 inputs by 64 outputs of signed bytes to all 64 positions,
// reading from any row on into the next tile; a store takes one half of the outputs, scales by a power of two, rounds down, and saturates or wraps.
static int acc[64][64] __attribute__((aligned(256)));static V table[2];static u32 half;static u32 hmxn[4];
static u32 word_[8192][2];static u32 sites;static u32*stubs;
u32 save_[64] __attribute__((aligned(256)));
// With a host's help: hmx_host.c, a program outside QEMU, maps the same memory and does the multiplies with the PC's own instructions, some 20 times as
// fast. The guest puts what is to be done in a ring; only a store, which leaves results, waits until all is done.
struct ring_{volatile u32 put,done,quit,pad[29];volatile u32 op[1024][4];};static struct ring_*ring;static u8*mem_;
static void ask(u32 n,u32 a,u32 b,u32 c){u32 p=ring->put;while(p-ring->done>=1000);volatile u32*q=ring->op[p&1023];q[0]=n;q[1]=a;q[2]=b;q[3]=c;__asm__ volatile("syncht":::"memory");ring->put=p+1;}
static void mac(u32 s,u32 t,u32 u){u8*base=(u8*)(s&~2047u);u32 row=((s>>7)&15)*2+((s>>1)&1),dy=t&~2047u;const V*w=(V*)(u&~2047u);
 for(u32 m=0;m<32;m++){u32 r=m+row;const u8*p=base+(r>>5)*dy+((r&31)>>1)*128+(r&1)*2;
  for(u32 b=0;b<2;b++){const u8*q=p+b;V*a=(V*)acc[2*m+b],x0=a[0],x1=a[1];
   for(u32 k=0;k<8;k++,q+=16){V v=Q6_V_vsplat_R(q[0]|q[4]<<8|q[8]<<16|(u32)q[12]<<24);x0=Q6_Vw_vrmpyacc_VwVubVb(x0,v,w[k]);x1=Q6_Vw_vrmpyacc_VwVubVb(x1,v,w[8+k]);}
   a[0]=x0;a[1]=x1;}}}
static void leave(u32 s,int sat,int keep){u8*o=(u8*)s;V sh=Q6_Vw_vsub_VwVw(Q6_V_vsplat_R(24),Q6_Vuw_vlsr_VuwR(table[0],10)),top=Q6_V_vsplat_R(255),zero=Q6_V_vzero();
 u32*t=(u32*)&table[0];for(int c=0;c<32;c++)if((t[c]&0x3ff)||t[c]<0x400||t[c]>0x7800)die(21);
 for(u32 m=0;m<32;m+=2){V d=zero;for(u32 h=0;h<2;h++)for(u32 b=0;b<2;b++){V a=((V*)acc[2*(m+h)+b])[half];a=Q6_Vw_vasr_VwVw(Q6_Vw_vadd_VwVw(a,table[1]),sh);
   if(sat){a=Q6_Vw_vmax_VwVw(a,zero);a=Q6_Vw_vmin_VwVw(a,top);}else a=Q6_V_vand_VV(a,top);d=Q6_V_vor_VV(d,Q6_Vw_vasl_VwR(a,16*h+8*b));}
  ((V*)o)[m/2]=d;}
 if(!keep)half^=1;}
// Both tiles that a multiply names must lie in one 4 MB page of fast memory: on the phone anything else is a crash. fast_: where that memory starts, 0 for
// a layer that knows no fast memory.
static u32 fast_;static void page(u32 s,u32 t){if(!fast_)return;u32 a=(s&~2047u)-(u32)mem_-fast_,b=a+(t&~2047u);if((a^b)>>22)die(25);}
#define R(k) save_[k]
void hmx_do(void){u32 n=(u32*)R(31)-stubs;n/=16;u32 a=word_[n][0],b=word_[n][1];
 u32 m0=(u32)mem_;
 if(ring){
  if(a==0xa6e0c011)ask(1,0,0,0);
  else if((a&0xffe03fff)==0x920003fe)ask(2,R((a>>16)&31)-m0,0,0);
  else if((a&0xffe020ff)==0x920000f0){page(R((a>>16)&31),R((a>>8)&31));if((b&0xffe020ff)!=0x920020e8||(R((b>>8)&31)&2047)!=2047)die(22);ask(3,R((a>>16)&31)-m0,R((a>>8)&31),R((b>>16)&31)-m0);hmxn[0]++;}
  else{u32 k=a&15;ask(4,R((a>>16)&31)-m0,k==4||k==12,k>=8);u32 p=ring->put;while(ring->done!=p);if(ring->quit)die(24);__asm__ volatile("syncht":::"memory");hmxn[1]++;}
  return;}
 if(a==0xa6e0c011){V z=Q6_V_vzero();for(u32 k=0;k<128;k++)((V*)acc)[k]=z;half=0;}
 else if((a&0xffe03fff)==0x920003fe){table[0]=((V*)R((a>>16)&31))[0];table[1]=((V*)R((a>>16)&31))[1];}
 else if((a&0xffe020ff)==0x920000f0){page(R((a>>16)&31),R((a>>8)&31));if((b&0xffe020ff)!=0x920020e8||(R((b>>8)&31)&2047)!=2047)die(22);mac(R((a>>16)&31),R((a>>8)&31),R((b>>16)&31));hmxn[0]++;}
 else{u32 k=a&15;leave(R((a>>16)&31),k==4||k==12,k>=8);hmxn[1]++;}}
// A stub: r0 and r31 aside, off to hmx_all, both back, and on to the packet after.
extern u32 stub_[];
__asm__(".p2align 5\n.globl stub_\nstub_:\n{ memw(##save_+128) = r0 }\n{ memw(##save_+132) = r31 }\n{ r0 = ##hmx_all }\n{ callr r0 }\n{ r31 = memw(##save_+132) }\n{ r0 = memw(##save_+128) }\n"
 ".globl hmx_all\nhmx_all:\n{ r0 = ##save_ }\n{ memd(r0+#8) = r3:2 }\n{ memw(r0+#4) = r1 }\n{ memd(r0+#16) = r5:4 }\n{ memd(r0+#24) = r7:6 }\n{ memd(r0+#32) = r9:8 }\n{ memd(r0+#40) = r11:10 }\n{ memd(r0+#48) = r13:12 }\n{ memd(r0+#56) = r15:14 }\n"
 "{ memd(r0+#64) = r17:16 }\n{ memd(r0+#72) = r19:18 }\n{ memd(r0+#80) = r21:20 }\n{ memd(r0+#88) = r23:22 }\n{ memd(r0+#96) = r25:24 }\n{ memd(r0+#104) = r27:26 }\n{ memw(r0+#112) = r28 }\n{ memw(r0+#116) = r29 }\n{ memw(r0+#124) = r31 }\n"
 "{ r1 = memw(r0+#128) }\n{ memw(r0+#0) = r1 }\n{ r3:2 = c1:0 }\n{ memd(r0+#136) = r3:2 }\n{ r3:2 = c3:2 }\n{ memd(r0+#144) = r3:2 }\n{ r2 = p3:0 }\n{ memw(r0+#152) = r2 }\n{ r2 = usr }\n{ memw(r0+#156) = r2 }\n"
 "{ r29 = add(r29,#-256) }\n{ call hmx_do }\n{ r0 = ##save_ }\n{ r3:2 = memd(r0+#136) }\n{ c1:0 = r3:2 }\n{ r3:2 = memd(r0+#144) }\n{ c3:2 = r3:2 }\n{ r2 = memw(r0+#152) }\n{ p3:0 = r2 }\n{ r2 = memw(r0+#156) }\n{ usr = r2 }\n"
 "{ r1 = memw(r0+#4) }\n{ r3:2 = memd(r0+#8) }\n{ r5:4 = memd(r0+#16) }\n{ r7:6 = memd(r0+#24) }\n{ r9:8 = memd(r0+#32) }\n{ r11:10 = memd(r0+#40) }\n{ r13:12 = memd(r0+#48) }\n{ r15:14 = memd(r0+#56) }\n"
 "{ r17:16 = memd(r0+#64) }\n{ r19:18 = memd(r0+#72) }\n{ r21:20 = memd(r0+#80) }\n{ r23:22 = memd(r0+#88) }\n{ r25:24 = memd(r0+#96) }\n{ r27:26 = memd(r0+#104) }\n{ r28 = memw(r0+#112) }\n{ r29 = memw(r0+#116) }\n{ r31 = memw(r0+#124) }\n{ jumpr r31 }\n");
static u32 jump_(u32*from,u32*to){int d=(int)(to-from);u32 x=(u32)d&0x3fffff;return 0x5800c000|((x>>13)&0x1ff)<<16|(x&0x1fff)<<1;}
// Goes through n words at c. place is room for 64 bytes a site, near the code.
static void hmx_patch(u32*c,u32 n,u32*place){stubs=place;for(u32 i=0;i<n;i++){u32 w=c[i],x=w&0xffffffff,len=0;
  if(x==0xa6e0c011||((w&0xffe03fff)==0x920003fe))len=1;else if((w&0xffe020ff)==0x920000f0&&(w&0xc000)==0x4000)len=2;else if((w&0xffe020f0)==0xa6e00000&&((w&15)==4||(w&15)==12||(w&15)==6||(w&15)==14))len=1;
  if(!len)continue;if(sites>=8192)die(23);u32*s=place+16*sites;word_[sites][0]=w;word_[sites][1]=len==2?c[i+1]:0;for(int k=0;k<11;k++)s[k]=stub_[k];s[11]=jump_(s+11,c+i+len);c[i]=jump_(c+i,s);if(len==2){c[i+1]=0x7f00c000;i++;}sites++;}}
