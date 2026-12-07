// zbmeasure: acoustic response of the built-in speakers as heard by the built-in microphone (a trend, not a calibrated
// measurement: the MEMS mics sit in the same chassis and have their own response; compare runs with each other).
//   zbmeasure gen <sweep.wav> [rate]          exponential sine sweep 20 Hz..20 kHz, 8 s, -12 dBFS, 1 s silence each side
//   zbmeasure rec <out.wav> <seconds>         record the default input (all channels, float) for N seconds
//   zbmeasure ana <rec.wav> [rate]            Farina deconvolution -> impulse response -> 1/3-octave levels (dB re 1 kHz)
#import <Foundation/Foundation.h>
#import <AudioToolbox/AudioToolbox.h>
#import <Accelerate/Accelerate.h>
#include <vector>
#include <string>
#include <algorithm>
#include <mach/mach_time.h>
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
struct Rec { std::vector<float> data; size_t want; int ch; bool done; uint64_t host; };
static void rec_cb(void *u, AudioQueueRef q, AudioQueueBufferRef b, const AudioTimeStamp *ts, UInt32, const AudioStreamPacketDescription *)
{
    Rec *r = (Rec *)u;
    if (r->data.empty() && ts) r->host = ts->mHostTime;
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
    if (getenv("ZB_RATE")) {   // e.g. 48000: same rate (and codec clock) as the speaker output, for zbmeasure dist
        Float64 want = atof(getenv("ZB_RATE"));
        AudioObjectSetPropertyData(dev, &a, 0, NULL, sizeof want, &want);
        usleep(300000);
    }
    AudioObjectGetPropertyData(dev, &a, 0, NULL, &sz, &rate);
    int ch = 2;
    AudioStreamBasicDescription f = { rate, kAudioFormatLinearPCM, kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked, (UInt32)(4 * ch), 1,
                                      (UInt32)(4 * ch), (UInt32)ch, 32, 0 };
    Rec r; r.want = (size_t)(secs * rate) * ch; r.ch = ch; r.done = false; r.host = 0; r.data.reserve(r.want);
    AudioQueueRef q;
    OSStatus e = AudioQueueNewInput(&f, rec_cb, &r, CFRunLoopGetCurrent(), kCFRunLoopCommonModes, 0, &q);
    if (e) { fprintf(stderr, "AudioQueueNewInput %d\n", (int)e); return 1; }
    for (int i = 0; i < 4; i++) { AudioQueueBufferRef b; AudioQueueAllocateBuffer(q, 4096 * 4 * ch, &b); AudioQueueEnqueueBuffer(q, b, 0, NULL); }
    if ((e = AudioQueueStart(q, NULL))) { fprintf(stderr, "AudioQueueStart %d (microphone permission?)\n", (int)e); return 1; }
    while (!r.done) CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.1, false);
    AudioQueueStop(q, true); AudioQueueDispose(q, true);
    float pk = 0; for (float v : r.data) pk = std::max(pk, fabsf(v));
    write_wav(path, r.data, ch, (uint32_t)rate);
    std::string hp = std::string(path) + ".host";
    if (FILE *h = fopen(hp.c_str(), "w")) { fprintf(h, "%llu\n", (unsigned long long)r.host); fclose(h); }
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

// ---- distortion: mic vs. what the DSP sent ---------------------------------------------------------------------------
// The linear part of the path (speaker + chassis + room + mic) is H = Sxy / Sxx over the whole take. In each 85 ms frame
// the residual E = Y - H X is what the reference cannot explain: background noise plus non-linear distortion (rattle,
// buzz, clipping). Noise does not grow with level; distortion does. So compare loud frames with medium ones per band.
static uint64_t read_host(const char *p) { FILE *f = fopen(p, "r"); unsigned long long v = 0; if (f) { fscanf(f, "%llu", &v); fclose(f); } return v; }
static int dist(const char *micPath, const char *refPath)
{
    std::vector<float> y, x; uint32_t ry = 0, rx = 0;
    if (!read_wav(micPath, y, ry) || !read_wav(refPath, x, rx)) { fprintf(stderr, "cannot read inputs\n"); return 1; }
    if (ry != rx) { fprintf(stderr, "rates differ (%u vs %u): record with ZB_RATE=%u\n", ry, rx, rx); return 1; }
    float clip = 0; size_t nclip = 0;
    for (float v : y) { clip = std::max(clip, fabsf(v)); if (fabsf(v) > 0.99f) nclip++; }
    mach_timebase_info_data_t tb; mach_timebase_info(&tb);
    uint64_t hy = read_host((std::string(micPath) + ".host").c_str()), hx = read_host((std::string(refPath) + ".host").c_str());
    double dt = ((double)hx - (double)hy) * tb.numer / tb.denom / 1e9;   // ref start relative to mic start, s
    long maxLag = rx / 5;
    if (!hy || !hx || fabs(dt) > 10) {   // input queue host times are not always valid: fall back to a wide search
        dt = getenv("ZB_OFFSET") ? atof(getenv("ZB_OFFSET")) : 1.6;
        maxLag = rx;
    }
    long coarse = lround(dt * rx);
    // fine alignment: cross-correlation of 2^17 samples of the reference against the mic around the coarse offset
    const long M = 1 << 17, S = 1 << 18;
    long x0 = std::max(0L, -coarse) + rx;   // reference segment start (skip 1 s)
    if (x0 + M > (long)x.size()) { fprintf(stderr, "takes do not overlap enough (offset %.2f s)\n", dt); return 1; }
    std::vector<float> xa(S, 0), ya(S, 0), xr, xi, yr, yi;
    for (long i = 0; i < M; i++) xa[i] = x[x0 + i];
    long ystart = x0 + coarse - maxLag;
    for (long i = 0; i < S && ystart + i < (long)y.size(); i++) if (ystart + i >= 0) ya[i] = y[ystart + i];
    fft_mag(xa, S, xr, xi); fft_mag(ya, S, yr, yi);
    std::vector<float> cr(S / 2), ci(S / 2);
    cr[0] = xr[0] * yr[0]; ci[0] = xi[0] * yi[0];
    for (long k = 1; k < S / 2; k++) { cr[k] = xr[k] * yr[k] + xi[k] * yi[k]; ci[k] = xr[k] * yi[k] - xi[k] * yr[k]; }   // conj(X) Y
    int lg = 18; FFTSetup st = vDSP_create_fftsetup(lg, kFFTRadix2);
    DSPSplitComplex z = { cr.data(), ci.data() };
    vDSP_fft_zrip(st, &z, 1, lg, kFFTDirection_Inverse);
    std::vector<float> c(S); vDSP_ztoc(&z, 1, (DSPComplex *)c.data(), 2, S / 2); vDSP_destroy_fftsetup(st);
    long best = 0; float bv = 0;
    for (long l = 0; l <= 2 * maxLag; l++) if (fabsf(c[l]) > bv) { bv = fabsf(c[l]); best = l; }
    long off = ystart + best - x0;   // y[i + off] ~ x[i]
    printf("# mic %s, ref %s: host offset %.3f s, acoustic+buffer delay %.1f ms, mic peak %.1f dBFS (%zu samples >= -0.1 dBFS)\n",
           micPath, refPath, dt, (off - coarse) * 1000.0 / rx, 20 * log10(clip + 1e-9), nclip);
    // Welch estimate of H
    const int F = 4096, HOP = 2048; int lgF = 12;
    FFTSetup sf = vDSP_create_fftsetup(lgF, kFFTRadix2);
    std::vector<float> win(F); for (int i = 0; i < F; i++) win[i] = 0.5f - 0.5f * cosf(2 * M_PI * i / F);
    long i0 = std::max(0L, -off), i1 = std::min((long)x.size(), (long)y.size() - off) - F;
    auto frame = [&](const std::vector<float> &v, long s0, std::vector<float> &re, std::vector<float> &im) {
        std::vector<float> b(F); for (int i = 0; i < F; i++) b[i] = v[s0 + i] * win[i];
        re.assign(F / 2, 0); im.assign(F / 2, 0); DSPSplitComplex zz = { re.data(), im.data() };
        vDSP_ctoz((const DSPComplex *)b.data(), 2, &zz, 1, F / 2); vDSP_fft_zrip(sf, &zz, 1, lgF, kFFTDirection_Forward);
        re[0] = 0; im[0] = 0;   // drop DC / Nyquist pack
    };
    std::vector<double> sxx(F / 2, 0), sxyr(F / 2, 0), sxyi(F / 2, 0);
    std::vector<float> ar, ai, br, bi;
    for (long s0 = i0; s0 < i1; s0 += HOP) {
        frame(x, s0, ar, ai); frame(y, s0 + off, br, bi);
        for (int k = 1; k < F / 2; k++) { sxx[k] += ar[k] * ar[k] + ai[k] * ai[k]; sxyr[k] += ar[k] * br[k] + ai[k] * bi[k]; sxyi[k] += ar[k] * bi[k] - ai[k] * br[k]; }
    }
    std::vector<double> syy(F / 2, 0);
    for (long s0 = i0; s0 < i1; s0 += HOP) { frame(y, s0 + off, br, bi); for (int k = 1; k < F / 2; k++) syy[k] += br[k] * br[k] + bi[k] * bi[k]; }
    {
        printf("# coherence (1 = fully explained by the reference):");
        const double ed[] = { 60, 125, 250, 500, 1000, 2000, 4000, 8000, 12000 };
        for (int b = 0; b + 1 < 9; b++) {
            double a = 0, c2 = 0;
            for (int k = 1; k < F / 2; k++) { double fq = (double)k * rx / F; if (fq >= ed[b] && fq < ed[b + 1]) { a += sxyr[k] * sxyr[k] + sxyi[k] * sxyi[k]; c2 += sxx[k] * syy[k]; } }
            printf(" %g:%.2f", ed[b], c2 > 0 ? a / c2 : 0);
        }
        printf("\n");
    }
    std::vector<double> hr(F / 2, 0), hi(F / 2, 0);
    for (int k = 1; k < F / 2; k++) if (sxx[k] > 0) { hr[k] = sxyr[k] / sxx[k]; hi[k] = sxyi[k] / sxx[k]; }
    struct Band { const char *name; double lo, hi; };
    const Band bands[] = { { "60-250", 60, 250 }, { "250-1k", 250, 1000 }, { "1k-4k", 1000, 4000 }, { "4k-12k", 4000, 12000 } };
    const int NB = 4;
    struct Fr { double t, lvl, sig[NB], res[NB]; };
    std::vector<Fr> fr;
    for (long s0 = i0; s0 < i1; s0 += HOP) {
        frame(x, s0, ar, ai); frame(y, s0 + off, br, bi);
        Fr f = { (double)s0 / rx, 0, {0}, {0} };
        double e = 0; for (int i = 0; i < F; i++) e += (double)x[s0 + i] * x[s0 + i];
        f.lvl = 10 * log10(e / F + 1e-20);
        for (int k = 1; k < F / 2; k++) {
            double fq = (double)k * rx / F;
            double pr = hr[k] * ar[k] - hi[k] * ai[k], pi = hr[k] * ai[k] + hi[k] * ar[k];
            double er = br[k] - pr, ei = bi[k] - pi;
            for (int b = 0; b < NB; b++) if (fq >= bands[b].lo && fq < bands[b].hi) { f.sig[b] += pr * pr + pi * pi; f.res[b] += er * er + ei * ei; }
        }
        fr.push_back(f);
    }
    vDSP_destroy_fftsetup(sf);
    std::vector<double> lv; for (auto &f : fr) if (f.lvl > -70) lv.push_back(f.lvl);
    if (lv.size() < 20) { printf("too little signal\n"); return 0; }
    std::sort(lv.begin(), lv.end());
    double p50 = lv[lv.size() / 2], p90 = lv[lv.size() * 9 / 10];
    printf("# reference RMS per frame: median %.1f dBFS, loudest 10%% above %.1f dBFS\n", p50, p90);
    printf("# residual / explained (dB), lower is cleaner. Distortion shows as loud > medium.\n%-10s %8s %8s %8s\n", "band", "medium", "loud", "change");
    for (int b = 0; b < NB; b++) {
        double sm = 0, rm = 0, sl = 0, rl = 0;
        for (auto &f : fr) {
            if (f.lvl >= p50 - 3 && f.lvl <= p50 + 3) { sm += f.sig[b]; rm += f.res[b]; }
            if (f.lvl >= p90) { sl += f.sig[b]; rl += f.res[b]; }
        }
        double m = 10 * log10(rm / (sm + 1e-30) + 1e-30), l = 10 * log10(rl / (sl + 1e-30) + 1e-30);
        printf("%-10s %8.1f %8.1f %+8.1f\n", bands[b].name, m, l, l - m);
    }
    // worst loud moments (low band, where rattle and over-excursion live)
    std::vector<const Fr *> loud; for (auto &f : fr) if (f.lvl >= p90) loud.push_back(&f);
    std::sort(loud.begin(), loud.end(), [](const Fr *a, const Fr *b) { return a->res[0] / (a->sig[0] + 1e-30) > b->res[0] / (b->sig[0] + 1e-30); });
    printf("# worst loud frames, 60-250 Hz residual:");
    for (size_t i = 0; i < std::min<size_t>(5, loud.size()); i++) printf("  %.1fs %+.1fdB", loud[i]->t, 10 * log10(loud[i]->res[0] / (loud[i]->sig[0] + 1e-30)));
    printf("\n");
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
        if (argc >= 4 && !strcmp(argv[1], "dist")) return dist(argv[2], argv[3]);
        fprintf(stderr, "usage: zbmeasure gen <wav> [rate] | rec <wav> <secs> | ana <wav>\n");
        return 2;
    }
}
