// Turns a recorded voice into other voices. This happens ahead of time and away from the audio thread, once for each
// recording, voice and speed.
//
// A voice is a row of puffs of air, one for each swing of the vocal cords, and each puff rings in the throat and the mouth.
// Cutting the recording into its puffs takes the two apart (the method is known as TD-PSOLA). Closer together they make a
// higher note, and played faster, each by itself, they come from a smaller throat. Repeating some of them, or leaving some
// out, changes the speed and nothing else.

#include "Sound.hpp"
#include "Voices.hpp"

using namespace helium;

namespace {

constexpr double kStep = .01;                    // seconds from one pitch to the next
constexpr float kLoudness = .15f;                // about -16 decibels, which is a voice in front of a full mix

struct Puff { double at, before, after; bool isVoiced; };        // in samples; the way from the last one, and to the next

class Recording {
public:
    explicit Recording(const HeliumTake &t) : take(t), x(t.samples, t.samples + t.count) {
        std::array<Filter, 2> low; for (auto &f : low) f.tune(80, .7, t.rate);
        for (auto &v : x) for (auto &f : low) v = f.run(v).high;                          // the room, the table, the breath
        findPuffs();
    }
    double pitch(double at) const {              // at a sample, or 0
        const int i = int(at / take.rate / kStep + .5); return i >= 0 && i < take.pitchCount ? double(take.pitches[i]) : 0;
    }
    float read(double at) const {                // between the samples, on a smooth curve
        const auto i = int64_t(std::floor(at)); if (i < 1 || i + 2 >= int64_t(x.size())) return 0;
        const float f = float(at - double(i)), a = x[size_t(i - 1)], b = x[size_t(i)], c = x[size_t(i + 1)], d = x[size_t(i + 2)];
        return b + .5f * f * (c - a + f * (2 * a - 5 * b + 4 * c - d + f * (3 * (b - c) + d - a)));
    }
    const HeliumTake &take; std::vector<float> x; std::vector<Puff> puffs;

private:
    // Each puff looks like the one before it. The next one is where the two fit best, about one swing further on.
    void findPuffs() {
        const double end = double(x.size()), still = .006 * take.rate; double at = 0; bool wasVoiced = false;
        while (at < end) {
            const double p = pitch(at);
            if (p <= 0) { add(at, still, false); at += still; wasVoiced = false; continue; }
            const double swing = take.rate / hertz(p);
            at = wasVoiced ? follow(puffs.back().at, swing) : loudest(at, swing);
            add(at, swing, true); wasVoiced = true; at += swing;
        }
    }
    void add(double at, double length, bool isVoiced) {
        const double before = puffs.empty() ? length : std::max(at - puffs.back().at, 1.0); if (!puffs.empty()) puffs.back().after = before;
        puffs.push_back({ at, before, length, isVoiced });
    }
    double loudest(double from, double swing) const {
        double best = from; float most = 0;
        for (auto i = size_t(from); i < std::min(x.size(), size_t(from + swing)); ++i) if (std::abs(x[i]) > most) { most = std::abs(x[i]); best = double(i); }
        return best;
    }
    double follow(double last, double swing) const {
        const int half = int(swing * .5), from = int(swing * .85), to = int(swing * 1.15) + 1, here = int(last);
        double best = swing; float most = -1;
        for (int way = from; way <= to; ++way) {
            if (here - half < 0 || here + way + half >= int(x.size())) break;
            float xy = 0, yy = 1e-9f;
            for (int k = -half; k < half; k += 2) { const float a = x[size_t(here + k)], b = x[size_t(here + way + k)]; xy += a * b; yy += b * b; }
            const float fit = xy / std::sqrt(yy) * (1 - .1f * float(std::abs(way - swing) / swing)); if (fit > most) { most = fit; best = way; }
        }
        return last + best;
    }
};

// Everybody sings into the same loop. What lies before its start or after its end belongs to its other side.
class Loop {
public:
    Loop(const HeliumTake &take, const HeliumArrangement &a)
        : left(size_t(std::max(1.0, std::round(a.seconds * take.rate)))), right(left.size()), rate_(take.rate), start_(a.start * double(left.size())),
          lead_(take.lead * a.seconds / take.seconds), tail_(double(take.count) / take.rate * a.seconds / take.seconds - lead_ - a.seconds), seconds_(a.seconds) {}
    // `at` is in samples from where the singer comes in.
    void add(int64_t at, float value, Stereo side) {
        const float g = gain(double(at) / rate_); if (g <= 0) return;
        const auto count = int64_t(left.size()); auto i = (at + int64_t(start_)) % count; if (i < 0) i += count;
        left[size_t(i)] += value * g * side.left; right[size_t(i)] += value * g * side.right;
    }
    std::vector<float> left, right;

private:
    // Fades in before the start, and out after the end.
    float gain(double t) const {
        if (t < 0) return lead_ > 0 ? soft(1 + t / lead_) : 0;
        if (t >= seconds_) return tail_ > 0 ? soft(1 - (t - seconds_) / tail_) : 0;
        return 1;
    }
    static float soft(double x) { const float v = float(std::clamp(x, 0.0, 1.0)); return v * v * (3 - 2 * v); }
    double rate_, start_, lead_, tail_, seconds_;
};

void sing(const Recording &voice, const HeliumSinger &singer, double stretch, Loop &loop) {
    const auto &take = voice.take; const double lead = take.lead * take.rate, late = double(singer.delay) * take.rate; const auto side = place(singer.pan);
    const bool isUntouched = !singer.pitches && singer.size == 1 && std::abs(stretch - 1) < 1e-6;
    if (isUntouched) { for (size_t i = 0; i < voice.x.size(); ++i) loop.add(int64_t(double(i) - lead + late), voice.x[i] * singer.gain, side); return; }

    const double end = double(voice.x.size()) * stretch, size = double(singer.size); size_t k = 0; bool isTurned = false; size_t last = SIZE_MAX;
    for (double to = 0; to < end && !voice.puffs.empty();) {
        const double from = to / stretch;
        while (k + 1 < voice.puffs.size() && std::abs(voice.puffs[k + 1].at - from) <= std::abs(voice.puffs[k].at - from)) ++k;
        const auto &puff = voice.puffs[k]; const int i = int(from / take.rate / kStep + .5);
        double way = puff.after; const float wanted = singer.pitches && i < take.pitchCount ? singer.pitches[i] : 0;
        if (puff.isVoiced && wanted > 0) way = take.rate / hertz(double(wanted));
        // Noise that repeats turns into a tone, unless it runs backwards every other time.
        isTurned = !puff.isVoiced && k == last ? !isTurned : false; last = k;
        // Next to each other as they were, they add up to the very recording they were cut from.
        const double middle = to - lead + late, before = isTurned ? puff.after : puff.before, after = isTurned ? puff.before : puff.after;
        const float g = singer.gain * float(std::sqrt(way / puff.after)); const auto at = int64_t(std::floor(middle)); const double rest = middle - double(at);
        for (int n = -int(before * size); n <= int(after * size) + 1; ++n) {
            const double away = (double(n) - rest) / size, w = away < 0 ? -away / before : away / after; if (w >= 1) continue;
            loop.add(at + n, voice.read(puff.at + (isTurned ? -away : away)) * g * float(.5 + .5 * std::cos(kPi * w)), side);
        }
        to += std::max(way, 16.0);
    }
}

// A vocoder: a synthesiser that speaks. The voice opens and closes twenty-four bands, and the synthesiser sounds through them.
void speak(Loop &loop, const HeliumArrangement &a, double rate) {
    struct Band { std::array<Filter, 2> in, outL, outR; float open = 0, gain = 1; };
    struct Tone { std::array<Oscillator, 3> saws; float hz = 0; Glide level; };
    const Waves &waves = Waves::shared(); Random random{0x51F15EEDu}; std::array<Band, 24> bands; std::array<Tone, 8> tones; Filter hiss; hiss.tune(4500, .7, rate);
    for (size_t b = 0; b < bands.size(); ++b) {
        const double hz = 110 * std::pow(8500.0 / 110, double(b) / double(bands.size() - 1));
        for (auto *f : { &bands[b].in, &bands[b].outL, &bands[b].outR }) for (auto &s : *f) s.tune(hz, 5.2, rate);
        bands[b].gain = float(std::pow(hz / 700, .32));                                    // a saw has less of the high tones than speech needs
    }
    for (auto &t : tones) t.level.k = approach(.012, rate);
    const float up = approach(.004, rate), down = approach(.022, rate); const size_t count = loop.left.size(); std::vector<float> left(count), right(count);
    const HeliumChord *chord = nullptr;
    for (size_t n = 0; n < 2 * count; ++n) {                                               // twice round, so that its start follows from its end
        const size_t i = n % count; const double t = double(i) / rate;
        if (!chord || t < chord->from || t >= chord->to) {
            chord = nullptr; for (int32_t c = 0; c < a.chordCount; ++c) if (a.chords[c].from <= t && t < a.chords[c].to) chord = &a.chords[c];
            for (size_t p = 0; p < tones.size(); ++p) {
                auto &tone = tones[p]; const bool isOn = chord && int32_t(p) < chord->count; tone.level.target = isOn ? 1 : 0; if (!isOn || tone.hz == chord->pitches[p]) continue;
                tone.hz = chord->pitches[p]; const double off[] = { 1, 1.0035, .9966 };
                for (size_t d = 0; d < 3; ++d) tone.saws[d].start(waves.saw, hertz(double(tone.hz)) * off[d], rate, float(p) * .19f + float(d) * .31f - std::floor(float(p) * .19f + float(d) * .31f));
            }
        }
        const float air = random.next(), x = (loop.left[i] + loop.right[i]) * .5f; float inL = air * 1.6f, inR = inL, outL = 0, outR = 0;
        if (chord && chord->count > 0) {
            inL = inR = hiss.run(air).high * .35f;                                         // for the s and the t
            for (auto &tone : tones) {
                const float g = tone.level.next(); if (g < 1e-4f || !tone.saws[0].table) continue;
                const float m = tone.saws[0].next(), l = tone.saws[1].next(), r = tone.saws[2].next(); inL += (m + l) * .5f * g; inR += (m + r) * .5f * g;
            }
        }
        for (auto &b : bands) {
            const float in = std::abs(b.in[1].run(b.in[0].run(x).band).band); b.open += (in - b.open) * (in > b.open ? up : down); const float g = b.open * b.gain;
            outL += b.outL[1].run(b.outL[0].run(inL).band).band * g; outR += b.outR[1].run(b.outR[0].run(inR).band).band * g;
        }
        if (n >= count) { left[i] = outL; right[i] = outR; }
    }
    loop.left.swap(left); loop.right.swap(right);
}

// How loud it is where it is loud, on both sides together. High tones count for more, as they do to the ear: a whisper is
// nothing else, and would come out far too loud.
float loudness(const float *left, const float *right, size_t count, double rate) {
    std::vector<float> parts; const auto size = size_t(rate * .05);
    std::array<Biquad, 2> ear; for (auto &f : ear) f.highShelf(1700, 6, rate);
    for (size_t i = 0; i + size <= count; i += size) {
        float sum = 0; for (size_t k = i; k < i + size; ++k) { const float l = ear[0].run(left[k]), r = ear[1].run(right[k]); sum += l * l + r * r; }
        parts.push_back(sum / float(2 * size));
    }
    if (parts.empty()) return 0;
    const float most = *std::max_element(parts.begin(), parts.end()); float sum = 0; int loud = 0;
    for (float p : parts) if (p > most * .01f) { sum += p; ++loud; }
    return loud ? std::sqrt(sum / float(loud)) : 0;
}

float loudness(const Loop &loop, double rate) { return loudness(loop.left.data(), loop.right.data(), loop.left.size(), rate); }

// Sits in the mix like a finished recording: always about as loud, clear, and without sudden peaks.
void finish(Loop &loop, double rate) {
    const size_t count = loop.left.size(), before = std::min(count, size_t(rate * .4)); std::array<Biquad, 2> mud, air;
    for (auto &f : mud) f.peak(260, .9, -2.5, rate); for (auto &f : air) f.highShelf(5200, 3, rate);
    // Everything comes in from the end of the loop, as it will when it plays.
    const auto round = [&](auto &&each) { for (size_t n = 0; n < count + before; ++n) each((n + count - before) % count, n >= before); };
    std::vector<float> left(count), right(count);
    round([&](size_t i, bool isHere) { const float l = air[0].run(mud[0].run(loop.left[i])), r = air[1].run(mud[1].run(loop.right[i])); if (isHere) { left[i] = l; right[i] = r; } });
    loop.left = left; loop.right = right;

    const float is = loudness(loop, rate), gain = is > 0 ? std::min(kLoudness / is, decibels(40)) : 0;
    const float up = approach(.004, rate), down = approach(.11, rate), start = 1.2f * kLoudness; float power = 0;
    round([&](size_t i, bool isHere) {
        const float l = left[i] * gain, r = right[i] * gain, now = std::max(l * l, r * r); power += (now - power) * (now > power ? up : down);
        const float peak = std::sqrt(power), g = peak > start ? std::pow(start / peak, .6f) : 1; if (isHere) { loop.left[i] = l * g; loop.right[i] = r * g; }
    });
    // The peaks of a voice were held down just now, and those of a whisper were not.
    const float now = loudness(loop, rate), trim = now > 0 ? std::min(.8f * kLoudness / now, 1.4f) : 1; for (size_t i = 0; i < count; ++i) { loop.left[i] *= trim; loop.right[i] *= trim; }
}

}  // namespace

HeliumSound *helium_sing(const HeliumTake *take, const HeliumArrangement *arrangement) {
    const Recording voice(*take); Loop loop(*take, *arrangement);
    for (int32_t i = 0; i < arrangement->singerCount; ++i) sing(voice, arrangement->singers[i], arrangement->seconds / take->seconds, loop);
    if (arrangement->chords) speak(loop, *arrangement, take->rate);
    finish(loop, take->rate);
    return new HeliumSound{ std::make_shared<const Samples>(Samples{ std::move(loop.left), std::move(loop.right) }) };
}
float helium_sound_gain(const float *left, const float *right, int32_t frames, double rate) {
    const float is = loudness(left, right, size_t(frames), rate); return is > 0 ? std::min(kLoudness / is, decibels(40)) : 1;
}
