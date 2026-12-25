# Every packet of a library: LLVM reads it, LLVM's assembler takes it back, and no packet has its only memory operation outside slot 0, which once hung the phone.
#   python check_code.py <library or kernel files>          The matrix unit's words are only counted: LLVM doesn't know them.
import struct,re,subprocess,sys,tempfile,os
code=b''.join(open(f,'rb').read() for f in sys.argv[1:]); os.chdir(tempfile.mkdtemp())
W=[w for w, in struct.iter_unpack('<I',code)]; open('code.s','w').write('.text\nf:\n'+''.join('.word 0x%08x\n'%w for w in W)); A='clang --target=hexagon -mcpu=hexagonv73 -mhvx -c '
subprocess.run(A+'code.s -o code.o',shell=True,check=True); t=subprocess.run('llvm-objdump-18 -d --mcpu=hexagonv73 --mattr=+hvxv73,+hvx-length128b code.o',shell=True,capture_output=True,text=True).stdout
txt={int(m[1],16):m[2] for m in re.finditer(r'^\s*([0-9a-f]+):\s*(?:[0-9a-f]{2}[ \t]){4}\s*[0-9a-f]{8} ?(.*)$',t,re.M)}
n=matrix=bad=0; first=0; out=[]
for i,w in enumerate(W):
    if w&0xC000 not in(0xC000,0): continue
    L=[txt.get(4*k,'?') for k in range(first,i+1)]; first=i+1; n+=1
    if '<unknown>' in L[0] and W[i]>>24 in(0xa6,0x92): matrix+=1; continue
    if '?' in L or any('<unknown>' in l for l in L): bad+=1; print('unknown',L); continue
    mem=[k for k,l in enumerate(L) if re.search(r'\b(?:v|mx)?mem\w*\(',l)]
    if len(mem)==1 and mem[0]!=len(L)-1: bad+=1; print('memory operation outside slot 0',L)
    p=re.sub(r'0x[0-9a-f]+ <[^>]*>','f','\n'.join(L)); out.append(re.sub(r'(loop[01]\()0x[0-9a-f]+',r'\1f',p))
open('again.s','w').write('.text\nf:\n'+'\n'.join(out)+'\n'); r=subprocess.run(A+'again.s -o again.o',shell=True,capture_output=True,text=True); bad+=r.stderr.count('error:')
print(n,'packets,',matrix,'of them for the matrix unit,',bad,'wrong'); print(r.stderr[:1500]); sys.exit(bad>0)
