"""Steady-state isolated-source sweeps using the RTL integer reference."""
from math import pi, sin, log10, cos, hypot, radians
from dual import XY, Q, beam, delays, mix

# Repeat the same equal-power tones at each bearing, covering 312.5-3375 Hz.
# Integer cycles in a 512-sample window avoid spectral leakage.
def source(angle, distance=None, *, bins=range(10,109,7), phase=0):
    paths = [(d/Q,1) for d in delays(angle)]
    if distance is not None:
        # Spherical point source. Normalize pressure at the centre microphone.
        x = distance*cos(radians(angle))
        y = distance*sin(radians(angle))
        radii = [hypot(x-mx/1e6,y-my/1e6) for mx,my in XY]
        paths = [((distance-r)*16000/343,distance/r) for r in radii]
    return [[round(sum(580*amp*sin(2*pi*f*(i+d)/512+f*f+phase*f) for f in bins))
             for d,amp in paths] for i in range(520)]

def power(samples, steering, reference):
    a,b = delays(steering),delays(reference)
    pairs = [(beam(samples,i,a,a),beam(samples,i,b,b)) for i in range(8,520)]
    return [sum(mix(x,y,k)**2 for x,y in pairs) for k in range(4)]

def db(ratio):
    return 10*log10(ratio)

def experiment(distance=None):
    speech = source(0,4.572 if distance else None)
    print('angle,error,gain,speech_change_dB,TV_change_dB,SIR_change_dB')
    for angle in [0,30,60,90,120,180]:
        tv = source(angle,distance)
        for error in (0,-15):
            s = power(speech,0,angle+error)
            t = power(tv,0,angle+error)
            for k in (1,2,3):
                ds,dt = db(s[k]/s[0]),db(t[k]/t[0])
                print(f'{angle},{error},{k/4},{ds:.2f},{dt:.2f},{ds-dt:.2f}')
                if angle==0 and distance is None:
                    assert ds==dt
                if angle==90 and not error and k==1:
                    assert ds>dt

if __name__=='__main__':
    import argparse
    parser = argparse.ArgumentParser()
    parser.add_argument('--tv-metres', type=float)
    args = parser.parse_args()
    if args.tv_metres is not None and not 0.1 <= args.tv_metres <= 100:
        parser.error('choose a TV distance between 0.1 and 100 metres')
    experiment(args.tv_metres)
