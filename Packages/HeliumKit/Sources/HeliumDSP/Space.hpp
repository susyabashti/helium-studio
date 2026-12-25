// What the whole band shares: an echo, a room, and the limiter at the end.

#pragma once

#include "Voices.hpp"

namespace helium {

class Echo {                                     // three quarters of a beat, left then right
public:
    explicit Echo(double rate) : left_(int(rate * 1.2)), right_(int(rate * 1.2)) { tone_.tune(2300, .4, rate); time_.k = approach(.08, rate); }
    void time(double frames) { time_.target = float(frames); if (time_.value == 0) time_.value = time_.target; }
    void render(const float *in, float *l, float *r, float *room, int frames) {
        const auto a = place(-.65f), b = place(.65f);
        for (int i = 0; i < frames; ++i) {
            const float t = time_.next(), x = left_.read(t), y = right_.read(t);
            left_.write(tone_.run(in[i]).band + y * .44f); right_.write(x * .62f);
            l[i] += (x * a.left + y * b.left) * .7071f; r[i] += (x * a.right + y * b.right) * .7071f; room[i] += y * .25f;
        }
    }
    void clear() { left_.clear(); right_.clear(); tone_.clear(); }

private:
    Delay left_, right_; Filter tone_; Glide time_;
};

// Eight delay lines feeding each other. Two smear the sound first, so it never rattles.
class Room {
public:
    explicit Room(double rate) : cut_(), rate_(rate) {
        const double ms[] = { 31.7, 37.1, 41.3, 46.9, 53.3, 59.9, 67.3, 74.9 }, early[] = { 4.77, 3.59, 12.73, 9.31 };
        lines_.reserve(8); early_.reserve(4);
        for (size_t i = 0; i < 8; ++i) { frames_[i] = float(ms[i] * .001 * rate); lines_.emplace_back(int(frames_[i] + 64)); gain_[i] = float(std::pow(10.0, -3 * ms[i] * .001 / 1.75)); }
        for (size_t i = 0; i < 4; ++i) { hop_[i] = int(early[i] * .001 * rate); early_.emplace_back(hop_[i]); }
        cut_.tune(260, 1.035, rate); damp_ = float(1 - std::exp(-2 * kPi * 4200 / rate));
    }
    void render(const float *in, float *l, float *r, int frames, float level) {
        for (int i = 0; i < frames; ++i) {
            float x = cut_.run(in[i]).high;
            for (size_t k = 0; k < 4; ++k) { const float d = early_[k].read(hop_[k] - 1), v = x + d * .62f; early_[k].write(v); x = d - v * .62f; }
            const float drift = wander_.next(.37 / rate_) * 9.0f; std::array<float, 8> v; float sum = 0;
            for (size_t k = 0; k < 8; ++k) { low_[k] += (lines_[k].read(frames_[k] + (k & 1 ? drift : -drift)) - low_[k]) * damp_; v[k] = low_[k] * gain_[k]; sum += v[k]; }
            sum *= .25f; for (size_t k = 0; k < 8; ++k) lines_[k].write(x + v[k] - sum);
            l[i] += (v[0] - v[2] + v[4] - v[6]) * level; r[i] += (v[1] - v[3] + v[5] - v[7]) * level;
        }
    }
    void clear() { for (auto &d : lines_) d.clear(); for (auto &d : early_) d.clear(); low_.fill(0); cut_.clear(); }

private:
    std::vector<Delay> lines_, early_; std::array<float, 8> frames_{}, gain_{}, low_{}; std::array<int, 4> hop_{};
    Filter cut_; float damp_ = 1; Sine wander_; double rate_;
};

// The wave between two samples can rise above both. This reads it at four times the rate, and turns the sound down for a
// moment where a converter would run out of room.
class PeakGuard {
public:
    explicit PeakGuard(double rate) : release_(approach(.05, rate)) {
        for (int phase = 0; phase < kPhases; ++phase) for (int k = 0; k < kTaps; ++k) {
            const double x = k - (kTaps / 2 - 1) - (phase + 1) / 4.0, window = std::cos(kPi * x / (kTaps + 2));
            taps_[size_t(phase)][size_t(k)] = float(std::sin(kPi * x) / (kPi * x) * window);
        }
        clear();
    }
    void render(float *l, float *r, int frames) {
        for (int i = 0; i < frames; ++i) {
            const float peak = std::max(left_.write(l[i], taps_), right_.write(r[i], taps_));
            gain_ = std::min(gain_ + (1 - gain_) * release_, peak > kCeiling ? kCeiling / peak : 1);
            lowest_[at_] = gain_;
            const float low = *std::min_element(lowest_.begin(), lowest_.end());
            sum_ += double(low) - double(recent_[at_]); recent_[at_] = low; at_ = (at_ + 1) % kAhead;
            const float g = float(sum_ / kAhead); l[i] = left_.read() * g; r[i] = right_.read() * g;
        }
    }
    void clear() { left_ = {}; right_ = {}; lowest_.fill(1); recent_.fill(1); sum_ = kAhead; gain_ = 1; at_ = 0; }

private:
    static constexpr float kCeiling = .89f;
    static constexpr int kPhases = 3, kTaps = 24, kAhead = 32;
    using Taps = std::array<std::array<float, kTaps>, kPhases>;
    struct Side {
        std::array<float, 64> past{}; size_t at = 0;
        float write(float x, const Taps &taps) {
            past[at = (at + 1) % 64] = x;
            float peak = std::abs(past[(at + 64 - kTaps / 2) % 64]);
            for (const auto &phase : taps) { float sum = 0; for (size_t k = 0; k < kTaps; ++k) sum += phase[k] * past[(at + 65 - kTaps + k) % 64]; peak = std::max(peak, std::abs(sum)); }
            return peak;
        }
        float read() const { return past[(at + 64 - kTaps / 2 - (kAhead - 1)) % 64]; }
    } left_, right_;
    Taps taps_{}; std::array<float, kAhead> lowest_{}, recent_{}; double sum_ = 0; float release_, gain_ = 1; size_t at_ = 0;
};

// Holds the mix together and keeps it under full scale. It looks 3 ms ahead, so it acts before a peak and not after.
class Limiter {
public:
    explicit Limiter(double rate) : ahead_(int(rate * .003)), left_(ahead_), right_(ahead_), attack_(approach(.0012, rate)), release_(approach(.14, rate)), guard_(rate) {}
    void render(float *l, float *r, int frames) {
        for (int i = 0; i < frames; ++i) {
            const float peak = std::max(std::abs(l[i]), std::abs(r[i])), db = 20 * std::log10(std::max(peak, 1e-6f)), over = db - kThreshold;
            const float want = over <= 0 ? 0 : over < kKnee ? -(1 - 1 / kRatio) * over * over / (2 * kKnee) : -(1 - 1 / kRatio) * (over - kKnee / 2);
            cut_ += (want - cut_) * (want < cut_ ? attack_ : release_);
            const float g = decibels(cut_ + kMakeUp); left_.write(l[i]); right_.write(r[i]);
            l[i] = soften(left_.read(ahead_) * g); r[i] = soften(right_.read(ahead_) * g);
        }
        guard_.render(l, r, frames);
    }
    void clear() { left_.clear(); right_.clear(); cut_ = 0; guard_.clear(); }
    // What it does to a sound that is too quiet to be held back.
    static float rest() { static const float gain = decibels(kMakeUp); return gain; }

private:
    static constexpr float kThreshold = -9, kKnee = 6, kRatio = 14, kMakeUp = .4f;
    static float soften(float x) { const float a = std::abs(x); return a < .70f ? x : std::copysign(.70f + .13f * std::tanh((a - .70f) / .13f), x); }
    int ahead_; Delay left_, right_; float attack_, release_, cut_ = 0; PeakGuard guard_;
};

}  // namespace helium
