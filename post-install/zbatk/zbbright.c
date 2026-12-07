// zbbright: 内蔵パネルの輝度を覚えて、起動・ログイン・スリープ復帰のたびに戻す（LaunchAgent、ログイン画面とログイン後の両方）。
// 890M のドライバは起動時に amdgpu の初期値（最大）で始まり、macOS は内蔵パネルの輝度をどこにも保存しないので、
// ここで /Users/Shared/.zbbright に保存する。輝度を変えて 2 秒たったら保存、戻すのは開始時と復帰時だけ
// （使っている人の操作とは争わない）。自動調光（環境光センサー）はセンサーの値が取れるようになったらここに足す。
#include <ApplicationServices/ApplicationServices.h>
#include <IOKit/pwr_mgt/IOPMLib.h>
#include <IOKit/IOMessage.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>
#include <sys/stat.h>

extern int DisplayServicesSetBrightness(CGDirectDisplayID, float);
extern int DisplayServicesGetBrightness(CGDirectDisplayID, float *);
#define SAVE "/Users/Shared/.zbbright"

static float gSaved = -1, gLast = -1; static double gChangedAt = 0; static int gRestoreTries = 0;
static double now(void) { return CFAbsoluteTimeGetCurrent(); }
static CGDirectDisplayID builtin(void) {
    CGDirectDisplayID ids[8]; uint32_t n = 0;
    if (CGGetOnlineDisplayList(8, ids, &n) != kCGErrorSuccess) return 0;
    for (uint32_t i = 0; i < n; i++) if (CGDisplayIsBuiltin(ids[i])) return ids[i];
    return 0;
}
static float loadSaved(void) {
    FILE *f = fopen(SAVE, "r"); float v = -1;
    if (f) { if (fscanf(f, "%f", &v) != 1) v = -1; fclose(f); }
    return (v >= 0.02f && v <= 1.0f) ? v : -1;
}
static void save(float v) {
    char tmp[64]; snprintf(tmp, sizeof tmp, SAVE ".%d", getpid());
    FILE *f = fopen(tmp, "w"); if (!f) return;
    fprintf(f, "%.4f\n", v); fclose(f); chmod(tmp, 0666); rename(tmp, SAVE); gSaved = v;
}
static void restore(const char *why) { gSaved = loadSaved(); gRestoreTries = gSaved >= 0 ? 20 : 0; (void)why; }
static void tick(CFRunLoopTimerRef t, void *c) {
    (void)t; (void)c;
    CGDirectDisplayID d = builtin(); float b = -1;
    if (!d || DisplayServicesGetBrightness(d, &b) != 0) return;
    if (gRestoreTries > 0) {                       // WindowServer / the backlight may not be ready yet: retry for 10 s
        gRestoreTries--;
        if (fabsf(b - gSaved) > 0.01f) { DisplayServicesSetBrightness(d, gSaved); return; }
        gRestoreTries = 0; gLast = gSaved; printf("restored %.2f\n", gSaved); fflush(stdout); return;
    }
    if (gLast < 0) { gLast = b; if (gSaved < 0) save(b); return; }   // first run: remember what is there now
    if (fabsf(b - gLast) > 0.005f) { gLast = b; gChangedAt = now(); return; }
    if (gChangedAt && now() - gChangedAt > 2 && fabsf(b - gSaved) > 0.005f) { save(b); gChangedAt = 0; }
}
static io_connect_t gPort;
static void power(void *r, io_service_t s, natural_t m, void *a) {
    (void)r; (void)s;
    if (m == kIOMessageCanSystemSleep || m == kIOMessageSystemWillSleep) IOAllowPowerChange(gPort, (long)a);
    else if (m == kIOMessageSystemHasPoweredOn) restore("wake");
}
int main(void) {
    restore("start");
    IONotificationPortRef np; io_object_t n;
    gPort = IORegisterForSystemPower(NULL, &np, power, &n);
    if (gPort) CFRunLoopAddSource(CFRunLoopGetCurrent(), IONotificationPortGetRunLoopSource(np), kCFRunLoopDefaultMode);
    CFRunLoopTimerRef t = CFRunLoopTimerCreate(NULL, now() + 0.5, 0.5, 0, 0, tick, NULL);
    CFRunLoopAddTimer(CFRunLoopGetCurrent(), t, kCFRunLoopDefaultMode);
    CFRunLoopRun();
}
