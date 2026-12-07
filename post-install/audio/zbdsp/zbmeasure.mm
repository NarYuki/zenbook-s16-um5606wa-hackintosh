// zbmeasure: acoustic response of the built-in speakers as heard by the built-in microphone (a trend, not a calibrated
// measurement: the MEMS mics sit in the same chassis and have their own response; compare runs with each other).
//   zbmeasure gen <sweep.wav> [rate]          exponential sine sweep 20 Hz..20 kHz, 8 s, -12 dBFS, 1 s silence each side
//   zbmeasure rec <out.wav> <seconds>         record the default input (all channels, float) for N seconds
//   zbmeasure ana <rec.wav> [rate]            Farina deconvolution -> impulse response -> 1/3-octave levels (dB re 1 kHz)
#import <Foundation/Foundation.h>
#import <AudioToolbox/AudioToolbox.h>
#import <Accelerate/Accelerate.h>
#include <vector>
#include <cmath>

static const double F1 = 20, F2 = 20000, T = 8, PAD = 1, AMP = 0.25;   // -12 dBFS

static void write_wav(const char *path, const std::vector<float> &x, int ch, uint32_t rate)
{
    FILE *o = fopen(path, "wb");
    uint32_t dl = (uint32_t)x.size() * 4, rl = 36 + dl, br = rate * 4 * ch, fl = 16;
    uint16_t pf = 3, nc = (uint16_t)ch, ba = (uint16_t)(4 * ch), bp = 32;
    fwrite("RIFF", 1, 4, o); fwrite(&rl, 4, 1, o); fwrite("WAVEfmt ", 1, 8, o); fwrite(&fl, 4, 1, o); fwrite(&pf, 2, 1, o);
    fwrite(&nc, 2, 1, o); fwrite(&rate, 4, 1, o); fwrite(&br, 4, 1, o); fwrite(&ba, 2, 1, o); fwrite(&bp, 2, 1, o);
    fwrite("data", 1, 4, o); fwrite(&dl, 4, 1, o); fwrite(x.data(), 4, x.size(), o); fclose(o);
}
static bool read_wav(const char *path, std::vector<float> &mono, uint32_t &rate)
{
    FILE *f = fopen(path, "rb"); if (!f) return false;
    fseek(f, 0, SEEK_END); long n = ftell(f); fseek(f, 0, SEEK_SET);
    std::vector<uint8_t> d(n); fread(d.data(), 1, n, f); fclose(f);
    int ch = 0, bits = 0, fmt = 0;
    for (long p = 12; p + 8 <= n;) {
        uint32_t cl; memcpy(&cl, &d[p + 4], 4);
        if (!memcmp(&d[p], "fmt ", 4)) { fmt = d[p + 8] | d[p + 9] << 8; ch = d[p + 10]; memcpy(&rate, &d[p + 12], 4); bits = d[p + 22]; }
        if (!memcmp(&d[p], "data", 4) && fmt == 3 && bits == 32) {
            const float *s = (const float *)&d[p + 8];
            size_t fr = std::min<long>(cl, n - p - 8) / (4 * ch);
            mono.resize(fr);
            for (size_t i = 0; i < fr; i++) { float a = 0; for (int c = 0; c < ch; c++) a += s[i * ch + c]; mono[i] = a / ch; }
            return true;
        }
        p += 8 + cl + (cl & 1);
    }
    return false;
}
static std::vector<float> sweep(uint32_t rate)
{
    size_t N = (size_t)(T * rate);
    double L = T / log(F2 / F1);
    std::vector<float> s(N);
    for (size_t i = 0; i < N; i++) {
        double t = (double)i / rate;
        double fade = std::min(1.0, std::min(t / 0.05, (T - t) / 0.02));
        s[i] = (float)(AMP * fade * sin(2 * M_PI * F1 * L * (exp(t / L) - 1)));
    }
    return s;
}

// ---- record (AudioQueue on the default input) --------------------------------------------------------------------------
struct Rec { std::vector<float> data; size_t want; int ch; bool done; };
static void rec_cb(void *u, AudioQueueRef q, AudioQueueBufferRef b, const AudioTimeStamp *, UInt32, const AudioStreamPacketDescription *)
{
    Rec *r = (Rec *)u;
    const float *s = (const float *)b->mAudioData;
    size_t n = b->mAudioDataByteSize / 4;
    for (size_t i = 0; i < n && r->data.size() < r->want; i++) r->data.push_back(s[i]);
    if (r->data.size() >= r->want) r->done = true; else AudioQueueEnqueueBuffer(q, b, 0, NULL);
}
static int record(const char *path, double secs)
{
    AudioObjectPropertyAddress a = { kAudioHardwarePropertyDefaultInputDevice, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain };
    AudioObjectID dev = 0; UInt32 sz = sizeof dev;
    AudioObjectGetPropertyData(kAudioObjectSystemObject, &a, 0, NULL, &sz, &dev);
    Float64 rate = 48000; a.mSelector = kAudioDevicePropertyNominalSampleRate; sz = sizeof rate;
    AudioObjectGetPropertyData(dev, &a, 0, NULL, &sz, &rate);
    int ch = 2;
    AudioStreamBasicDescription f = { rate, kAudioFormatLinearPCM, kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked, (UInt32)(4 * ch), 1,
                                      (UInt32)(4 * ch), (UInt32)ch, 32, 0 };
    Rec r; r.want = (size_t)(secs * rate) * ch; r.ch = ch; r.done = false; r.data.reserve(r.want);
    AudioQueueRef q;
    OSStatus e = AudioQueueNewInput(&f, rec_cb, &r, CFRunLoopGetCurrent(), kCFRunLoopCommonModes, 0, &q);
    if (e) { fprintf(stderr, "AudioQueueNewInput %d\n", (int)e); return 1; }
    for (int i = 0; i < 4; i++) { AudioQueueBufferRef b; AudioQueueAllocateBuffer(q, 4096 * 4 * ch, &b); AudioQueueEnqueueBuffer(q, b, 0, NULL); }
    if ((e = AudioQueueStart(q, NULL))) { fprintf(stderr, "AudioQueueStart %d (microphone permission?)\n", (int)e); return 1; }
    while (!r.done) CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.1, false);
    AudioQueueStop(q, true); AudioQueueDispose(q, true);
    float pk = 0; for (float v : r.data) pk = std::max(pk, fabsf(v));
    write_wav(path, r.data, ch, (uint32_t)rate);
    printf("recorded %.1f s at %.0f Hz, peak %.1f dBFS\n", secs, rate, 20 * log10(pk + 1e-9));
    return 0;
}

// ---- analyse ---------------------------------------------------------------------------------------------------------
static void fft_mag(std::vector<float> &x, size_t N, std::vector<float> &re, std::vector<float> &im)   // forward real FFT
{
    int lg = (int)lround(log2((double)N));
    FFTSetup s = vDSP_create_fftsetup(lg, kFFTRadix2);
    x.resize(N, 0);
    re.assign(N / 2, 0); im.assign(N / 2, 0);
    DSPSplitComplex z = { re.data(), im.data() };
    vDSP_ctoz((const DSPComplex *)x.data(), 2, &z, 1, N / 2);
    vDSP_fft_zrip(s, &z, 1, lg, kFFTDirection_Forward);
    vDSP_destroy_fftsetup(s);
}
static int analyse(const char *path)
{
    std::vector<float> y; uint32_t rate = 0;
    if (!read_wav(path, y, rate)) { fprintf(stderr, "cannot read %s\n", path); return 1; }
    std::vector<float> s = sweep(rate);
    // inverse filter: time-reversed sweep with -6 dB/oct amplitude so the product is flat
    double L = T / log(F2 / F1);
    std::vector<float> inv(s.size());
    for (size_t i = 0; i < s.size(); i++) { double t = (double)i / rate; inv[s.size() - 1 - i] = (float)(s[i] * exp(-(T - t) / L)); }
    size_t N = 1; while (N < y.size() + inv.size()) N <<= 1;
    std::vector<float> a = y, b = inv, ar, ai, br, bi;
    fft_mag(a, N, ar, ai); fft_mag(b, N, br, bi);
    // multiply (packed format: [0] holds DC re and Nyquist in im)
    std::vector<float> cr(N / 2), ci(N / 2);
    cr[0] = ar[0] * br[0]; ci[0] = ai[0] * bi[0];
    for (size_t k = 1; k < N / 2; k++) { cr[k] = ar[k] * br[k] - ai[k] * bi[k]; ci[k] = ar[k] * bi[k] + ai[k] * br[k]; }
    int lg = (int)lround(log2((double)N));
    FFTSetup st = vDSP_create_fftsetup(lg, kFFTRadix2);
    DSPSplitComplex z = { cr.data(), ci.data() };
    vDSP_fft_zrip(st, &z, 1, lg, kFFTDirection_Inverse);
    std::vector<float> h(N);
    vDSP_ztoc(&z, 1, (DSPComplex *)h.data(), 2, N / 2);
    vDSP_destroy_fftsetup(st);
    size_t pk = 0; float pv = 0;
    for (size_t i = 0; i < N; i++) if (fabsf(h[i]) > pv) { pv = fabsf(h[i]); pk = i; }
    // linear IR window: 2 ms before the peak to 60 ms after (keeps the desk / near reflections: a listening trend)
    size_t pre = rate / 500, len = (size_t)(0.060 * rate);
    size_t W = 1; while (W < (pre + len) * 2) W <<= 1;
    W = std::max<size_t>(W, 16384);
    std::vector<float> w(W, 0);
    for (size_t i = 0; i < pre + len && pk + i >= pre && pk - pre + i < N; i++) {
        double win = i < pre ? 0.5 - 0.5 * cos(M_PI * i / pre) : (i > pre + len * 3 / 4 ? 0.5 + 0.5 * cos(M_PI * (i - pre - len * 3 / 4) / (len / 4.0)) : 1);
        w[i] = (float)(h[pk - pre + i] * win);
    }
    std::vector<float> hr, hi;
    fft_mag(w, W, hr, hi);
    auto band = [&](double fc) {
        double lo = fc / pow(2, 1 / 6.0), hi2 = fc * pow(2, 1 / 6.0), e = 0; int n = 0;
        for (size_t k = 1; k < W / 2; k++) { double f = (double)k * rate / W; if (f >= lo && f < hi2) { e += hr[k] * hr[k] + hi[k] * hi[k]; n++; } }
        return n ? 10 * log10(e / n + 1e-30) : -999.0;
    };
    double ref = band(1000);
    static const double fcs[] = { 50, 63, 80, 100, 125, 160, 200, 250, 315, 400, 500, 630, 800, 1000, 1250, 1600, 2000, 2500, 3150,
                                  4000, 5000, 6300, 8000, 10000, 12500, 16000 };
    printf("# %s: rate %u, IR peak at %.3f s, level %.1f dB\n", path, rate, (double)pk / rate, 20 * log10(pv + 1e-12));
    for (double fc : fcs) printf("%7.0f %6.1f\n", fc, band(fc) - ref);
    return 0;
}

int main(int argc, char **argv)
{
    @autoreleasepool {
        if (argc >= 3 && !strcmp(argv[1], "gen")) {
            uint32_t rate = argc > 3 ? (uint32_t)atoi(argv[3]) : 48000;
            std::vector<float> s = sweep(rate), out((size_t)((T + 2 * PAD) * rate) * 2, 0);
            for (size_t i = 0; i < s.size(); i++) out[((size_t)(PAD * rate) + i) * 2] = out[((size_t)(PAD * rate) + i) * 2 + 1] = s[i];
            write_wav(argv[2], out, 2, rate);
            return 0;
        }
        if (argc >= 4 && !strcmp(argv[1], "rec")) return record(argv[2], atof(argv[3]));
        if (argc >= 3 && !strcmp(argv[1], "ana")) return analyse(argv[2]);
        fprintf(stderr, "usage: zbmeasure gen <wav> [rate] | rec <wav> <secs> | ana <wav>\n");
        return 2;
    }
}
