#pragma once
#include <cmath>
#include <cstdint>
#include <cstring>

namespace esphome {
namespace matrixio {

// One host owns steering. All addresses are 16-bit words. Only issue writes
// after the BF01 signature and a healthy, stable published frame.
class FpgaBeam {
 public:
  enum class Result { SOFTWARE, HARDWARE, DROP };
  struct Snapshot {
    uint16_t signature, status, frame, published, active, requested;
  };
  static_assert(sizeof(Snapshot) == 12, "Unexpected register layout");

  // Optional lab protocol. Always send an explicit zero-gain command to
  // release a previous hold before returning to legacy single-beam calls.
  struct Dual {
    float tv[8]{};
    uint8_t quarters{0};
    bool hold{false};
    uint8_t adaptive{0}; // 1: TV-only training, 2: frozen cancellation
  };

  // Tuned AD01 leaves headroom. Zero is legitimate while acquiring,
  // but a frozen zero filter has learned no cancellation.
  static bool valid_weights(const int16_t (&report)[4]) {
    return std::abs(int(report[0])) < 256 && std::abs(int(report[1])) < 384 &&
           std::abs(int(report[2])) < 256 &&
           (report[3] == 1 || (report[3] == 2 && (report[0] || report[1] || report[2])));
  }

  void reset() { *this = FpgaBeam{}; }
  void discard_pending() { fallback(); }
  bool unsupported() const { return unsupported_; }

  template<class Bus> void begin(Bus &bus) {
    if (unsupported_) return;
    before_ = snapshot(bus);
    if (before_.signature != SIGNATURE) unsupported_ = true;
  }

  template<class Bus>
  Result finish(Bus &bus, const float (&target)[8], const int16_t *raw,
                uint8_t *mono, float (&delay)[8], int16_t (&history)[8][8], const Dual *dual = nullptr) {
    if (unsupported_) return fallback();
    const Snapshot now = snapshot(bus);
    if (now.signature != SIGNATURE) return fallback();
    // The raw window changed during the four SPI reads. Neither the DSP
    // task nor voice callbacks should see mixed channels. Next IRQ retries.
    if (now.frame != before_.frame) {
      fallback();
      return Result::DROP;
    }
    if (!healthy(before_) || !healthy(now)) return fallback();
    if (have_frame_ && now.frame == last_frame_) return fallback();
    if (have_frame_ && now.frame != uint16_t(last_frame_ + 1)) depth_ = 0;
    last_frame_ = now.frame;
    have_frame_ = true;
    if (now.status & PENDING) return fallback();
    if ((depth_ >= 1 && now.active != queued_.tag) ||
        (depth_ >= 2 && now.published != current_.tag)) depth_ = 0;

    // The IRQ for F arrives after capture of F+1 has begun. A commit
    // here is consumed at the start of F+2, including at counter wrap.
    Command next{};
    next.tag = uint16_t(now.frame + 2);
    for (int c = 0; c < 8; ++c) {
      if (!std::isfinite(target[c]) || target[c] < -2 || target[c] > 32767.0f/16384.0f) return fallback();
      next.q[c] = static_cast<int16_t>(std::lround(target[c] * 16384.0f));
    }
    if (dual) {
      if (dual->quarters > 3 || (dual->hold && !depth_)) return fallback();
      uint16_t extension = 0;
      bus.read(0x5006, reinterpret_cast<uint8_t *>(&extension), sizeof(extension));
      if (extension != 0xdb01) return fallback();
      for (int c = 0; c < 8; ++c) {
        const float d = dual->tv[c];
        if (!std::isfinite(d) || d < -2 || d > 32767.0f/16384.0f) return fallback();
        next.tv[c] = static_cast<int16_t>(std::lround(d * 16384.0f));
        if (dual->hold) next.q[c] = queued_.q[c];
      }
      if (dual->adaptive) {
        if (dual->adaptive > 2 || (dual->adaptive == 2 &&
            (depth_ < 2 || !queued_.adaptive))) return fallback();
        // Reject nearly coincident steering vectors before any writes.
        // One sample on a ring mic needs roughly 33 degrees of separation.
        bool separated = false;
        for (int c = 0; c < 8; ++c)
          if (std::abs(int(next.q[c]) - next.tv[c]) >= 16384) separated = true;
        if (!separated) return fallback();
        uint16_t signature = 0;
        bus.read(0x5008, reinterpret_cast<uint8_t *>(&signature), sizeof(signature));
        if (signature != 0xad01) return fallback();
        next.adaptive = dual->adaptive;
        bus.reg_write(0x5009, next.adaptive);
      }
      next.quarters = dual->quarters;
      bus.write(0x5018, reinterpret_cast<const uint8_t *>(next.tv), sizeof(next.tv));
      bus.reg_write(0x5007, next.quarters | (dual->hold ? 4 : 0));
    }
    bus.write(0x5010, reinterpret_cast<const uint8_t *>(next.q), sizeof(next.q));
    bus.reg_write(0x5005, next.tag);
    // The accepted command has its own immutable copy. Clear the staging
    // control so a later legacy commit cannot inherit a lock or gain.
    if (dual) bus.reg_write(0x5007, 0);
    if (next.adaptive) bus.reg_write(0x5009, 0);
    Snapshot check = snapshot(bus);
    if (!stable(now, check, next.tag)) return fallback();

    bool use = depth_ == 3;
    if (use) {
      if (current_.adaptive) {
        int16_t report[4]{};
        bus.read(0x500a, reinterpret_cast<uint8_t *>(report), sizeof(report));
        if (report[3] != current_.adaptive || !valid_weights(report)) return fallback();
        if (current_.adaptive == 2 && (!verified_ || !previous_.adaptive ||
            std::memcmp(report, weights_, sizeof(weights_)))) return fallback();
        std::memcpy(weights_, report, sizeof(weights_));
      }
      bus.read(0x5200, mono, 1024);
      check = snapshot(bus);
      if (!stable(now, check, next.tag)) return fallback();
      // Compare a whole frame on acquisition, then eight distributed
      // samples per frame. Fixed-point arithmetic mirrors beamformer.v.
      const auto *pcm = reinterpret_cast<const int16_t *>(mono);
      for (int i = 0; i < 512; i += verified_ && current_.adaptive == previous_.adaptive ? 64 : 1) {
        if (pcm[i] != reference(i, raw, history)) return fallback();
      }
      for (int c = 0; c < 8; ++c) {
        if (current_.adaptive) {
          // Last eight beam samples never need the preceding raw frame.
          tail_a_[c] = sample_beam(504+c, raw, history, previous_.q, current_.q);
          tail_b_[c] = sample_beam(504+c, raw, history, previous_.tv, current_.tv);
        }
        delay[c] = current_.q[c] / 16384.0f;
        std::memcpy(history[c], raw + c * 512 + 504, sizeof(history[c]));
      }
    }
    verified_ = use;
    previous_ = current_;
    current_ = queued_;
    queued_ = next;
    if (depth_ < 3) ++depth_;
    return use ? Result::HARDWARE : Result::SOFTWARE;
  }

 private:
  static constexpr uint16_t SIGNATURE = 0xbf01;
  enum : uint16_t { VALID = 1, FAULT = 2, PENDING = 4, REJECTED = 8 };
  struct Command { int16_t q[8], tv[8]; uint16_t tag, quarters, adaptive; };
  int16_t tail_a_[8]{}, tail_b_[8]{}, weights_[3]{};
  Snapshot before_{};
  Command previous_{}, current_{}, queued_{};
  bool unsupported_{false}, have_frame_{false}, verified_{false};
  uint16_t last_frame_{0};
  uint8_t depth_{0};

  template<class Bus> static Snapshot snapshot(Bus &bus) {
    Snapshot s{};
    bus.read(0x5000, reinterpret_cast<uint8_t *>(&s), sizeof(s));
    return s;
  }
  static bool healthy(const Snapshot &s) {
    return (s.status & (VALID | FAULT)) == VALID;
  }
  static bool stable(const Snapshot &a, const Snapshot &b, uint16_t tag) {
    return b.signature == SIGNATURE && healthy(b) && b.frame == a.frame &&
           b.published == a.published && b.active == a.active &&
           (b.status & (PENDING | REJECTED)) == PENDING && b.requested == tag;
  }
  Result fallback() {
    depth_ = 0;
    verified_ = false;
    return Result::SOFTWARE;
  }
  int16_t reference(int i, const int16_t *raw, const int16_t (&hist)[8][8]) const {
    if (current_.adaptive == 2) {
      auto tv = [&](int j) {
        return j < 0 ? int(tail_b_[8+j]) : sample_beam(j, raw, hist, previous_.tv, current_.tv);
      };
      const int a = i < 4 ? tail_a_[i+4] : sample_beam(i-4, raw, hist, previous_.q, current_.q);
      const int predicted = weights_[0]*tv(i-4) +
          weights_[1]*((tv(i-2)+tv(i-6)) >> 1) + weights_[2]*((tv(i)+tv(i-8)) >> 1);
      const int e = a - (predicted >> 10);
      return e > 32767 ? 32767 : e < -32768 ? -32768 : e;
    }
    int value = sample_beam(i, raw, hist, previous_.q, current_.q);
    if (current_.quarters) {
      int tv = sample_beam(i, raw, hist, previous_.tv, current_.tv);
      value = (4*value - tv*current_.quarters) >> 2;
      if (value > 32767) return 32767;
      if (value < -32768) return -32768;
    }
    return static_cast<int16_t>(value);
  }
  static int sample_beam(int i, const int16_t *raw, const int16_t (&hist)[8][8],
                         const int16_t *from, const int16_t *to) {
    int32_t sum = 0;
    for (int c = 0; c < 8; ++c) {
      const int d = ((512-i)*from[c] + i*to[c]) >> 9;
      const int age = 4 + (d >> 14);
      const int frac = d & 16383;
      auto sample = [&](int k) { return k < 0 ? hist[c][8+k] : raw[512*c+k]; };
      sum += (sample(i-age)*(16384-frac) + sample(i-age-1)*frac) / 16384;
    }
    return static_cast<int16_t>(sum / 8);
  }
};
}  // namespace matrixio
}  // namespace esphome
