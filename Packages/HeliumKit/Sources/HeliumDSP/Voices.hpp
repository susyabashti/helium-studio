// The band. Every sound is synthesised, so the app ships no samples.
// Each instrument has a fixed number of voices. Starting one never allocates; when all are busy, the oldest is taken.

#pragma once

#include "Parts.hpp"

namespace helium {

struct Waves {
    Wavetable saw{Wavetable::saw()}, square{Wavetable::square()}, triangle{Wavetable::triangle()};
    // Drawbars from the 16-foot bar up, and the partials of a struck string.
    Wavetable drawbars{{.80, .85, .55, .50, 0, .32, 0, .26, 0, .08, 0, .07}};
    Wavetable strings{{1, .62, .40, .30, .17, .13, .07, .06, .035, .02}};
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

struct Voice { bool active = false; uint32_t born = 0; int wait = 0; };   // `wait`: frames until it starts

// A burst of filtered noise: claps, hats, tambourine, and the click at the front of keys and kicks.
struct Burst : Voice {
    enum Kind { Band, High };
    Filter filter; float gain = 0, fade = 1; int left = 0; Kind kind = Band; int lane = 0; float send = 0; Stereo pan{1, 1}; bool toOrgan = false;
    void start(int delay, double length, Kind type, double hz, double q, float level, int bus, double rate) {
        wait = delay; left = int((length + .02) * rate); kind = type; filter.tune(hz, q, rate); gain = level; lane = bus;
        fade = float(std::pow(.0008 / double(level), 1.0 / (length * rate)));
    }
    void render(float *out, int frames, Random &noise) {
        for (int i = 0; i < frames; ++i) {
            if (wait > 0) { --wait; continue; }
            if (left-- <= 0) { active = false; return; }
            const auto f = filter.run(noise.next()); out[i] += (kind == Band ? f.band : f.high) * gain; gain *= fade;
        }
    }
};

struct Kick : Voice {
    double phase = 0; int age = 0;
    void render(float *out, int frames, double rate) {
        for (int i = 0; i < frames; ++i) {
            if (wait > 0) { --wait; continue; }
            const double t = age++ / rate;
            if (t > .60) { active = false; return; }
            const double hz = t < .06 ? 176 * std::pow(56.0 / 176, t / .06) : t < .32 ? 56 * std::pow(43.0 / 56, (t - .06) / .26) : 43;
            const double level = t < .002 ? .84 * t / .002 : t < .07 ? .84 : .84 * std::exp(-(t - .07) / .075);
            out[i] += float(std::sin(2 * kPi * phase) * level); phase += hz / rate;
        }
    }
};

struct SynthPad : Voice {
    std::array<Oscillator, 3> osc; Filter filter; Envelope env; double age = 0, length = 0; std::array<Stereo, 3> pan{};
    void start(int delay, const Waves &w, double pitch, double seconds, double rate) {
        wait = delay; length = seconds; env.start(.025, .060f, .4, .045f, seconds, .10, rate);
        const double detune[] = { -11, 2, 12 };
        for (size_t i = 0; i < 3; ++i) { osc[i].start(w.saw, hertz(pitch) * cents(detune[i]), rate, float(i) * .31f); pan[i] = place((float(i) - 1) * .42f); }
    }
    void tune(double rate) {
        const double up = std::min(length, 1.4), hz = age < up ? 700 + 2700 * age / up : 3400 - 1500 * std::min(1.0, (age - up) / std::max(.05, length - up));
        filter.tune(hz, 1.109, rate); side.tune(hz, 1.109, rate);
    }
    Filter side;
    void render(float *l, float *r, int frames, double rate) {
        tune(rate);
        for (int i = 0; i < frames; ++i) {
            if (wait > 0) { --wait; continue; }
            float a = 0, b = 0;
            for (size_t k = 0; k < 3; ++k) { const float v = osc[k].next(); a += v * pan[k].left; b += v * pan[k].right; }
            const float e = env.next(); l[i] += filter.run(a).low * e; r[i] += side.run(b).low * e; age += 1 / rate;
        }
        if (env.done()) active = false;
    }
};

struct OrganKey : Voice {
    Oscillator osc; Envelope env;
    void start(int delay, const Waves &w, double pitch, double seconds, double rate) { wait = delay; osc.start(w.drawbars, hertz(pitch) / 2, rate); env.start(.008, .18f, .2, .157f, seconds, .03, rate); }
    void render(float *out, int frames) {
        for (int i = 0; i < frames; ++i) { if (wait > 0) { --wait; continue; } out[i] += osc.next() * env.next(); }
        if (env.done()) active = false;
    }
};

struct BassNote : Voice {
    Oscillator saw, square; Sine sub; double subStep = 0; Filter filter; Envelope env; double cutoff = 0, fall = 0;
    void start(int delay, const Waves &w, double pitch, double seconds, float velocity, double rate) {
        wait = delay; const double hz = hertz(pitch); saw.start(w.saw, hz, rate); square.start(w.square, hz * cents(6), rate); subStep = hz / rate;
        env.start(.004, .165f * velocity, .16, .11f * velocity, seconds, .022, rate); cutoff = 260 + 1500 * double(velocity); fall = std::exp(-kBlock / (.07 * rate));
    }
    void render(float *out, int frames, double rate) {
        filter.tune(cutoff, 1.995, rate); if (wait <= 0) cutoff = 280 + (cutoff - 280) * fall;
        for (int i = 0; i < frames; ++i) {
            if (wait > 0) { --wait; continue; }
            out[i] += (filter.run(saw.next() + square.next() * .35f).low + sub.next(subStep) * .75f) * env.next();
        }
        if (env.done()) active = false;
    }
};

struct PianoKey : Voice {
    std::array<Oscillator, 2> osc; Filter filter, side; Envelope env; double cutoff = 0, fall = 0;
    void start(int delay, const Waves &w, double pitch, double seconds, float velocity, double rate) {
        wait = delay; osc[0].start(w.strings, hertz(pitch) * cents(-5), rate); osc[1].start(w.strings, hertz(pitch) * cents(5), rate);
        env.start(.002, .105f * velocity, .19, .026f, seconds + .05, .05, rate); cutoff = 7600 * double(velocity); fall = std::exp(-kBlock / (.16 * rate));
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

struct Pluck : Voice {                           // two sines, one bending the other: glass
    double phase = 0, step = 0, modPhase = 0, modStep = 0, depth = 0, floor = 0, fall = 0; Envelope env;
    void start(int delay, double pitch, float velocity, double rate) {
        wait = delay; const double hz = hertz(pitch); step = hz / rate; modStep = step * 3.004; depth = step * 1.9; floor = step * .05; fall = std::exp(-1 / (.06 * rate));
        env.start(.002, .13f * velocity, .085, 0, .3, .03, rate);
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

// One voice that slides from note to note, the way a singer does.
class Lead {
public:
    void prepare(const Waves &w, double rate) {
        rate_ = rate; waves_ = &w; hz_.k = approach(.016, rate); level_.k = approach(.014, rate); release_ = approach(.035, rate); attack_ = level_.k;
        hz_.value = hz_.target = 440; filter_.tune(2100, 1.175, rate);
    }
    void start(int delay, double pitch, double seconds, float velocity) {
        for (auto &e : events_) if (!e.live) { e = { true, delay, delay + int((seconds - .012) * rate_), float(hertz(pitch)), .135f * velocity }; return; }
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
            out[i] += filter_.run(a_.next() * .42f + b_.next() * .95f).low * level_.next();
        }
    }
    void clear() { for (auto &e : events_) e.live = false; level_.value = level_.target = 0; }

private:
    struct Event { bool live = false; int on = 0, off = 0; float hz = 0, level = 0; };
    std::array<Event, 8> events_{};
    const Event *owner_ = nullptr;
    const Waves *waves_ = nullptr;
    Glide hz_, level_; float attack_ = 0, release_ = 0;
    Oscillator a_, b_; Sine vibrato_; Filter filter_; double rate_ = 48000;
};

}  // namespace helium
