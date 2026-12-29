// Small building blocks: filters, envelopes, tables, delay lines.

#pragma once

#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include <vector>

#if defined(__x86_64__)
#include <xmmintrin.h>
#endif

namespace helium {

constexpr double kPi = 3.14159265358979323846;
constexpr int kBlock = 32;                       // frames rendered at a time; also how often filters are retuned

inline double hertz(double midi) { return 440.0 * std::pow(2.0, (midi - 69.0) / 12.0); }
inline double cents(double c) { return std::pow(2.0, c / 1200.0); }
inline float decibels(float db) { return std::pow(10.0f, db / 20.0f); }

// Very quiet tails turn into denormal numbers, which are slow. Treat them as silence while rendering.
struct FlushTiny {
#if defined(__aarch64__)
    uint64_t was;
    FlushTiny() { __asm__ volatile("mrs %0, fpcr" : "=r"(was)); __asm__ volatile("msr fpcr, %0" : : "r"(was | (uint64_t(1) << 24))); }
    ~FlushTiny() { __asm__ volatile("msr fpcr, %0" : : "r"(was)); }
#elif defined(__x86_64__)
    unsigned was = _mm_getcsr();
    FlushTiny() { _mm_setcsr(was | 0x8040); }
    ~FlushTiny() { _mm_setcsr(was); }
#endif
};

// How far to move each sample to approach a target with time constant `tau`.
inline float approach(double tau, double rate) { return float(1.0 - std::exp(-1.0 / (tau * rate))); }

struct Random {
    uint32_t state;
    float next() {                               // -1 to 1
        state ^= state << 13; state ^= state >> 17; state ^= state << 5;
        return float(int32_t(state)) * (1.0f / 2147483648.0f);
    }
    // One that goes its own way from here on.
    Random another() { next(); return { (state * 0x9E3779B9u) | 1 }; }
};

// A value that glides to where it is told to go.
struct Glide {
    float value = 0, target = 0, k = 1;
    float next() { return value += (target - value) * k; }
};

// State variable filter (Andrew Simper's trapezoidal form). Stays stable while its frequency moves.
struct Filter {
    float g = 0, k = 1, a1 = 1, a2 = 0, a3 = 0, s1 = 0, s2 = 0;
    void tune(double hz, double q, double rate) {
        g = float(std::tan(kPi * std::clamp(hz, 10.0, rate * .49) / rate)); k = float(1.0 / q);
        a1 = 1.0f / (1.0f + g * (g + k)); a2 = g * a1; a3 = g * a2;
    }
    void clear() { s1 = s2 = 0; }
    struct Out { float low, band, high, all; };
    Out run(float x) {
        const float v3 = x - s2, v1 = a1 * s1 + a2 * v3, v2 = s2 + a2 * s1 + a3 * v3;
        s1 = 2 * v1 - s1; s2 = 2 * v2 - s2;
        return { v2, k * v1, x - k * v1 - v2, x - 2 * k * v1 };
    }
};

// Fixed tone controls.
struct Biquad {
    float b0 = 1, b1 = 0, b2 = 0, a1 = 0, a2 = 0, x1 = 0, x2 = 0, y1 = 0, y2 = 0;
    void peak(double hz, double q, double db, double rate) {
        const double a = std::pow(10, db / 40), w = 2 * kPi * hz / rate, al = std::sin(w) / (2 * q), c = std::cos(w), n = 1 + al / a;
        b0 = float((1 + al * a) / n); b1 = a1 = float(-2 * c / n); b2 = float((1 - al * a) / n); a2 = float((1 - al / a) / n);
    }
    void highShelf(double hz, double db, double rate) {
        const double a = std::pow(10, db / 40), w = 2 * kPi * hz / rate, c = std::cos(w), s = std::sin(w) * std::sqrt(2 * a);
        const double n = (a + 1) - (a - 1) * c + s;
        b0 = float(a * ((a + 1) + (a - 1) * c + s) / n); b1 = float(-2 * a * ((a - 1) + (a + 1) * c) / n);
        b2 = float(a * ((a + 1) + (a - 1) * c - s) / n); a1 = float(2 * ((a - 1) - (a + 1) * c) / n); a2 = float(((a + 1) - (a - 1) * c - s) / n);
    }
    float run(float x) {
        const float y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2;
        x2 = x1; x1 = x; y2 = y1; y1 = y; return y;
    }
    void clear() { x1 = x2 = y1 = y2 = 0; }
};

// A linear rise, an exponential fall to a held level, and an exponential release when the note ends.
struct Envelope {
    float value = 0, step = 0, sustain = 0, fall = 0, release = 0;
    int rise = 0, held = 0;
    void start(double attack, float peak, double decay, float sustainLevel, double length, double releaseTime, double rate) {
        rise = std::max(1, int(attack * rate)); step = peak / float(rise); value = 0; sustain = sustainLevel;
        fall = approach(decay, rate); release = approach(releaseTime, rate); held = std::max(1, int(length * rate));
    }
    float next() {
        if (held > 0) {
            --held;
            if (rise > 0) { --rise; value += step; } else value += (sustain - value) * fall;
        } else value -= value * release;
        return value;
    }
    bool done() const { return held <= 0 && value < 1e-5f; }
};

// One cycle of a waveform, stored once per octave with only the partials that fit below the Nyquist frequency.
class Wavetable {
public:
    static constexpr int kSize = 2048, kLevels = 11;
    explicit Wavetable(const std::vector<double> &partials) : data_(size_t(kLevels) * (kSize + 1)) {
        double peak = 0;
        for (int level = 0; level < kLevels; ++level) {
            const int top = std::min<int>(int(partials.size()), (kSize / 2) >> level);
            for (int i = 0; i < kSize; ++i) {
                double v = 0;
                for (int n = 1; n <= top; ++n) if (partials[size_t(n - 1)] != 0) v += partials[size_t(n - 1)] * sine((int64_t(i) * n) % kSize);
                data_[size_t(level * (kSize + 1) + i)] = float(v);
                if (level == 0) peak = std::max(peak, std::abs(v));
            }
        }
        for (auto &v : data_) v /= float(peak);
        for (int level = 0; level < kLevels; ++level) data_[size_t(level * (kSize + 1) + kSize)] = data_[size_t(level * (kSize + 1))];
    }
    const float *forFrequency(double hz, double rate) const {
        int level = 0;
        while (level < kLevels - 1 && ((kSize / 2) >> level) * hz > rate * .5) ++level;
        return &data_[size_t(level * (kSize + 1))];
    }
    static std::vector<double> saw() { std::vector<double> a(1024); for (size_t i = 0; i < a.size(); ++i) a[i] = 1.0 / double(i + 1); return a; }
    static std::vector<double> square() { std::vector<double> a(1024); for (size_t i = 0; i < a.size(); i += 2) a[i] = 1.0 / double(i + 1); return a; }
    static std::vector<double> triangle() { std::vector<double> a(1024); for (size_t i = 0; i < a.size(); i += 2) a[i] = (i % 4 ? -1.0 : 1.0) / double((i + 1) * (i + 1)); return a; }

private:
    static double sine(int64_t i) {
        static const std::vector<double> table = [] { std::vector<double> t(kSize); for (int i = 0; i < kSize; ++i) t[size_t(i)] = std::sin(2 * kPi * i / kSize); return t; }();
        return table[size_t(i)];
    }
    std::vector<float> data_;
};

struct Oscillator {
    const float *table = nullptr;
    float phase = 0, step = 0;                   // in table samples
    void start(const Wavetable &wave, double hz, double rate, float at = 0) { table = wave.forFrequency(hz, rate); step = float(hz / rate * Wavetable::kSize); phase = at * Wavetable::kSize; }
    float next() {
        const int i = int(phase); const float f = phase - float(i), v = table[i] + (table[i + 1] - table[i]) * f;
        phase += step; if (phase >= Wavetable::kSize) phase -= Wavetable::kSize;
        return v;
    }
};

struct Sine {
    double phase = 0;                            // in turns
    float next(double step) { const float v = float(std::sin(2 * kPi * phase)); phase += step; phase -= std::floor(phase); return v; }
};

class Delay {
public:
    explicit Delay(int frames) { int n = 1; while (n < frames + 4) n <<= 1; data_.assign(size_t(n), 0); mask_ = n - 1; }
    void write(float x) { data_[size_t(at_ = (at_ + 1) & mask_)] = x; }
    float read(int back) const { return data_[size_t((at_ - back) & mask_)]; }
    float read(float back) const {               // cubic, so a moving delay stays clean
        const int i = int(back); const float f = back - float(i);
        const float a = read(i - 1), b = read(i), c = read(i + 1), d = read(i + 2);
        const float m = .5f * (c - a), n = .5f * (d - b), e = b - c;
        return ((2 * e + m + n) * f - (3 * e + 2 * m + n)) * f * f + m * f + b;
    }
    void clear() { std::fill(data_.begin(), data_.end(), 0.0f); }

private:
    std::vector<float> data_;
    int mask_ = 0, at_ = 0;
};

}  // namespace helium
