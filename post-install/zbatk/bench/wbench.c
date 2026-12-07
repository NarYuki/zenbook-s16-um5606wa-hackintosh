// wbench: CPU の「性能あたりの電力」を測る。N スレッドで決まった計算（整数ハッシュ + 浮動小数の多項式）を T 秒回し、
// 回数とパッケージのエネルギー（AmdCppc の RAPL カウンタ、debug.amdcppc.sensors の rapl=単位/カウンタ）から
// 「Mops」「W」「Mops/J」を出す。root 不要。  wbench <threads> <seconds>
#include <pthread.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/sysctl.h>
#include <time.h>
#include <unistd.h>
static atomic_int stop;
static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec + t.tv_nsec * 1e-9; }
static int rapl(unsigned *unit, unsigned *ctr, double *tctl) {
    char b[256]; size_t n = sizeof b - 1;
    if (sysctlbyname("debug.amdcppc.sensors", b, &n, NULL, 0)) return -1;
    b[n] = 0; char *p = strstr(b, "rapl="), *t = strstr(b, "tctl=");
    if (!p) return -1;
    if (tctl && t) *tctl = atoi(t + 5) / 1000.0;
    return sscanf(p + 5, "%x/%x", unit, ctr) == 2 ? 0 : -1;
}
static void *work(void *a) {
    unsigned long long *out = a, n = 0; unsigned x = 0x9e3779b9; double f = 1.0;
    while (!atomic_load_explicit(&stop, memory_order_relaxed)) {
        for (int i = 0; i < 4096; i++) { x ^= x << 13; x ^= x >> 17; x ^= x << 5; f = f * 0.999999 + (x & 7) * 1e-9; }
        n++;
    }
    *out = n + (f > 1e9);   // keep f live
    return NULL;
}
int main(int c, char **v) {
    int th = c > 1 ? atoi(v[1]) : 24; double secs = c > 2 ? atof(v[2]) : 15;
    unsigned u0, e0, u1, e1, e[64]; double t0c, t1c, tc = 0;
    pthread_t t[256]; unsigned long long cnt[256] = {0};
    // RAPL counter wraps after 2^32 units (~65 kJ at 2^-16 J): sample every 100 ms and add deltas
    if (rapl(&u0, &e0, &t0c)) { fprintf(stderr, "debug.amdcppc.sensors が読めません\n"); return 1; }
    double start = now(); unsigned long long ej = 0; unsigned last = e0;
    for (int i = 0; i < th; i++) pthread_create(&t[i], NULL, work, &cnt[i]);
    while (now() - start < secs) { usleep(100000); if (!rapl(&u1, &e1, &tc)) { ej += (unsigned)(e1 - last); last = e1; } }
    atomic_store(&stop, 1);
    double el = now() - start;
    unsigned long long tot = 0; for (int i = 0; i < th; i++) { pthread_join(t[i], NULL); tot += cnt[i]; }
    double unit = 1.0 / (double)(1u << ((u0 >> 8) & 0x1f));
    double joules = ej * unit, w = joules / el, mops = tot * 4096.0 / el / 1e6;
    (void)e; (void)t1c;
    printf("threads %2d  %6.0f Mops  %5.1f W  %6.1f Mops/J  Tctl %.0f C\n", th, mops, w, mops / w, tc);
    return 0;
}
