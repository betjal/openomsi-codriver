import wave, math, struct, sys
sr=22050
def bell(f,t0,dur,amp,n):
    out=[0.0]*n
    for i in range(int(t0*sr), min(n,int((t0+dur)*sr))):
        t=i/sr-t0
        env=min(1,t/0.004)*math.exp(-t*3.2)
        v=(math.sin(2*math.pi*f*t)+0.35*math.sin(2*math.pi*2.0*f*t)*math.exp(-t*6)+0.12*math.sin(2*math.pi*3.01*f*t)*math.exp(-t*9))
        out[i]+=amp*env*v
    return out
n=int(1.6*sr)
a=bell(783.99,0.0,1.6,0.45,n)   # G5
b=bell(659.25,0.42,1.18,0.45,n) # E5
s=[x+y for x,y in zip(a,b)]
for i in range(n-int(0.05*sr),n): s[i]*= (n-i)/(0.05*sr)
m=max(abs(x) for x in s); s=[x/m*0.8 for x in s]
w=wave.open(sys.argv[1],'wb'); w.setnchannels(1); w.setsampwidth(2); w.setframerate(sr)
w.writeframes(b''.join(struct.pack('<h',int(x*32767)) for x in s)); w.close()
