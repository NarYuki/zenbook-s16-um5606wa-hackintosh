// nmx-seed: NVMTLDriver を読み込んで、渡された metallib を索引させるだけの道具（nmx-install.sh が root で使う）。
// 索引の記録（aircache/idx2-*.plist）は実行したユーザーのキャッシュに残り、それを共有の seed に集める。
//   nmx-seed <NVMTLDriver の実行ファイル> <metallib>...
#import <Foundation/Foundation.h>
#include <dlfcn.h>
typedef NSDictionary *(*F)(NSData *, NSDictionary **, NSDictionary **);
int main(int c, char **v) { @autoreleasepool {
    if (c < 3) { fprintf(stderr, "usage: nmx-seed <NVMTLDriver> <metallib>...\n"); return 2; }
    void *h = dlopen(v[1], RTLD_NOW); if (!h) { fprintf(stderr, "dlopen: %s\n", dlerror()); return 1; }
    F f = (F)dlsym(h, "nvmtl_translate_metallib"); if (!f) { fprintf(stderr, "nvmtl_translate_metallib がない\n"); return 1; }
    int ok = 0, none = 0;
    for (int i = 2; i < c; i++) { @autoreleasepool {
        NSData *d = [NSData dataWithContentsOfFile:@(v[i]) options:NSDataReadingMappedIfSafe error:nil];
        NSDictionary *st = nil, *ai = nil;
        if (d && f(d, &st, &ai)) ok++; else none++;
    } }
    printf("索引: %d 個、関数なし/失敗 %d 個\n", ok, none);
    return 0;
} }
