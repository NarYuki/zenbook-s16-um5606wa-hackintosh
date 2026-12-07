// Speaker rendering DSP: protection-aware tuning for small laptop drivers.
//
// Chain per frame:
//   pre-gain -> HPF -> EQ -> loudness shelf -> stereo width -> + virtual bass
//   -> excursion limiter (low band only, lookahead) -> thermal gain -> peak limiter (lookahead)
//
// prepare() allocates; everything else is allocation-free and safe on the audio thread.
#pragma once
#include <cmath>
#include <cstdint>
#include <cstring>
#include <vector>
#include <algorithm>
#include "../common/SharedState.h"

namespace ba {

constexpr double kPi = 3.14159265358979323846;

inline float DbToLin(float db) { return std::pow(10.0f, db / 20.0f); }
inline float LinToDb(float lin) { return 20.0f * std::log10(std::max(lin, 1e-9f)); }

// Internal-only filter type (not selectable from the ini).
constexpr int kAllpass = 100;

struct BiquadCoef {
    double b0 = 1, b1 = 0, b2 = 0, a1 = 0, a2 = 0;
};

// RBJ cookbook designs.
inline BiquadCoef Design(int type, double fs, double f0, double gainDb, double q)
{
    BiquadCoef c;
    if (type == FT_NONE || f0 <= 0 || f0 >= fs * 0.49 || q <= 0) return c;
    const double A = std::pow(10.0, gainDb / 40.0);
    const double w0 = 2 * kPi * f0 / fs;
    const double cw = std::cos(w0), sw = std::sin(w0);
    const double alpha = sw / (2 * q);
    double b0, b1, b2, a0, a1, a2;
    switch (type) {
    case FT_PEAK:
        b0 = 1 + alpha * A; b1 = -2 * cw; b2 = 1 - alpha * A;
        a0 = 1 + alpha / A; a1 = -2 * cw; a2 = 1 - alpha / A;
        break;
    case FT_LOWSHELF: {
        const double s = 2 * std::sqrt(A) * alpha;
        b0 = A * ((A + 1) - (A - 1) * cw + s);
        b1 = 2 * A * ((A - 1) - (A + 1) * cw);
        b2 = A * ((A + 1) - (A - 1) * cw - s);
        a0 = (A + 1) + (A - 1) * cw + s;
        a1 = -2 * ((A - 1) + (A + 1) * cw);
        a2 = (A + 1) + (A - 1) * cw - s;
        break;
    }
    case FT_HIGHSHELF: {
        const double s = 2 * std::sqrt(A) * alpha;
        b0 = A * ((A + 1) + (A - 1) * cw + s);
        b1 = -2 * A * ((A - 1) + (A + 1) * cw);
        b2 = A * ((A + 1) + (A - 1) * cw - s);
        a0 = (A + 1) - (A - 1) * cw + s;
        a1 = 2 * ((A - 1) - (A + 1) * cw);
        a2 = (A + 1) - (A - 1) * cw - s;
        break;
    }
    case FT_LOWPASS:
        b0 = (1 - cw) / 2; b1 = 1 - cw; b2 = (1 - cw) / 2;
        a0 = 1 + alpha; a1 = -2 * cw; a2 = 1 - alpha;
        break;
    case FT_HIGHPASS:
        b0 = (1 + cw) / 2; b1 = -(1 + cw); b2 = (1 + cw) / 2;
        a0 = 1 + alpha; a1 = -2 * cw; a2 = 1 - alpha;
        break;
    case kAllpass:
        b0 = 1 - alpha; b1 = -2 * cw; b2 = 1 + alpha;
        a0 = 1 + alpha; a1 = -2 * cw; a2 = 1 - alpha;
        break;
    default:
        return c;
    }
    c.b0 = b0 / a0; c.b1 = b1 / a0; c.b2 = b2 / a0;
    c.a1 = a1 / a0; c.a2 = a2 / a0;
    return c;
}

// Transposed direct form II with double state (low-frequency filters at 48 kHz need it).
struct Biquad {
    BiquadCoef c;
    double s1 = 0, s2 = 0;
    inline float Process(float x)
    {
        const double y = c.b0 * x + s1;
        s1 = c.b1 * x - c.a1 * y + s2;
        s2 = c.b2 * x - c.a2 * y;
        return (float)y;
    }
    void Reset() { s1 = s2 = 0; }
};

// Bass the drivers cannot play is re-created as its 2nd/3rd harmonics, which the ear
// hears as the missing fundamental. Chebyshev T2/T3 on the envelope-normalised band give
// clean harmonics for tones without level-dependent distortion.
struct VirtualBass {
    Biquad inLp1, inLp2, inHp, outHp1, outHp2, outLp;
    float env = 0, rel = 0;

    void Design(double fs, float fc)
    {
        inLp1.c = inLp2.c = ba::Design(FT_LOWPASS, fs, fc, 0, 0.7071);
        inHp.c = ba::Design(FT_HIGHPASS, fs, std::max(25.0f, fc * 0.2f), 0, 0.7071);
        outHp1.c = outHp2.c = ba::Design(FT_HIGHPASS, fs, fc, 0, 0.7071);
        outLp.c = ba::Design(FT_LOWPASS, fs, std::min(fc * 4.5, fs * 0.45), 0, 0.7071);
        rel = (float)(1 - std::exp(-1.0 / (0.05 * fs)));
    }
    inline float Process(float x)
    {
        const float b = inHp.Process(inLp2.Process(inLp1.Process(x)));
        const float a = std::fabs(b);
        // Instant attack keeps |b| <= env, so n never needs clamping (clamping is a hard clip).
        env = a > env ? a : env + rel * (a - env);
        const float e = env + 1e-9f;
        const float n = std::min(std::max(b / e, -1.0f), 1.0f);
        // Harmonics 2-5 (Chebyshev T2..T5). A 45 Hz sub only becomes audible on these drivers
        // through its 3rd-5th harmonics (135-225 Hz), so the higher orders carry the weight.
        // 0.5 overall: the harmonics support the note; louder reads as buzz.
        const float n2 = n * n;
        const float t2 = 2 * n2 - 1;
        const float t3 = (4 * n2 - 3) * n;
        const float t4 = 8 * n2 * n2 - 8 * n2 + 1;
        const float t5 = (16 * n2 * n2 - 20 * n2 + 5) * n;
        const float h = 0.5f * e * (0.30f * t2 + 0.30f * t3 + 0.22f * t4 + 0.18f * t5);
        return outLp.Process(outHp2.Process(outHp1.Process(h)));
    }
    void Reset()
    {
        inLp1.Reset(); inLp2.Reset(); inHp.Reset(); outHp1.Reset(); outHp2.Reset(); outLp.Reset();
        env = 0;
    }
};

// Adds "air": envelope-normalised Chebyshev harmonics of the treble band, like VirtualBass
// but upwards, so the amount does not depend on playback level.
struct Exciter {
    Biquad in1, in2, out;
    float env = 0, rel = 0;

    void Design(double fs, float fc)
    {
        in1.c = in2.c = ba::Design(FT_HIGHPASS, fs, fc, 0, 0.7071);
        out.c = ba::Design(FT_HIGHPASS, fs, std::min(fc * 1.5, fs * 0.45), 0, 0.7071);
        rel = (float)(1 - std::exp(-1.0 / (0.02 * fs)));
    }
    inline float Process(float x)
    {
        const float h = in2.Process(in1.Process(x));
        const float a = std::fabs(h);
        // Instant attack keeps |b| <= env, so n never needs clamping (clamping is a hard clip).
        env = a > env ? a : env + rel * (a - env);
        const float e = env + 1e-9f;
        const float n = std::min(std::max(h / e, -1.0f), 1.0f);
        return out.Process(e * (0.5f * (2 * n * n - 1) + 0.5f * (4 * n * n * n - 3 * n)));
    }
    void Reset() { in1.Reset(); in2.Reset(); out.Reset(); env = 0; }
};

// Three-band compressor (LR4 split, stereo-linked RMS detection). Compresses each band
// above -24 dBFS and adds make-up gain, so quiet detail comes up and the bands sit closer
// together: the dense, "finished" sound of commercial speaker tunings.
class Density {
public:
    static constexpr int kMaxCh = 8;
    static constexpr int kBands = 3;
    static constexpr int kGainInterval = 16; // samples between gain-curve evaluations

    void Design(double fs, float lowHz, float highHz, float amount)
    {
        const BiquadCoef l1 = ba::Design(FT_LOWPASS, fs, lowHz, 0, 0.7071);
        const BiquadCoef h1 = ba::Design(FT_HIGHPASS, fs, lowHz, 0, 0.7071);
        const BiquadCoef l2 = ba::Design(FT_LOWPASS, fs, highHz, 0, 0.7071);
        const BiquadCoef h2 = ba::Design(FT_HIGHPASS, fs, highHz, 0, 0.7071);
        const BiquadCoef ap = ba::Design(kAllpass, fs, highHz, 0, 0.7071);
        for (int c = 0; c < kMaxCh; ++c) {
            m_lp1[c][0].c = m_lp1[c][1].c = l1;
            m_hp1[c][0].c = m_hp1[c][1].c = h1;
            m_lp2[c][0].c = m_lp2[c][1].c = l2;
            m_hp2[c][0].c = m_hp2[c][1].c = h2;
            m_apLow[c].c = ap; // keeps the low band in phase with mid+high after the second split
        }
        // Detector time constants scale with the band: an attack shorter than a few periods
        // makes the gain follow the waveform itself, which is distortion, not compression.
        static const double kAtt[kBands] = { 0.040, 0.015, 0.008 };
        static const double kRel[kBands] = { 0.250, 0.150, 0.100 };
        for (int b = 0; b < kBands; ++b) {
            m_att[b] = (float)(1 - std::exp(-1.0 / (kAtt[b] * fs)));
            m_rel[b] = (float)(1 - std::exp(-1.0 / (kRel[b] * fs)));
        }
        m_smooth = (float)(1 - std::exp(-1.0 / (0.005 * fs)));
        m_amount = amount;
        m_slope = 1.0f - 1.0f / (1.0f + 1.5f * amount); // ratio 1:1 .. 2.5:1
        m_makeupDb = 6.0f * amount;
    }

    void Reset()
    {
        for (int c = 0; c < kMaxCh; ++c) {
            for (int i = 0; i < 2; ++i) { m_lp1[c][i].Reset(); m_hp1[c][i].Reset(); m_lp2[c][i].Reset(); m_hp2[c][i].Reset(); }
            m_apLow[c].Reset();
        }
        for (int b = 0; b < kBands; ++b) { m_ms[b] = 0; m_gain[b] = m_target[b] = 1; }
        m_count = 0;
    }

    bool Active() const { return m_amount > 1e-3f; }

    // y: one frame, ch channels, processed in place.
    inline void Process(float* y, int ch)
    {
        float band[kBands][kMaxCh];
        float sq[kBands] = { 0, 0, 0 };
        for (int c = 0; c < ch; ++c) {
            const float lo = m_apLow[c].Process(m_lp1[c][1].Process(m_lp1[c][0].Process(y[c])));
            const float rest = m_hp1[c][1].Process(m_hp1[c][0].Process(y[c]));
            const float mid = m_lp2[c][1].Process(m_lp2[c][0].Process(rest));
            const float hi = m_hp2[c][1].Process(m_hp2[c][0].Process(rest));
            band[0][c] = lo; band[1][c] = mid; band[2][c] = hi;
            sq[0] += lo * lo;
            sq[1] += mid * mid;
            sq[2] += hi * hi;
        }
        const float invCh = 1.0f / (float)ch;
        for (int b = 0; b < kBands; ++b) {
            const float e = sq[b] * invCh;
            m_ms[b] += (e > m_ms[b] ? m_att[b] : m_rel[b]) * (e - m_ms[b]);
        }
        if (++m_count >= kGainInterval) {
            m_count = 0;
            for (int b = 0; b < kBands; ++b) {
                // RMS of a sine is peak/sqrt2; +3 dB reads the level as the sine's peak.
                const float lvl = 10.0f * std::log10(m_ms[b] + 1e-12f) + 3.0f;
                const float over = std::max(0.0f, lvl - kThresholdDb);
                m_target[b] = DbToLin(m_makeupDb - over * m_slope);
            }
        }
        for (int b = 0; b < kBands; ++b) m_gain[b] += (m_target[b] - m_gain[b]) * m_smooth;
        for (int c = 0; c < ch; ++c)
            y[c] = band[0][c] * m_gain[0] + band[1][c] * m_gain[1] + band[2][c] * m_gain[2];
    }

    float GainDb(int b) const { return LinToDb(m_gain[b]); }

private:
    static constexpr float kThresholdDb = -24.0f;
    Biquad m_lp1[kMaxCh][2], m_hp1[kMaxCh][2], m_lp2[kMaxCh][2], m_hp2[kMaxCh][2], m_apLow[kMaxCh];
    float m_ms[kBands] = { 0, 0, 0 };
    float m_gain[kBands] = { 1, 1, 1 }, m_target[kBands] = { 1, 1, 1 };
    float m_att[kBands] = {}, m_rel[kBands] = {}, m_smooth = 0;
    float m_amount = 0, m_slope = 0, m_makeupDb = 0;
    int m_count = 0;
};

// Adaptive tonal balance. Tracks the long-term spectrum of what is playing in seven bands,
// compares it with the balance of a typical well-mixed master and nudges each band toward
// it with peaking filters. Two fast extras ride on top: a de-harsh cut when 4-7 kHz jumps
// above its own long-term level, and a centre (mid-signal) presence lift when a dense, wide
// mix buries the vocal. The static EQ stays the speaker correction; this follows the song.
class AutoTone {
public:
    static constexpr int kMaxCh = 8;
    static constexpr int kBands = 7;
    static constexpr int kUpdate = 32; // samples between coefficient updates

    void Prepare(double fs)
    {
        m_fs = fs;
        // 4th-order band-pass (two cascaded sections) so loud neighbours do not leak in.
        for (int b = 0; b < kBands; ++b) m_an[b][0].c = m_an[b][1].c = BandPass(fs, kFreq[b], 1.4);
        m_anMid.c = m_anSide.c = BandPass(fs, kVocalHz, 1.2);
        m_slowA = (float)(1 - std::exp(-1.0 / (4.0 * fs)));
        m_fastAtt = (float)(1 - std::exp(-1.0 / (0.01 * fs)));
        m_fastRel = (float)(1 - std::exp(-1.0 / (0.08 * fs)));
        m_gainA = (float)(1 - std::exp(-(double)kUpdate / (0.3 * fs)));
        Reset();
    }

    void SetAmounts(float autoEq, float maxDb, float deHarsh, float vocal)
    {
        m_amount = autoEq;
        m_maxDb = maxDb;
        m_deHarsh = deHarsh;
        m_vocal = vocal;
    }

    bool Active() const { return m_amount > 1e-3f || m_deHarsh > 1e-3f || m_vocal > 1e-3f; }

    void Reset()
    {
        for (int b = 0; b < kBands; ++b) {
            m_an[b][0].Reset();
            m_an[b][1].Reset();
            m_slow[b] = DbToPow(kTargetDb[b] - 30.0f); // start "balanced" so nothing jumps at stream start
            m_fast[b] = m_slow[b];
            m_gainDb[b] = 0;
            m_harshGainDb[b] = 0;
            for (int c = 0; c < kMaxCh; ++c) m_eq[c][b].Reset();
        }
        m_anMid.Reset(); m_anSide.Reset();
        m_midE = m_sideE = 1e-6f;
        m_vocalDb = 0;
        m_vocalEq.Reset();
        m_count = 0;
        UpdateCoefs();
    }

    // analysisIn: the frame before any tuning (what the song itself sounds like).
    // y: the frame to correct, in place.
    inline void Process(const float* analysisIn, float* y, int ch)
    {
        // analysis on the mono sum
        float mono = 0;
        for (int c = 0; c < ch; ++c) mono += analysisIn[c];
        mono /= (float)ch;
        for (int b = 0; b < kBands; ++b) {
            const float v = m_an[b][1].Process(m_an[b][0].Process(mono));
            const float e = v * v;
            m_slow[b] += m_slowA * (e - m_slow[b]);
            m_fast[b] += (e > m_fast[b] ? m_fastAtt : m_fastRel) * (e - m_fast[b]);
        }
        if (ch >= 2) {
            const float mv = m_anMid.Process(0.5f * (analysisIn[0] + analysisIn[1]));
            const float sv = m_anSide.Process(0.5f * (analysisIn[0] - analysisIn[1]));
            m_midE += m_slowA * 4.0f * (mv * mv - m_midE);
            m_sideE += m_slowA * 4.0f * (sv * sv - m_sideE);
        }

        if (++m_count >= kUpdate) {
            m_count = 0;
            ComputeTargets();
            UpdateCoefs();
        }

        for (int c = 0; c < ch; ++c) {
            float v = y[c];
            for (int b = 0; b < kBands; ++b) v = m_eq[c][b].Process(v);
            y[c] = v;
        }
        if (ch >= 2 && m_vocal > 1e-3f) {
            // Filter only the mid signal: L,R += (EQ(M) - M).
            const float m = 0.5f * (y[0] + y[1]);
            const float d = m_vocalEq.Process(m) - m;
            y[0] += d;
            y[1] += d;
        }
    }

    float BandGainDb(int b) const { return m_gainDb[b]; }
    float VocalDb() const { return m_vocalDb; }
    float DeHarshDb() const { return m_harshDb; }

private:
    static inline float DbToPow(float db) { return std::pow(10.0f, db / 10.0f); }
    static inline float PowToDb(float p) { return 10.0f * std::log10(std::max(p, 1e-14f)); }

    static BiquadCoef BandPass(double fs, double f0, double q)
    {
        // constant 0 dB peak gain band-pass (RBJ)
        BiquadCoef c;
        const double w0 = 2 * kPi * f0 / fs, alpha = std::sin(w0) / (2 * q), a0 = 1 + alpha;
        c.b0 = alpha / a0; c.b1 = 0; c.b2 = -alpha / a0;
        c.a1 = -2 * std::cos(w0) / a0; c.a2 = (1 - alpha) / a0;
        return c;
    }

    void ComputeTargets()
    {
        float lvl[kBands];
        float total = 0;
        for (int b = 0; b < kBands; ++b) { lvl[b] = PowToDb(m_slow[b]); total += m_slow[b]; }
        // Hold the current correction through silence and very quiet passages.
        const bool adapt = PowToDb(total) > -65.0f;

        // Deviation from the reference balance, relative to the mean deviation of the
        // midrange anchor (400 Hz - 2 kHz) so overall level does not matter and a treble or
        // bass tilt shows up in full.
        float dev[kBands], mean = 0;
        int n = 0;
        for (int b = 0; b < kBands; ++b) {
            dev[b] = lvl[b] - kTargetDb[b];
            if (b >= 1 && b <= 3) { mean += dev[b]; ++n; }
        }
        mean /= (float)n;

        float harshDb = 0;
        for (int b = 0; b < kBands; ++b) {
            float target = m_gainDb[b];
            if (adapt) {
                const float maxBoost = b == 0 ? std::min(2.0f, m_maxDb) : m_maxDb;
                target = std::min(maxBoost, std::max(-m_maxDb, -m_amount * kStrength * (dev[b] - mean)));
            }
            m_gainDb[b] += (target - m_gainDb[b]) * m_gainA;

            // De-harsh: short-term jump above the band's own long-term level. Kept apart from
            // the slow correction; noise-like fluctuation stays under the 4 dB threshold.
            if (b == 4 || b == 5) {
                const float jump = PowToDb(m_fast[b]) - PowToDb(m_slow[b]);
                const float cut = -std::min(5.0f, std::max(0.0f, jump - 4.0f) * 0.8f) * m_deHarsh;
                float& g = m_harshGainDb[b];
                g = cut < g ? cut : g + (cut - g) * m_gainA * 4.0f; // instant attack, ~75 ms release
                harshDb = std::min(harshDb, g);
            }
        }
        m_harshDb = harshDb;

        // Vocal lift: the more side energy relative to mid around 2 kHz, the more buried a
        // centred vocal tends to be in a dense mix.
        float vTarget = 0;
        if (m_vocal > 1e-3f && adapt) {
            const float ratio = PowToDb(m_sideE) - PowToDb(m_midE); // ~-20 dB: mono-ish, ~0 dB: very wide
            vTarget = std::min(3.0f, std::max(0.0f, (ratio + 12.0f) * 0.25f)) * m_vocal;
        } else if (!adapt) {
            vTarget = m_vocalDb;
        }
        m_vocalDb += (vTarget - m_vocalDb) * m_gainA;
    }

    void UpdateCoefs()
    {
        for (int b = 0; b < kBands; ++b) {
            const BiquadCoef c = ba::Design(FT_PEAK, m_fs, kFreq[b], m_gainDb[b] + m_harshGainDb[b], 1.0);
            for (int ch = 0; ch < kMaxCh; ++ch) m_eq[ch][b].c = c;
        }
        m_vocalEq.c = ba::Design(FT_PEAK, m_fs, kVocalHz, m_vocalDb, 1.0);
    }

    static constexpr float kFreq[kBands] = { 150, 400, 1000, 2000, 4000, 7000, 12000 };
    // Long-term band levels of the reference balance (dB, as read by the 4th-order analysis
    // bands): pink noise with -12 dB above 4 kHz, i.e. a slope of roughly -4.5 dB/oct above
    // 1 kHz like typical modern masters. OfflineTest checks that this reads as neutral.
    static constexpr float kTargetDb[kBands] = { 0.2f, 0, 0, -1.3f, -5.7f, -10.7f, -14 };
    static constexpr float kVocalHz = 2200;
    static constexpr float kStrength = 0.8f; // dB of correction per dB of deviation, at amount 1

    double m_fs = 48000;
    Biquad m_an[kBands][2], m_anMid, m_anSide;
    Biquad m_eq[kMaxCh][kBands], m_vocalEq;
    float m_slow[kBands] = {}, m_fast[kBands] = {}, m_gainDb[kBands] = {}, m_harshGainDb[kBands] = {};
    float m_midE = 1e-6f, m_sideE = 1e-6f, m_vocalDb = 0, m_harshDb = 0;
    float m_slowA = 0, m_fastAtt = 0, m_fastRel = 0, m_gainA = 0;
    float m_amount = 0, m_maxDb = 3, m_deHarsh = 0, m_vocal = 0;
    int m_count = 0;
};

// Speech-aware dialogue enhancement for videos and game commentary. Speech is recognised
// by three cues measured every kHop samples: voice-band energy (250 Hz - 4 kHz) is a large
// share of the total, it sits in the centre (mid >> side), and its envelope is modulated at
// syllable rate (2-10 Hz). Steady music and game ambience fail the modulation test. While
// speech is present the mid signal gets a presence lift and the side is pulled back.
class DialogueEnhancer {
public:
    static constexpr int kHop = 64;

    void Prepare(double fs)
    {
        m_fs = fs;
        const double hopRate = fs / kHop;
        m_midHp.c = m_sideHp.c = ba::Design(FT_HIGHPASS, fs, 250, 0, 0.7071);
        m_midLp.c = m_sideLp.c = ba::Design(FT_LOWPASS, fs, 4000, 0, 0.7071);
        m_modHp.c = ba::Design(FT_HIGHPASS, hopRate, 2.0, 0, 0.7071);
        m_modLp.c = ba::Design(FT_LOWPASS, hopRate, 10.0, 0, 0.7071);
        m_slowA = (float)(1 - std::exp(-1.0 / (1.0 * hopRate)));
        m_upA = (float)(1 - std::exp(-1.0 / (0.4 * hopRate)));
        m_downA = (float)(1 - std::exp(-1.0 / (2.0 * hopRate)));
        m_gainA = (float)(1 - std::exp(-1.0 / (0.01 * fs)));
        Reset();
    }

    void SetAmount(float a) { m_amount = a; }
    bool Active() const { return m_amount > 1e-3f; }

    void Reset()
    {
        m_midHp.Reset(); m_midLp.Reset(); m_sideHp.Reset(); m_sideLp.Reset();
        m_modHp.Reset(); m_modLp.Reset(); m_presence.Reset();
        m_eSp = m_eSs = m_eAll = 0;
        m_sSp = m_sSs = m_sAll = 1e-9f;
        m_modE = 0; m_meanE = 1e-9f;
        m_prob = 0; m_presenceDb = 0; m_sideGain = m_sideTarget = 1;
        m_count = 0;
        m_presence.c = ba::Design(FT_PEAK, m_fs, kPresenceHz, 0, 0.9);
    }

    // Stereo frame in place (callers only use it for ch >= 2).
    inline void Process(float& l, float& r)
    {
        float mid = 0.5f * (l + r);
        float side = 0.5f * (l - r);
        const float sp = m_midLp.Process(m_midHp.Process(mid));
        const float ss = m_sideLp.Process(m_sideHp.Process(side));
        m_eSp += sp * sp;
        m_eSs += ss * ss;
        m_eAll += mid * mid + side * side;
        if (++m_count >= kHop) Analyse();

        mid = m_presence.Process(mid);
        m_sideGain += (m_sideTarget - m_sideGain) * m_gainA;
        side *= m_sideGain;
        l = mid + side;
        r = mid - side;
    }

    float SpeechProbability() const { return m_prob; }
    float PresenceDb() const { return m_presenceDb; }

private:
    void Analyse()
    {
        const float inv = 1.0f / kHop;
        const float sp = m_eSp * inv, ss = m_eSs * inv, all = m_eAll * inv;
        m_eSp = m_eSs = m_eAll = 0;
        m_count = 0;

        m_sSp += (sp - m_sSp) * m_slowA;
        m_sSs += (ss - m_sSs) * m_slowA;
        m_sAll += (all - m_sAll) * m_slowA;
        // Syllabic modulation of the voice-band envelope.
        const float env = std::sqrt(sp);
        const float mod = m_modLp.Process(m_modHp.Process(env));
        m_modE += (mod * mod - m_modE) * m_slowA;
        m_meanE += (env * env - m_meanE) * m_slowA;

        const bool audible = m_sAll > 1e-6f; // about -60 dBFS
        if (audible) {
            auto ramp = [](float x, float lo, float hi) { return std::min(1.0f, std::max(0.0f, (x - lo) / (hi - lo))); };
            const float modIndex = m_modE / (m_meanE + 1e-12f);
            const float centre = m_sSp / (m_sSp + m_sSs + 1e-12f);
            const float voiceShare = m_sSp / (m_sAll + 1e-12f);
            const float score = ramp(modIndex, 0.08f, 0.30f) * ramp(centre, 0.60f, 0.85f) * ramp(voiceShare, 0.20f, 0.50f);
            m_prob += (score - m_prob) * (score > m_prob ? m_upA : m_downA);
        }

        const float target = 4.0f * m_amount * m_prob;
        if (std::fabs(target - m_presenceDb) > 0.05f) {
            m_presenceDb += (target - m_presenceDb) * 0.2f;
            m_presence.c = ba::Design(FT_PEAK, m_fs, kPresenceHz, m_presenceDb, 0.9);
        }
        m_sideTarget = DbToLin(-3.0f * m_amount * m_prob);
    }

    static constexpr float kPresenceHz = 2500;
    double m_fs = 48000;
    Biquad m_midHp, m_midLp, m_sideHp, m_sideLp, m_modHp, m_modLp, m_presence;
    float m_eSp = 0, m_eSs = 0, m_eAll = 0;
    float m_sSp = 1e-9f, m_sSs = 1e-9f, m_sAll = 1e-9f;
    float m_modE = 0, m_meanE = 1e-9f;
    float m_prob = 0, m_presenceDb = 0, m_sideGain = 1, m_sideTarget = 1;
    float m_slowA = 0, m_upA = 0, m_downA = 0, m_gainA = 0, m_amount = 0;
    int m_count = 0;
};

// Boost-only leveller: lifts quiet programme (a softly spoken commentator, a quiet upload)
// toward a target loudness and never turns loud masters down. Loudness is a K-weighting
// approximation (HPF 60 Hz + 4 dB shelf at 1.5 kHz) over 400 ms windows, gated at -55 dB.
class Leveler {
public:
    static constexpr int kHop = 64;

    void Prepare(double fs)
    {
        m_fs = fs;
        const double hopRate = fs / kHop;
        m_kHp.c = ba::Design(FT_HIGHPASS, fs, 60, 0, 0.7071);
        m_kShelf.c = ba::Design(FT_HIGHSHELF, fs, 1500, 4.0, 0.707);
        m_msA = (float)(1 - std::exp(-1.0 / (0.4 * hopRate)));
        m_upStep = (float)(2.0 / hopRate);   // dB per hop: 2 dB/s up
        m_downStep = (float)(10.0 / hopRate); // 10 dB/s back down when the programme gets louder
        m_smoothA = (float)(1 - std::exp(-1.0 / (0.02 * fs)));
        Reset();
    }

    void SetAmount(float a) { m_amount = a; }
    bool Active() const { return m_amount > 1e-3f; }

    void Reset()
    {
        m_kHp.Reset(); m_kShelf.Reset();
        m_acc = 0; m_ms = 0; m_gainDb = 0; m_gain = m_target = 1; m_count = 0;
    }

    // Measures the mono sum of the frame, then scales the frame.
    inline void Process(float* y, int ch)
    {
        float mono = 0;
        for (int c = 0; c < ch; ++c) mono += y[c];
        mono /= (float)ch;
        const float k = m_kShelf.Process(m_kHp.Process(mono));
        m_acc += k * k;
        if (++m_count >= kHop) {
            m_ms += (m_acc / kHop - m_ms) * m_msA;
            m_acc = 0;
            m_count = 0;
            const float lvl = 10.0f * std::log10(m_ms + 1e-12f);
            if (lvl > kGateDb) {
                const float want = std::min(kMaxBoostDb, std::max(0.0f, kTargetDb - lvl)) * m_amount;
                if (want > m_gainDb) m_gainDb = std::min(want, m_gainDb + m_upStep);
                else m_gainDb = std::max(want, m_gainDb - m_downStep);
            } // below the gate (pauses, silence) the gain holds: no pumping up of noise
            m_target = DbToLin(m_gainDb);
        }
        m_gain += (m_target - m_gain) * m_smoothA;
        for (int c = 0; c < ch; ++c) y[c] *= m_gain;
    }

    float GainDb() const { return m_gainDb; }

private:
    static constexpr float kTargetDb = -22.0f;
    static constexpr float kMaxBoostDb = 10.0f;
    static constexpr float kGateDb = -55.0f;
    double m_fs = 48000;
    Biquad m_kHp, m_kShelf;
    float m_acc = 0, m_ms = 0, m_gainDb = 0, m_gain = 1, m_target = 1;
    float m_msA = 0, m_upStep = 0, m_downStep = 0, m_smoothA = 0, m_amount = 0;
    int m_count = 0;
};

// Gain computer with lookahead L: min-hold over L+1 samples, release smoothing, then a
// box filter of length L. The returned gain is meant for the input delayed by L samples
// and is never above the required gain of that sample.
class LookaheadGain {
public:
    void Setup(int lookahead)
    {
        m_L = std::max(1, lookahead);
        m_cap = m_L + 2;
        m_dqVal.assign(m_cap, 1.0f);
        m_dqIdx.assign(m_cap, 0);
        m_box.assign(m_L, 1.0f);
        Reset();
    }
    void SetRelease(double fs, float ms) { m_rel = (float)(1 - std::exp(-1.0 / (ms * 1e-3 * fs))); }
    void Reset()
    {
        m_head = m_size = 0;
        m_n = 0;
        m_state = 1.0f;
        std::fill(m_box.begin(), m_box.end(), 1.0f);
        m_boxPos = 0;
        m_boxSum = m_L;
    }
    int Lookahead() const { return m_L; }

    inline float Process(float req)
    {
        // monotonic deque of minima over the window [n-L, n]
        while (m_size > 0 && m_dqVal[Back()] >= req) --m_size;
        const int slot = (m_head + m_size) % m_cap;
        m_dqVal[slot] = req;
        m_dqIdx[slot] = m_n;
        ++m_size;
        while (m_dqIdx[m_head] < m_n - m_L) { m_head = (m_head + 1) % m_cap; --m_size; }
        const float held = m_dqVal[m_head];
        ++m_n;

        if (held < m_state) m_state = held;
        else m_state += (held - m_state) * m_rel;

        m_boxSum += (double)m_state - m_box[m_boxPos];
        m_box[m_boxPos] = m_state;
        if (++m_boxPos == m_L) {
            m_boxPos = 0;
            double s = 0; // re-sum once per lap to stop drift
            for (float v : m_box) s += v;
            m_boxSum = s;
        }
        return (float)(m_boxSum / m_L);
    }

private:
    int Back() const { return (m_head + m_size - 1) % m_cap; }
    int m_L = 1, m_cap = 3, m_head = 0, m_size = 0;
    int64_t m_n = 0;
    std::vector<float> m_dqVal;
    std::vector<int64_t> m_dqIdx;
    float m_state = 1.0f, m_rel = 0.001f;
    std::vector<float> m_box;
    int m_boxPos = 0;
    double m_boxSum = 1;
};

struct DspTelemetry {
    float coilTempC[2];
    float magnetTempC[2];
    float ambientC;
    float thermalGainDb;
    float excursionGainDb;
    float limiterGainDb;
    float outPeakDb;
    float autoEqDb[AutoTone::kBands];
    float vocalDb;
    float deHarshDb;
    float speechProb;
    float dialogueDb;
    float levelerDb;
};

class SpeakerDsp {
public:
    static constexpr int kMaxCh = 8;
    // Aim slightly under Xmax: a time-varying gain through the resonant model overshoots a little.
    static constexpr float kExTarget = 0.95f;

    SpeakerDsp() : m_params(DefaultParams()) {}

    // Not real-time safe (allocates).
    void Prepare(double fs, int channels)
    {
        m_fs = fs;
        m_ch = std::min(std::max(channels, 1), kMaxCh);
        m_L1 = std::max(1, (int)std::lround(0.002 * fs));
        m_L2 = std::max(1, (int)std::lround(0.001 * fs));
        m_exGain.Setup(m_L1);
        m_limGain.Setup(m_L2);
        m_d1Lo.assign((size_t)m_L1 * m_ch, 0.0f);
        m_d1Hi.assign((size_t)m_L1 * m_ch, 0.0f);
        m_d2.assign((size_t)m_L2 * m_ch, 0.0f);
        m_auto.Prepare(fs);
        m_dialog.Prepare(fs);
        m_level.Prepare(fs);
        ApplyParams();
        Reset();
    }

    int LatencySamples() const { return m_L1 + m_L2; }

    void Reset()
    {
        for (int c = 0; c < kMaxCh; ++c) {
            for (auto& b : m_hpf[c]) b.Reset();
            for (auto& b : m_eq[c]) b.Reset();
            m_loud[c].Reset();
            m_vb[c].Reset();
            m_exc[c].Reset();
            m_exPred[c].Reset();
            m_exPredHi[c].Reset();
            for (auto& b : m_xLo[c]) b.Reset();
            for (auto& b : m_xHi[c]) b.Reset();
        }
        m_sideHp.Reset();
        m_density.Reset();
        m_auto.Reset();
        m_dialog.Reset();
        m_level.Reset();
        std::fill(m_d1Lo.begin(), m_d1Lo.end(), 0.0f);
        std::fill(m_d1Hi.begin(), m_d1Hi.end(), 0.0f);
        std::fill(m_d2.begin(), m_d2.end(), 0.0f);
        m_d1Pos = m_d2Pos = 0;
        m_exGain.Reset();
        m_limGain.Reset();
    }

    // Thermal state is deliberately not reset with the filters: a coil stays hot across streams.
    void ResetThermal(float ambientC)
    {
        for (int i = 0; i < 2; ++i) { m_tVc[i] = ambientC; m_tMag[i] = ambientC; }
        m_ambient = ambientC;
        m_thermalGain = m_thermalTarget = 1.0f;
    }

    void SetParams(const DspParams& p)
    {
        m_params = p;
        Sanitize(m_params);
        ApplyParams();
    }
    const DspParams& Params() const { return m_params; }

    // zoneTempC may be NaN (unknown). volumeDb is the endpoint master volume.
    void SetEnvironment(float zoneTempC, float volumeDb, bool muted, bool hwVolume)
    {
        const DspParams& p = m_params;
        if (zoneTempC == zoneTempC && zoneTempC > -20.0f && zoneTempC < 120.0f)
            m_ambient = zoneTempC * p.ambientK + p.ambientOffsetC;
        else
            m_ambient = p.ambientFallbackC;

        if (!(volumeDb == volumeDb)) volumeDb = 0.0f;
        volumeDb = std::min(std::max(volumeDb, -96.0f), 0.0f);
        // With hardware volume the samples we see are full scale; scale the models instead.
        m_modelScale = muted ? 0.0f : (hwVolume ? DbToLin(volumeDb) : 1.0f);

        const float loud = std::min(9.0f, p.loudnessAmount * std::max(0.0f, -volumeDb - 10.0f) * 0.3f);
        if (std::fabs(loud - m_loudDb) > 0.2f) {
            m_loudDb = loud;
            const BiquadCoef lc = Design(FT_LOWSHELF, m_fs, p.loudnessShelfHz, m_loudDb, 0.707);
            for (int c = 0; c < kMaxCh; ++c) m_loud[c].c = lc;
        }
    }

    // Advance the thermal model across a gap with no audio (coil cools at zero power).
    void Idle(double seconds)
    {
        seconds = std::min(seconds, 3600.0);
        while (seconds > 0) {
            const double dt = std::min(seconds, 0.05);
            for (int i = 0; i < 2; ++i) StepThermal(i, 0.0, dt);
            seconds -= dt;
        }
        m_thermalTarget = ComputeThermalTarget();
        m_thermalGain = std::max(m_thermalGain, m_thermalTarget);
    }

    void Process(float* buf, uint32_t frames)
    {
        const int ch = m_ch;
        const DspParams& p = m_params;
        if (!p.enabled) {
            m_tele.excursionGainDb = m_tele.limiterGainDb = 0.0f;
            AccumulateAndUpdateThermal(buf, frames);
            return;
        }

        const float pre = m_preGain;
        const float exLimit = m_exLimitInv * m_modelScale;
        const float ceil = m_ceiling;
        const float width = p.width;
        const bool doWidth = ch >= 2 && std::fabs(width - 1.0f) > 1e-3f;
        const bool doVb = p.vbEnabled && p.vbAmount > 0.0f;
        const float vbAmt = p.vbAmount;
        const bool doDensity = m_density.Active();
        const bool doAuto = m_auto.Active();
        const bool doLevel = m_level.Active();
        const bool doDialog = ch >= 2 && m_dialog.Active();
        const bool doExc = p.exciterAmount > 0.0f;
        const float excAmt = 0.3f * p.exciterAmount;
        const int nEq = m_numEq;

        const float tgStart = m_thermalGain;
        const float tgStep = (m_thermalTarget - m_thermalGain) / (float)std::max<uint32_t>(frames, 1);

        float minEx = 1.0f, minLim = 1.0f, peak = 0.0f;
        float y[kMaxCh], lo[kMaxCh], hi[kMaxCh];

        for (uint32_t n = 0; n < frames; ++n) {
            float* f = buf + (size_t)n * m_chStride();

            // 1-4: tone shaping
            float xin[kMaxCh];
            for (int c = 0; c < ch; ++c) xin[c] = f[c] * pre;
            if (doLevel) m_level.Process(xin, ch); // lift quiet programme before anything else
            for (int c = 0; c < ch; ++c) {
                float v = m_hpf[c][1].Process(m_hpf[c][0].Process(xin[c]));
                for (int i = 0; i < nEq; ++i) v = m_eq[c][i].Process(v);
                y[c] = v;
            }
            if (doAuto) m_auto.Process(xin, y, ch); // analyses the untouched input
            if (doDialog) m_dialog.Process(y[0], y[1]);
            for (int c = 0; c < ch; ++c) {
                float v = m_loud[c].Process(y[c]);
                if (doVb) v += vbAmt * m_vb[c].Process(xin[c]);
                y[c] = v;
            }
            if (doDensity) m_density.Process(y, ch);
            if (doExc)
                for (int c = 0; c < ch; ++c) y[c] += excAmt * m_exc[c].Process(y[c]);
            // 5: width on the side signal above widthHz
            if (doWidth) {
                const float mid = 0.5f * (y[0] + y[1]);
                const float side = 0.5f * (y[0] - y[1]);
                const float sHi = m_sideHp.Process(side);
                const float s2 = side + (width - 1.0f) * sHi;
                y[0] = mid + s2;
                y[1] = mid - s2;
            }

            // 6: excursion limiter: predict cone displacement, attenuate the low band ahead of time.
            // The model is linear, so excursion = X(low) + X(high); solve |g*X(low) + X(high)| <= 1.
            float req = 1.0f;
            for (int c = 0; c < ch; ++c) {
                lo[c] = m_xLo[c][1].Process(m_xLo[c][0].Process(y[c]));
                hi[c] = m_xHi[c][1].Process(m_xHi[c][0].Process(y[c]));
                const float xLo = m_exPred[c].Process(lo[c]) * exLimit;
                const float xHi = m_exPredHi[c].Process(hi[c]) * exLimit;
                if (std::fabs(xLo + xHi) > kExTarget) {
                    const float room = std::max(0.0f, kExTarget - std::fabs(xHi));
                    req = std::min(req, room / std::max(std::fabs(xLo), 1e-9f));
                }
            }
            const float gEx = m_exGain.Process(req);
            minEx = std::min(minEx, gEx);

            const float tg = tgStart + tgStep * (float)n;
            float lpk = 0.0f;
            float* d1Lo = &m_d1Lo[(size_t)m_d1Pos * ch];
            float* d1Hi = &m_d1Hi[(size_t)m_d1Pos * ch];
            for (int c = 0; c < ch; ++c) {
                // LR4 bands sum to an all-pass, so low + high reconstructs the signal.
                const float v = (d1Lo[c] * gEx + d1Hi[c]) * tg;
                d1Lo[c] = lo[c];
                d1Hi[c] = hi[c];
                y[c] = v;
                lpk = std::max(lpk, std::fabs(v));
            }
            if (++m_d1Pos == m_L1) m_d1Pos = 0;

            // 7: brickwall peak limiter
            const float gLim = m_limGain.Process(lpk > ceil ? ceil / lpk : 1.0f);
            minLim = std::min(minLim, gLim);
            float* d2 = &m_d2[(size_t)m_d2Pos * ch];
            for (int c = 0; c < ch; ++c) {
                float o = d2[c] * gLim;
                o = std::min(std::max(o, -ceil), ceil);
                d2[c] = y[c];
                f[c] = o;
                peak = std::max(peak, std::fabs(o));
            }
            if (++m_d2Pos == m_L2) m_d2Pos = 0;
        }
        m_thermalGain = m_thermalTarget;

        m_tele.excursionGainDb = LinToDb(minEx);
        m_tele.limiterGainDb = LinToDb(minLim);
        m_tele.outPeakDb = LinToDb(peak);
        AccumulateAndUpdateThermal(buf, frames);
    }

    DspTelemetry Telemetry() const
    {
        DspTelemetry t = m_tele;
        for (int i = 0; i < 2; ++i) { t.coilTempC[i] = (float)m_tVc[i]; t.magnetTempC[i] = (float)m_tMag[i]; }
        t.ambientC = m_ambient;
        t.thermalGainDb = LinToDb(m_thermalGain);
        for (int b = 0; b < AutoTone::kBands; ++b) t.autoEqDb[b] = m_auto.BandGainDb(b);
        t.vocalDb = m_auto.VocalDb();
        t.deHarshDb = m_auto.DeHarshDb();
        t.speechProb = m_dialog.SpeechProbability();
        t.dialogueDb = m_dialog.PresenceDb();
        t.levelerDb = m_level.GainDb();
        return t;
    }

    // Predicted excursion relative to Xmax, for tests.
    float ExcursionLimitInv() const { return m_exLimitInv; }

private:
    int m_chStride() const { return m_ch; }

    void ApplyParams()
    {
        if (m_fs <= 0) return;
        const DspParams& p = m_params;
        const double fs = m_fs;
        m_preGain = DbToLin(p.preGainDb);
        m_ceiling = DbToLin(p.limiterCeilingDb);
        m_exLimitInv = 1.0f / DbToLin(p.excursionLimitDbfs);
        m_numEq = p.numEq;

        const BiquadCoef h0 = Design(FT_HIGHPASS, fs, p.hpfHz, 0, 0.5412);
        const BiquadCoef h1 = Design(FT_HIGHPASS, fs, p.hpfHz, 0, 1.3066);
        BiquadCoef eq[kMaxEq];
        for (int i = 0; i < m_numEq; ++i) eq[i] = Design(p.eq[i].type, fs, p.eq[i].freq, p.eq[i].gainDb, p.eq[i].q);
        const BiquadCoef ex = Design(FT_LOWPASS, fs, p.speakerFsHz, 0, p.speakerQ);
        const BiquadCoef xl = Design(FT_LOWPASS, fs, p.excursionXoverHz, 0, 0.7071);
        const BiquadCoef xh = Design(FT_HIGHPASS, fs, p.excursionXoverHz, 0, 0.7071);
        const BiquadCoef lc = Design(FT_LOWSHELF, fs, p.loudnessShelfHz, m_loudDb, 0.707);

        for (int c = 0; c < kMaxCh; ++c) {
            m_hpf[c][0].c = h0;
            m_hpf[c][1].c = h1;
            for (int i = 0; i < m_numEq; ++i) m_eq[c][i].c = eq[i];
            m_exPred[c].c = m_exPredHi[c].c = ex;
            m_xLo[c][0].c = m_xLo[c][1].c = xl;
            m_xHi[c][0].c = m_xHi[c][1].c = xh;
            m_loud[c].c = lc;
            m_vb[c].Design(fs, p.vbCutoffHz);
            m_exc[c].Design(fs, p.exciterHz);
        }
        m_density.Design(fs, p.densityLowHz, p.densityHighHz, p.densityAmount);
        m_auto.SetAmounts(p.autoEqAmount, p.autoEqMaxDb, p.deHarshAmount, p.vocalAmount);
        m_dialog.SetAmount(p.dialogueAmount);
        m_level.SetAmount(p.levelerAmount);
        m_sideHp.c = Design(FT_HIGHPASS, fs, p.widthHz, 0, 0.7071);
        m_exGain.SetRelease(fs, p.excursionReleaseMs);
        m_limGain.SetRelease(fs, p.limiterReleaseMs);
    }

    void StepThermal(int i, double powerW, double dt)
    {
        const DspParams& p = m_params;
        const double cVc = p.tauVc / p.rthVc;   // J/K
        const double cMag = p.tauMag / p.rthMag;
        const double qVcMag = (m_tVc[i] - m_tMag[i]) / p.rthVc;
        const double qMagAmb = (m_tMag[i] - m_ambient) / p.rthMag;
        m_tVc[i] += (powerW - qVcMag) / cVc * dt;
        m_tMag[i] += (qVcMag - qMagAmb) / cMag * dt;
    }

    float ComputeThermalTarget() const
    {
        const DspParams& p = m_params;
        const double t = std::max(m_tVc[0], m_tVc[1]);
        if (t <= p.tStartC) return 1.0f;
        const double frac = std::min(1.0, (t - p.tStartC) / (p.tMaxC - p.tStartC));
        return DbToLin((float)(-frac * p.maxThermalAttenDb));
    }

    void AccumulateAndUpdateThermal(const float* buf, uint32_t frames)
    {
        if (frames == 0) return;
        const DspParams& p = m_params;
        double ms[2] = { 0, 0 };
        for (uint32_t n = 0; n < frames; ++n) {
            const float* f = buf + (size_t)n * m_ch;
            ms[0] += (double)f[0] * f[0];
            ms[1] += m_ch >= 2 ? (double)f[1] * f[1] : (double)f[0] * f[0];
        }
        const double v2 = (double)p.fullScaleVpeak * p.fullScaleVpeak * m_modelScale * m_modelScale;
        double dt = frames / m_fs;
        for (int i = 0; i < 2; ++i) {
            const double powerW = ms[i] / frames * v2 / p.reOhm;
            double rem = dt;
            while (rem > 0) {
                const double step = std::min(rem, 0.02);
                StepThermal(i, powerW, step);
                rem -= step;
            }
        }
        // Attack fast, release slowly so the gain does not pump with the music.
        const float target = ComputeThermalTarget();
        const double tau = target < m_thermalTarget ? 0.3 : 2.0;
        const float a = (float)(1 - std::exp(-dt / tau));
        m_thermalTarget += (target - m_thermalTarget) * a;
    }

    DspParams m_params;
    double m_fs = 0;
    int m_ch = 2;
    int m_L1 = 1, m_L2 = 1;

    float m_preGain = 1, m_ceiling = 1, m_exLimitInv = 1;
    int m_numEq = 0;
    float m_loudDb = 0;
    float m_modelScale = 1;

    Biquad m_hpf[kMaxCh][2];
    Biquad m_eq[kMaxCh][kMaxEq];
    Biquad m_loud[kMaxCh];
    VirtualBass m_vb[kMaxCh];
    Exciter m_exc[kMaxCh];
    Density m_density;
    AutoTone m_auto;
    DialogueEnhancer m_dialog;
    Leveler m_level;
    Biquad m_sideHp;
    Biquad m_exPred[kMaxCh], m_exPredHi[kMaxCh];
    Biquad m_xLo[kMaxCh][2], m_xHi[kMaxCh][2];

    LookaheadGain m_exGain, m_limGain;
    std::vector<float> m_d1Lo, m_d1Hi, m_d2;
    int m_d1Pos = 0, m_d2Pos = 0;

    double m_tVc[2] = { 40, 40 }, m_tMag[2] = { 40, 40 };
    float m_ambient = 40;
    float m_thermalGain = 1, m_thermalTarget = 1;

    DspTelemetry m_tele{};
};

} // namespace ba
