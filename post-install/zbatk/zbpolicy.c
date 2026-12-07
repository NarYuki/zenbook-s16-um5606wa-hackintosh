// zbpolicy: Zenbook S16 の電源ポリシー（root の LaunchDaemon）。起動時・電源の抜き差し・スリープ復帰・設定変更（SIGHUP）で
// /etc/zbatk.conf を読み、ZenbookAtk（性能モード = ファンと電力上限、キーボードの明るさ、充電の上限）と
// AmdCppc（CPU の EPP）に書く。
// 設定（key=value、# はコメント）:
//   mode=auto|standard|performance|whisper   auto は ac_mode / battery_mode を使う
//   ac_mode=standard   battery_mode=whisper   kbd=0..3   charge=20..100
// EPP（0 = 性能優先 .. 255 = 省電力優先）はモードに合わせる: performance 0、standard 128（電源）/ 191（電池）、whisper 255。
// asusctl の platform_profile_linked_epp と同じ考え方。
#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/pwr_mgt/IOPMLib.h>
#include <IOKit/ps/IOPowerSources.h>
#include <IOKit/ps/IOPSKeys.h>
#include <IOKit/IOMessage.h>
#include <sys/sysctl.h>
#include <sys/event.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define CONF "/etc/zbatk.conf"
static io_connect_t gPower;
static int gLastMode = -1, gLastEpp = -1, gLastKbd = -1, gLastCharge = -1;

static int wr(const char *k, int v) { return sysctlbyname(k, NULL, NULL, &v, sizeof v); }
static int modeOf(const char *s) {
    if (!strcmp(s, "performance") || !strcmp(s, "1")) return 1;
    if (!strcmp(s, "whisper") || !strcmp(s, "quiet") || !strcmp(s, "2")) return 2;
    if (!strcmp(s, "standard") || !strcmp(s, "0")) return 0;
    return -1;
}
static int onAC(void) {
    CFTypeRef info = IOPSCopyPowerSourcesInfo(); if (!info) return 1;
    CFStringRef t = IOPSGetProvidingPowerSourceType(info);
    int ac = !t || CFStringCompare(t, CFSTR(kIOPMACPowerKey), 0) == kCFCompareEqualTo;
    CFRelease(info); return ac;
}
static void apply(const char *why, int force) {
    char mode[32] = "auto", acm[32] = "standard", btm[32] = "whisper"; int kbd = 1, charge = 100;
    FILE *f = fopen(CONF, "r");
    if (f) {
        char l[128], k[32], v[32];
        while (fgets(l, sizeof l, f)) {
            if (l[0] == '#' || sscanf(l, " %31[^= ] = %31s", k, v) != 2) continue;
            if (!strcmp(k, "mode")) strlcpy(mode, v, sizeof mode);
            else if (!strcmp(k, "ac_mode")) strlcpy(acm, v, sizeof acm);
            else if (!strcmp(k, "battery_mode")) strlcpy(btm, v, sizeof btm);
            else if (!strcmp(k, "kbd")) kbd = atoi(v);
            else if (!strcmp(k, "charge")) charge = atoi(v);
        }
        fclose(f);
    }
    int ac = onAC();
    int m = strcmp(mode, "auto") ? modeOf(mode) : modeOf(ac ? acm : btm);
    if (m < 0) m = ac ? 0 : 2;
    int epp = m == 1 ? 0 : m == 2 ? 255 : (ac ? 128 : 191);
    if (force || m != gLastMode) { if (wr("debug.zbatk.mode", m) == 0) gLastMode = m; else perror("debug.zbatk.mode"); }
    if (force || epp != gLastEpp) {
        wr("debug.amdcppc.cppc", 1);                       // CPPC on (stays on until reset, as Linux amd-pstate)
        if (wr("debug.amdcppc.epp", epp) == 0) gLastEpp = epp; else perror("debug.amdcppc.epp");
    }
    if ((force || kbd != gLastKbd) && kbd >= 0 && kbd <= 3) { if (wr("debug.zbatk.kbd", kbd) == 0) gLastKbd = kbd; }
    if ((force || charge != gLastCharge) && charge >= 20 && charge <= 100) { if (wr("debug.zbatk.charge", charge) == 0) gLastCharge = charge; }
    printf("%s: %s, mode %d, EPP %d, kbd %d, charge %d\n", why, ac ? "AC" : "battery", gLastMode, gLastEpp, gLastKbd, gLastCharge);
    fflush(stdout);
}
static void psChanged(void *ctx) { (void)ctx; apply("power source", 0); }
static void powerCb(void *ref, io_service_t s, natural_t msg, void *arg) {
    (void)ref; (void)s;
    if (msg == kIOMessageCanSystemSleep || msg == kIOMessageSystemWillSleep) IOAllowPowerChange(gPower, (long)arg);
    else if (msg == kIOMessageSystemHasPoweredOn) apply("wake", 1);
}

int main(void) {
    // the kexts' sysctls appear once the AuxKC has loaded them: wait up to 2 minutes
    for (int i = 0; i < 240 && sysctlbyname("debug.zbatk.status", NULL, NULL, NULL, 0) != 0; i++) usleep(500000);
    apply("start", 1);
    CFRunLoopSourceRef ps = IOPSNotificationCreateRunLoopSource(psChanged, NULL);
    if (ps) CFRunLoopAddSource(CFRunLoopGetCurrent(), ps, kCFRunLoopDefaultMode);
    IONotificationPortRef port; io_object_t n;
    gPower = IORegisterForSystemPower(NULL, &port, powerCb, &n);
    if (gPower) CFRunLoopAddSource(CFRunLoopGetCurrent(), IONotificationPortGetRunLoopSource(port), kCFRunLoopDefaultMode);
    // SIGHUP (zbatk コマンドが設定を書いたあと) -> 読み直し。シグナルは run loop の外で受けるので 1 秒ごとに見る
    signal(SIGHUP, SIG_IGN);
    int kq = kqueue(); struct kevent ev; EV_SET(&ev, SIGHUP, EVFILT_SIGNAL, EV_ADD, 0, 0, NULL); kevent(kq, &ev, 1, NULL, 0, NULL);
    for (;;) {
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 1.0, false);
        struct timespec z = {0, 0}; struct kevent got;
        if (kevent(kq, NULL, 0, &got, 1, &z) > 0) apply("config", 1);
    }
}
