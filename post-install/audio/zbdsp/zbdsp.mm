// zbdsp: BetterAudio's speaker DSP (dsp/SpeakerDsp.h, unchanged from the Windows APO) for the built-in speakers on macOS.
//
// How the audio gets through, with no driver:
//   apps -> (CoreAudio process tap, global, muted while tapped) -> zbdsp IOProc: SpeakerDsp -> Built-in Output
// The tap and a private aggregate device (tap as input, Built-in Output as output) exist only while the default output is
// Built-in Output with the internal-speaker data source. Headphones, HDMI, Bluetooth: the tap is removed and apps play
// directly, untouched. If zbdsp exits or crashes, CoreAudio destroys its tap and aggregate with it, and audio goes
// straight to the speakers again (no DSP, still protected by the amps' own firmware).
//
// The macOS volume (Built-in Output) is applied after the DSP, like Windows' hardware volume: hwVolume = true, so the
// excursion and thermal models are scaled by it and loudness compensation follows it.
//
// Config: ~/Library/Application Support/zbdsp/betteraudio.ini (BetterAudio format), reloaded within a second of a save.
// Needs "System Audio Recording" permission (asked once).
//   zbdsp [-v] [--config path]      run (LaunchAgent)
//   zbdsp --render in.wav out.wav    offline: 48 kHz stereo float/16-bit WAV through the DSP, for listening tests
#import <Foundation/Foundation.h>
#import <CoreAudio/CoreAudio.h>
#import <CoreAudio/AudioHardwareTapping.h>
#import <CoreAudio/CATapDescription.h>
#include <dlfcn.h>
#include <signal.h>
#include <sys/stat.h>
#include <atomic>
#include <fstream>
#include <sstream>
#include <string>
#include "dsp/SpeakerDsp.h"

using namespace ba;

static int g_verbose;
static void logf(const char *fmt, ...) __attribute__((format(printf, 1, 2)));
static void logf(const char *fmt, ...)
{
    char ts[32]; time_t t = time(NULL); strftime(ts, sizeof ts, "%m-%d %H:%M:%S", localtime(&t));
    va_list ap; va_start(ap, fmt);
    fprintf(stdout, "%s ", ts); vfprintf(stdout, fmt, ap); fputc('\n', stdout); fflush(stdout);
    va_end(ap);
}

// ---- config (same keys as BetterAudioSensor's LoadConfig) ----------------------------------------------------------
static std::string Trim(const std::string &s)
{
    size_t a = s.find_first_not_of(" \t\r\n");
    if (a == std::string::npos) return {};
    return s.substr(a, s.find_last_not_of(" \t\r\n") - a + 1);
}
static std::string Lower(std::string s) { for (auto &c : s) c = (char)tolower((unsigned char)c); return s; }
static int ParseFilterType(const std::string &t)
{
    std::string l = Lower(t);
    return l == "peak" ? FT_PEAK : l == "lowshelf" ? FT_LOWSHELF : l == "highshelf" ? FT_HIGHSHELF :
           l == "lowpass" ? FT_LOWPASS : l == "highpass" ? FT_HIGHPASS : FT_NONE;
}
static bool LoadConfig(const std::string &path, DspParams &out, std::string &err)
{
    std::ifstream f(path);
    if (!f) { err = "cannot open " + path; return false; }
    DspParams p = DefaultParams();
    p.numEq = 0;
    bool sawEq = false;
    struct K { const char *n; float *d; } keys[] = {
        { "pregaindb", &p.preGainDb }, { "hpfhz", &p.hpfHz }, { "vbcutoffhz", &p.vbCutoffHz }, { "vbamount", &p.vbAmount },
        { "loudnessamount", &p.loudnessAmount }, { "loudnessshelfhz", &p.loudnessShelfHz }, { "width", &p.width },
        { "widthhz", &p.widthHz }, { "densityamount", &p.densityAmount }, { "densitylowhz", &p.densityLowHz },
        { "densityhighhz", &p.densityHighHz }, { "exciteramount", &p.exciterAmount }, { "exciterhz", &p.exciterHz },
        { "autoeqamount", &p.autoEqAmount }, { "autoeqmaxdb", &p.autoEqMaxDb }, { "deharshamount", &p.deHarshAmount },
        { "vocalamount", &p.vocalAmount }, { "dialogueamount", &p.dialogueAmount }, { "leveleramount", &p.levelerAmount },
        { "speakerfshz", &p.speakerFsHz }, { "speakerq", &p.speakerQ }, { "excursionlimitdbfs", &p.excursionLimitDbfs },
        { "excursionxoverhz", &p.excursionXoverHz }, { "excursionreleasems", &p.excursionReleaseMs }, { "reohm", &p.reOhm },
        { "fullscalevpeak", &p.fullScaleVpeak }, { "rthvc", &p.rthVc }, { "tauvc", &p.tauVc }, { "rthmag", &p.rthMag },
        { "taumag", &p.tauMag }, { "tstartc", &p.tStartC }, { "tmaxc", &p.tMaxC }, { "maxthermalattendb", &p.maxThermalAttenDb },
        { "ambientk", &p.ambientK }, { "ambientoffsetc", &p.ambientOffsetC }, { "ambientfallbackc", &p.ambientFallbackC },
        { "limiterceilingdb", &p.limiterCeilingDb }, { "limiterreleasems", &p.limiterReleaseMs },
    };
    std::string line;
    int no = 0;
    while (std::getline(f, line)) {
        ++no;
        size_t h = line.find_first_of("#;");
        if (h != std::string::npos) line.resize(h);
        line = Trim(line);
        if (line.empty() || line[0] == '[') continue;
        size_t e = line.find('=');
        if (e == std::string::npos) continue;
        std::string key = Lower(Trim(line.substr(0, e))), val = Trim(line.substr(e + 1));
        if (key == "enabled") { p.enabled = atoi(val.c_str()) != 0; continue; }
        if (key == "vbenabled") { p.vbEnabled = atoi(val.c_str()) != 0; continue; }
        if (key == "eq") {
            sawEq = true;
            std::stringstream ss(val);
            std::string t, fr, g, q;
            std::getline(ss, t, ','); std::getline(ss, fr, ','); std::getline(ss, g, ','); std::getline(ss, q, ',');
            int type = ParseFilterType(Trim(t));
            if (type == FT_NONE || p.numEq >= kMaxEq) { err = "bad eq line " + std::to_string(no); return false; }
            p.eq[p.numEq++] = { type, (float)atof(fr.c_str()), (float)atof(g.c_str()), q.empty() ? 0.707f : (float)atof(q.c_str()) };
            continue;
        }
        bool found = false;
        for (auto &k : keys) if (key == k.n) { *k.d = (float)atof(val.c_str()); found = true; break; }
        if (!found && key != "endpointmatch" && key != "thermalzone") logf("config: unknown key '%s' line %d (ignored)", key.c_str(), no);
    }
    if (!sawEq) { DspParams d = DefaultParams(); p.numEq = d.numEq; memcpy(p.eq, d.eq, sizeof p.eq); }
    Sanitize(p);
    out = p;
    return true;
}

// ---- shared state between the control loop and the IO thread (no locks on the IO side) ------------------------------
struct Env { float volumeDb; int muted; float zoneC; };
static SpeakerDsp g_dsp;
static DspParams g_pending[2];
static std::atomic<int> g_paramsGen{0};   // even: g_pending[gen/2 & 1] is ready
static Env g_envSlot[2];
static std::atomic<int> g_envGen{0};
static std::atomic<uint64_t> g_frames{0};
static std::atomic<int> g_peakMilli{0};

static void publish_params(const DspParams &p)
{
    int gen = g_paramsGen.load() + 1;
    g_pending[gen & 1] = p;
    g_paramsGen.store(gen, std::memory_order_release);
}
static void publish_env(Env e)
{
    int gen = g_envGen.load() + 1;
    g_envSlot[gen & 1] = e;
    g_envGen.store(gen, std::memory_order_release);
}

// Output capture for acoustic checks (zbmeasure dist): `kill -USR1 <zbdsp>` records the next kCapSecs of what the DSP
// sends to the speakers, with the host time of its first sample, to ~/Library/Application Support/zbdsp/capture.wav.
static const int kCapSecs = 30;
static float *g_cap;
static size_t g_capWant;
static std::atomic<size_t> g_capPos{0};
static std::atomic<int> g_capState{0};   // 0 idle, 1 armed, 2 recording, 3 done
static uint64_t g_capHost;
static volatile sig_atomic_t g_capReq;
static void on_usr1(int) { g_capReq = 1; }

static OSStatus io_proc(AudioObjectID, const AudioTimeStamp *, const AudioBufferList *in, const AudioTimeStamp *,
                        AudioBufferList *out, const AudioTimeStamp *outTime, void *)
{
    static int seenParams = 0, seenEnv = 0;
    static float scratch[4096 * 2];
    int pg = g_paramsGen.load(std::memory_order_acquire);
    if (pg != seenParams) { g_dsp.SetParams(g_pending[pg & 1]); seenParams = pg; }
    int eg = g_envGen.load(std::memory_order_acquire);
    if (eg != seenEnv) { Env e = g_envSlot[eg & 1]; g_dsp.SetEnvironment(e.zoneC, e.volumeDb, e.muted, true); seenEnv = eg; }

    // output: Built-in, interleaved stereo float in one buffer (AppleHDA); input: the tap (stereo float)
    for (UInt32 b = 0; b < out->mNumberBuffers; b++) memset(out->mBuffers[b].mData, 0, out->mBuffers[b].mDataByteSize);
    if (!in || !in->mNumberBuffers || !out->mNumberBuffers) return noErr;
    const AudioBuffer &ib = in->mBuffers[0];
    AudioBuffer &ob = out->mBuffers[0];
    UInt32 ich = ib.mNumberChannels ? ib.mNumberChannels : 2, och = ob.mNumberChannels ? ob.mNumberChannels : 2;
    UInt32 frames = std::min<UInt32>(ib.mDataByteSize / (4 * ich), ob.mDataByteSize / (4 * och));
    frames = std::min<UInt32>(frames, 4096);
    const float *src = (const float *)ib.mData;
    if (in->mNumberBuffers >= 2 && ich == 1) {   // non-interleaved tap
        const float *r = (const float *)in->mBuffers[1].mData;
        for (UInt32 i = 0; i < frames; i++) { scratch[2 * i] = src[i]; scratch[2 * i + 1] = r[i]; }
    } else {
        for (UInt32 i = 0; i < frames; i++) { scratch[2 * i] = src[i * ich]; scratch[2 * i + 1] = src[i * ich + (ich > 1)]; }
    }
    g_dsp.Process(scratch, frames);
    float *dst = (float *)ob.mData;
    float peak = 0;
    for (UInt32 i = 0; i < frames; i++) {
        float l = scratch[2 * i], r = scratch[2 * i + 1];
        if (!(l == l) || !(r == r)) l = r = 0;   // never pass NaN to the amps
        l = std::min(1.0f, std::max(-1.0f, l)); r = std::min(1.0f, std::max(-1.0f, r));
        dst[i * och] = l;
        if (och > 1) dst[i * och + 1] = r;
        peak = std::max(peak, std::max(fabsf(l), fabsf(r)));
    }
    int cs = g_capState.load(std::memory_order_acquire);
    if (cs == 1) { g_capHost = outTime ? outTime->mHostTime : 0; g_capPos.store(0); g_capState.store(cs = 2); }
    if (cs == 2) {
        size_t p = g_capPos.load(std::memory_order_relaxed), n = std::min<size_t>(frames, g_capWant - p);
        for (size_t i = 0; i < n; i++) { g_cap[2 * (p + i)] = dst[i * och]; g_cap[2 * (p + i) + 1] = och > 1 ? dst[i * och + 1] : dst[i * och]; }
        g_capPos.store(p + n, std::memory_order_relaxed);
        if (p + n >= g_capWant) g_capState.store(3, std::memory_order_release);
    }
    g_frames.fetch_add(frames, std::memory_order_relaxed);
    int pm = (int)(peak * 1000);
    if (pm > g_peakMilli.load(std::memory_order_relaxed)) g_peakMilli.store(pm, std::memory_order_relaxed);
    return noErr;
}

// ---- CoreAudio helpers -----------------------------------------------------------------------------------------------
static AudioObjectPropertyAddress addr(AudioObjectPropertySelector s, AudioObjectPropertyScope sc = kAudioObjectPropertyScopeGlobal,
                                       AudioObjectPropertyElement e = kAudioObjectPropertyElementMain)
{
    return { s, sc, e };
}
template <typename T> static bool get(AudioObjectID o, AudioObjectPropertyAddress a, T &v)
{
    UInt32 sz = sizeof v;
    return AudioObjectGetPropertyData(o, &a, 0, NULL, &sz, &v) == noErr;
}
static AudioObjectID default_output(void)
{
    AudioObjectID d = 0;
    get(kAudioObjectSystemObject, addr(kAudioHardwarePropertyDefaultOutputDevice), d);
    return d;
}
static bool is_builtin_speaker(AudioObjectID d)
{
    UInt32 transport = 0, src = 0;
    if (!d || !get(d, addr(kAudioDevicePropertyTransportType), transport) || transport != kAudioDeviceTransportTypeBuiltIn) return false;
    UInt32 sz = 0;
    AudioObjectPropertyAddress sa = addr(kAudioDevicePropertyStreams, kAudioObjectPropertyScopeOutput);
    if (AudioObjectGetPropertyDataSize(d, &sa, 0, NULL, &sz) || !sz) return false;
    // AppleHDA: 'ispk' internal speakers, 'hdpn' headphones. No data source property: treat as speakers.
    if (get(d, addr(kAudioDevicePropertyDataSource, kAudioObjectPropertyScopeOutput), src) && src != 'ispk') return false;
    return true;
}
static NSString *device_uid(AudioObjectID d)
{
    CFStringRef s = NULL;
    if (!get(d, addr(kAudioDevicePropertyDeviceUID), s) || !s) return nil;
    return (__bridge_transfer NSString *)s;
}
static Env read_env(AudioObjectID d)
{
    Env e = { 0, 0, NAN };
    Float32 db = 0; UInt32 m = 0;
    if (get(d, addr(kAudioDevicePropertyVolumeDecibels, kAudioObjectPropertyScopeOutput), db) ||
        get(d, addr(kAudioDevicePropertyVolumeDecibels, kAudioObjectPropertyScopeOutput, 1), db)) e.volumeDb = db;
    if (get(d, addr(kAudioDevicePropertyMute, kAudioObjectPropertyScopeOutput), m)) e.muted = m != 0;
    return e;
}

// Hottest measured voice coil (amps' Protect Lite TEMP_COIL_C, published by zbampctl daemon), or NaN when stale / idle.
// Used as the thermal model's ambient: the model then adds its own heating on top, which errs on the safe side.
static float coil_temp_c(void)
{
    NSDictionary *d = [NSDictionary dictionaryWithContentsOfFile:@"/var/run/zbamp-status.plist"];
    if (!d || fabs([d[@"updated"] doubleValue] - (double)time(NULL)) > 15) return NAN;
    float best = NAN;
    for (NSNumber *n in d[@"coilC"]) {
        float c = n.floatValue;
        if (c > -20 && c < 200 && !(best >= c)) best = c;
    }
    return best;
}

// System Audio Recording permission (TCC service kTCCServiceAudioCapture), as Apple's process-tap sample apps do.
static int tcc_audio_capture(bool request)
{
    void *h = dlopen("/System/Library/PrivateFrameworks/TCC.framework/Versions/A/TCC", RTLD_NOW);
    if (!h) return -1;
    typedef int (*Preflight)(CFStringRef, CFDictionaryRef);
    typedef void (*Request)(CFStringRef, CFDictionaryRef, void (^)(BOOL));
    auto pre = (Preflight)dlsym(h, "TCCAccessPreflight");
    auto req = (Request)dlsym(h, "TCCAccessRequest");
    if (!pre) return -1;
    int st = pre(CFSTR("kTCCServiceAudioCapture"), NULL);   // 0 granted, 1 denied, 2 unknown
    if (st != 0 && request && req) {   // also after a "denied" preflight: a never-asked launchd agent can read as denied
        dispatch_semaphore_t s = dispatch_semaphore_create(0);
        __block BOOL ok = NO;
        req(CFSTR("kTCCServiceAudioCapture"), NULL, ^(BOOL g) { ok = g; dispatch_semaphore_signal(s); });
        dispatch_semaphore_wait(s, dispatch_time(DISPATCH_TIME_NOW, 120 * NSEC_PER_SEC));
        st = ok ? 0 : 1;
    }
    return st;
}

struct Route {
    AudioObjectID tap = 0, agg = 0, out = 0;
    AudioDeviceIOProcID proc = NULL;
};
static void route_down(Route &r)
{
    if (r.agg && r.proc) { AudioDeviceStop(r.agg, r.proc); AudioDeviceDestroyIOProcID(r.agg, r.proc); }
    if (r.agg) AudioHardwareDestroyAggregateDevice(r.agg);
    if (r.tap) AudioHardwareDestroyProcessTap(r.tap);
    if (r.tap) logf("route: off (apps play directly)");
    r = Route();
}
static bool route_up(Route &r, AudioObjectID out)
{
    NSString *outUID = device_uid(out);
    if (!outUID) return false;
    AudioObjectID self = 0;
    pid_t pid = getpid();
    AudioObjectPropertyAddress pa = addr(kAudioHardwarePropertyTranslatePIDToProcessObject);
    UInt32 sz = sizeof self;
    AudioObjectGetPropertyData(kAudioObjectSystemObject, &pa, sizeof pid, &pid, &sz, &self);
    NSArray *exclude = self ? @[ @(self) ] : @[];
    CATapDescription *desc = [[CATapDescription alloc] initStereoGlobalTapButExcludeProcesses:exclude];
    desc.name = @"zbdsp";
    desc.privateTap = YES;
    desc.muteBehavior = CATapMutedWhenTapped;   // apps are silent on the device only while we read the tap
    NSString *tapUID = desc.UUID.UUIDString;
    OSStatus e = AudioHardwareCreateProcessTap(desc, &r.tap);
    if (e) { logf("route: process tap failed (%d)", (int)e); r.tap = 0; return false; }
    NSDictionary *agg = @{
        @kAudioAggregateDeviceNameKey : @"zbdsp",
        @kAudioAggregateDeviceUIDKey : [NSString stringWithFormat:@"zbdsp-%d", pid],
        @kAudioAggregateDeviceIsPrivateKey : @YES,
        @kAudioAggregateDeviceMainSubDeviceKey : outUID,
        @kAudioAggregateDeviceSubDeviceListKey : @[ @{ @kAudioSubDeviceUIDKey : outUID } ],
        @kAudioAggregateDeviceTapListKey : @[ @{ @kAudioSubTapUIDKey : tapUID, @kAudioSubTapDriftCompensationKey : @YES } ],
        @kAudioAggregateDeviceTapAutoStartKey : @YES,
    };
    if ((e = AudioHardwareCreateAggregateDevice((__bridge CFDictionaryRef)agg, &r.agg))) {
        logf("route: aggregate failed (%d)", (int)e); route_down(r); return false;
    }
    Float64 fs = 48000;
    get(r.agg, addr(kAudioDevicePropertyNominalSampleRate), fs);
    g_dsp.Prepare(fs, 2);
    if ((e = AudioDeviceCreateIOProcID(r.agg, io_proc, NULL, &r.proc)) || (e = AudioDeviceStart(r.agg, r.proc))) {
        logf("route: start failed (%d)", (int)e); route_down(r); return false;
    }
    r.out = out;
    logf("route: on (%.0f Hz, DSP latency %d samples)", fs, g_dsp.LatencySamples());
    return true;
}

// ---- offline render --------------------------------------------------------------------------------------------------
static int render(const char *inPath, const char *outPath, const DspParams &p)
{
    FILE *f = fopen(inPath, "rb");
    if (!f) { perror(inPath); return 1; }
    fseek(f, 0, SEEK_END); long n = ftell(f); fseek(f, 0, SEEK_SET);
    std::vector<uint8_t> d(n);
    if (fread(d.data(), 1, n, f) != (size_t)n) { fclose(f); return 1; }
    fclose(f);
    if (n < 44 || memcmp(d.data(), "RIFF", 4) || memcmp(d.data() + 8, "WAVE", 4)) { fprintf(stderr, "not a WAV\n"); return 1; }
    int fmt = 0, ch = 0, bits = 0; uint32_t rate = 0; const uint8_t *pcm = NULL; uint32_t len = 0;
    for (long pos = 12; pos + 8 <= n;) {
        uint32_t cl; memcpy(&cl, &d[pos + 4], 4);
        if (!memcmp(&d[pos], "fmt ", 4)) { fmt = d[pos + 8] | d[pos + 9] << 8; ch = d[pos + 10]; memcpy(&rate, &d[pos + 12], 4); bits = d[pos + 22]; }
        if (!memcmp(&d[pos], "data", 4)) { pcm = &d[pos + 8]; len = (uint32_t)std::min<long>(cl, n - pos - 8); }
        pos += 8 + cl + (cl & 1);
    }
    if (fmt == 0xFFFE) fmt = bits == 32 ? 3 : 1;
    if (!pcm || ch < 1 || ch > 2 || !((fmt == 1 && bits == 16) || (fmt == 3 && bits == 32))) {
        fprintf(stderr, "need 16-bit PCM or 32-bit float, mono/stereo\n"); return 1;
    }
    uint32_t frames = len / (ch * bits / 8);
    std::vector<float> buf((size_t)frames * 2);
    for (uint32_t i = 0; i < frames; i++)
        for (int c = 0; c < 2; c++) {
            int sc = c < ch ? c : 0;
            buf[2 * i + c] = fmt == 1 ? (int16_t)(pcm[(i * ch + sc) * 2] | pcm[(i * ch + sc) * 2 + 1] << 8) / 32768.0f
                                      : ((const float *)pcm)[i * ch + sc];
        }
    SpeakerDsp dsp;
    dsp.Prepare(rate, 2);
    dsp.SetParams(p);
    dsp.SetEnvironment(NAN, 0, false, true);
    for (uint32_t i = 0; i < frames; i += 512) dsp.Process(&buf[2 * i], std::min<uint32_t>(512, frames - i));
    FILE *o = fopen(outPath, "wb");
    if (!o) { perror(outPath); return 1; }
    uint32_t dl = frames * 8, rl = 36 + dl, br = rate * 8; uint16_t pf = 3, nc = 2, ba = 8, bp = 32; uint32_t fl = 16;
    fwrite("RIFF", 1, 4, o); fwrite(&rl, 4, 1, o); fwrite("WAVEfmt ", 1, 8, o); fwrite(&fl, 4, 1, o); fwrite(&pf, 2, 1, o);
    fwrite(&nc, 2, 1, o); fwrite(&rate, 4, 1, o); fwrite(&br, 4, 1, o); fwrite(&ba, 2, 1, o); fwrite(&bp, 2, 1, o);
    fwrite("data", 1, 4, o); fwrite(&dl, 4, 1, o); fwrite(buf.data(), 4, buf.size(), o);
    fclose(o);
    auto t = dsp.Telemetry();
    printf("rendered %u frames at %u Hz; out peak %.1f dB, excursion %.1f dB, limiter %.1f dB\n", frames, rate, t.outPeakDb,
           t.excursionGainDb, t.limiterGainDb);
    return 0;
}

int main(int argc, char **argv)
{
    @autoreleasepool {
        std::string cfg = std::string(getenv("HOME") ?: "") + "/Library/Application Support/zbdsp/betteraudio.ini";
        const char *rin = NULL, *rout = NULL;
        for (int i = 1; i < argc; i++) {
            if (!strcmp(argv[i], "-v")) g_verbose = 1;
            else if (!strcmp(argv[i], "--config") && i + 1 < argc) cfg = argv[++i];
            else if (!strcmp(argv[i], "--render") && i + 2 < argc) { rin = argv[++i]; rout = argv[++i]; }
            else { fprintf(stderr, "usage: zbdsp [-v] [--config ini] [--render in.wav out.wav]\n"); return 2; }
        }
        DspParams params = DefaultParams();
        std::string err;
        if (!LoadConfig(cfg, params, err)) logf("config: %s (using built-in defaults)", err.c_str());
        if (rin) return render(rin, rout, params);

        g_capWant = (size_t)kCapSecs * 48000;
        g_cap = (float *)calloc(g_capWant * 2, sizeof(float));
        signal(SIGUSR1, on_usr1);
        int perm = tcc_audio_capture(true);
        logf("zbdsp: config %s, System Audio Recording %s", cfg.c_str(), perm == 0 ? "granted" : perm == 1 ? "DENIED" : "unknown");
        publish_params(params);
        g_dsp.Prepare(48000, 2);
        g_dsp.ResetThermal(params.ambientFallbackC);

        Route r;
        struct timespec cfgTime = {};
        uint64_t lastFrames = 0;
        int tick = 0, failWait = 0;
        for (;; tick++) {
            // config reload
            struct stat st;
            if (!stat(cfg.c_str(), &st) && (st.st_mtimespec.tv_sec != cfgTime.tv_sec || st.st_mtimespec.tv_nsec != cfgTime.tv_nsec)) {
                if (cfgTime.tv_sec && LoadConfig(cfg, params, err)) { publish_params(params); logf("config: reloaded"); }
                else if (cfgTime.tv_sec) logf("config: %s (kept previous)", err.c_str());
                cfgTime = st.st_mtimespec;
            }
            // route follows the default output: on only for the built-in speakers
            AudioObjectID out = default_output();
            bool granted = perm == 0 || (perm = tcc_audio_capture(false)) == 0;
            // TCC keeps a process's first answer: once the user adds zbdsp in Settings only a new process sees it.
            // Not granted: exit after 30 s and let launchd start a fresh one.
            if (!granted && tick > 120) { logf("zbdsp: no permission yet, restarting to re-check"); return 1; }
            bool want = is_builtin_speaker(out) && granted;
            if (r.tap && (!want || out != r.out)) route_down(r);
            if (!r.tap && want && failWait-- <= 0) {
                if (!route_up(r, out)) failWait = 20;   // retry in 5 s
            }
            if (r.tap) {
                Env e = read_env(out);
                static float coil = NAN;
                if (tick % 8 == 0) coil = coil_temp_c();
                // SetEnvironment maps a zone reading to ambient = zone * ambientK + ambientOffsetC; invert it so ambient = coil
                if (coil == coil) e.zoneC = (coil - params.ambientOffsetC) / std::max(0.05f, params.ambientK);
                publish_env(e);
                // a stalled IO proc while we hold the tap would leave apps muted: drop the route and rebuild it
                if (tick % 8 == 7) {
                    uint64_t f = g_frames.load();
                    UInt32 running = 0;
                    get(r.agg, addr(kAudioDevicePropertyDeviceIsRunningSomewhere), running);
                    if (f == lastFrames && running) { logf("route: IO stalled, rebuilding"); route_down(r); }
                    lastFrames = f;
                    if (g_verbose) {
                        auto t = g_dsp.Telemetry();
                        logf("peak %.3f  vol %.1f dB  amp coil %.1f C  exc %.1f  lim %.1f  therm %.1f dB  model coil %.0f/%.0f C",
                             g_peakMilli.exchange(0) / 1000.0, read_env(out).volumeDb, coil_temp_c(), t.excursionGainDb, t.limiterGainDb, t.thermalGainDb, t.coilTempC[0], t.coilTempC[1]);
                    }
                }
            }
            if (g_capReq && r.tap) { g_capReq = 0; g_capState.store(1, std::memory_order_release); logf("capture: armed (%d s)", kCapSecs); }
            if (g_capState.load(std::memory_order_acquire) == 3) {
                std::string base = std::string(getenv("HOME") ?: "") + "/Library/Application Support/zbdsp/capture";
                std::vector<float> v(g_cap, g_cap + g_capWant * 2);
                FILE *o = fopen((base + ".wav.tmp").c_str(), "wb");
                if (o) {
                    uint32_t rate = 48000, dl = (uint32_t)v.size() * 4, rl = 36 + dl, br = rate * 8, fl = 16; uint16_t pf = 3, nc = 2, ba = 8, bp = 32;
                    fwrite("RIFF", 1, 4, o); fwrite(&rl, 4, 1, o); fwrite("WAVEfmt ", 1, 8, o); fwrite(&fl, 4, 1, o); fwrite(&pf, 2, 1, o);
                    fwrite(&nc, 2, 1, o); fwrite(&rate, 4, 1, o); fwrite(&br, 4, 1, o); fwrite(&ba, 2, 1, o); fwrite(&bp, 2, 1, o);
                    fwrite("data", 1, 4, o); fwrite(&dl, 4, 1, o); fwrite(v.data(), 4, v.size(), o); fclose(o);
                    rename((base + ".wav.tmp").c_str(), (base + ".wav").c_str());
                    FILE *h = fopen((base + ".host").c_str(), "w");
                    if (h) { fprintf(h, "%llu\n", (unsigned long long)g_capHost); fclose(h); }
                    logf("capture: written %s.wav", base.c_str());
                }
                g_capState.store(0);
            }
            usleep(250000);
        }
    }
}
