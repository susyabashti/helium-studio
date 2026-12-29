// The band. Every sound is synthesised, so the app ships no samples.
// Each instrument has a fixed number of voices. Starting one never allocates; when all are busy, the oldest is taken.

#pragma once

#include "HeliumDSP.h"
#include "Parts.hpp"

namespace helium {

struct Waves {
    Wavetable saw{Wavetable::saw()}, square{Wavetable::square()}, triangle{Wavetable::triangle()};
    // Drawbars from the 16-foot bar up, and the partials of a struck string.
    Wavetable drawbars{{.80, .85, .55, .50, 0, .32, 0, .26, 0, .08, 0, .07}};
    Wavetable strings{{1, .62, .40, .30, .17, .13, .07, .06, .035, .02}};
    // They are the same for everybody, and take a while to make.
    static const Waves &shared() { static const Waves waves; return waves; }
};

struct Stereo { float left, right; };

// Equal power, -1 left to 1 right, with the middle at full level.
inline Stereo place(float pan) { const float a = (pan + 1) * float(kPi) / 4; return { std::cos(a) * 1.41421356f, std::sin(a) * 1.41421356f }; }

template <typename V, int N>
struct Pool {
    std::array<V, N> voices{};
    uint32_t clock = 0;
    V &take() {
        V *best = &voices[0];
        for (auto &v : voices) {
            if (!v.active) { best = &v; break; }
            if (v.born < best->born) best = &v;
        }
        *best = V{}; best->active = true; best->born = ++clock;
        return *best;
    }
    template <typename F> void each(F &&f) { for (auto &v : voices) if (v.active) f(v); }
    void clear() { for (auto &v : voices) v.active = false; }
};

struct Voice { bool active = false; uint32_t born = 0; int wait = 0, lane = 0; };   // `wait`: frames until it starts

// A burst of filtered noise: claps, hats, tambourine, and the click at the front of keys and kicks.
struct Burst : Voice {
    enum Kind { Band, High };
    Filter filter; float gain = 0, fade = 1, swell = 0, up = 1; int left = 0; Kind kind = Band; float send = 0; Stereo pan{1, 1}; Random noise{1};
    void start(int delay, double length, Kind type, double hz, double q, float level, double rate) {
        wait = delay; left = int((length + .02) * rate); kind = type; filter.tune(hz, q, rate); gain = level;
        fade = float(std::pow(.0008 / std::max(double(level), .001), 1.0 / (length * rate)));
    }
    void swellFor(double seconds, double rate) { up = 0; swell = float(1 / (seconds * rate)); }
    void render(float *out, int frames) {
        for (int i = 0; i < frames; ++i) {
            if (wait > 0) { --wait; continue; }
            if (left-- <= 0) { active = false; return; }
            const auto f = filter.run(noise.next()); out[i] += (kind == Band ? f.band : f.high) * gain * up; gain *= fade; up = std::min(1.0f, up + swell);
        }
    }
};

struct Kick : Voice {                            // `weight` 1 is short and tight, and more than that is a long boom
    double phase = 0, fall = .075, end = .60, gain = 1; int age = 0;
    // It carries the song, so it is as loud as it gets from the usual velocity on. Only one that is meant to be soft is softer.
    void start(int delay, double weight, double velocity) { wait = delay; fall = .075 * weight; end = .16 + .44 * weight; gain = std::min(velocity / .8, 1.0); }
    void render(float *out, int frames, double rate) {
        for (int i = 0; i < frames; ++i) {
            if (wait > 0) { --wait; continue; }
            const double t = age++ / rate;
            if (t > end) { active = false; return; }
            const double hz = t < .06 ? 176 * std::pow(56.0 / 176, t / .06) : t < .32 ? 56 * std::pow(43.0 / 56, (t - .06) / .26) : 43;
            const double level = t < .002 ? .84 * t / .002 : t < .07 ? .84 : .84 * std::exp(-(t - .07) / fall);
            out[i] += float(std::sin(2 * kPi * phase) * level * gain); phase += hz / rate;
        }
    }
};

struct Skin : Voice {                            // a tom, the body of a snare, or a cowbell when both tones stay put
    Sine a, b; double low = 0, high = 0, bend = 0, fade = 1, bent = 1; float level = 0;
    void start(int delay, double hz, double second, double drop, double length, float gain, double rate) {
        wait = delay; low = hz / rate; high = second / rate; bend = drop; fade = std::exp(-1 / (length * rate)); bent = std::exp(-1 / (.03 * rate)); level = gain;
    }
    void render(float *out, int frames) {
        for (int i = 0; i < frames; ++i) {
            if (wait > 0) { --wait; continue; }
            out[i] += (a.next(low * (1 + bend)) + b.next(high * (1 + bend)) * .5f) * level; bend *= bent; level *= float(fade);
        }
        if (level < 1e-5f) active = false;
    }
};

struct SynthPad : Voice {
    std::array<Oscillator, 3> osc; Filter filter, side; Envelope env; double age = 0, length = 0, tone = 1, q = 1.109, sweep = 1.4; std::array<Stereo, 3> pan{};
    void start(int delay, const Waves &w, double pitch, double seconds, float velocity, const HeliumPatch &p, double rate) {
        wait = delay; length = seconds; tone = double(p.tone); q = double(p.resonance); sweep = double(p.sweep);
        const float peak = .075f * p.gain * velocity; env.start(double(p.attack), peak, double(p.decay), peak * p.sustain, seconds, double(p.release), rate);
        const double detune[] = { -11, 2, 12 };
        for (size_t i = 0; i < 3; ++i) { osc[i].start(w.saw, hertz(pitch) * cents(detune[i] * double(p.spread)), rate, float(i) * .31f); pan[i] = place(std::clamp((float(i) - 1) * .42f * p.spread, -1.0f, 1.0f)); }
    }
    void tune(double rate) {
        const double up = std::min(length, sweep), hz = tone * (age < up ? 700 + 2700 * age / up : 3400 - 1500 * std::min(1.0, (age - up) / std::max(.05, length - up)));
        filter.tune(hz, q, rate); side.tune(hz, q, rate);
    }
    void render(float *l, float *r, int frames, double rate) {
        tune(rate);
        for (int i = 0; i < frames; ++i) {
            if (wait > 0) { --wait; continue; }
            float x = 0, y = 0;
            for (size_t k = 0; k < 3; ++k) { const float v = osc[k].next(); x += v * pan[k].left; y += v * pan[k].right; }
            const float e = env.next(); l[i] += filter.run(x).low * e; r[i] += side.run(y).low * e; age += 1 / rate;
        }
        if (env.done()) active = false;
    }
};

struct OrganKey : Voice {
    Oscillator osc; Envelope env;
    void start(int delay, const Waves &w, double pitch, double seconds, float velocity, const HeliumPatch &p, double rate) {
        wait = delay; osc.start(w.drawbars, hertz(pitch) / 2, rate);
        const float peak = .2025f * p.gain * velocity; env.start(double(p.attack), peak, double(p.decay), peak * p.sustain, seconds, double(p.release), rate);
    }
    void render(float *out, int frames) {
        for (int i = 0; i < frames; ++i) { if (wait > 0) { --wait; continue; } out[i] += osc.next() * env.next(); }
        if (env.done()) active = false;
    }
};

struct BassNote : Voice {
    Oscillator saw, square; Sine sub; double subStep = 0; Filter filter; Envelope env; double cutoff = 0, floor = 280, fall = 0, q = 1.995; float weight = .75f, edge = 1;
    void start(int delay, const Waves &w, double pitch, double seconds, float velocity, const HeliumPatch &p, double rate) {
        wait = delay; const double hz = hertz(pitch); saw.start(w.saw, hz, rate); square.start(w.square, hz * cents(6), rate); subStep = hz / rate;
        const float peak = .165f * velocity * p.gain; env.start(double(p.attack), peak, double(p.decay), peak * p.sustain, seconds, double(p.release), rate);
        cutoff = (260 + 1500 * double(velocity)) * double(p.tone); floor = 280 * std::sqrt(double(p.tone)); fall = std::exp(-kBlock / (double(p.sweep) * rate)); q = double(p.resonance); weight = .75f * p.weight; edge = p.spread;
    }
    void render(float *out, int frames, double rate) {
        filter.tune(cutoff, q, rate); if (wait <= 0) cutoff = floor + (cutoff - floor) * fall;
        for (int i = 0; i < frames; ++i) {
            if (wait > 0) { --wait; continue; }
            out[i] += (filter.run((saw.next() + square.next() * .35f) * edge).low + sub.next(subStep) * weight) * env.next();
        }
        if (env.done()) active = false;
    }
};

struct PianoKey : Voice {
    std::array<Oscillator, 2> osc; Filter filter, side; Envelope env; double cutoff = 0, fall = 0;
    void start(int delay, const Waves &w, double pitch, double seconds, float velocity, const HeliumPatch &p, double rate) {
        wait = delay; osc[0].start(w.strings, hertz(pitch) * cents(-5), rate); osc[1].start(w.strings, hertz(pitch) * cents(5), rate);
        const float peak = .105f * velocity * p.gain; env.start(double(p.attack), peak, double(p.decay), peak * p.sustain, seconds + .05, double(p.release), rate);
        cutoff = 7600 * double(velocity); fall = std::exp(-kBlock / (.16 * rate));
    }
    void render(float *l, float *r, int frames, double rate) {
        filter.tune(cutoff, 1.035, rate); side.tune(cutoff, 1.035, rate); if (wait <= 0) cutoff = 2200 + (cutoff - 2200) * fall;
        for (int i = 0; i < frames; ++i) {
            if (wait > 0) { --wait; continue; }
            const float a = osc[0].next(), b = osc[1].next(), e = env.next();
            l[i] += filter.run(a * 1.25f + b * .75f).low * e; r[i] += side.run(a * .75f + b * 1.25f).low * e;
        }
        if (env.done()) active = false;
    }
};

struct Bell : Voice {                            // two sines, one bending the other: glass, tines, wood and bells
    double phase = 0, step = 0, modPhase = 0, modStep = 0, depth = 0, floor = 0, fall = 0; Envelope env;
    void start(int delay, double pitch, double seconds, float velocity, const HeliumPatch &p, double rate) {
        wait = delay; const double hz = hertz(pitch), high = std::min(1.0, 2200 / hz);     // high notes bend less, or they turn harsh
        step = hz / rate; modStep = step * double(p.ratio); depth = step * double(p.depth) * (p.depth < 1.5f ? double(velocity) * high : 1); floor = step * .05; fall = std::exp(-1 / (double(p.sweep) * rate));
        const float peak = .13f * velocity * p.gain; env.start(double(p.attack), peak, double(p.decay), peak * p.sustain, std::max(seconds, double(p.ring)), double(p.release), rate);
    }
    void render(float *out, int frames) {
        for (int i = 0; i < frames; ++i) {
            if (wait > 0) { --wait; continue; }
            out[i] += float(std::sin(2 * kPi * phase)) * env.next();
            phase += step + depth * std::sin(2 * kPi * modPhase); phase -= std::floor(phase); modPhase += modStep; modPhase -= std::floor(modPhase);
            depth = floor + (depth - floor) * fall;
        }
        if (env.done()) active = false;
    }
};

// A note that somebody recorded, a little faster or slower to reach the pitch. Struck softly, it is darker too.
struct ToneNote : Voice {
    const HeliumTone *tone = nullptr; const void *owner = nullptr; double at = 0, step = 1; Envelope env; Filter filter, side;
    void start(int delay, const HeliumTone &t, double semitones, double seconds, float velocity, const HeliumPatch &p, double rate) {
        wait = delay; tone = &t; step = std::pow(2.0, semitones / 12) * HELIUM_TONE_RATE / rate; const float peak = p.gain * velocity; env.start(double(p.attack), peak, 1, peak, seconds, double(p.release), rate);
        const double hz = 800 * std::pow(25.0, double(velocity)) * double(p.tone); filter.tune(hz, .7, rate); side.tune(hz, .7, rate);
    }
    void render(float *l, float *r, int frames) {
        const int last = tone->loopEnd > 0 ? tone->loopEnd : tone->frames; const bool one = tone->left == tone->right;
        for (int i = 0; i < frames; ++i) {
            if (wait > 0) { --wait; continue; }
            if (at >= last) { if (tone->loopEnd <= 0) { active = false; return; } at -= tone->loopEnd - tone->loopStart; }
            const int k = int(at); const float f = float(at - k), e = env.next(), x = filter.run(read(tone->left, k, f, last)).low * e;
            l[i] += x; r[i] += one ? x : side.run(read(tone->right, k, f, last)).low * e; at += step;
        }
        if (env.done()) active = false;
    }

private:
    float read(const float *s, int k, float f, int last) const {                         // cubic, and across the seam of a loop
        const auto v = [&](int i) { return i < 0 ? 0 : i < last ? s[i] : tone->loopEnd > 0 ? s[i - last + tone->loopStart] : 0; };
        const float a = v(k - 1), b = v(k), c = v(k + 1), d = v(k + 2), m = .5f * (c - a), n = .5f * (d - b), h = b - c;
        return ((2 * h + m + n) * f - (3 * h + 2 * m + n)) * f * f + m * f + b;
    }
};

// One voice that slides from note to note, the way a singer does.
class Lead {
public:
    void prepare(const Waves &w, double rate) {
        rate_ = rate; waves_ = &w; hz_.k = approach(.016, rate); level_.k = attack_ = approach(.014, rate); release_ = approach(.035, rate); edge_.k = approach(.02, rate);
        hz_.value = hz_.target = 440; filter_.tune(2100, 1.175, rate);
    }
    void start(int delay, double pitch, double seconds, float velocity, const HeliumPatch &p) {
        for (auto &e : events_) if (!e.live) { e = { true, delay, delay + std::max(1, int((seconds - .012) * rate_)), float(hertz(pitch)), .135f * velocity * p.gain }; break; }
        attack_ = approach(double(p.attack), rate_); release_ = approach(double(p.release), rate_); edge_.target = p.spread; filter_.tune(2100 * double(p.tone), double(p.resonance), rate_); awake_ = true;
    }
    void render(float *out, int frames) {
        a_.table = waves_->saw.forFrequency(double(hz_.value), rate_); b_.table = waves_->triangle.forFrequency(double(hz_.value), rate_);
        const float unit = Wavetable::kSize / float(rate_);
        for (int i = 0; i < frames; ++i) {
            for (auto &e : events_) if (e.live) {
                if (e.on-- == 0) { hz_.target = e.hz; level_.target = e.level; level_.k = attack_; owner_ = &e; }
                if (e.off-- == 0) { if (owner_ == &e) { level_.target = 0; level_.k = release_; } e.live = false; }
            }
            const float bend = 1 + vibrato_.next(5.3 / rate_) * .00405f, hz = hz_.next();        // 7 cents
            a_.step = hz * bend * unit; b_.step = hz * bend * 1.00405f * unit;
            const float edge = edge_.next(); out[i] += filter_.run(a_.next() * .42f * edge + b_.next() * (1.3f - .35f * edge)).low * level_.next();
        }
        if (level_.target == 0 && level_.value < 1e-6f) { awake_ = false; for (auto &e : events_) awake_ = awake_ || e.live; }
    }
    bool awake() const { return awake_; }
    void clear() { for (auto &e : events_) e.live = false; level_.value = level_.target = 0; awake_ = false; }

private:
    struct Event { bool live = false; int on = 0, off = 0; float hz = 0, level = 0; };
    std::array<Event, 8> events_{};
    const Event *owner_ = nullptr;
    const Waves *waves_ = nullptr;
    Glide hz_, level_, edge_{1, 1}; float attack_ = 0, release_ = 0; bool awake_ = false;
    Oscillator a_, b_; Sine vibrato_; Filter filter_; double rate_ = 48000;
};

}  // namespace helium
