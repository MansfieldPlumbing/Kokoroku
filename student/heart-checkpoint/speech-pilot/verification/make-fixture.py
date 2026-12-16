# Fixture generation only. No Python in the score-transfer runtime.
import ctypes as c, wave, csv, pathlib
root=pathlib.Path(__file__).parent/'fixtures'; root.mkdir(exist_ok=True)
lib=c.CDLL('libespeak.so.1')
class ID(c.Union): _fields_=[('number',c.c_int),('name',c.c_char_p),('string',c.c_char*8)]
class Event(c.Structure): _fields_=[('type',c.c_int),('unique_identifier',c.c_uint),('text_position',c.c_int),('length',c.c_int),('audio_position',c.c_int),('sample',c.c_int),('user_data',c.c_void_p),('id',ID)]
CB=c.CFUNCTYPE(c.c_int,c.POINTER(c.c_short),c.c_int,c.POINTER(Event))
lib.espeak_Initialize.argtypes=[c.c_int,c.c_int,c.c_char_p,c.c_int];lib.espeak_Initialize.restype=c.c_int
rate=lib.espeak_Initialize(2,0,None,3);assert rate>0
lib.espeak_SetVoiceByName.argtypes=[c.c_char_p];assert lib.espeak_SetVoiceByName(b'en-us')==0
lib.espeak_SetSynthCallback.argtypes=[CB]
lib.espeak_Synth.argtypes=[c.c_void_p,c.c_size_t,c.c_uint,c.c_int,c.c_uint,c.c_uint,c.POINTER(c.c_uint),c.c_void_p]
for name,text in [('plain','We need more time.'),('emphasis','We <prosody rate="65%" pitch="+30%">need</prosody> more <prosody rate="85%" pitch="-15%">time</prosody>.')]:
    pcm=bytearray();events=[]
    @CB
    def cb(wav,n,ev):
        if wav and n: pcm.extend(c.string_at(wav,n*2))
        i=0
        while ev[i].type:
            e=ev[i];events.append((e.type,e.text_position,e.length,e.audio_position,e.sample,bytes(e.id.string).decode('utf8','replace') if e.type==7 else ''));i+=1
        return 0
    lib.espeak_SetSynthCallback(cb)
    buf=c.create_string_buffer(text.encode());assert lib.espeak_Synth(buf,len(buf),0,1,0,1|16, None,None)==0
    lib.espeak_Synchronize()
    with wave.open(str(root/(name+'.wav')),'wb') as f:f.setparams((1,2,rate,0,'NONE','not compressed'));f.writeframes(pcm)
    with (root/(name+'-events.csv')).open('w') as f:
        w=csv.writer(f);w.writerow(['Type','TextPosition','Length','AudioMs','Sample','Phone']);w.writerows(events)
    print(name,rate,len(pcm)//2,events)
lib.espeak_Terminate()
