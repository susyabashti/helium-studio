#include "HeliumDSP.h"

#include "Space.hpp"

#include <atomic>
#include <cstring>
#include <memory>

#if defined(__x86_64__)
#include <xmmintrin.h>
#endif

using namespace helium;

namespace {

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

struct Score {
    struct Part { int lane, voice; double from, to; size_t first, count; };
    std::vector<Part> parts;
    std::vector<HeliumNote> notes;
    Score *next = nullptr;                       // the next one waiting to be deleted
};

using Buffer = std::array<float, kBlock>;
constexpr float kSend[HELIUM_LANE_COUNT] = { .05f, 0, .22f, .16f, .12f, .28f, .34f };
constexpr double kStart = 122.0 / 60.0, kNowhere = -1e300;

}  // namespace

struct HeliumEngine {
    explicit HeliumEngine(double sampleRate) : rate(sampleRate), speaker(sampleRate), echo(sampleRate), room(sampleRate), limiter(sampleRate) {
        for (auto &l : level) { l.value = l.target = 1; l.k = approach(.015, rate); }
        for (auto &l : wantLevel) l.store(1);
        volume.k = approach(.015, rate); duck.value = duck.target = 1; duckDown = approach(.004, rate); duckUp = approach(.085, rate); duck.k = duckUp;
        airL.highShelf(2200, 5.5, rate); airR.highShelf(2200, 5.5, rate); lead.prepare(waves, rate); echo.time(.75 * rate / tempo);
        publish(0);
    }
    ~HeliumEngine() { delete score; delete incoming.load(); sweep(); }

    // Control thread. Scores the audio thread is done with are deleted here, because freeing memory can block.
    void sweep() { for (Score *s = retired.exchange(nullptr); s;) { Score *next = s->next; delete s; s = next; } }

    // Audio thread. `play` is read first: whatever was set before it is then visible too.
    void obey() {
        const bool go = wantPlaying.load(std::memory_order_acquire);
        if (Score *s = incoming.exchange(nullptr, std::memory_order_acq_rel)) {
            if (score) { score->next = retired.load(std::memory_order_relaxed); while (!retired.compare_exchange_weak(score->next, score, std::memory_order_release, std::memory_order_relaxed)) {} }
            score = s;
        }
        if (const double to = wantBeat.exchange(kNowhere, std::memory_order_acq_rel); to != kNowhere) { beat = to; hush(); }
        if (const double t = wantTempo.load(std::memory_order_relaxed); t != tempo) { tempo = t; echo.time(.75 * rate / tempo); }
        for (size_t i = 0; i < HELIUM_LANE_COUNT; ++i) level[i].target = wantLevel[i].load(std::memory_order_relaxed);
        playing = go; volume.target = go ? wantVolume.load(std::memory_order_relaxed) : 0;
    }
    void hush() {
        bursts.clear(); kicks.clear(); pads.clear(); organ.clear(); bass.clear(); piano.clear(); plucks.clear(); lead.clear();
        speaker.clear(); echo.clear(); room.clear(); limiter.clear(); duckHold = 0; duck.value = duck.target = 1;
    }

    void burst(int at, double length, Burst::Kind kind, double hz, double q, float v, int lane, float send = 0, float pan = 0) {
        auto &b = bursts.take(); b.start(at, length, kind, hz, q, v, lane, rate); b.send = send; b.pan = place(pan);
    }
    void strike(const Score::Part &p, const HeliumNote &n, int at) {
        const double seconds = n.length / tempo; const float v = n.velocity; const int lane = p.lane;
        switch (p.voice) {
            case HeliumVoiceKit:
                if (n.drum == HeliumDrumKick) {
                    kicks.take().wait = at; burst(at, .014, Burst::High, 2600, 1.047, .22f, lane); duckAt = at; duckHold = int(.055 * rate);
                } else if (n.drum == HeliumDrumClap) {
                    burst(at, .016, Burst::Band, 1450, 1.1, .30f * v * 1.5f, lane, .30f, -.12f); burst(at + int(.011 * rate), .016, Burst::Band, 1450, 1.1, .26f * v * 1.5f, lane, .30f, .14f);
                    burst(at + int(.022 * rate), .19, Burst::Band, 1450, 1.1, .40f * v * 1.5f, lane, .30f);
                } else burst(at, .13, Burst::High, 8200, 1.096, .20f * v * 1.5f, lane, 0, .16f);
                break;
            case HeliumVoiceSynth: pads.take().start(at, waves, n.pitch, seconds, rate); break;
            case HeliumVoiceOrgan: organ.take().start(at, waves, n.pitch, seconds, rate); { auto &b = bursts.take(); b.start(at, .012, Burst::Band, 2400, .8, .05f, lane, rate); b.toOrgan = true; } break;
            case HeliumVoiceBass: bass.take().start(at, waves, n.pitch, seconds, v, rate); break;
            case HeliumVoicePiano: piano.take().start(at, waves, n.pitch, seconds, v, rate); burst(at, .018, Burst::Band, 1900, .8, .035f * v, lane); break;
            case HeliumVoiceTambourine:
                burst(at, .06 + .05 * double(v), Burst::Band, 9400, 1.6, .46f * v, lane, 0, -.30f); burst(at + int(.012 * rate), .05, Burst::Band, 6400, 5, .27f * v, lane, 0, -.22f); break;
            case HeliumVoiceArpeggiator: plucks.take().start(at, n.pitch, v, rate); break;
            case HeliumVoiceLead: lead.start(at, n.pitch, seconds, v); break;
            default: break;
        }
    }
    // Start every note that falls inside the next `frames`.
    void sequence(int frames) {
        const double perFrame = tempo / rate, until = beat + frames * perFrame;
        if (score) for (const auto &p : score->parts) {
            if (p.to <= beat || p.from >= until) continue;
            for (size_t i = p.first; i < p.first + p.count; ++i) {
                const auto &n = score->notes[i]; const double b = std::ceil((beat - n.beat) / HELIUM_LOOP_BEATS - 1e-12) * HELIUM_LOOP_BEATS + n.beat;
                if (b < until && b >= p.from - 1e-9 && b < p.to - 1e-9) strike(p, n, std::clamp(int((b - beat) / perFrame), 0, frames - 1));
            }
        }
        beat = until;
    }

    void block(float *outL, float *outR, int frames) {
        if (playing) sequence(frames);
        std::array<Buffer, HELIUM_LANE_COUNT> l{}, r{}; Buffer organIn{}, echoIn{}, roomIn{}, wetL{}, wetR{}, mono{};

        kicks.each([&](Kick &k) { k.render(l[HeliumLaneDrums].data(), frames, rate); });
        r[HeliumLaneDrums] = l[HeliumLaneDrums];
        pads.each([&](SynthPad &v) { v.render(l[HeliumLaneChords].data(), r[HeliumLaneChords].data(), frames, rate); });
        organ.each([&](OrganKey &v) { v.render(organIn.data(), frames); });
        piano.each([&](PianoKey &v) { v.render(l[HeliumLanePiano].data(), r[HeliumLanePiano].data(), frames, rate); });
        const auto both = [&](int lane, auto &&fill) { mono.fill(0); fill(mono.data()); for (int i = 0; i < frames; ++i) { l[size_t(lane)][size_t(i)] += mono[size_t(i)]; r[size_t(lane)][size_t(i)] += mono[size_t(i)]; } };
        both(HeliumLaneBass, [&](float *m) { bass.each([&](BassNote &v) { v.render(m, frames, rate); }); });
        both(HeliumLaneArpeggiator, [&](float *m) { plucks.each([&](Pluck &v) { v.render(m, frames); }); });
        for (int i = 0; i < frames; ++i) echoIn[size_t(i)] += mono[size_t(i)] * .34f * level[HeliumLaneArpeggiator].value;
        both(HeliumLaneLead, [&](float *m) { lead.render(m, frames); });
        for (int i = 0; i < frames; ++i) echoIn[size_t(i)] += mono[size_t(i)] * .22f * level[HeliumLaneLead].value;
        bursts.each([&](Burst &b) {
            if (b.toOrgan) { b.render(organIn.data(), frames, noise); return; }
            mono.fill(0); b.render(mono.data(), frames, noise); const auto lane = size_t(b.lane); const float send = b.send * level[lane].value;
            for (size_t i = 0; i < size_t(frames); ++i) { l[lane][i] += mono[i] * b.pan.left; r[lane][i] += mono[i] * b.pan.right; roomIn[i] += mono[i] * send; }
        });
        speaker.render(organIn.data(), l[HeliumLaneChords].data(), r[HeliumLaneChords].data(), frames);
        echo.render(echoIn.data(), wetL.data(), wetR.data(), roomIn.data(), frames);

        // Everything but the drums and the tambourine breathes with the kick.
        for (size_t i = 0; i < size_t(frames); ++i) {
            if (duckHold > 0) { if (duckAt > 0) --duckAt; else { duck.target = .40f; duck.k = duckDown; if (--duckHold == 0) { duck.target = 1; duck.k = duckUp; } } }
            const float d = duck.next(); float a = wetL[i] * d, b = wetR[i] * d, s = 0;
            for (size_t k = 0; k < HELIUM_LANE_COUNT; ++k) {
                const float g = level[k].next(), x = l[k][i] * g, y = r[k][i] * g, m = k == HeliumLaneDrums || k == HeliumLaneTambourine ? 1 : d;
                a += x * m; b += y * m; s += (x + y) * .5f * kSend[k];
            }
            outL[i] = a; outR[i] = b; roomIn[i] += s;
        }
        room.render(roomIn.data(), outL, outR, frames, .30f);
        for (int i = 0; i < frames; ++i) { outL[i] = airL.run(outL[i]) * .92f; outR[i] = airR.run(outR[i]) * .92f; }
        limiter.render(outL, outR, frames);
        for (int i = 0; i < frames; ++i) { const float v = volume.next(); outL[i] *= v; outR[i] *= v; }
    }

    void render(float *l, float *r, int frames, uint64_t hostTime) {
        const FlushTiny flush; obey(); publish(hostTime);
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
        clockBeat.store(beat, std::memory_order_relaxed); clockTempo.store(tempo, std::memory_order_relaxed); clockHost.store(hostTime, std::memory_order_relaxed); clockPlaying.store(playing, std::memory_order_relaxed);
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

    const double rate; const Waves waves;
    // What the control thread asks for. Only the latest value matters, so nothing can pile up while the sound is off.
    std::atomic<Score *> incoming{nullptr}, retired{nullptr}; std::atomic<bool> wantPlaying{false}; std::atomic<double> wantBeat{kNowhere}, wantTempo{kStart};
    std::atomic<float> wantVolume{1}; std::array<std::atomic<float>, HELIUM_LANE_COUNT> wantLevel;
    std::atomic<uint32_t> version{0}; std::atomic<double> clockBeat{0}, clockTempo{kStart}; std::atomic<uint64_t> clockHost{0}; std::atomic<bool> clockPlaying{false}, silent{true};

    Score *score = nullptr; double beat = 0, tempo = kStart; bool playing = false;
    std::array<Glide, HELIUM_LANE_COUNT> level; Glide volume, duck; float duckDown = 0, duckUp = 0; int duckAt = 0, duckHold = 0;
    Random noise{0x9E3779B9u};
    Pool<Burst, 48> bursts; Pool<Kick, 4> kicks; Pool<SynthPad, 12> pads; Pool<OrganKey, 12> organ; Pool<BassNote, 6> bass; Pool<PianoKey, 20> piano; Pool<Pluck, 10> plucks; Lead lead;
    TurningSpeaker speaker; Echo echo; Room room; Biquad airL, airR; Limiter limiter;
};

HeliumEngine *helium_engine_create(double sampleRate) { return new HeliumEngine(sampleRate); }
void helium_engine_destroy(HeliumEngine *engine) { delete engine; }

void helium_engine_set_parts(HeliumEngine *engine, const HeliumPart *parts, int32_t count) {
    engine->sweep();
    auto score = std::make_unique<Score>();
    for (int32_t i = 0; i < count; ++i) {
        const auto &p = parts[i];
        score->parts.push_back({ p.lane, p.voice, p.from, p.to, score->notes.size(), size_t(p.noteCount) });
        score->notes.insert(score->notes.end(), p.notes, p.notes + p.noteCount);
    }
    delete engine->incoming.exchange(score.release(), std::memory_order_acq_rel);        // one the audio thread never picked up
}
void helium_engine_play(HeliumEngine *engine) { engine->wantPlaying.store(true, std::memory_order_release); }
void helium_engine_pause(HeliumEngine *engine) { engine->wantPlaying.store(false, std::memory_order_release); }
void helium_engine_seek(HeliumEngine *engine, double beat) { engine->wantBeat.store(beat, std::memory_order_release); }
void helium_engine_set_tempo(HeliumEngine *engine, double beatsPerMinute) { engine->wantTempo.store(std::clamp(beatsPerMinute, 40.0, 240.0) / 60, std::memory_order_relaxed); }
void helium_engine_set_level(HeliumEngine *engine, int32_t lane, float level) { if (lane >= 0 && lane < HELIUM_LANE_COUNT) engine->wantLevel[size_t(lane)].store(level, std::memory_order_relaxed); }
void helium_engine_set_volume(HeliumEngine *engine, float volume) { engine->wantVolume.store(volume, std::memory_order_relaxed); }
HeliumClock helium_engine_clock(const HeliumEngine *engine) { return engine->clock(); }
bool helium_engine_is_silent(const HeliumEngine *engine) { return engine->silent.load(std::memory_order_relaxed); }
void helium_engine_render(HeliumEngine *engine, float *left, float *right, int32_t frames, uint64_t hostTime) { engine->render(left, right, frames, hostTime); }
