// Recordings and inserts, as they are handed to the audio thread. A song holds on to the ones it plays, and gives them up
// on the control thread.

#pragma once

#include "HeliumDSP.h"
#include "Parts.hpp"

#include <memory>

namespace helium {

struct Samples { std::vector<float> left, right; };

struct Bank {
    std::vector<HeliumTone> tones; void *context; HeliumBankRelease release;
    Bank(const HeliumTone *first, int32_t count, void *c, HeliumBankRelease end) : tones(first, first + count), context(c), release(end) {}
    Bank(const Bank &) = delete;
    ~Bank() { release(context); }
};

struct Insert {
    void *context; HeliumInsertRender render; HeliumInsertRelease release;
    Insert(void *c, HeliumInsertRender run, HeliumInsertRelease end) : context(c), render(run), release(end) {}
    Insert(const Insert &) = delete;
    ~Insert() { release(context); }
};

// Plays a recording in step with the song: where to read follows from the beat. When it has to jump, or another recording
// takes its place, the old sound fades out while the new one fades in.
class Tape {
public:
    // `place` is how much of the recording is over: from 0 to 1, or else there is nothing to hear right now. When it gets to
    // `turn` it goes on from `back`. It never does if those are the same.
    void render(const Samples *wanted, double place, double back, double turn, float *l, float *r, int frames) {
        const double count = wanted ? double(wanted->left.size()) : 0; const auto frame = [&](double share) { return int64_t(std::floor(share * count + .5)); };
        const int64_t first = frame(back), last = frame(turn); int64_t at = frame(place); if (last > first && at >= last) at -= last - first;
        if (wanted != now_ || (now_ && away(at) > 2)) { letGo(); start(wanted, at); }
        first_ = first; last_ = last;
        for (int i = 0; i < frames; ++i) {
            if (last_ > first_ && at_ >= last_) { const Samples *same = now_; const int64_t next = at_ - last_ + first_; letGo(true); start(same, next); }
            if (now_ && at_ >= 0 && at_ < size()) { const float g = rise_ < kRise ? ramp(rise_++, kRise) : 1; l[i] += now_->left[size_t(at_)] * g; r[i] += now_->right[size_t(at_)] * g; }
            if (fall_ < kFade) { l[i] += oldL_[size_t(fall_)]; r[i] += oldR_[size_t(fall_)]; ++fall_; }
            ++at_;
        }
    }
    // The recording may be gone after this. What is left of it to hear is kept here: how it would have gone on, or what
    // comes after the place where it turns.
    void letGo(bool turns = false) {
        if (!now_) return;
        for (int i = 0; i < kFade; ++i) {
            int64_t from = at_ + i; if (!turns && last_ > first_ && from >= last_) from -= last_ - first_;
            const bool heard = from >= 0 && from < size(), rest = fall_ + i < kFade; const size_t to = size_t(i); const float g = heard ? (rise_ < kRise ? ramp(rise_, kRise) : 1) * (1 - ramp(i, kFade)) : 0;
            oldL_[to] = (heard ? now_->left[size_t(from)] * g : 0) + (rest ? oldL_[size_t(fall_ + i)] : 0); oldR_[to] = (heard ? now_->right[size_t(from)] * g : 0) + (rest ? oldR_[size_t(fall_ + i)] : 0);
        }
        fall_ = 0; now_ = nullptr;
    }
    const Samples *now() const { return now_; }
    bool silent() const { return !now_ && fall_ >= kFade; }
    void clear() { now_ = nullptr; fall_ = kFade; first_ = last_ = 0; }

private:
    static constexpr int kFade = 256, kRise = 64;                              // up is quicker than down, so a drum right after a jump keeps its edge
    static float ramp(int i, int of) { const float x = float(i) / float(of); return x * x * (3 - 2 * x); }
    // Its first frame is a good place to begin. Any other needs a little help.
    void start(const Samples *next, int64_t at) { now_ = next; at_ = at; rise_ = now_ && at > 0 && at < size() ? 0 : kRise; }
    int64_t size() const { return int64_t(now_->left.size()); }
    int64_t away(int64_t at) const { const int64_t d = std::abs(at - at_); return last_ > first_ ? std::min(d, std::abs(last_ - first_ - d)) : d; }
    const Samples *now_ = nullptr; int64_t at_ = 0, first_ = 0, last_ = 0; int rise_ = 0, fall_ = kFade; std::array<float, kFade> oldL_{}, oldR_{};
};

}  // namespace helium

struct HeliumBank { std::shared_ptr<const helium::Bank> bank; };
struct HeliumSound { std::shared_ptr<const helium::Samples> samples; };
struct HeliumInsert { std::shared_ptr<helium::Insert> insert; };
