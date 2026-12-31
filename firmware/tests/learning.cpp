#include "../esphome/components/matrixio/microphone/tv_learning.h"
#include <cassert>
#include <cstdio>
#include <random>
using namespace esphome::matrixio;

static const float xy[][2] = {{0,0},{-.038133,.003576},{-.020980,.032043},
  {.011971,.036381},{.035908,.013323},{.032805,-.019767},{.004999,-.037972},{-.026571,-.027584}};

// Independent tones at two bearings. Each bin has its own initial phase.
struct Room {
  DirectionEstimator estimator;
  std::mt19937 rng{77};
  Room() { estimator.setup(xy,16000); }
  DirectionResult frame(float tv, float seat, float near=0, float reflection=0) {
    int16_t pcm[4096];
    for(int c=0;c<8;c++) for(int i=0;i<512;i++) {
      const double radius=std::hypot(near-xy[c][0],xy[c][1]);
      const double lead=near ? near-radius : xy[c][0];
      double v=int(rng()%11)-5;
      for(int k=10;k<65;k++) {
        double phase=k*2*M_PI/512;
        v+=tv*(near ? near/radius : 1)*std::sin(phase*(i+lead*16000/343)+k*k);
        v+=tv*reflection*std::sin(phase*(i-49-xy[c][1]*16000/343)+k*k);
        v+=seat*std::sin(phase*(i+xy[c][1]*16000/343)+k*k*1.33);
      }
      pcm[c*512+i]=int16_t(v);
    }
    return estimator.process(pcm);
  }
};

int main() {
  TvLearning policy;
  DirectionResult tv;
  tv.valid=true; tv.angle_deg=359; tv.instant_angle=1;
  tv.coherence=.997; tv.confidence=.85; tv.instant_confidence=.86; tv.over_floor_db=13;
  uint32_t t=0xfffffe00;
  auto step=[&](DirectionResult r,bool fresh=true,bool turn=false,bool hw=true) {
    t+=32;
    return policy.tick(t,r,fresh,turn,hw);
  };
  policy.configure(true,0,59);
  assert(!policy.enabled());
  policy.configure(true,NAN,90);
  assert(!policy.enabled());
  policy.configure(true,0,90);
  for(int i=0;i<15;i++) assert(step(tv)==0);
  for(int i=0;i<8;i++) assert(step(tv)==1);
  for(int i=0;i<4;i++) assert(step(tv)==2);
  assert(policy.phase()==TvLearning::FROZEN);
  for(int i=0;i<100;i++) assert(step({},true,true)==2);
  policy.block(t);
  for(int i=0;i<37;i++) assert(step(tv)==0);
  for(int i=0;i<16;i++) step(tv);
  assert(policy.phase()==TvLearning::LEARNING);
  for(int failure=0;failure<11;failure++) {
    policy.reset();
    for(int i=0;i<(failure==10?24:17);i++) step(tv);
    auto r=tv;
    if(failure==0) r.instant_angle=60;
    if(failure==1) r.angle_deg=45;
    if(failure==2) r.instant_confidence=.3;
    if(failure==3) r.clipped=true;
    if(failure==4) r.over_floor_db=2;
    if(failure==5) r.valid=false;
    if(failure==6) t+=100;
    assert(step(r,failure!=7,failure==8 || failure==10,failure!=9)==0);
    assert(!policy.steering());
  }
  policy.reset();
  for(int i=0;i<28;i++) step(tv);
  for(int i=0;i<48;i++) step({});
  assert(!policy.steering());
  policy.reset();
  for(int i=0;i<28;i++) step(tv);
  for(int i=0;i<940;i++) step(tv,true,true);
  assert(!policy.steering());
  // Frame F sees direction from F-1 and queues the command for F+2.
  // Contamination at any training frame must invalidate the batch before
  // its first frozen audio could reach the voice pipeline.
  for(int overlap=17;overlap<=24;overlap++) {
    policy.reset();
    int queued[40]{};
    bool trained_on_overlap=false;
    for(int frame=0;frame<35;frame++) {
      auto observation=tv;
      if(frame-1==overlap) observation.instant_angle=90;
      if(frame==overlap && queued[frame]==1) trained_on_overlap=true;
      queued[frame+2]=step(observation);
      if(trained_on_overlap && queued[frame]==2) assert(!policy.steering());
      assert(policy.phase()!=TvLearning::FROZEN);
    }
    assert(trained_on_overlap && !policy.steering());
  }
  policy.reset();
  for(int i=0;i<27;i++) step(tv);
  policy.configure(true,1,90);
  assert(!policy.steering());
  policy.configure(true,0,90);
  for(int i=0;i<27;i++) step(tv);
  policy.configure(false,0,90);
  assert(!policy.steering() && !policy.enabled());
  policy.configure(true,0,90);
  Room room;
  for(int i=0;i<10;i++) assert(step(room.frame(0,0))==0);
  int learned=0;
  for(int i=0;i<40;i++) {
    auto r=room.frame(280,0);
    learned+=step(r)==1;
    if(i==39) printf("TV %.1f deg, confidence %.3f, state %s\n",r.angle_deg,r.instant_confidence,policy.label());
  }
  assert(learned==8 && policy.phase()==TvLearning::FROZEN);
  assert(step(room.frame(0,280),true,true)==2);
  policy.reset();
  for(int i=0;i<45;i++) assert(step(room.frame(0,280))==0);
  for(int i=0;i<45;i++) assert(step(room.frame(280,280))==0);
  for(float level : {35.f,70.f,100.f,140.f,200.f}) {
    policy.reset();
    DirectionResult r; int count=0;
    for(int i=0;i<40;++i) { r=room.frame(280,level); count+=step(r)==1; }
    assert(count==0);
    printf("TV 280, speaker %.0f, coherence %.3f, bearing %.1f, learning frames %d\n", level,r.coherence,r.instant_angle,count);
  }
  for(float reflection : {0.f,.1f,.4f}) {
    policy.reset();
    DirectionResult r;
    for(int i=0;i<40;++i) {
      r=room.frame(280,0,.30,reflection);
      step(r);
    }
    printf("TV 30 cm, echo %.2f, coherence %.4f, state %s\n",reflection,r.coherence,policy.label());
    if(reflection<=.1f) assert(policy.phase()==TvLearning::FROZEN);
    else assert(!policy.steering());
  }
  puts("TV acquisition, speech, double talk, silence, turn, expiry, failures and timer wrap passed");
}
