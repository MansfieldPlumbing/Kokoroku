import hashlib,re,sys
p='Kokoroku.psd1';s=open(p,encoding='utf8',newline='').read()
for f in('word-leans','lone-replies','question-endings'):
    h=hashlib.sha256(open('student/%s.txt'%f,'rb').read()).hexdigest().upper();s,n=re.subn(r"(student/%s\.txt'; Kind = '\w+'; SHA256 = ')[0-9A-F]{64}"%f,lambda m:m[1]+h,s);assert n==1
open(p,'w',encoding='utf8',newline='').write(s)
