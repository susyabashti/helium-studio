// Makes a sound from nothing, the way it is written down in a design: waves, noise, strings and things that ring, each with its own
// movement, and then everything together in a room. An agent writes these designs, so nothing in here is an instrument by itself.
//
// This is not for the audio thread. A design is played once for every few keys, and from then on the notes are played like those
// that somebody recorded. So there is time to do it well: it all runs at twice the rate, and every player has a filter of their own.

#include "HeliumDSP.h"
#include "Parts.hpp"
#include "Voices.hpp"

#include <memory>

using namespace helium;

namespace {

constexpr double kRate = 2.0 * HELIUM_TONE_RATE;
constexpr int kStep = 2 * HELIUM_STEP;           // frames in here for each value of a motion

float at(const HeliumMotion &m, int64_t step, float otherwise) {
    return m.values && m.count > 0 ? m.values[size_t(std::clamp<int64_t>(step, 0, m.count - 1))] : otherwise;
}
// From one value to the next, so that nothing moves in stairs.
struct Slope {
    float value = 0, by = 0;
    void aim(float from, float to) { value = from; by = (to - from) / kStep; }
    float next() { const float v = value; value += by; return v; }
};
inline float bounded(float x) { return std::isfinite(x) ? std::clamp(x, -64.0f, 64.0f) : 0; }
inline double follow(double pitch, double share) { return std::pow(2.0, (pitch - 60) / 12 * share); }

// The same as in Strip.hpp: the louder it is pushed, the more it is turned down again.
inline float push(float x, float amount) {
    if (amount <= 0) return x;
    const float force = 1 + 30 * amount * amount, wet = std::min(1.0f, amount * 8);
    return x + (std::tanh(x * 4 * force) / (4 * std::pow(force, .3f)) - x) * wet;
}

// Noise that gets quieter towards the top, by three decibels an octave for pink and six for a rumble.
struct Hiss {
    Random random{1}; float a = 0, b = 0, c = 0, d = 0;
    float next(float colour) {
        const float w = random.next(); if (colour <= 0) return w * .5f;
        a = .99765f * a + w * .0990460f; b = .96300f * b + w * .2965164f; c = .57000f * c + w * 1.0526913f; const float pink = (a + b + c + w * .1848f) * .22f;
        d += (w - d) * .012f; const float low = d * 4.5f;
        return colour <= 1 ? w * .5f * (1 - colour) + pink * colour : pink * (2 - colour) + low * (colour - 1);
    }
};

// A string: what is on it runs back and forth, and loses a little of its brightness each time.
class PluckedString {
public:
    void start(double hz, float bright, float ring, Random &random) {
        const double period = kRate / std::clamp(hz, 16.0, 12000.0); damp_ = float(.18 + .8 * std::clamp(double(bright), 0.0, 1.0)); size_ = size_t(period) + 8; line_.assign(size_, 0);
        keep_ = float(std::pow(.001, period / kRate / std::max(double(ring), .02)));
        // Plucked at a seventh of its length, by something soft or hard.
        const size_t count = size_t(period), pick = std::max<size_t>(1, count / 7); std::vector<float> hit(count); float soft = 0, sum = 0; const float edge = .08f + .9f * bright * bright;
        for (auto &v : hit) { soft += (random.next() - soft) * edge; v = soft; sum += v; }
        float most = 1e-6f; for (size_t i = 0; i < count; ++i) { const float v = hit[i] - hit[(i + count - pick) % count]; line_[i] = v; most = std::max(most, std::abs(v)); }
        for (auto &v : line_) v *= .7f / most;
        write_ = count; (void)sum;
    }
    float next(double hz) {
        // The filter in the loop is half a sample to one and a half late, and that belongs to the length of the string.
        const double back = std::clamp(kRate / std::max(hz, 1.0) - double((1 - damp_) / damp_), 2.0, double(size_ - 4)); const size_t whole = size_t(back); const float f = float(back - double(whole));
        const auto v = [&](size_t i) { return line_[(write_ + size_ - i) % size_]; };
        const float a = v(whole - 1), b = v(whole), c = v(whole + 1), d = v(whole + 2), m = .5f * (c - a), n = .5f * (d - b), h = b - c;
        const float x = ((2 * h + m + n) * f - (3 * h + 2 * m + n)) * f * f + m * f + b;
        low_ += (x - low_) * damp_; line_[write_] = low_ * keep_; write_ = (write_ + 1) % size_; return x;
    }

private:
    std::vector<float> line_{0}; size_t size_ = 1, write_ = 0; float damp_ = 1, keep_ = 1, low_ = 0;
};

// A sine that dies away.
struct Ringing {
    double x = 0, y = 0, ratio = 1, fall = 1;
    float next(double cosine, double sine) { const double u = (x * cosine - y * sine) * fall; y = (x * sine + y * cosine) * fall; x = u; return float(y); }
};

struct Seat { float left, right; };              // how loud somebody is on each side

struct Player {
    float phase = 0, apart = 0, late = 0, keen = 1, loud = 1, drift = 0, drifting = 0, breath = 0, breathing = 0, rate = 1; double sway = 0, bending = 0, place = 0; int64_t wait = 0; Seat seat{1, 1};
    Filter filter, second; Hiss hiss; PluckedString string; std::vector<Ringing> rings; const HeliumTone *tone = nullptr; Random random{1};
};

float reading(const HeliumTone &t, const float *s, double place) {                       // cubic, and across the seam of a loop
    const int last = t.loopEnd > 0 ? t.loopEnd : t.frames, k = int(place); const float f = float(place - k);
    const auto v = [&](int i) { return i < 0 ? 0.0f : i < last ? s[i] : t.loopEnd > 0 ? s[i - last + t.loopStart] : 0.0f; };
    const float a = v(k - 1), b = v(k), c = v(k + 1), d = v(k + 2), m = .5f * (c - a), n = .5f * (d - b), h = b - c;
    return ((2 * h + m + n) * f - (3 * h + 2 * m + n)) * f * f + m * f + b;
}

struct Layer {
    HeliumLayer plan; std::unique_ptr<Wavetable> own; const Wavetable *wave = nullptr;

    explicit Layer(const HeliumLayer &l) : plan(l) {
        plan.players = std::clamp(l.players, 1, HELIUM_DESIGN_PLAYERS); plan.partialCount = std::clamp(l.partialCount, 0, HELIUM_DESIGN_PARTIALS); plan.peakCount = std::clamp(l.peakCount, 0, 8);
        if (l.source == HeliumSourceSaw || l.source == HeliumSourcePulse) wave = &Waves::shared().saw;
        if (l.source == HeliumSourceSquare) wave = &Waves::shared().square;
        if (l.source != HeliumSourceWave) return;
        std::vector<double> partials(plan.partials, plan.partials + plan.partialCount); if (partials.empty()) partials = { 1 };
        own = std::make_unique<Wavetable>(partials); wave = own.get();
    }

    void play(double note, int64_t frames, uint32_t seed, float *outL, float *outR) const {
        const int count = plan.players; const double base = plan.hertz > 0 ? 69 + 12 * std::log2(double(plan.hertz) / 440) : note + double(plan.shift); Random random{seed | 1};
        std::vector<Player> players(static_cast<size_t>(count));
        for (int i = 0; i < count; ++i) {
            auto &p = players[size_t(i)]; const float share = count == 1 ? 0 : 2 * float(i) / float(count - 1) - 1, loose = plan.loose;       // from the first, -1, to the last, 1
            p.random = random.another(); const auto any = [&] { return p.random.next(); };
            p.hiss.random = p.random.another(); p.phase = count == 1 ? 0 : (any() * .5f + .5f); p.apart = plan.detune * (count == 1 ? 0 : share + any() * .25f) / 100; p.sway = double(any()); p.rate = 1 + .12f * loose * any();
            p.late = count == 1 ? 0 : loose * .045f * std::abs(any()); p.keen = 1 + .22f * loose * any(); p.loud = std::pow(10.0f, 2.0f * loose * any() / 20); p.wait = int64_t(double(p.late) * kRate);
            // Neighbours in pitch sit on different sides, or a wide sound would be higher on one of them.
            const float side = count == 1 ? 0 : (i % 2 ? 1.0f : -1.0f) * float(i / 2 * 2 + 1) / float(count); const Stereo s = place(std::clamp(plan.pan + side * plan.width, -1.0f, 1.0f)); p.seat = { s.left, s.right };
            const double hz = hertz(base + double(p.apart) + double(at(plan.pitch, 0, 0)));
            if (plan.source == HeliumSourceString) p.string.start(hz, plan.colour, plan.ring, p.random);
            if (plan.source == HeliumSourceBody) for (int k = 0; k < plan.partialCount; ++k) {
                const float *v = plan.partials + 3 * k; const double turn = double(any()) * .02 * kPi * double(loose);
                p.rings.push_back({ double(v[1]) * std::sin(turn), 0, double(v[0]), std::pow(.001, 1 / (std::max(double(v[2]), .005) * kRate)) }); p.rings.back().x = double(v[1]) * std::cos(turn); p.rings.back().y = double(v[1]) * std::sin(turn);
            }
            if (plan.source == HeliumSourceTones && plan.toneCount > 0) {
                // Two who play the same recording would sound like one in a tube, so everybody takes another one from nearby.
                int k = 0; while (k < plan.toneCount - 1 && base > double(plan.tones[k].top)) ++k;
                static constexpr int kOthers[] = { 0, 1, -1, 2, -2 }; p.tone = &plan.tones[std::clamp(k + kOthers[i % 5], 0, plan.toneCount - 1)]; p.place = i < 5 ? 0 : double(int(.013 * HELIUM_TONE_RATE) * (i / 5));
            }
        }
        std::vector<float> l(kStep), r(kStep); std::array<Biquad, 16> peaks; const auto mean = std::pow(float(count), -.5f) * plan.gain;
        for (int k = 0; k < plan.peakCount; ++k) for (size_t side = 0; side < 2; ++side) peaks[size_t(k) * 2 + side].peak(std::clamp(double(plan.peaks[k].hertz), 20.0, 20000.0), 1 / std::clamp(double(plan.peaks[k].width), .1, 4.0), std::clamp(double(plan.peaks[k].decibels), -30.0, 30.0), kRate);

        for (int64_t from = 0; from < frames; from += kStep) {
            const int64_t step = from / kStep; const int n = int(std::min<int64_t>(kStep, frames - from)); const double t = double(from) / kRate;
            std::fill(l.begin(), l.end(), 0.0f); std::fill(r.begin(), r.end(), 0.0f);
            for (auto &p : players) {
                if (p.wait > 0) { p.wait -= n; continue; }                                 // everybody has a way of their own through the design
                const int64_t mine = step - int64_t(double(p.late) * kRate) / kStep;
                p.drifting += (p.random.next() * .06f * plan.loose - p.drifting) * .004f; p.drift += (p.drifting * 4 - p.drift) * .01f;
                // Nobody blows or bows quite evenly. More breath is louder, and brighter still.
                p.breathing += (p.random.next() - p.breathing) * .02f; p.breath += (p.breathing * 5 * plan.loose - p.breath) * .02f; const float loud = p.loud * std::exp2(p.breath * .5f), keen = p.keen * std::exp2(p.breath);
                const double sway = plan.vibrato > 0 ? double(plan.vibrato) * std::min(1.0, t / std::max(double(plan.vibratoDelay), .001)) * std::sin(2 * kPi * p.sway) : 0; p.sway += double(plan.vibratoRate * p.rate) * n / kRate;
                const double pitch = base + double(p.apart + p.drift + at(plan.pitch, mine, 0)) + sway, hz = std::clamp(hertz(pitch), 4.0, 22000.0);
                Slope level, bend, narrow; level.aim(at(plan.level, mine, 1) * loud, at(plan.level, mine + 1, 1) * loud); bend.aim(at(plan.bend, mine, 0), at(plan.bend, mine + 1, 0)); narrow.aim(at(plan.narrow, mine, .5f), at(plan.narrow, mine + 1, .5f));
                if (plan.filter != HeliumFilterNone) {
                    const double cut = std::clamp(double(at(plan.cutoff, mine, 20000) * keen) * follow(note, double(plan.follow)), 20.0, 22000.0), q = .7071 * std::pow(18.0, std::clamp(double(at(plan.resonance, mine, 0)), 0.0, 1.0));
                    p.filter.tune(cut, plan.filter == HeliumFilterSteep ? .5412 : plan.filter == HeliumFilterBand || plan.filter == HeliumFilterNotch ? q * 1.5 : q, kRate); p.second.tune(cut, q * 1.3066 / .7071, kRate);
                }
                const float *table = wave ? wave->forFrequency(hz, kRate) : nullptr; const float stride = float(hz / kRate); const double bending = hz * double(plan.ratio) / kRate; std::array<std::pair<double, double>, HELIUM_DESIGN_PARTIALS> turns;
                if (plan.source == HeliumSourceBody) for (size_t k = 0; k < p.rings.size(); ++k) { const double w = 2 * kPi * hz * p.rings[k].ratio / kRate; turns[k] = w < 2.8 ? std::pair{ std::cos(w), std::sin(w) } : std::pair{ 0.0, 0.0 }; }
                const double pace = p.tone ? std::pow(2.0, (pitch - double(p.tone->pitch)) / 12) / 2 : 0; const auto looked = [&](float phase) { phase = (phase - std::floor(phase)) * Wavetable::kSize; const int i = std::min(int(phase), Wavetable::kSize - 1); return table[i] + (table[i + 1] - table[i]) * (phase - float(i)); };
                for (int i = 0; i < n; ++i) {
                    float x = 0, y = 0; bool two = false;
                    switch (plan.source) {
                        case HeliumSourceWave: case HeliumSourceSaw: case HeliumSourceSquare: case HeliumSourcePulse: {
                            const float b = bend.next(); float where = p.phase; if (b != 0) { where += b * float(std::sin(2 * kPi * p.bending)); p.bending += bending; p.bending -= std::floor(p.bending); }
                            x = looked(where); if (plan.source == HeliumSourcePulse) x = (x - looked(where + std::clamp(narrow.next(), .02f, .98f))) * .8f;
                            p.phase += stride; if (p.phase >= 1) p.phase -= std::floor(p.phase); break;
                        }
                        case HeliumSourceNoise: x = p.hiss.next(plan.colour); break;
                        case HeliumSourceString: x = p.string.next(hz); break;
                        case HeliumSourceBody: for (size_t k = 0; k < p.rings.size(); ++k) x += p.rings[k].next(turns[k].first, turns[k].second); break;
                        default: if (p.tone) {
                            const auto &tone = *p.tone; const int last = tone.loopEnd > 0 ? tone.loopEnd : tone.frames; if (p.place >= last) { if (tone.loopEnd <= 0) { p.tone = nullptr; break; } p.place -= tone.loopEnd - tone.loopStart; }
                            x = reading(tone, tone.left, p.place); two = tone.left != tone.right; y = two ? reading(tone, tone.right, p.place) : 0; p.place += pace;
                        }
                    }
                    if (two && count > 1) { x = (x + y) * .5f; two = false; }                 // a crowd sits where it is told to
                    if (plan.filter != HeliumFilterNone) {
                        const auto f = p.filter.run(x);
                        switch (plan.filter) {
                            case HeliumFilterLow: x = f.low; break;
                            case HeliumFilterSteep: x = p.second.run(f.low).low; break;
                            case HeliumFilterHigh: x = f.high; break;
                            case HeliumFilterBand: x = f.band; break;
                            default: x = x - f.band;
                        }
                        two = false;
                    }
                    const float g = level.next(); l[size_t(i)] += x * g * p.seat.left; r[size_t(i)] += (two ? y : x) * g * p.seat.right;
                }
            }
            Slope drive; drive.aim(at(plan.drive, step, 0), at(plan.drive, step + 1, 0));
            for (int i = 0; i < n; ++i) {
                const float d = drive.next(); float x = push(l[size_t(i)] * mean, d), y = push(r[size_t(i)] * mean, d);
                for (int k = 0; k < plan.peakCount; ++k) { x = peaks[size_t(k) * 2].run(x); y = peaks[size_t(k) * 2 + 1].run(y); }
                outL[from + i] += bounded(x); outR[from + i] += bounded(y);
            }
        }
    }
};

// A hall of any size: sixteen lines that feed each other, and a few walls that are close.
class Hall {
public:
    Hall(double seconds, double tone, double rate) : rate_(rate) {
        static constexpr double kMs[] = { 29.3, 33.7, 37.9, 41.1, 45.7, 49.3, 53.9, 57.1, 61.7, 65.3, 70.1, 73.9, 79.3, 83.7, 89.1, 97.3 }, kNear[] = { 7.1, 11.3, 5.3, 13.7 }; const double size = std::clamp(.55 + seconds * .16, .55, 1.35);
        for (size_t i = 0; i < 16; ++i) { frames_[i] = float(kMs[i] * size * .001 * rate); lines_.emplace_back(int(frames_[i] + 128)); gain_[i] = float(std::pow(.001, kMs[i] * size * .001 / std::max(seconds, .1))); }
        for (size_t side = 0; side < 2; ++side) for (size_t i = 0; i < 4; ++i) { hop_[side * 4 + i] = int((kNear[i] + double(side) * .83) * .001 * rate); near_.emplace_back(hop_[side * 4 + i]); }
        wait_ = int((.008 + .012 * std::min(seconds, 4.0) / 4) * rate); for (int side = 0; side < 2; ++side) { before_.emplace_back(wait_ + 8); cut_[size_t(side)].tune(110, .7, rate); }
        damp_ = float(1 - std::exp(-2 * kPi * (1800 * std::pow(6.0, std::clamp(tone, 0.0, 1.0))) / rate));
    }
    Stereo next(float l, float r) {
        std::array<float, 2> in{ l, r };
        for (size_t s = 0; s < 2; ++s) {
            before_[s].write(cut_[s].run(in[s]).high); float x = before_[s].read(wait_);
            for (size_t k = 0; k < 4; ++k) { auto &line = near_[s * 4 + k]; const float d = line.read(hop_[s * 4 + k] - 1), v = x + d * .6f; line.write(v); x = d - v * .6f; }
            in[s] = x;
        }
        if (count_++ % 32 == 0) drift_ = slow_.next(32 * .31 / rate_) * 14;
        std::array<float, 16> v; float sum = 0; for (size_t k = 0; k < 16; ++k) { low_[k] += (lines_[k].read(frames_[k] + (k % 2 ? drift_ : -drift_)) - low_[k]) * damp_; v[k] = low_[k] * gain_[k]; sum += v[k]; }
        sum *= .125f; Stereo out{0, 0};
        for (size_t k = 0; k < 16; ++k) { lines_[k].write(in[k % 2] + v[k] - sum); (k % 2 ? out.right : out.left) += k % 4 < 2 ? v[k] : -v[k]; }
        return { out.left * .42f, out.right * .42f };
    }

private:
    std::vector<Delay> lines_, near_, before_; std::array<float, 16> frames_{}, gain_{}, low_{}; std::array<int, 8> hop_{}; std::array<Filter, 2> cut_; int wait_ = 0, count_ = 0; float damp_ = 1, drift_ = 0; Sine slow_; double rate_;
};

// Down to half the rate, without what would fold back.
void halve(const std::vector<float> &in, float *out, int32_t frames) {
    constexpr int kReach = 32; static const auto taps = [] {
        std::array<float, 2 * kReach + 1> t{}; double sum = 0;
        for (int i = -kReach; i <= kReach; ++i) { const double x = i * .5 * .94, w = .42 + .5 * std::cos(kPi * i / (kReach + 1)) + .08 * std::cos(2 * kPi * i / (kReach + 1)), v = (i ? std::sin(kPi * x) / (kPi * x) : 1) * w; t[size_t(i + kReach)] = float(v); sum += v; }
        for (auto &v : t) v /= float(sum);
        return t;
    }();
    const int64_t count = int64_t(in.size());
    for (int64_t i = 0; i < frames; ++i) { float v = 0; for (int k = -kReach; k <= kReach; ++k) { const int64_t j = 2 * i + k; if (j >= 0 && j < count) v += in[size_t(j)] * taps[size_t(k + kReach)]; } out[i] = v; }
}

}  // namespace

struct HeliumDesign {
    std::vector<Layer> layers; HeliumFinish finish;

    void play(double note, int32_t frames, float *left, float *right) const {
        const FlushTiny flush; const int64_t count = 2 * int64_t(frames); std::vector<float> l(size_t(count), 0), r(size_t(count), 0);
        for (size_t k = 0; k < layers.size(); ++k) layers[k].play(note, count, 0x9E3779B9u * uint32_t(k + 1) ^ uint32_t(int(note * 8) * 7919), l.data(), r.data());
        end(l, r); halve(l, left, frames); halve(r, right, frames);
    }

private:
    void end(std::vector<float> &l, std::vector<float> &r) const {
        const auto &f = finish; Filter lowL, lowR, highL, highR; std::array<Biquad, 6> tone; const size_t count = l.size();
        for (size_t s = 0; s < 2; ++s) { tone[s].peak(75, .5, double(f.lows), kRate); tone[2 + s].peak(900, .5, double(f.mids), kRate); tone[4 + s].highShelf(4500, double(f.highs), kRate); }
        Delay wideL(int(.03 * kRate)), wideR(int(.03 * kRate)), echoL(int(2.1 * kRate)), echoR(int(2.1 * kRate)); Sine slow, slower; slower.phase = .3; Filter dull; dull.tune(3200, .6, kRate); const int back = int(std::clamp(double(f.echoTime), .02, 2.0) * kRate);
        std::unique_ptr<Hall> hall; if (f.space > 0) hall = std::make_unique<Hall>(double(f.spaceTime), double(f.spaceTone), kRate);
        float held = 0, holdL = 0, holdR = 0, turn = 0; const float quick = approach(.004, kRate), calm = approach(.14, kRate); const float levels = std::pow(2.0f, 15 - 12 * f.crush), hold = 1 + 22 * f.crush * f.crush;
        for (size_t i = 0; i < count; ++i) {
            if (i % size_t(kStep) == 0) {
                const auto step = int64_t(i) / kStep; if (f.lowpass.values) { const double hz = double(at(f.lowpass, step, 20000)); lowL.tune(hz, .8, kRate); lowR.tune(hz, .8, kRate); }
                if (f.highpass.values) { const double hz = double(at(f.highpass, step, 20)); highL.tune(hz, .8, kRate); highR.tune(hz, .8, kRate); }
            }
            float x = push(l[i], f.drive), y = push(r[i], f.drive);
            if (f.crush > 0) { turn += 1; if (turn >= hold) { turn -= hold; holdL = std::round(x * levels) / levels; holdR = std::round(y * levels) / levels; } x = holdL; y = holdR; }
            for (size_t k = 0; k < 6; k += 2) { x = tone[k].run(x); y = tone[k + 1].run(y); }
            if (f.lowpass.values) { x = lowL.run(x).low; y = lowR.run(y).low; }
            if (f.highpass.values) { x = highL.run(x).high; y = highR.run(y).high; }
            if (f.chorus > 0) {
                wideL.write(x); wideR.write(y); const float a = slow.next(.55 / kRate), b = slower.next(.37 / kRate), g = 1 / (1 + .35f * f.chorus);
                x = (x + f.chorus * .7f * wideL.read(float((.011 + .0032 * double(a)) * kRate))) * g; y = (y + f.chorus * .7f * wideR.read(float((.013 + .0036 * double(b)) * kRate))) * g;
            }
            if (f.squeeze > 0) {
                const float peak = std::max(std::abs(x), std::abs(y)); held += (peak - held) * (peak > held ? quick : calm); const float least = .5f * std::pow(.06f, f.squeeze), over = std::max(held / least, 1.0f);
                const float g = std::pow(over, -.75f) * std::pow(1 / least * .5f, .55f); x *= g; y *= g;
            }
            if (f.echo > 0) { const float a = echoL.read(back), b = echoR.read(back); echoL.write(dull.run((x + y) * .5f).low + b * .5f); echoR.write(a * .72f); x += a * f.echo * .7f; y += b * f.echo * .7f; }
            if (hall) { const Stereo w = hall->next(x, y); const float dry = 1 - .45f * f.space; x = x * dry + w.left * f.space; y = y * dry + w.right * f.space; }
            if (f.width != 1) { const float m = (x + y) * .5f, s = (x - y) * .5f * f.width; x = m + s; y = m - s; }
            l[i] = bounded(x); r[i] = bounded(y);
        }
    }
};

HeliumDesign *helium_design_create(const HeliumLayer *layers, int32_t count, const HeliumFinish *finish) {
    auto *design = new HeliumDesign{ {}, *finish };
    for (int32_t i = 0; i < std::min(count, HELIUM_DESIGN_LAYERS); ++i) design->layers.emplace_back(layers[i]);
    return design;
}
void helium_design_destroy(HeliumDesign *design) { delete design; }
void helium_design_play(const HeliumDesign *design, float pitch, int32_t frames, float *left, float *right) { design->play(double(pitch), frames, left, right); }

void helium_design_loop(float *left, float *right, int32_t first, int32_t last, int32_t *start, int32_t *end) {
    // The last stretch is compared with every earlier one. A coarse search at a quarter of the samples finds the neighbourhood.
    const int32_t cross = std::min<int32_t>(int32_t(.16 * HELIUM_TONE_RATE), (last - first) / 3), from = first + cross, to = last - std::max(cross, (last - first) / 3); int32_t best = from; double most = -2;
    const auto alike = [&](int32_t s, int32_t hop) {
        double same = 0, a = 1e-12, b = 1e-12;
        for (int32_t i = 0; i < cross; i += hop) { const double x = double(left[last - cross + i]), y = double(left[s - cross + i]), u = double(right[last - cross + i]), v = double(right[s - cross + i]); same += x * y + u * v; a += x * x + u * u; b += y * y + v * v; }
        return same / std::sqrt(a * b);
    };
    for (int32_t s = from; s < to; s += 6) { const double q = alike(s, 24); if (q > most) { most = q; best = s; } }
    const int32_t near = best; most = -2;
    for (int32_t s = std::max(from, near - 8); s < std::min(to, near + 9); ++s) { const double q = alike(s, 3); if (q > most) { most = q; best = s; } }
    const double like = std::max(most, 0.0);
    for (int32_t i = 0; i < cross; ++i) {
        const double w = double(i + 1) / cross, g = 1 / std::sqrt((1 - w) * (1 - w) + w * w + 2 * like * w * (1 - w));
        for (float *side : { left, right }) side[last - cross + i] = float((double(side[last - cross + i]) * (1 - w) + double(side[best - cross + i]) * w) * g);
    }
    *start = best; *end = last;
}
