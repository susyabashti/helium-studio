#include "HeliumDSP.h"

#include "Sound.hpp"
#include "Space.hpp"
#include "Strip.hpp"

#include <atomic>
#include <cstring>
#include <memory>
#include <unordered_map>
#include <utility>

using namespace helium;

namespace {

struct Score {
    struct Extras { std::shared_ptr<const Samples> sound; std::shared_ptr<Insert> insert; std::shared_ptr<const Bank> bank; };
    std::vector<HeliumPart> parts;               // their notes point into `notes`
    std::vector<Extras> extras;                  // what else each of them plays, or goes through
    std::vector<HeliumNote> notes;
    std::vector<HeliumPace> paces;
    Score *next = nullptr;                       // the next one waiting to be deleted
};

using Buffer = std::array<float, kBlock>;
using Bus = std::array<Buffer, HELIUM_LANE_COUNT>;
constexpr double kStart = 122.0 / 60.0, kNowhere = -1e300, kSoon = .045;

template <size_t... I> std::array<Strip, sizeof...(I)> strips(double rate, std::index_sequence<I...>) { return { ((void)I, Strip(rate))... }; }

}  // namespace

struct HeliumEngine {
    explicit HeliumEngine(double sampleRate) : rate(sampleRate), strip(strips(sampleRate, std::make_index_sequence<HELIUM_LANE_COUNT>())), echo(sampleRate), room(sampleRate), limiter(sampleRate) {
        for (auto &l : level) { l.value = l.target = 1; l.k = approach(.015, rate); }
        for (auto &l : wantLevel) l.store(1);
        volume.k = approach(.015, rate); duck.value = duck.target = 1; duckDown = approach(.004, rate); duckUp = approach(.085, rate); duck.k = duckUp;
        airL.highShelf(2200, 5.5, rate); airR.highShelf(2200, 5.5, rate); for (auto &v : leads) v.prepare(waves, rate); echo.time(.75 * rate / tempo);
        for (size_t k = 0; k < HELIUM_LANE_COUNT; ++k) noise[k].state = 0x9E3779B9u * uint32_t(2 * k + 1);
        away.k = approach(.09, rate); trim.value = trim.target = 1; trim.k = approach(.25, rate); publish(0);
    }
    ~HeliumEngine() { delete score; delete incoming.load(); sweep(); while (Score *s = lingering) { lingering = s->next; delete s; } }

    // Control thread. Scores the audio thread is done with are deleted here, because freeing memory can block.
    void sweep() { for (Score *s = retired.exchange(nullptr); s;) { Score *next = s->next; delete s; s = next; } }

    // Audio thread. `play` is read first: whatever was set before it is then visible too.
    void obey(double to) {
        const bool go = wantPlaying.load(std::memory_order_acquire);
        trim.target = wantTrim.load(std::memory_order_relaxed); if (silent.load(std::memory_order_relaxed)) trim.value = trim.target;
        if (Score *s = incoming.exchange(nullptr, std::memory_order_acq_rel)) {
            for (auto &t : tapes) if (t.now() && std::none_of(s->extras.begin(), s->extras.end(), [&](const auto &e) { return e.sound.get() == t.now(); })) t.letGo();
            if (score) { score->next = lingering; lingering = score; }
            score = s; extras.fill(nullptr); now.fill(nullptr);
        }
        if (lingering) retire();
        if (to != kNowhere) { beat = to; aim(beat); hush(); lead(); } else if (go && !playing && silent.load(std::memory_order_relaxed)) lead();
        for (size_t i = 0; i < HELIUM_LANE_COUNT; ++i) level[i].target = wantLevel[i].load(std::memory_order_relaxed);
        playing = go; volume.target = go ? wantVolume.load(std::memory_order_relaxed) : 0; away.target = wantAway.load(std::memory_order_relaxed);
    }
    // A song that made way for another one goes back to the control thread once the last of its notes has died away.
    void retire() {
        Score *left = nullptr;
        while (Score *s = lingering) {
            lingering = s->next; bool rings = false; tones.each([&](ToneNote &v) { rings |= v.owner == s; });
            if (rings) { s->next = left; left = s; continue; }
            s->next = retired.load(std::memory_order_relaxed); while (!retired.compare_exchange_weak(s->next, s, std::memory_order_release, std::memory_order_relaxed)) {}
        }
        lingering = left;
    }
    // A track that goes through an insert is played early, because it comes out late. So where the music starts, the clock
    // waits for the slowest one, or else its first notes would be lost.
    void lead() {
        begin = beat; int most = 0;
        if (score) for (const auto &p : score->parts) if (p.from <= begin && p.to > begin) most = std::max(most, int(p.ahead));
        beat -= most * tempo / rate;
    }
    void hush() {
        bursts.clear(); kicks.clear(); skins.clear(); pads.clear(); organ.clear(); bass.clear(); piano.clear(); bells.clear(); tones.clear();
        for (auto &v : leads) v.clear();
        for (auto &t : tapes) t.clear();
        for (auto &s : strip) s.clear();
        echo.clear(); room.clear(); limiter.clear(); late.fill(0); airL.clear(); airR.clear(); duckHold = 0; duck.value = duck.target = 1; trim.value = trim.target;
    }

    void burst(int at, double length, Burst::Kind kind, double hz, double q, float v, int lane, float send = 0, float pan = 0, double swell = 0) {
        auto &b = bursts.take(); b.lane = lane; b.noise = noise[size_t(lane)].another(); b.start(at, length, kind, hz, q, v, rate); b.send = send; b.pan = place(pan); if (swell > 0) b.swellFor(swell, rate);
    }
    void skin(int at, double hz, double second, double drop, double length, float v, int lane) { auto &s = skins.take(); s.lane = lane; s.start(at, hz, second, drop, length, v, rate); }

    // A kick that can be heard pushes the other tracks aside.
    void push(int at, int lane, int ahead) { if (level[size_t(lane)].target > 0 && strip[size_t(lane)].left.target + strip[size_t(lane)].right.target > 0) { duckAt = at + ahead; duckHold = int(.055 * rate); } }

    void drum(const HeliumPatch &p, const HeliumNote &n, int at, int lane, int ahead) {
        const float v = n.velocity * p.gain; const double thin = double(p.tone);
        switch (n.drum) {
            case HeliumDrumKick:
                { auto &k = kicks.take(); k.lane = lane; k.start(at, double(p.weight), double(n.velocity)); } burst(at, .014, Burst::High, 2600, 1.047, .22f * std::min(n.velocity / .8f, 1.0f), lane); push(at, lane, ahead); break;
            case HeliumDrumClap:
                burst(at, .016, Burst::Band, 1450, 1.1, .30f * v * 1.5f, lane, .30f, -.12f); burst(at + int(.011 * rate), .016, Burst::Band, 1450, 1.1, .26f * v * 1.5f, lane, .30f, .14f);
                burst(at + int(.022 * rate), .19, Burst::Band, 1450, 1.1, .40f * v * 1.5f, lane, .30f); break;
            case HeliumDrumSnare: skin(at, 186, 332, .55, .055, .30f * v, lane); burst(at, .17, Burst::High, 1900, .8, .30f * v, lane, .14f, .04f); burst(at, .05, Burst::Band, 900, .9, .22f * v, lane); break;
            case HeliumDrumHat: burst(at, .045, Burst::High, 8800 * thin, 1.2, .30f * v, lane, 0, .16f); break;
            case HeliumDrumRim: skin(at, 1720, 1130, 0, .009, .30f * v, lane); burst(at, .012, Burst::Band, 2600, 1.2, .25f * v, lane, .10f, -.10f); break;
            case HeliumDrumTom: { const double hz = 98 * std::pow(2.0, (double(n.pitch) - 45) / 12); skin(at, hz, hz * 1.52, .7, .13, .46f * v, lane); burst(at, .02, Burst::Band, 1100, .9, .12f * v, lane); break; }
            case HeliumDrumCowbell: skin(at, 562, 845, 0, .09, .16f * v, lane); skin(at, 1124, 1690, 0, .05, .06f * v, lane); break;
            case HeliumDrumCrash: burst(at, 1.5, Burst::High, 5200, .8, .24f * v, lane, .20f, -.22f); burst(at, .9, Burst::Band, 3400, 1.4, .10f * v, lane, .20f, .20f); break;
            default: burst(at, .13, Burst::High, 8200 * thin, 1.096, .20f * v * 1.5f, lane, 0, .16f);
        }
    }
    void strike(const HeliumPart &part, const Bank *bank, const HeliumNote &n, int at, int ahead) {
        const auto &p = part.patch; const double seconds = n.length / tempo, pitch = double(n.pitch); const float v = n.velocity; const int lane = part.lane;
        const auto take = [&](auto &pool) -> auto & { auto &voice = pool.take(); voice.lane = lane; return voice; };
        switch (p.voice) {
            case HeliumVoiceKit: drum(p, n, at, lane, ahead); break;
            case HeliumVoiceTambourine: burst(at, .06 + .05 * double(v), Burst::Band, 9400, 1.6, .46f * v, lane, 0, -.30f); burst(at + int(.012 * rate), .05, Burst::Band, 6400, 5, .27f * v, lane, 0, -.22f); break;
            case HeliumVoiceShaker: burst(at, .09, Burst::Band, 7200, 1.1, 1.0f * v, lane, 0, .26f, .022); break;
            case HeliumVoiceBass: take(bass).start(at, waves, pitch, seconds, v, p, rate); break;
            case HeliumVoiceSynth: take(pads).start(at, waves, pitch, seconds, v, p, rate); break;
            case HeliumVoiceOrgan: take(organ).start(at, waves, pitch, seconds, v, p, rate); burst(at, .012, Burst::Band, 2400, .8, .025f, lane); break;
            case HeliumVoicePiano: take(piano).start(at, waves, pitch, seconds, v, p, rate); burst(at, .018, Burst::Band, 1900, .8, .035f * v, lane); break;
            case HeliumVoiceBell: take(bells).start(at, pitch, seconds, v, p, rate); break;
            case HeliumVoiceLead: leads[size_t(lane)].start(at, pitch, seconds, v, p); break;
            case HeliumVoiceTones: {
                if (!bank) break;
                // Something that only happens once goes on to its end, however short the note is.
                for (const auto &t : bank->tones) if (pitch <= t.top) { auto &voice = take(tones); voice.owner = score; voice.start(at, t, pitch - double(t.pitch), std::max(seconds, double(p.ring)), v, p, rate); break; }
                break;
            }
            case HeliumVoiceToneKit: {
                if (!bank) break;
                for (const auto &t : bank->tones) if (n.drum == t.top) { auto &voice = take(tones); voice.owner = score; voice.start(at, t, 0, double(t.frames) / HELIUM_TONE_RATE, v, p, rate); break; }
                if (n.drum == HeliumDrumKick) push(at, lane, ahead);
                break;
            }
            default: break;
        }
    }
    // Set the speed and the strips to what the song says at `at`. A strip needs a moment to get there, so it sets out a little early:
    // a track that is muted from a beat on is silent there, and one that comes back has all of its first note.
    void aim(double at) {
        if (!score) return;
        for (const auto &p : score->parts) {
            const double soon = at + (kSoon * rate + p.ahead) * tempo / rate;
            if (p.from <= soon && p.to > soon) strip[size_t(p.lane)].aim(p);
        }
        double pace = tempo; for (const auto &p : score->paces) if (p.from <= at) pace = p.beatsPerSecond;
        if (pace != tempo) { tempo = pace; echo.time(.75 * rate / tempo); }
    }
    // Start every note that falls inside the next `frames`.
    void sequence(int frames) {
        aim(std::max(beat, begin));
        const double perFrame = tempo / rate; extras.fill(nullptr); now.fill(nullptr); behind.fill(0);
        if (score) for (size_t k = 0; k < score->parts.size(); ++k) {
            const auto &p = score->parts[k]; const double early = beat + p.ahead * perFrame, until = early + frames * perFrame;
            if (p.to <= early || p.from >= until || begin >= until) continue;
            extras[size_t(p.lane)] = &score->extras[k]; now[size_t(p.lane)] = &p; places[size_t(p.lane)] = early; behind[size_t(p.lane)] = p.ahead;
            // Both ends give way by the same tiny bit, so a note right between two blocks is played once and not twice.
            for (int32_t i = 0; i < p.noteCount; ++i) {
                const auto &n = p.notes[i]; const double first = p.origin + n.beat, b = std::ceil((early - first) / p.period - 1e-12) * p.period + first;
                if (b < until - 1.6e-11 && b >= std::max(p.from, begin) - 1e-9 && b < p.to - 1e-9) strike(p, score->extras[k].bank.get(), n, std::clamp(int((b - early) / perFrame), 0, frames - 1), p.ahead);
            }
        }
        beat += frames * perFrame;
    }

    // Where on its recording a lane is, and between which places it goes round, all as shares of the whole.
    struct Reel { double place = 0, back = 0, turn = 0; };
    Reel reel(size_t k) const {
        const auto &p = *now[k]; double since = places[k] - p.soundStart;                       // a block can begin a moment before its first beat
        if (p.soundPeriod > 0 && (since >= 0 || p.from < p.soundStart)) since -= std::floor(since / p.soundPeriod) * p.soundPeriod;
        return { (p.soundPassed + since) / p.soundBeats, p.soundPassed / p.soundBeats, (p.soundPassed + p.soundPeriod) / p.soundBeats };
    }

    void block(float *outL, float *outR, int frames) {
        if (playing) sequence(frames);
        Bus l{}, r{}; Buffer echoIn{}, roomIn{}, wetL{}, wetR{}, mono{};
        const auto wake = [&](int lane) { if (std::exchange(awake[size_t(lane)], int(rate)) <= 0) { strip[size_t(lane)].clear(); level[size_t(lane)].value = level[size_t(lane)].target; } };
        const auto both = [&](int lane, auto &&fill) { wake(lane); mono.fill(0); fill(mono.data()); for (size_t i = 0; i < size_t(frames); ++i) { l[size_t(lane)][i] += mono[i]; r[size_t(lane)][i] += mono[i]; } };

        kicks.each([&](Kick &v) { both(v.lane, [&](float *m) { v.render(m, frames, rate); }); });
        skins.each([&](Skin &v) { both(v.lane, [&](float *m) { v.render(m, frames); }); });
        organ.each([&](OrganKey &v) { both(v.lane, [&](float *m) { v.render(m, frames); }); });
        bass.each([&](BassNote &v) { both(v.lane, [&](float *m) { v.render(m, frames, rate); }); });
        bells.each([&](Bell &v) { both(v.lane, [&](float *m) { v.render(m, frames); }); });
        for (int k = 0; k < HELIUM_LANE_COUNT; ++k) if (leads[size_t(k)].awake()) both(k, [&](float *m) { leads[size_t(k)].render(m, frames); });
        pads.each([&](SynthPad &v) { wake(v.lane); v.render(l[size_t(v.lane)].data(), r[size_t(v.lane)].data(), frames, rate); });
        piano.each([&](PianoKey &v) { wake(v.lane); v.render(l[size_t(v.lane)].data(), r[size_t(v.lane)].data(), frames, rate); });
        tones.each([&](ToneNote &v) { wake(v.lane); v.render(l[size_t(v.lane)].data(), r[size_t(v.lane)].data(), frames); });
        bursts.each([&](Burst &b) {
            wake(b.lane); mono.fill(0); b.render(mono.data(), frames); const auto lane = size_t(b.lane); const float send = b.send * level[lane].value * strip[lane].left.value; const size_t from = lateAt + size_t(behind[lane]);
            for (size_t i = 0; i < size_t(frames); ++i) { l[lane][i] += mono[i] * b.pan.left; r[lane][i] += mono[i] * b.pan.right; late[(from + i) % kLate] += mono[i] * send; }
        });

        // A lane that nothing has played on for a second is left alone.
        for (size_t k = 0; k < HELIUM_LANE_COUNT; ++k) {
            const Samples *sound = playing && extras[k] ? extras[k]->sound.get() : nullptr;
            if (sound || !tapes[k].silent() || (extras[k] && extras[k]->insert)) wake(int(k));
            if (awake[k] <= 0) continue;
            const auto [place, back, turn] = sound ? reel(k) : Reel{}; awake[k] -= frames; tapes[k].render(sound, place, back, turn, l[k].data(), r[k].data(), frames);
            strip[k].render(l[k].data(), r[k].data(), frames); const float g = level[k].value;
            if (extras[k] && extras[k]->insert) extras[k]->insert->render(extras[k]->insert->context, l[k].data(), r[k].data(), frames, places[k], tempo, playing);
            for (size_t i = 0; i < size_t(frames); ++i) { l[k][i] *= strip[k].left.next(); r[k][i] *= strip[k].right.next(); echoIn[i] += (l[k][i] + r[k][i]) * .5f * g * strip[k].echo.next(); }
        }
        echo.render(echoIn.data(), wetL.data(), wetR.data(), roomIn.data(), frames);

        // The kick pushes the others aside for a moment, each as far as it lets itself be pushed.
        for (size_t i = 0; i < size_t(frames); ++i) {
            if (duckHold > 0) { if (duckAt > 0) --duckAt; else { duck.target = .40f; duck.k = duckDown; if (--duckHold == 0) { duck.target = 1; duck.k = duckUp; } } }
            const float d = duck.next(), under = (1 - d) / .6f; float a = wetL[i] * d, b = wetR[i] * d, s = 0;
            for (size_t k = 0; k < HELIUM_LANE_COUNT; ++k) if (awake[k] > 0) {
                const float g = level[k].next(), x = l[k][i] * g, y = r[k][i] * g, m = 1 - strip[k].pump.next() * under;
                a += x * m; b += y * m; s += (x + y) * .5f * strip[k].reverb.next();
            }
            outL[i] = a; outR[i] = b; roomIn[i] += s + std::exchange(late[lateAt], 0.0f); lateAt = (lateAt + 1) % kLate;
        }
        room.render(roomIn.data(), outL, outR, frames, .30f);
        for (int i = 0; i < frames; ++i) { const float g = .92f * trim.next(); outL[i] = airL.run(outL[i]) * g; outR[i] = airR.run(outR[i]) * g; }
        if (bare) for (int i = 0; i < frames; ++i) { outL[i] *= Limiter::rest(); outR[i] *= Limiter::rest(); } else limiter.render(outL, outR, frames);
        stepBack(outL, outR, frames);
        for (int i = 0; i < frames; ++i) { const float v = volume.next(); outL[i] *= v; outR[i] *= v; }
    }

    // Quieter, and as if heard from the next room. What is left stays out of the way of speech.
    void stepBack(float *l, float *r, int frames) {
        if (away.target == 0 && away.value < 1e-4f) { if (away.value > 0) { away.value = 0; farL.clear(); farR.clear(); } return; }
        const double hz = 19000 * std::pow(1300.0 / 19000, double(away.value)); farL.tune(hz, .6, rate); farR.tune(hz, .6, rate);
        for (int i = 0; i < frames; ++i) {
            const float a = away.next(), in = std::min(1.0f, a * 20), g = 1 - .78f * a;       // fades in while the filters fill up
            const float x = farL.run(l[i]).low, y = farR.run(r[i]).low; l[i] = (l[i] + (x - l[i]) * in) * g; r[i] = (r[i] + (y - r[i]) * in) * g;
        }
    }

    void render(float *l, float *r, int frames, uint64_t hostTime) {
        const FlushTiny flush; double to = wantBeat.load(std::memory_order_acquire); publish(hostTime);
        if (to != kNowhere && volume.value > .001f) {                                         // let go of what is playing first, or it clicks
            volume.target = 0;
            for (int at = 0; at < frames; at += kBlock) block(l + at, r + at, std::min(kBlock, frames - at));
            return;
        }
        obey(to); publish(hostTime);
        if (to != kNowhere) wantBeat.compare_exchange_strong(to, kNowhere, std::memory_order_acq_rel);     // unless there is a newer one
        if (!playing && volume.value < 1e-4f) {
            if (!silent.load(std::memory_order_relaxed)) { hush(); volume.value = 0; silent.store(true, std::memory_order_relaxed); }
            std::memset(l, 0, sizeof(float) * size_t(frames)); std::memset(r, 0, sizeof(float) * size_t(frames)); return;
        }
        silent.store(false, std::memory_order_relaxed);
        for (int at = 0; at < frames; at += kBlock) block(l + at, r + at, std::min(kBlock, frames - at));
    }

    // The clock is written by the audio thread and read by any other. A reader that catches it half written tries again.
    void publish(uint64_t hostTime) {
        const uint32_t s = version.load(std::memory_order_relaxed); version.store(s + 1, std::memory_order_relaxed); std::atomic_thread_fence(std::memory_order_release);
        clockBeat.store(std::max(beat, begin), std::memory_order_relaxed); clockTempo.store(tempo, std::memory_order_relaxed); clockHost.store(hostTime, std::memory_order_relaxed); clockPlaying.store(playing, std::memory_order_relaxed);
        version.store(s + 2, std::memory_order_release);
    }
    HeliumClock clock() const {
        for (;;) {
            const uint32_t s = version.load(std::memory_order_acquire);
            const HeliumClock c = { clockBeat.load(std::memory_order_relaxed), clockTempo.load(std::memory_order_relaxed), clockHost.load(std::memory_order_relaxed), clockPlaying.load(std::memory_order_relaxed) };
            std::atomic_thread_fence(std::memory_order_acquire);
            if (!(s & 1) && s == version.load(std::memory_order_relaxed)) return c;
        }
    }

    bool bare = false;                           // never limited, so that what two songs sound like can be added up
    const double rate; const Waves &waves = Waves::shared();
    // What the control thread asks for. Only the latest value matters, so nothing can pile up while the sound is off.
    std::atomic<Score *> incoming{nullptr}, retired{nullptr}; std::atomic<bool> wantPlaying{false}; std::atomic<double> wantBeat{kNowhere};
    std::atomic<float> wantVolume{1}, wantAway{0}, wantTrim{1}; std::array<std::atomic<float>, HELIUM_LANE_COUNT> wantLevel;
    std::atomic<uint32_t> version{0}; std::atomic<double> clockBeat{0}, clockTempo{kStart}; std::atomic<uint64_t> clockHost{0}; std::atomic<bool> clockPlaying{false}, silent{true};

    // What plays on each lane in this block, where in the song that is, and for how many more frames there may be something to hear.
    std::array<const Score::Extras *, HELIUM_LANE_COUNT> extras{}; std::array<const HeliumPart *, HELIUM_LANE_COUNT> now{}; std::array<double, HELIUM_LANE_COUNT> places{}; std::array<int, HELIUM_LANE_COUNT> awake{};
    std::array<Tape, HELIUM_LANE_COUNT> tapes;
    Score *score = nullptr, *lingering = nullptr; double beat = 0, begin = kNowhere, tempo = kStart; bool playing = false;     // it began to play at `begin`
    // What reaches the room later, because the sound it belongs to is still in an insert.
    static constexpr size_t kLate = 1 << 16; std::array<float, kLate> late{}; size_t lateAt = 0; std::array<int, HELIUM_LANE_COUNT> behind{};
    std::array<Glide, HELIUM_LANE_COUNT> level; Glide volume, duck, away, trim; Filter farL, farR; float duckDown = 0, duckUp = 0; int duckAt = 0, duckHold = 0;
    // Each track has its own, so that it sounds the same whatever else plays.
    std::array<Random, HELIUM_LANE_COUNT> noise;
    Pool<Burst, 96> bursts; Pool<Kick, 8> kicks; Pool<Skin, 24> skins; Pool<SynthPad, 64> pads; Pool<OrganKey, 40> organ; Pool<BassNote, 16> bass; Pool<PianoKey, 56> piano; Pool<Bell, 48> bells; Pool<ToneNote, 96> tones;
    std::array<Lead, HELIUM_LANE_COUNT> leads; std::array<Strip, HELIUM_LANE_COUNT> strip; Echo echo; Room room; Biquad airL, airR; Limiter limiter;
};

HeliumEngine *helium_engine_create(double sampleRate) { return new HeliumEngine(sampleRate); }
void helium_engine_destroy(HeliumEngine *engine) { delete engine; }

void helium_engine_set_song(HeliumEngine *engine, const HeliumPart *parts, int32_t partCount, const HeliumPace *paces, int32_t paceCount) {
    engine->sweep();
    auto score = std::make_unique<Score>();
    score->parts.assign(parts, parts + partCount); score->paces.assign(paces, paces + paceCount);
    size_t count = 0; for (auto &p : score->parts) { count += size_t(p.noteCount); if (!(p.period > 0)) p.period = HELIUM_LOOP_BEATS; }
    score->notes.reserve(count);                 // so the notes stay where they are while the parts point at them
    std::unordered_map<const HeliumNote *, const HeliumNote *> known;                     // parts that share their notes go on sharing them
    for (auto &p : score->parts) if (p.noteCount > 0) {
        const auto [found, isNew] = known.try_emplace(p.notes, score->notes.data() + score->notes.size());
        if (isNew) score->notes.insert(score->notes.end(), p.notes, p.notes + p.noteCount);
        p.notes = found->second;
    }
    for (auto &p : score->parts) { score->extras.push_back({ p.sound ? p.sound->samples : nullptr, p.insert ? p.insert->insert : nullptr, p.bank ? p.bank->bank : nullptr }); p.sound = nullptr; p.insert = nullptr; p.bank = nullptr; }
    delete engine->incoming.exchange(score.release(), std::memory_order_acq_rel);        // one the audio thread never picked up
}
void helium_engine_play(HeliumEngine *engine) { engine->wantPlaying.store(true, std::memory_order_release); }
void helium_engine_pause(HeliumEngine *engine) { engine->wantPlaying.store(false, std::memory_order_release); }
void helium_engine_seek(HeliumEngine *engine, double beat) { engine->wantBeat.store(beat, std::memory_order_release); }
void helium_engine_set_level(HeliumEngine *engine, int32_t lane, float level) { if (lane >= 0 && lane < HELIUM_LANE_COUNT) engine->wantLevel[size_t(lane)].store(level, std::memory_order_relaxed); }
void helium_engine_set_volume(HeliumEngine *engine, float volume) { engine->wantVolume.store(volume, std::memory_order_relaxed); }
void helium_engine_set_away(HeliumEngine *engine, float away) { engine->wantAway.store(away, std::memory_order_relaxed); }
void helium_engine_set_trim(HeliumEngine *engine, float trim) { engine->wantTrim.store(trim, std::memory_order_relaxed); }
void helium_engine_set_bare(HeliumEngine *engine) { engine->bare = true; }
HeliumClock helium_engine_clock(const HeliumEngine *engine) {
    const double to = engine->wantBeat.load(std::memory_order_acquire); HeliumClock clock = engine->clock();
    if (to != kNowhere) { clock.beat = to; clock.hostTime = 0; }                         // already there, as far as anyone can tell
    return clock;
}
bool helium_engine_is_silent(const HeliumEngine *engine) { return engine->silent.load(std::memory_order_relaxed); }
void helium_engine_render(HeliumEngine *engine, float *left, float *right, int32_t frames, uint64_t hostTime) { engine->render(left, right, frames, hostTime); }

HeliumBank *helium_bank_create(const HeliumTone *tones, int32_t count, void *context, HeliumBankRelease release) { return new HeliumBank{ std::make_shared<const Bank>(tones, count, context, release) }; }
void helium_bank_destroy(HeliumBank *bank) { delete bank; }
HeliumSound *helium_sound_create(const float *left, const float *right, int32_t frames) {
    return new HeliumSound{ std::make_shared<const Samples>(Samples{ { left, left + frames }, { right, right + frames } }) };
}
void helium_sound_destroy(HeliumSound *sound) { delete sound; }
int32_t helium_sound_length(const HeliumSound *sound) { return int32_t(sound->samples->left.size()); }
void helium_sound_read(const HeliumSound *sound, float *left, float *right) {
    std::copy(sound->samples->left.begin(), sound->samples->left.end(), left); std::copy(sound->samples->right.begin(), sound->samples->right.end(), right);
}
HeliumInsert *helium_insert_create(void *context, HeliumInsertRender render, HeliumInsertRelease release) { return new HeliumInsert{ std::make_shared<Insert>(context, render, release) }; }
void helium_insert_destroy(HeliumInsert *insert) { delete insert; }
