from pathlib import Path
from math import sqrt

def trunc(x, n):
    return x//n if x>=0 else -((-x)//n)

hist = [[0]*8 for _ in range(8)]
previous = [0]*8
expected = []
for line in Path("build/rtl.txt").read_text().splitlines():
    data = list(map(int,line.split()))
    assert len(data)==4104
    targets = data[:8]
    for i in range(512):
        total = 0
        for c in range(8):
            # Independent absolute read position, in samples scaled by 2^14.
            d = ((512-i)*previous[c] + i*targets[c])//512
            base, frac = divmod(-4*16384-d,16384)
            h = hist[c]
            total += trunc(h[base]*(16384-frac)+h[base+1]*frac,16384)
            h.append(data[8+8*i+c])
        expected.append(trunc(total,8))
    previous = targets
actual, ref = [list(map(int,Path("build/"+name+".txt").read_text().split()))
               for name in ("mono","float")]
assert len(actual)==len(expected)==len(ref)>0
for i,(a,b) in enumerate(zip(actual,expected)):
    assert a==b,(i,a,b)
errors = [abs(a-b) for a,b in zip(actual,ref)]
rms = sqrt(sum(x*x for x in errors)/len(errors))
print(f"{len(errors)} bit-exact fixed-point samples. Host float: peak {max(errors)}, RMS {rms:.4f} PCM counts")
assert max(errors)<=6 and rms<1
