import pickle,sys;M,terms,c=pickle.load(open('build/lm.pkl','rb'))
import re
w=sorted((a,b) for a,b in M[1].items() if c[a]>=10 and re.fullmatch(r"[a-z']+",a) and abs(b)>=.03)
o=["# How strongly readers lean on a word, from 0 to about 3: the middle, what each kind of place adds (StudentContext, by number), and what each word adds.",
"# Learned from 502,547 words by 225 readers: the Helsinki prosody corpus over LibriTTS (CC BY 4.0). In readers not used it foretells 41% of the leaning.",
"middle %.3f"%M[0]]+["place %d %.3f"%(t,b) for t,b in zip(terms,M[2]) if t and abs(b)>=.03]+["%s %.2f"%x for x in w]
open('student/word-leans.txt','w',encoding='utf8',newline='\n').write('\n'.join(o)+'\n');print(len(w),len(o))
