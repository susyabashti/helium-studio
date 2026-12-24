// What the band plays through: a phaser and a turning speaker for the organ, an echo, a room, and the limiter at the end.

#pragma once

#include "Voices.hpp"

namespace helium {

class TurningSpeaker {
public:
    explicit TurningSpeaker(double rate) : rate_(rate), horn_(int(.05 * rate)) { tone_.peak(1500, .8, 3, rate); low_.tune(260, 1.059, rate); }
    void render(const float *in, float *l, float *r, int frames) {
        const float sweep = slow_.next(.21 * kBlock / rate_);
        for (size_t i = 0; i < 4; ++i) stages_[i].tune(kCentre[i] + double(sweep) * 182 * double(i + 1), .7, rate_);
        for (int i = 0; i < frames; ++i) {
            const float dry = in[i] * .9f; float x = dry + back_ * .32f;
            for (auto &s : stages_) x = s.run(x).all;
            back_ = x; horn_.write(x * .55f + dry * .75f);
            const float turn = spin_.next(6.7 / rate_), v = tone_.run(horn_.read(float((.004 + .00042 * double(turn)) * rate_))) * (.82f + .22f * turn);
            const auto p = place(turn * .5f); const float body = low_.run(dry).low * .35f;
            l[i] += v * p.left * .7071f + body; r[i] += v * p.right * .7071f + body;
        }
    }
    void clear() { horn_.clear(); back_ = 0; for (auto &s : stages_) s.clear(); tone_.clear(); low_.clear(); }

private:
    static constexpr double kCentre[4] = { 420, 700, 1200, 2100 };
    double rate_; std::array<Filter, 4> stages_; Filter low_; Biquad tone_; Delay horn_; Sine slow_, spin_; float back_ = 0;
};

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

// Holds the mix together and keeps it under full scale. It looks 3 ms ahead, so it acts before a peak and not after.
class Limiter {
public:
    explicit Limiter(double rate) : ahead_(int(rate * .003)), left_(ahead_), right_(ahead_), attack_(approach(.0012, rate)), release_(approach(.14, rate)) {}
    void render(float *l, float *r, int frames) {
        for (int i = 0; i < frames; ++i) {
            const float peak = std::max(std::abs(l[i]), std::abs(r[i])), db = 20 * std::log10(std::max(peak, 1e-6f)), over = db - kThreshold;
            const float want = over <= 0 ? 0 : over < kKnee ? -(1 - 1 / kRatio) * over * over / (2 * kKnee) : -(1 - 1 / kRatio) * (over - kKnee / 2);
            cut_ += (want - cut_) * (want < cut_ ? attack_ : release_);
            const float g = decibels(cut_ + kMakeUp); left_.write(l[i]); right_.write(r[i]);
            l[i] = soften(left_.read(ahead_) * g); r[i] = soften(right_.read(ahead_) * g);
        }
    }
    void clear() { left_.clear(); right_.clear(); cut_ = 0; }

private:
    static constexpr float kThreshold = -9, kKnee = 6, kRatio = 14, kMakeUp = 1.6f;
    static float soften(float x) { const float a = std::abs(x); return a < .78f ? x : std::copysign(.78f + .11f * std::tanh((a - .78f) / .11f), x); }
    int ahead_; Delay left_, right_; float attack_, release_, cut_ = 0;
};

}  // namespace helium
