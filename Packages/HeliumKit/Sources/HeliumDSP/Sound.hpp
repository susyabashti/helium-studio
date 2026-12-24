// Recordings and inserts, as they are handed to the audio thread. A song holds on to the ones it plays, and gives them up
// on the control thread.

#pragma once

#include "HeliumDSP.h"
#include "Parts.hpp"

#include <memory>

namespace helium {

struct Samples { std::vector<float> left, right; };

struct Insert {
    void *context; HeliumInsertRender render; HeliumInsertRelease release;
    Insert(void *c, HeliumInsertRender run, HeliumInsertRelease end) : context(c), render(run), release(end) {}
    Insert(const Insert &) = delete;
    ~Insert() { release(context); }
};

// Plays a recording in step with the loop: where to read follows from the beat. When it has to jump, or another recording
// takes its place, the old sound fades out while the new one fades in.
class Tape {
public:
    void render(const Samples *wanted, double place, float *l, float *r, int frames) {
        const int64_t count = wanted ? int64_t(wanted->left.size()) : 0, at = count ? int64_t(place * double(count) + .5) % count : 0;
        if (wanted != now_ || (now_ && away(at, count) > 2)) { letGo(); now_ = wanted; at_ = at; rise_ = 0; }
        for (int i = 0; i < frames && now_; ++i) {
            const float g = rise_ < kFade ? ramp(rise_++) : 1; l[i] += now_->left[size_t(at_)] * g; r[i] += now_->right[size_t(at_)] * g;
            if (++at_ == count) at_ = 0;
        }
        for (int i = 0; i < frames && fall_ < kFade; ++i, ++fall_) { l[i] += oldL_[size_t(fall_)]; r[i] += oldR_[size_t(fall_)]; }
    }
    // The recording may be gone after this. What is left of it to hear is kept here.
    void letGo() {
        if (!now_) return;
        for (int i = 0; i < kFade; ++i) {
            const size_t from = size_t((at_ + i) % int64_t(now_->left.size())), to = size_t(i); const float g = (rise_ < kFade ? ramp(rise_) : 1) * (1 - ramp(i));
            const bool rest = fall_ + i < kFade;
            oldL_[to] = now_->left[from] * g + (rest ? oldL_[size_t(fall_ + i)] : 0); oldR_[to] = now_->right[from] * g + (rest ? oldR_[size_t(fall_ + i)] : 0);
        }
        fall_ = 0; now_ = nullptr;
    }
    const Samples *now() const { return now_; }
    void clear() { now_ = nullptr; fall_ = kFade; }

private:
    static constexpr int kFade = 256;
    static float ramp(int i) { const float x = float(i) / float(kFade); return x * x * (3 - 2 * x); }
    int64_t away(int64_t at, int64_t count) const { const int64_t d = std::abs(at - at_); return std::min(d, count - d); }
    const Samples *now_ = nullptr; int64_t at_ = 0; int rise_ = 0, fall_ = kFade; std::array<float, kFade> oldL_{}, oldR_{};
};

}  // namespace helium

struct HeliumSound { std::shared_ptr<const helium::Samples> samples; };
struct HeliumInsert { std::shared_ptr<helium::Insert> insert; };
