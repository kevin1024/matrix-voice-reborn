#pragma once
#include "direction_estimator.h"
#include <cmath>

namespace esphome {
namespace matrixio {

// Called once per captured 512-sample frame. Angles use microphone coordinates.
// A bearing is evidence of a source, not proof that the source is a TV.
class TvLearning {
 public:
  enum Phase { OFF, WAITING, SETTLING, LEARNING, DRAINING, FROZEN, COOLDOWN };
  static float distance(float a, float b) {
    return std::fabs(std::remainder(a-b,360.0f));
  }
  void configure(bool enable, float tv, float seat) {
    enable = enable && std::isfinite(tv) && std::isfinite(seat) && distance(tv,seat)>=60;
    if (!enable || !enabled_ || tv!=tv_ || seat!=seat_) reset();
    enabled_=enable;
    tv_=tv;
    seat_=seat;
  }
  void reset() {
    phase_=OFF;
    count_=0;
    quiet_=0;
    last_=0;
  }
  bool enabled() const { return enabled_; }
  float tv() const { return tv_; }
  float seat() const { return seat_; }
  Phase phase() const { return phase_; }
  bool steering() const { return phase_>=SETTLING && phase_<=FROZEN; }
  const char *label() const {
    static const char *const names[]={"Off","Waiting","Settling","Learning","Checking","Frozen","Cooldown"};
    return names[phase_];
  }
  void block(uint32_t now) {
    phase_=COOLDOWN;
    last_=0;
    since_=now;
    count_=0;
  }
  // Returns the AD01 request for F+2. A completed learning window must
  // survive three more observations before any frozen output is trusted.
  int tick(uint32_t now, const DirectionResult &r, bool fresh, bool turn, bool hardware) {
    if (!enabled_ || !hardware) { reset(); return 0; }
    if (phase_==OFF) phase_=WAITING;
    if (phase_==COOLDOWN) {
      if (turn) since_=now;
      if (now-since_<1200) return 0;
      phase_=WAITING;
    }
    if (last_ && now-last_>64) { block(now); return 0; }
    last_=now;
    const bool tv_only = fresh && r.valid && r.instant_confidence>=0.78f &&
        r.coherence>=0.996f && r.confidence>=0.72f && r.over_floor_db>=10 && !r.clipped &&
        distance(r.instant_angle,tv_)<=12 && distance(r.angle_deg,tv_)<=12;
    if (phase_==FROZEN) {
      if (tv_only) quiet_=0;
      else if (quiet_<255) ++quiet_;
      if (now-since_>=30000 || (!turn && quiet_>=48) || !fresh) {
        block(now);
        return 0;
      }
      return 2;
    }
    if (turn || !tv_only) {
      if (turn || steering()) block(now);
      count_=0;
      return 0;
    }
    ++count_;
    if (phase_==WAITING && count_>=12) {
      phase_=SETTLING; count_=0;
    } else if (phase_==SETTLING && count_>=4) {
      phase_=LEARNING; count_=0;
    } else if (phase_==LEARNING && count_>=8) {
      phase_=DRAINING; count_=0;
    } else if (phase_==DRAINING && count_>=3) {
      phase_=FROZEN; since_=now; quiet_=0;
    }
    return phase_==LEARNING ? 1 : (phase_==DRAINING || phase_==FROZEN ? 2 : 0);
  }
 private:
  Phase phase_{OFF};
  bool enabled_{false};
  float tv_{0}, seat_{0};
  unsigned count_{0}, quiet_{0};
  uint32_t since_{0}, last_{0};
};

}  // namespace matrixio
}  // namespace esphome
