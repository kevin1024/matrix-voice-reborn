"""Build a host harness around the checkout's unmodified function body."""
import math
from pathlib import Path
import random
import re
import sys

fw = Path(sys.argv[1])
if len(sys.argv) > 2:
    source = (fw / "microphone_fir.h").read_text()
    taps = re.search(r"16000u,\s*\{([^}]+)", source)[1]
    values = [int(x) for x in taps.split(",") if x.strip()]
    assert len(values) == 128
    Path("build/coeff.hex").write_text("".join(f"{v & 65535:04x}\n" for v in values))
    sys.exit()

source = (fw / "microphone/microphone_array.cpp").read_text()
positions = re.search(r"static const float MIC_POSITIONS.*?};", source, re.S)[0]
method = re.search(r"void Microphone::beamform_\(\) \{.*?\n}", source, re.S)[0]
Path("build/reference.cpp").write_text("""
#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <iostream>
#include <fstream>
constexpr int NUMBER_OF_SAMPLES=512, BF_HISTORY=8;
struct Microphone {
    std::array<int16_t,4096> raw_;
    std::array<int16_t,512> mono_;
    float delay_[8]{}, steer_angle_;
    bool steering_;
    int16_t history_[8][8]{};
    void beamform_();
};
""" + positions + "\n" + method + """
int main(){
    Microphone m{};
    std::ofstream vectors("build/rtl.txt");
    while(std::cin >> m.steering_ >> m.steer_angle_){
        for(auto &s:m.raw_) if(!(std::cin >> s)) return 1;
        m.beamform_();
        for(auto d:m.delay_) vectors << std::lround(d*16384) << ' ';
        for(int i=0;i<512;i++){
            for(int c=0;c<8;c++) vectors << m.raw_[512*c+i] << ' ';
            std::cout << m.mono_[i] << '\\n';
        }
        vectors << '\\n';
    }
}
""")
rng = random.Random(43)
angles = [None, None, 0, 0, 90, 270, 45, 225, 359, None, None, 135, 315, None]
with open("build/input.txt","w") as f:
    for frame, angle in enumerate(angles):
        print(int(angle is not None), angle or 0, file=f)
        for c in range(8):
            for i in range(512):
                if frame == 0:
                    x = 32767 if i in (c*10,511) else 0
                elif frame in (1,2):
                    x = round(28000*math.sin(0.42*i+0.7*c))
                elif frame in (6,7):
                    x = 32767 if (i+c)%2 else -32768
                elif frame == 10:
                    x = -32768 if i<256 else 32767
                else:
                    x = rng.randrange(-32768,32768)
                print(x, file=f)
