#include "../esphome/components/matrixio/microphone/fpga_beam.h"
#include <algorithm>
#include <cassert>
#include <fstream>
#include <iostream>
#include <vector>
using Beam = esphome::matrixio::FpgaBeam;
using Result = Beam::Result;

struct Bus {
  Beam::Snapshot s{0xbf01,1,65531,0,0,0};
  int16_t q[8]{}, pcm[512]{};
  uint16_t extension = 0, control = 0, staged = 0;
  uint16_t signature=0, staged_mode=0, mode=0;
  int16_t report[4]{};
  int16_t tv[8]{};
  int writes = 0, reads = 0;
  bool reject = false, tear = false;
  void read(uint16_t addr, uint8_t *dst, int bytes) {
    ++reads;
    if(addr==0x5008) {
      assert(bytes==2);
      std::memcpy(dst,&signature,2);
      return;
    }
    if(addr==0x500a) {
      assert(bytes==8);
      std::memcpy(dst,report,8);
      return;
    }
    if (addr == 0x5006) {
      assert(bytes == 2);
      std::memcpy(dst,&extension,2);
      return;
    }
    if (addr == 0x5000) {
      assert(bytes == sizeof(s));
      std::memcpy(dst,&s,bytes);
    } else {
      assert(addr == 0x5200 && bytes == sizeof(pcm));
      std::memcpy(dst,pcm,bytes);
      if (tear) ++s.frame;
    }
  }
  void write(uint16_t addr, const uint8_t *src, int bytes) {
    if (addr == 0x5018) {
      assert(extension == 0xdb01 && bytes == sizeof(tv));
      std::memcpy(tv,src,bytes);
      return;
    }
    assert(addr == 0x5010 && bytes == sizeof(q));
    ++writes;
    std::memcpy(q,src,bytes);
  }
  void reg_write(uint16_t addr, uint16_t tag) {
    if(addr==0x5009) {
      assert(signature==0xad01);
      staged_mode=tag;
      return;
    }
    if (addr == 0x5007) {
      assert(extension == 0xdb01);
      staged = tag;
      return;
    }
    assert(addr == 0x5005 && tag == uint16_t(s.frame+2));
    if (reject) { s.status |= 8; return; }
    mode=staged_mode;
    staged_mode=0;
    control = staged;
    s.requested = tag;
    s.status = 5;
  }
  void advance() {
    ++s.frame;
    s.published = s.active;
    s.active = s.requested;
    s.status = 1;
  }
};

struct Fixture {
  Beam beam;
  Bus bus;
  float delay[8]{}, target[8]{};
  int16_t history[8][8]{}, raw[4096]{}, mono[512]{};
  Result finish() {
    return beam.finish(bus,target,raw,reinterpret_cast<uint8_t *>(mono),delay,history);
  }
  Result capture() { beam.begin(bus); return finish(); }
  void warm() {
    for (int i=0;i<3;++i) {
      assert(capture() == Result::SOFTWARE);
      bus.advance();
    }
  }
};

struct Frame { int16_t q[8], raw[4096], mono[512]; };
void check_dual(bool adaptive=false) {
  Fixture x;
  Beam::Dual request;
  auto capture = [&]() {
    x.beam.begin(x.bus);
    return x.beam.finish(x.bus,x.target,x.raw,reinterpret_cast<uint8_t *>(x.mono),
                         x.delay,x.history,&request);
  };
  assert(capture()==Result::SOFTWARE && !x.bus.writes); // BF01 only
  x.bus.advance();
  x.bus.extension=0xdb01;
  request.hold=true;
  assert(capture()==Result::SOFTWARE && !x.bus.writes); // nothing to hold
  x.bus.advance();
  request.hold=false;
  request.tv[0]=NAN;
  assert(capture()==Result::SOFTWARE && !x.bus.writes);
  x.bus.advance();
  request.tv[0]=0;
  request.quarters=4;
  assert(capture()==Result::SOFTWARE && !x.bus.writes);
  x.bus.advance();
  if(adaptive) {
    request.quarters=0;
    request.tv[1]=1.5;
    request.adaptive=1;
    assert(capture()==Result::SOFTWARE && !x.bus.writes);
    x.bus.advance();
    x.bus.signature=0xad01;
    request.tv[1]=0;
    assert(capture()==Result::SOFTWARE && !x.bus.writes);
    x.bus.advance();
    request.tv[1]=1.5;
    request.adaptive=2;
    assert(capture()==Result::SOFTWARE && !x.bus.writes);
    x.bus.advance();
  }
  std::ifstream in("build/dual.txt"), out(adaptive ? "build/adaptive_mixed.txt" : "build/mixed.txt");
  int16_t reports[4][4]={{0,0,0,1},{0,0,0,1},{0,0,0,2},{0,0,0,0}};
  Frame frames[4]{};
  int16_t tv[4][8]{};
  for(int f=0;f<4;f++) {
    for(auto &d:frames[f].q) assert(in>>d);
    for(auto &d:tv[f]) assert(in>>d);
    for(int i=0;i<512;i++)
      for(int c=0;c<8;c++) assert(in>>frames[f].raw[512*c+i]);
    for(auto &v:frames[f].mono) assert(out>>v);
    if(adaptive) for(int j=0;j<3;j++) assert(out>>reports[f][j]);
  }
  for(int f=-2;f<4;f++) {
    int next=f+2;
    request.quarters=next<4 ? next : 0;
    request.adaptive=adaptive && next<4 ? reports[next][3] : 0;
    request.hold=next==1 || next==2;
    for(int c=0;c<8;c++) {
      x.target[c]=next<4 ? frames[next].q[c]/16384.f : 0;
      request.tv[c]=next<4 ? tv[next][c]/16384.f : 0;
    }
    if(f>=0) {
      if(adaptive) std::memcpy(x.bus.report,reports[f],8);
      std::memcpy(x.raw,frames[f].raw,sizeof(x.raw));
      std::memcpy(x.bus.pcm,frames[f].mono,sizeof(x.bus.pcm));
    }
    if(adaptive && f==1) {
      int16_t zero[4]={0,0,0,1};
      assert(Beam::valid_weights(zero));
      zero[3]=2;
      assert(!Beam::valid_weights(zero));
      int16_t measured[4]={237,355,237,2};
      assert(Beam::valid_weights(measured));
      const auto saved=x;
      for(int c=0;c<3;c++) for(int sign : {-1,1}) {
        x.bus.report[c]=sign*(c==1 ? 384 : 256);
        assert(capture()==Result::SOFTWARE);
        x=saved;
      }
    }
    if(adaptive && f==2) {
      const auto saved=x;
      x.bus.report[1]++;
      assert(capture()==Result::SOFTWARE);
      x=saved;
      x.bus.pcm[511]^=1;
      assert(capture()==Result::SOFTWARE);
      x=saved;
    }
    assert(capture()==(f<1 ? Result::SOFTWARE : Result::HARDWARE));
    assert(x.bus.staged==0 && x.bus.staged_mode==0 && x.bus.mode==request.adaptive);
    assert(x.bus.control==(request.quarters | (request.hold ? 4 : 0)));
    if(next<4) {
      assert(std::memcmp(x.bus.tv,tv[next],16)==0);
      assert(std::memcmp(x.bus.q,frames[request.hold ? 0 : next].q,16)==0);
    }
    if(f==0) for(int c=0;c<8;c++) std::memcpy(x.history[c],x.raw+512*c+504,16);
    if(f>=1) assert(std::memcmp(x.mono,frames[f].mono,sizeof(x.mono))==0);
    x.bus.advance();
  }
  std::cout << (adaptive ? "AD01 " : "") << "DB01 capability, hold, gain, release and mixed verification passed.\n";
}

int main(int argc, char **) {
  if(argc>1) check_dual();
  if(argc>2) check_dual(true);
  std::ifstream input("build/rtl.txt"), output("build/mono.txt");
  std::vector<Frame> frames;
  Frame f{};
  while (input >> f.q[0]) {
    for (int c=1;c<8;++c) assert(input >> f.q[c]);
    for (int i=0;i<512;++i)
      for (int c=0;c<8;++c) assert(input >> f.raw[c*512+i]);
    for (auto &v:f.mono) assert(output >> v);
    frames.push_back(f);
  }
  assert(frames.size() >= 8);
  Fixture x;
  for (size_t i=0;i<frames.size();++i) {
    const auto &next = frames[std::min(i+2,frames.size()-1)];
    for (int c=0;c<8;++c) x.target[c]=next.q[c]/16384.f;
    std::memcpy(x.raw,frames[i].raw,sizeof(x.raw));
    std::memcpy(x.bus.pcm,frames[i].mono,sizeof(x.bus.pcm));
    assert(x.capture() == (i<3 ? Result::SOFTWARE : Result::HARDWARE));
    assert(std::memcmp(x.bus.q,next.q,sizeof(next.q))==0);
    if (i>=3) assert(std::memcmp(x.mono,frames[i].mono,sizeof(x.mono))==0);
    for (int c=0;c<8;++c) {
      auto *tail=x.raw+c*512+504;
      if (i<3) std::memcpy(x.history[c],tail,16); // Software warmup
      else {
        assert(x.delay[c]==frames[i].q[c]/16384.f);
        assert(std::memcmp(x.history[c],tail,16)==0);
      }
    }
    x.bus.advance();
  }
  Fixture stock;
  stock.bus.s.signature=0xffff;
  assert(stock.capture()==Result::SOFTWARE && stock.beam.unsupported());
  assert(stock.capture()==Result::SOFTWARE && stock.bus.reads==1 && !stock.bus.writes);
  stock.beam.reset();
  stock.bus.s.signature=0xbf01;
  stock.warm();
  assert(stock.capture()==Result::HARDWARE);
  for (int status : {0,2,3,5}) {
    Fixture a;
    a.bus.s.status=status;
    assert(a.capture()==Result::SOFTWARE && !a.bus.writes);
  }
  Fixture ready;
  ready.warm();
  for (int fault=0;fault<9;++fault) {
    auto a=ready;
    switch (fault) {
      case 0: ++a.bus.s.published; break;
      case 1: ++a.bus.s.active; break;
      case 2: ++a.bus.s.frame; break;
      case 3: --a.bus.s.frame; break;
      case 4: a.bus.reject=true; break;
      case 5: a.bus.tear=true; break;
      case 6: a.bus.pcm[511]=1; break;
      case 7: a.target[4]=2; break;
      case 8: a.target[1]=NAN; break;
    }
    assert(a.capture()==Result::SOFTWARE);
  }
  ready.beam.begin(ready.bus);
  ready.bus.advance();
  assert(ready.finish()==Result::DROP);
  ready.warm();
  assert(ready.capture()==Result::HARDWARE);
  ready.bus.advance();
  ready.bus.pcm[64]=1;
  assert(ready.capture()==Result::SOFTWARE);
  std::cout << (frames.size()-3)*512 << " RTL samples selected across counter wrap. Fallback and recovery passed.\n";
}
