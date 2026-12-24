// What a track goes through on its way to the mix. Everything here can be turned at any moment without a click.

#pragma once

#include "HeliumDSP.h"
#include "Voices.hpp"

namespace helium {

// Overdrive. The louder it is pushed the more it is turned down again, so a track keeps its place in the mix.
class Drive {
public:
    explicit Drive(double rate) { amount.k = approach(.02, rate); }
    void render(float *l, float *r, int frames) {
        for (int i = 0; i < frames; ++i) {
            const float a = amount.next(), push = 1 + 30 * a * a, in = 4 * push, out = std::min(1.0f, a * 8), back = 1 / (4 * std::pow(push, .3f));
            l[i] += (std::tanh(l[i] * in) * back - l[i]) * out; r[i] += (std::tanh(r[i] * in) * back - r[i]) * out;
        }
    }
    void clear() {}
    Glide amount;
};

// Two filters at the ends of the spectrum. At rest they are out of the way.
class Tone {
public:
    explicit Tone(double rate) : rate_(rate) { low.k = high.k = shelf.k = approach(.02, rate / kBlock); }
    void render(float *l, float *r, int frames) {
        const float a = low.next(), b = high.next(), c = shelf.next();
        if (a > .001f) { const double hz = 18000 * std::pow(.0085, double(a)); for (auto &f : low_) f.tune(hz, .9, rate_); run(l, r, frames, low_, &Filter::Out::low); }
        if (b > .001f) { const double hz = 20 * std::pow(170.0, double(b)); for (auto &f : high_) f.tune(hz, .8, rate_); run(l, r, frames, high_, &Filter::Out::high); }
        if (std::abs(c) > .001f) {
            for (auto &f : shelf_) f.highShelf(1100, double(c) * 13, rate_);
            for (int i = 0; i < frames; ++i) { l[i] = shelf_[0].run(l[i]); r[i] = shelf_[1].run(r[i]); }
        }
    }
    void clear() { for (auto &f : low_) f.clear(); for (auto &f : high_) f.clear(); for (auto &f : shelf_) f.clear(); }
    Glide low, high, shelf;

private:
    static void run(float *l, float *r, int frames, std::array<Filter, 2> &f, float Filter::Out::*which) {
        for (int i = 0; i < frames; ++i) { l[i] = f[0].run(l[i]).*which; r[i] = f[1].run(r[i]).*which; }
    }
    std::array<Filter, 2> low_, high_; std::array<Biquad, 2> shelf_; double rate_;
};

class Phaser {
public:
    explicit Phaser(double rate) : rate_(rate) { amount.k = approach(.03, rate); }
    void render(float *l, float *r, int frames) {
        const float sweep = slow_.next(.21 * kBlock / rate_); float *side[2] = { l, r };
        for (size_t c = 0; c < 2; ++c) for (size_t i = 0; i < 4; ++i) stages_[c][i].tune(kCentre[i] + double(sweep) * 182 * double(i + 1), .7, rate_);
        for (int i = 0; i < frames; ++i) {
            const float a = amount.next();
            for (size_t c = 0; c < 2; ++c) {
                const float dry = side[c][i]; float x = dry + back_[c] * .32f;
                for (auto &s : stages_[c]) x = s.run(x).all;
                back_[c] = x; side[c][i] = dry + (x * .55f - dry * .25f) * a;
            }
        }
    }
    void clear() { back_ = {}; for (auto &c : stages_) for (auto &s : c) s.clear(); }
    Glide amount;

private:
    static constexpr double kCentre[4] = { 420, 700, 1200, 2100 };
    std::array<std::array<Filter, 4>, 2> stages_; std::array<float, 2> back_{}; Sine slow_; double rate_;
};

class Chorus {
public:
    explicit Chorus(double rate) : rate_(rate), left_(int(.03 * rate)), right_(int(.03 * rate)) { amount.k = approach(.03, rate); }
    void render(float *l, float *r, int frames) {
        for (int i = 0; i < frames; ++i) {
            const float a = amount.next(), x = slow_.next(.55 / rate_), y = slower_.next(.37 / rate_); left_.write(l[i]); right_.write(r[i]);
            const auto at = [&](float ms) { return float(ms * .001 * rate_); };
            const float wetL = left_.read(at(11 + 2.6f * x)) + right_.read(at(17 - 3.1f * y)) * .6f, wetR = right_.read(at(13 - 2.6f * x)) + left_.read(at(19 + 3.1f * y)) * .6f;
            l[i] += (wetL * .72f - l[i] * .22f) * a; r[i] += (wetR * .72f - r[i] * .22f) * a;
        }
    }
    void clear() { left_.clear(); right_.clear(); }
    Glide amount;

private:
    double rate_; Delay left_, right_; Sine slow_, slower_;
};

// The turning speaker of an organ: the horn swings past you, closer and further, and the low notes stay put.
class Rotary {
public:
    explicit Rotary(double rate) : rate_(rate), horn_(int(.05 * rate)) { amount.k = approach(.03, rate); tone_.peak(1500, .8, 3, rate); low_.tune(260, 1.059, rate); }
    // `steady` is what the low notes are taken from: the track before a phaser moved them about.
    void render(float *l, float *r, const float *steady, int frames) {
        for (int i = 0; i < frames; ++i) {
            const float a = amount.next(), in = (l[i] + r[i]) * .5f; horn_.write(in * kMakeUp);
            const float turn = spin_.next(6.7 / rate_), v = tone_.run(horn_.read(float((.004 + .00042 * double(turn)) * rate_))) * (.82f + .22f * turn);
            const auto p = place(turn * .5f); const float body = low_.run(steady[i] * kMakeUp).low * .35f;
            l[i] += (v * p.left * .7071f + body - l[i]) * a; r[i] += (v * p.right * .7071f + body - r[i]) * a;
        }
    }
    void clear() { horn_.clear(); tone_.clear(); low_.clear(); }
    Glide amount;

private:
    static constexpr float kMakeUp = 1.78f;      // a horn that points away is quieter than one that doesn't move
    double rate_; Filter low_; Biquad tone_; Delay horn_; Sine spin_;
};

class Tremolo {
public:
    explicit Tremolo(double rate) : rate_(rate) { amount.k = approach(.03, rate); }
    void render(float *l, float *r, int frames) {
        for (int i = 0; i < frames; ++i) { const float g = 1 - amount.next() * (.45f + .45f * spin_.next(5.4 / rate_)); l[i] *= g; r[i] *= g; }
    }
    void clear() {}
    Glide amount;

private:
    double rate_; Sine spin_;
};

class Strip {
public:
    explicit Strip(double rate) : drive_(rate), tone_(rate), phaser_(rate), chorus_(rate), rotary_(rate), tremolo_(rate) {
        for (auto *g : { &left, &right, &reverb, &echo, &pump }) g->k = approach(.015, rate);
    }
    void aim(const HeliumPart &p) {
        const auto side = place(p.pan); left.target = p.level * side.left; right.target = p.level * side.right;
        reverb.target = p.effects[HeliumEffectReverb]; echo.target = p.effects[HeliumEffectEcho]; pump.target = p.effects[HeliumEffectPump];
        drive_.amount.target = p.effects[HeliumEffectDrive]; phaser_.amount.target = p.effects[HeliumEffectPhaser]; chorus_.amount.target = p.effects[HeliumEffectChorus];
        rotary_.amount.target = p.effects[HeliumEffectRotary]; tremolo_.amount.target = p.effects[HeliumEffectTremolo];
        tone_.low.target = p.effects[HeliumEffectLowpass]; tone_.high.target = p.effects[HeliumEffectHighpass]; tone_.shelf.target = p.brightness;
    }
    void render(float *l, float *r, int frames) {
        run(drive_, l, r, frames); tone_.render(l, r, frames);
        std::array<float, kBlock> steady; for (size_t i = 0; i < size_t(frames); ++i) steady[i] = (l[i] + r[i]) * .5f;
        run(phaser_, l, r, frames); run(chorus_, l, r, frames); run(rotary_, l, r, steady.data(), frames); run(tremolo_, l, r, frames);
    }
    void clear() {                               // and jump to where everything was heading
        drive_.clear(); tone_.clear(); phaser_.clear(); chorus_.clear(); rotary_.clear(); tremolo_.clear();
        for (auto *g : { &left, &right, &reverb, &echo, &pump, &drive_.amount, &tone_.low, &tone_.high, &tone_.shelf, &phaser_.amount, &chorus_.amount, &rotary_.amount, &tremolo_.amount }) g->value = g->target;
    }
    Glide left{1, 1}, right{1, 1}, reverb, echo, pump;

private:
    // An effect that is off costs nothing. When it comes on, nothing old may be left in it.
    template <typename E, typename... More> static void run(E &e, float *l, float *r, More... more) {
        if (e.amount.target == 0 && e.amount.value < 1e-4f) { if (e.amount.value != 0) { e.amount.value = 0; e.clear(); } return; }
        e.render(l, r, more...);
    }
    Drive drive_; Tone tone_; Phaser phaser_; Chorus chorus_; Rotary rotary_; Tremolo tremolo_;
};

}  // namespace helium
