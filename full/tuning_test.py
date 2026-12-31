"""Compare the tuned trajectory to the original AD01 on identical inputs."""
from adaptive import Filter, LIMIT, paired, scene, power, db
from math import sin, pi
from random import Random

def train(pairs, tuned):
    f = Filter(tuned)
    hits = 0
    for a,b in pairs*8:
        f.step(a,b,1)
        hits += any(abs(w)>=lim for w,lim in zip(f.w,LIMIT))
    if tuned:
        assert hits==0
    before = f.w[:]
    for a,b in pairs:
        f.step(a,b,2)
    assert before==f.w
    return before,hits

def stress():
    rng=Random(310)
    cases = {'coherent low band':[(int(5000*sin(2*pi*i/64)),)*2 for i in range(512)],
             'common DC':[(12000,12000)]*512,
             'independent noise':[(rng.randrange(-31000,31000),rng.randrange(-31000,31000)) for _ in range(512)],
             'silence':[(0,0)]*512}
    for name,pairs in cases.items():
        old,hits=train(pairs,False)
        new,after=train(pairs,True)
        print(name,old,new,'updates at a limit',hits,after)
        if name=='common DC':
            assert old==list(LIMIT) and hits>3000
        if name=='silence':
            assert new==[0,0,0]

def sweep():
    with open('build/tuning.csv','w') as out:
        print('reflection,angle,error,old_speech_db,new_speech_db,old_sir_db,new_sir_db,old_limit_samples,new_limit_samples',file=out)
        for reflected in (False,True):
            for angle in (60,90,120,180):
                for error in (0,-15,15):
                    direction=angle+error
                    training=paired(scene(angle,.30,range(13,112,7),-.71,reflected),direction)
                    tv=paired(scene(angle,.30,range(10,109,7),-.71,reflected),direction)
                    speech=paired(scene(0,4.572,range(10,109,7),-1.13,reflected),direction)
                    def score(tuned):
                        w,hits=train(training,tuned)
                        def gain(channel):
                            return db(power(channel,w)/sum(a*a for a,b in channel))
                        s=gain(speech)
                        return s,s-gain(tv),hits
                    old,new=score(False),score(True)
                    assert new[1]>0 and new[0]>-3.5
                    print(int(reflected),angle,error,*(round(v,3) for v in (old[0],new[0],old[1],new[1],old[2],new[2])),sep=',',file=out)

if __name__=='__main__':
    stress()
    sweep()
