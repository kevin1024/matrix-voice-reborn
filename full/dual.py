"""Deterministic eight-channel vectors and independent integer oracle."""
import math
import random

XY = [(0,0),(-38133,3576),(-20980,32043),(11971,36381),
      (35908,13323),(32805,-19767),(4999,-37972),(-26571,-27584)]
Q = 16384

def delays(degrees):
    a = math.radians(degrees)
    return [round((x*math.cos(a)+y*math.sin(a))*16000*Q/343e6) for x,y in XY]

def trunc(x, n):
    return x//n if x>=0 else -((-x)//n)

def beam(samples, i, prev, target):
    total = 0
    for c in range(8):
        t = i%512
        delay = ((512-t)*prev[c]+t*target[c])//512
        base, frac = divmod((i-4)*Q-delay,Q)
        def at(j):
            return samples[j][c] if j>=0 else 0
        total += trunc((Q-frac)*at(base)+frac*at(base+1),Q)
    return trunc(total,8)

def mix(a,b,k):
    return max(-32768,min(32767,(4*a-k*b)//4))

def generate():
    rng = random.Random(42)
    frames = [[rng.randrange(-32768,32768) for _ in XY] for _ in range(2048)]
    a = b = [0]*8
    with open('build/dual.txt','w') as inputs, open('build/mixed.txt','w') as outputs:
        for k in range(4):
            speaker = delays([0,135,-45,180][k])
            tv = delays([90,75,90,110][k])
            held = a if k in (1,2) else speaker
            print(*speaker,*tv,file=inputs)
            for i in range(k*512,(k+1)*512):
                print(*frames[i],file=inputs)
                print(mix(beam(frames,i,a,held),beam(frames,i,b,tv),k),file=outputs)
            a,b = held,tv

if __name__=='__main__':
    generate()
