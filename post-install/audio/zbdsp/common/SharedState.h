// Parameters and the cross-process state shared between the APO (inside audiodg.exe)
// and the sensor service. Plain-old-data only: this struct lives in a file mapping.
#pragma once
#include <cstdint>
#include <algorithm>

namespace ba {

enum FilterType : int32_t {
    FT_NONE = 0,
    FT_PEAK = 1,
    FT_LOWSHELF = 2,
    FT_HIGHSHELF = 3,
    FT_LOWPASS = 4,
    FT_HIGHPASS = 5,
};

struct EqBand {
    int32_t type;
    float freq;
    float gainDb;
    float q;
};

constexpr int kMaxEq = 12;

struct DspParams {
    int32_t enabled;
    float preGainDb;          // headroom before EQ boosts
    float hpfHz;              // 4th-order Butterworth high-pass: content the drivers cannot reproduce

    int32_t numEq;
    EqBand eq[kMaxEq];

    int32_t vbEnabled;        // psychoacoustic bass: harmonics of content below vbCutoffHz
    float vbCutoffHz;
    float vbAmount;

    float loudnessAmount;     // extra bass shelf at low volume (needs the sensor's volume reading)
    float loudnessShelfHz;

    float width;              // 1.0 = unchanged; side gain above widthHz
    float widthHz;

    // 3-band "density" compressor: evens out levels per band and lifts detail (0 = off).
    float densityAmount;
    float densityLowHz;
    float densityHighHz;

    // Treble exciter: soft-saturated harmonics of the band above exciterHz (0 = off).
    float exciterAmount;
    float exciterHz;

    // Adaptive tonal balance that follows the song (0 = off for each).
    float autoEqAmount;       // pull the long-term spectrum toward a balanced master
    float autoEqMaxDb;        // per-band correction limit
    float deHarshAmount;      // fast cut when 4-7 kHz spikes above its own average
    float vocalAmount;        // centre presence lift in wide, dense mixes

    // Video / game commentary (0 = off for each).
    float dialogueAmount;     // speech-detected presence lift + side pull-back
    float levelerAmount;      // boost-only loudness levelling of quiet programme

    // Excursion model: sealed-box cone displacement ~ 2nd-order low-pass at speakerFsHz.
    float speakerFsHz;
    float speakerQ;
    float excursionLimitDbfs; // peak level of a low-frequency tone that reaches Xmax
    float excursionXoverHz;   // only the band below this is attenuated by the excursion limiter
    float excursionReleaseMs;

    // Two-node voice-coil / magnet thermal model.
    float reOhm;
    float fullScaleVpeak;     // amplifier output peak voltage at 0 dBFS
    float rthVc;              // K/W, voice coil -> magnet
    float tauVc;              // s
    float rthMag;             // K/W, magnet -> ambient
    float tauMag;             // s
    float tStartC;            // start attenuating here
    float tMaxC;              // full attenuation here
    float maxThermalAttenDb;

    // Speaker ambient estimate from the chassis thermal zone: ambient = zone * k + offset.
    float ambientK;
    float ambientOffsetC;
    float ambientFallbackC;   // used when no sensor reading is available

    float limiterCeilingDb;
    float limiterReleaseMs;
};

inline DspParams DefaultParams()
{
    DspParams p{};
    p.enabled = 1;
    p.preGainDb = 0.0f;
    p.hpfHz = 140.0f;

    p.numEq = 3;
    p.eq[0] = { FT_LOWSHELF, 260.0f, 4.0f, 0.707f };
    p.eq[1] = { FT_PEAK, 1100.0f, -2.0f, 1.2f };
    p.eq[2] = { FT_HIGHSHELF, 9000.0f, 1.5f, 0.707f };

    p.vbEnabled = 1;
    p.vbCutoffHz = 140.0f; // only the sub-bass the drivers cannot play at all
    p.vbAmount = 1.0f;

    p.loudnessAmount = 1.0f;
    p.loudnessShelfHz = 200.0f;

    p.width = 1.25f;
    p.widthHz = 1500.0f;

    p.densityAmount = 0.0f;
    p.densityLowHz = 250.0f;
    p.densityHighHz = 3000.0f;

    p.exciterAmount = 0.0f;
    p.exciterHz = 4000.0f;

    p.autoEqAmount = 0.6f;
    p.autoEqMaxDb = 3.0f;
    p.deHarshAmount = 0.7f;
    p.vocalAmount = 0.6f;

    p.dialogueAmount = 0.6f;
    p.levelerAmount = 0.6f;

    p.speakerFsHz = 420.0f;
    p.speakerQ = 1.0f;
    p.excursionLimitDbfs = -9.0f;
    p.excursionXoverHz = 700.0f;
    p.excursionReleaseMs = 150.0f;

    p.reOhm = 4.0f;
    p.fullScaleVpeak = 6.0f;
    p.rthVc = 30.0f;
    p.tauVc = 2.0f;
    p.rthMag = 50.0f;
    p.tauMag = 150.0f;
    p.tStartC = 85.0f;
    p.tMaxC = 105.0f;
    p.maxThermalAttenDb = 12.0f;

    p.ambientK = 0.7f;
    p.ambientOffsetC = 5.0f;
    p.ambientFallbackC = 40.0f;

    p.limiterCeilingDb = -1.0f;
    p.limiterReleaseMs = 60.0f;
    return p;
}

// Clamp everything to ranges that cannot produce unstable filters or absurd gain.
// The shared mapping is writable by other processes, so the APO never trusts it raw.
inline void Sanitize(DspParams& p)
{
    auto c = [](float& v, float lo, float hi) {
        if (!(v == v)) v = lo; // NaN
        v = std::min(std::max(v, lo), hi);
    };
    c(p.preGainDb, -24.0f, 6.0f);
    c(p.hpfHz, 20.0f, 1000.0f);
    p.numEq = std::min(std::max(p.numEq, 0), kMaxEq);
    for (int i = 0; i < p.numEq; ++i) {
        EqBand& b = p.eq[i];
        if (b.type < FT_NONE || b.type > FT_HIGHPASS) b.type = FT_NONE;
        c(b.freq, 20.0f, 20000.0f);
        c(b.gainDb, -18.0f, 12.0f);
        c(b.q, 0.1f, 10.0f);
    }
    c(p.vbCutoffHz, 60.0f, 500.0f);
    c(p.vbAmount, 0.0f, 2.0f);
    c(p.loudnessAmount, 0.0f, 2.0f);
    c(p.loudnessShelfHz, 60.0f, 500.0f);
    c(p.width, 0.0f, 2.0f);
    c(p.widthHz, 200.0f, 8000.0f);
    c(p.densityAmount, 0.0f, 1.0f);
    c(p.densityLowHz, 80.0f, 1000.0f);
    c(p.densityHighHz, p.densityLowHz * 2.0f, 10000.0f);
    c(p.exciterAmount, 0.0f, 1.0f);
    c(p.exciterHz, 1500.0f, 12000.0f);
    c(p.autoEqAmount, 0.0f, 1.0f);
    c(p.autoEqMaxDb, 0.0f, 6.0f);
    c(p.deHarshAmount, 0.0f, 1.0f);
    c(p.vocalAmount, 0.0f, 1.0f);
    c(p.dialogueAmount, 0.0f, 1.0f);
    c(p.levelerAmount, 0.0f, 1.0f);
    c(p.speakerFsHz, 100.0f, 2000.0f);
    c(p.speakerQ, 0.3f, 3.0f);
    c(p.excursionLimitDbfs, -30.0f, 0.0f);
    c(p.excursionXoverHz, 150.0f, 3000.0f);
    c(p.excursionReleaseMs, 10.0f, 2000.0f);
    c(p.reOhm, 1.0f, 32.0f);
    c(p.fullScaleVpeak, 0.5f, 30.0f);
    c(p.rthVc, 1.0f, 200.0f);
    c(p.tauVc, 0.05f, 60.0f);
    c(p.rthMag, 1.0f, 500.0f);
    c(p.tauMag, 1.0f, 3600.0f);
    c(p.tMaxC, 40.0f, 130.0f);
    c(p.tStartC, 30.0f, p.tMaxC - 1.0f);
    c(p.maxThermalAttenDb, 0.0f, 40.0f);
    c(p.ambientK, 0.0f, 1.5f);
    c(p.ambientOffsetC, -30.0f, 40.0f);
    c(p.ambientFallbackC, 0.0f, 70.0f);
    c(p.limiterCeilingDb, -12.0f, 0.0f);
    c(p.limiterReleaseMs, 5.0f, 2000.0f);
}

constexpr uint32_t kSharedMagic = 0x42415544; // 'BAUD'
constexpr uint32_t kSharedVersion = 4;

struct SensorData {
    float zoneTempC;          // NaN when unknown
    float volumeDb;
    int32_t muted;
    int32_t hwVolume;         // 1: endpoint volume is applied in hardware after the APO
    int64_t tick;             // GetTickCount64 of last update
};

struct ApoTelemetry {
    float coilTempC[2];
    float magnetTempC[2];
    float ambientC;
    float thermalGainDb;
    float excursionGainDb;    // minimum over the last block
    float limiterGainDb;      // minimum over the last block
    float outPeakDb;
    float autoEqDb[7];        // 150, 400, 1k, 2k, 4k, 7k, 12k Hz
    float vocalDb;
    float deHarshDb;
    float speechProb;         // 0..1
    float dialogueDb;
    float levelerDb;
    float sampleRate;
    int32_t channels;
    int32_t latencySamples;
    int64_t tick;
};

// Each section is guarded by a seqlock: the writer makes the counter odd, writes, makes it even.
struct SharedState {
    uint32_t magic;
    uint32_t version;

    // service -> APO
    volatile long paramsSeq;
    DspParams params;

    volatile long sensorSeq;
    SensorData sensor;

    // APO -> service
    volatile long teleSeq;
    ApoTelemetry tele;
};

constexpr const wchar_t* kSharedName = L"Global\\BetterAudioSharedV4";

} // namespace ba
