// What music sounds like, in numbers. An agent can't listen, so this tells it what its change did, and the mix is balanced with
// it as well.

#include "HeliumDSP.h"
#include "Parts.hpp"
#include <memory>
#include <utility>

using namespace helium;

namespace {

// How loud a sound is to the ear, as broadcasters and music services measure it (ITU-R BS.1770). High tones count for a little more,
// and the very lowest for less.
class Ear {
public:
    explicit Ear(double rate) {
        const double k = std::tan(kPi * 1681.974450955533 / rate), q = .7071752369554196, high = std::pow(10, 3.999843853973347 / 20), mid = std::pow(high, .4996667741545416), a = 1 + k / q + k * k;
        shelf_ = { (high + mid * k / q + k * k) / a, 2 * (k * k - high) / a, (high - mid * k / q + k * k) / a, 2 * (k * k - 1) / a, (1 - k / q + k * k) / a };
        const double l = std::tan(kPi * 38.13547087602444 / rate), p = .5003270373238773, b = 1 + l / p + l * l;
        rumble_ = { 1, -2, 1, 2 * (l * l - 1) / b, (1 - l / p + l * l) / b };
    }
    double run(double x) { return rumble_.run(shelf_.run(x)); }

private:
    struct Stage {
        double b0 = 1, b1 = 0, b2 = 0, a1 = 0, a2 = 0, s1 = 0, s2 = 0;
        double run(double x) { const double y = b0 * x + s1; s1 = b1 * x - a1 * y + s2; s2 = b2 * x - a2 * y; return y; }
    } shelf_, rumble_;
};

// Blocks of 0.4 seconds, a new one every tenth of a second. The quiet ones between the notes don't count.
float loudness(const std::vector<double> &tenths) {
    std::vector<double> blocks;
    for (size_t i = 0; i + 4 <= tenths.size(); ++i) blocks.push_back((tenths[i] + tenths[i + 1] + tenths[i + 2] + tenths[i + 3]) / 4);
    const auto over = [&](double least) { double sum = 0; int count = 0; for (double b : blocks) if (b > least) { sum += b; ++count; } return count ? sum / count : 0; };
    const double all = over(std::pow(10, (-70 + .691) / 10)), rest = all > 0 ? over(all / 10) : 0;
    return rest > 0 ? float(-.691 + 10 * std::log10(rest)) : HELIUM_SILENCE;
}

// How well the ear hears a tone that isn't loud, as a factor for its power (the A curve of IEC 61672). A deep one has to be far
// stronger than a middle one.
double keenness(double hertz) {
    const double f = hertz * hertz, by = 148693636.0 * f * f / ((f + 424.36) * std::sqrt((f + 11599.29) * (f + 544496.41)) * (f + 148693636.0));
    return by * by * 1.5849;
}

// Two filters for each half of an octave, on one side. All bands take a step together, which is several times faster than one band
// after another.
class Bands {
public:
    explicit Bands(double rate) {
        for (size_t k = 0; k < kCount; ++k) {
            const double middle = 45 * std::pow(2, double(k) / 2); Filter f; f.tune(middle, 2.4, rate);
            a1_[k] = f.a1; a2_[k] = f.a2; a3_[k] = f.a3; k_[k] = f.k; keen_[k] = float(keenness(middle));
        }
    }
    void run(float in) {
        for (size_t k = 0; k < kCount; ++k) {
            const float v3 = in - s2_[k], v1 = a1_[k] * s1_[k] + a2_[k] * v3, v2 = s2_[k] + a2_[k] * s1_[k] + a3_[k] * v3, x = k_[k] * v1;
            s1_[k] = 2 * v1 - s1_[k]; s2_[k] = 2 * v2 - s2_[k];
            const float w3 = x - t2_[k], w1 = a1_[k] * t1_[k] + a2_[k] * w3, w2 = t2_[k] + a2_[k] * t1_[k] + a3_[k] * w3, y = k_[k] * w1;
            t1_[k] = 2 * w1 - t1_[k]; t2_[k] = 2 * w2 - t2_[k]; power_[k] += y * y;
        }
    }
    // The power on both sides since the last time.
    void take(Bands &other, float *levels, float share) { for (size_t k = 0; k < HELIUM_BANDS; ++k) levels[k] = (std::exchange(power_[k], 0.0f) + std::exchange(other.power_[k], 0.0f)) * keen_[k] * share; }

private:
    static constexpr size_t kCount = (HELIUM_BANDS + 3) / 4 * 4;                          // processors take four at a time
    using Row = std::array<float, kCount>;
    Row a1_{}, a2_{}, a3_{}, k_{}, keen_{}, s1_{}, s2_{}, t1_{}, t2_{}, power_{};
};

}  // namespace

HeliumImpression helium_listen(const float *left, const float *right, int32_t frames, double rate, float *levels) {
    Ear earL(rate), earR(rate); std::vector<double> tenths; const auto tenth = size_t(rate / 10), hit = size_t(rate / 100), moment = size_t(rate / HELIUM_MOMENTS), count = size_t(std::max(frames, 0));
    double sum = 0, all = 0, apart = 0, change = 0, stroke = 0, lastL = 0, lastR = 0; std::vector<float> strokes;
    for (size_t i = 0; i < count; ++i) {
        const double l = left[i], r = right[i], power = l * l + r * r, x = earL.run(l), y = earR.run(r);
        sum += x * x + y * y; all += power; apart += (l - r) * (l - r); stroke += power; if (i > 0) change += (l - lastL) * (l - lastL) + (r - lastR) * (r - lastR);
        lastL = l; lastR = r;
        if ((i + 1) % tenth == 0) { tenths.push_back(sum / double(tenth)); sum = 0; }
        if ((i + 1) % hit == 0) { strokes.push_back(float(stroke / double(hit))); stroke = 0; }
    }
    std::sort(strokes.begin(), strokes.end());
    const auto stroked = [&](size_t percent) { return strokes.empty() ? 0.0 : 10 * std::log10(double(strokes[strokes.size() * percent / 100]) + 1e-12); };

    if (levels) {
        const Bands ear(rate); Bands a = ear, b = ear;
        for (size_t at = 0, m = 0; m < count / moment; ++m) {
            for (const size_t end = at + moment; at < end; ++at) { a.run(left[at]); b.run(right[at]); }
            a.take(b, levels + m * HELIUM_BANDS, 1 / float(moment));
        }
    }
    return { loudness(tenths), all > 0 ? float(10 * std::log10(change / all)) : 0, float(stroked(97) - stroked(50)), all > 0 ? float(apart / (2 * all)) : 0 };
}
