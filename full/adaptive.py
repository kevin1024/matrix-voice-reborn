"""Integer reference for the three-coefficient symmetric TV canceller."""
from acoustics import source, db
from dual import beam, delays, mix
import random

LIMIT = (256,384,256)
def clamp(x,n):
    return max(-n,min(n,x))

class Filter:
    def __init__(self, tuned=True):
        self.tuned = tuned
        self.index = 0
        self.a = [0]*4
        self.b = [0]*8
        self.w = [0]*3

    def step(self,a,b,mode,k=0,index=None):
        if index is None:
            index = self.index
        self.index = (index+1)%512
        phase = ((index&1)<<2) | (index&2) | ((index&4)>>2)
        x = [self.b[3],(self.b[1]+self.b[5])//2,(b+self.b[7])//2]
        target = self.a[3]
        error = target - sum(v*w for v,w in zip(x,self.w))//1024
        self.a = [a]+self.a[:3]
        self.b = [b]+self.b[:7]
        if mode in (0,3):
            self.w = [0]*3
        elif mode==1 and abs(error)>=16 and max(map(abs,x))>=256:
            for j,v in enumerate(x):
                w = self.w[j]
                if self.tuned and abs(w) >= LIMIT[j]*(56+phase)//64:
                    self.w[j] -= 1 if w>0 else -1
                elif abs(v)>=64:
                    self.w[j] = clamp(self.w[j]+(1 if v*error>0 else -1),LIMIT[j])
        if mode==2:
            return max(-32768,min(32767,error))
        return mix(a,b,k)

def paired(samples,angle):
    a,b = delays(0),delays(angle)
    return [(beam(samples,i,a,a),beam(samples,i,b,b)) for i in range(8,520)]

def power(pairs,weights):
    f = Filter()
    f.w = weights[:]

    for a,b in pairs[-8:]:
        f.step(a,b,2)
    return sum(f.step(a,b,2)**2 for a,b in pairs)

def scene(angle, distance, bins, phase, reflection):
    direct = source(angle, distance, bins=bins)
    if not reflection:
        return direct
    # One delayed image source, 40% pressure at the array centre.
    echo = source(angle+105, distance+2, bins=bins, phase=phase)
    return [[v+round(.4*r) for v,r in zip(row,refl)]
            for row,refl in zip(direct,echo)]

def experiment():
    print('reflection,angle,error,weights,speech_dB,tv_dB,adaptive_SIR_gain_dB,fixed_SIR_gain_dB')
    for reflected in (False,True):
        for angle in (0,30,60,90,120,180):
            for error in (0,-15):
                steering = angle+error
                train = paired(scene(angle,.30,range(13,112,7),-.71,reflected),steering)
                tv = paired(scene(angle,.30,range(10,109,7),-.71,reflected),steering)
                sp = paired(scene(0,4.572,range(10,109,7),-1.13,reflected),steering)
                f = Filter()
                for a,b in train*8:
                    f.step(a,b,1)
                def change(pairs):
                    ref = sum(a*a for a,b in pairs)
                    return db(power(pairs,f.w)/ref),db(sum(mix(a,b,1)**2 for a,b in pairs)/ref)
                s,s0 = change(sp)
                t,t0 = change(tv)
                if not reflected and angle==90 and not error:
                    assert s-t > s0-t0 and s > -3
                if not reflected and angle==0:
                    assert abs(s-t)<.1
                print(f'{int(reflected)},{angle},{error},{" ".join(map(str,f.w))},{s:.2f},{t:.2f},{s-t:.2f},{s0-t0:.2f}')

def vectors():
    rng = random.Random(314)
    with open('build/adapt.txt','w') as out:
        for i in range(8192):
            mode = (0,1,1,1,2,2,3,1,1,2,1,2,1,2,1,2)[i//512]
            reset = i in (0,5600)
            if reset:
                f = Filter()
            a,b = [rng.randint(-32768,32767) for _ in range(2)]
            if i<2048:
                a=b
            if 4096<=i<4608:
                b=255
            if i%43==0:
                a,b=-32768,32767
            k = i%4
            print(a,b,k,mode,int(reset),f.step(a,b,mode,k,i),*f.w,file=out)

def system_vectors():
    from dual import generate
    generate()
    f = Filter()
    a=b=[0]*8
    frames=[]
    with open('build/dual.txt') as inputs, open('build/adaptive_mixed.txt','w') as outputs:
        for k,mode in enumerate((1,1,2,0)):
            targets=list(map(int,next(inputs).split()))
            held=a if k in (1,2) else targets[:8]
            tv=targets[8:]
            for i in range(k*512,(k+1)*512):
                frames.append(list(map(int,next(inputs).split())))
                print(f.step(beam(frames,i,a,held),beam(frames,i,b,tv),mode,k),file=outputs)
            print(*f.w,file=outputs)
            a,b=held,tv

if __name__=='__main__':
    experiment()
    vectors()
    system_vectors()
