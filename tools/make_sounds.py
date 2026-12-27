# Original synthesized loops (no third-party recordings). Run from the project root.
import numpy as np, wave, subprocess, os
R,T=22050,20; N=R*T; t=np.arange(N)/R; g=np.random.default_rng(7)
def noise(lo,hi,tilt):
    f=np.fft.rfftfreq(N,1/R); S=np.fft.rfft(g.standard_normal(N))*((f>lo)&(f<hi))/np.maximum(f,20)**tilt
    x=np.fft.irfft(S,N); return x/x.std()
def lfo(k,p=0): return .5+.5*np.sin(2*np.pi*k*t/T+p)
def events(n,d,make,a,b):
    y=np.zeros(N)
    for _ in range(n):
        m=int(R*d*g.uniform(.5,1.5)); y[:m]+=make(m)*g.uniform(a,b); y=np.roll(y,g.integers(N))
    return y
decay=lambda m,k: np.exp(-np.linspace(0,k,m))
click=lambda m: g.standard_normal(m)*decay(m,8)
drip=lambda m: np.sin(2*np.pi*g.uniform(900,1800)*np.arange(m)/R)*decay(m,9)
thunder=lambda m: noise(20,160,.5)[:m]*decay(m,5)*np.minimum(1,np.arange(m)/(R*.1))
rain=noise(400,9000,.3)+events(2500,.006,click,1,4)
out=dict(rain=rain, storm=rain*.7+events(3,2.5,thunder,5,8),
 wind=noise(60,900,1)*(.3+lfo(2)*lfo(5,1)), ocean=noise(40,2500,.8)*(.15+lfo(3)**3),
 fire=.5*noise(30,300,1)+events(300,.01,click,2,9),
 night=.15*noise(50,600,1)+.8*np.sin(2*np.pi*4200*t)*(np.sin(2*np.pi*30*t)>0)*(lfo(16)>.7),
 cave=.3*noise(30,250,1)+events(25,.35,drip,2,5))
tone=lambda f,m: np.sin(2*np.pi*f*np.arange(m)/R)
env=lambda m: np.sin(np.linspace(0,np.pi,m))
chirp=lambda m: np.sin(2*np.pi*np.cumsum(np.linspace(*g.uniform(2000,5000,2),m))/R)*env(m)
caw=lambda m: np.sign(tone(g.uniform(500,650),m))*(.5+.5*noise(500,3000,0)[:m])*env(m)
hoot=lambda m: tone(g.uniform(320,380),m)*env(m)
boom=lambda m: noise(30,90,0)[:m]*decay(m,4)*np.minimum(1,np.arange(m)/(R*.3))
bell=lambda m: (tone(660,m)+.5*tone(1320,m)+.3*tone(1780,m))*decay(m,5)
air=noise(80,600,1)*(.4+.6*lfo(3))
beat=(np.exp(-((t%1)-.1)**2/.001)+.7*np.exp(-((t%1)-.35)**2/.001))*tone(55,N)
drone=tone(55,N)+tone(58,N)*lfo(2)+.4*tone(233,N)*lfo(3,2)
out.update(forest=.3*air+events(60,.15,chirp,1,4), village=.25*air+events(25,.15,chirp,1,3)+events(3,2.5,bell,1,2),
 beach=out['ocean']+.3*noise(2000,8000,.3)*lfo(3)**4, crows=.2*air+events(12,.3,caw,1,2), darkforest=.5*air+events(7,.6,hoot,2,4),
 creepy=drone+.3*air, distant=.2*air+events(6,1.5,boom,2,4), tense=3*beat+.5*drone, fireplace=.25*noise(30,200,1)+events(120,.012,click,2,6),
 window=noise(200,2500,.6)+events(120,.04,drip,1,3))
a=np.zeros((256,256,4),np.uint8); a[...,3]=g.integers(0,16,(256,256))
subprocess.run(['ffmpeg','-v','error','-y','-f','rawvideo','-pix_fmt','rgba','-s','256x256','-i','-','-frames:v','1','assets/paper.png'],input=a.tobytes(),check=True)
for k,x in out.items():
    x=np.clip(x/np.percentile(abs(x),99.9)*.7,-1,1)
    with wave.open('a.wav','wb') as w:
        w.setparams((1,2,R,0,'NONE','')); w.writeframes((x*32767).astype('<i2').tobytes())
    subprocess.run(['ffmpeg','-v','error','-y','-i','a.wav','-c:a','libvorbis','-q:a','2',f'assets/audio/{k}.ogg'],check=True)
os.remove('a.wav')
