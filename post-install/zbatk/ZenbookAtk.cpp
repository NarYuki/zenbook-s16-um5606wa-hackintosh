// ZenbookAtk: ASUS Zenbook S16 (UM5606WA) の ATKD（ACPI WMI, _UID "ATK"）を macOS から使う小さな kext。
// この BIOS（DSDT の \_SB.ATKD.WMNB）が実際に受け付ける Linux asus-wmi の機能 ID だけを使う:
//   0x00110019 THROTTLE_THERMAL_POLICY  性能モード。EC がファン回転と電力上限を自分で切り替える
//              書く値: 0 = 標準, 1 = パフォーマンス, 2 = ウィスパー（静音）。読むと最後に書いた値（\_SB.FANF）
//   0x00050021 KBD_BACKLIGHT            キーボードの明るさ 0..3（書く値は 0x80 | 段階。EC0.SLKB）
//   0x00120057 RSOC                     充電の上限 %（EC0.SRSC）
//   0x00110013 / 0x00110014             ファン（EC0.RTAH / 100。Linux は x100 で rpm とするが、この機種では静かなときに
//                                       70 前後が出るので rpm ではない。単位が分かるまで生の値を出す）
// ROG 用の ID（0x00120075 のモード、PPT 電力上限、ファンカーブ、dGPU）はこの BIOS に無いので使わない。
// WMNB の呼び方（20 バイトの引数バッファ）は thanhnndev/rog-control-macos の AsusWmi と同じ（BSD-3-Clause-Clear）。
// 操作は root の sysctl だけ（再起動すると消える。起動時の設定は LaunchDaemon zbatk-apply が書く）:
//   debug.zbatk.mode=0|1|2   debug.zbatk.kbd=0..3   debug.zbatk.charge=20..100
//   debug.zbatk.status（読むだけ）"mode=<n> kbd=<n> charge=<n> fan1raw=<n> fan2raw=<n>"
#include <IOKit/IOService.h>
#include <IOKit/IOLib.h>
#include <IOKit/acpi/IOACPIPlatformDevice.h>
#include <sys/sysctl.h>
#include <libkern/libkern.h>

#define INIT 0x54494E49u   // "OS の ATK ドライバがいる"（ATKP = 1）。Linux asus-wmi も最初に送る
#define DSTS 0x53545344u
#define DEVS 0x53564544u
#define ID_MODE   0x00110019u
#define ID_KBD    0x00050021u
#define ID_CHARGE 0x00120057u
#define ID_FAN1   0x00110013u
#define ID_FAN2   0x00110014u

class ZenbookAtk : public IOService {
    OSDeclareDefaultStructors(ZenbookAtk)
public:
    bool start(IOService *provider) override;
    void stop(IOService *provider) override;
    bool wmi(uint32_t method, uint32_t id, uint32_t arg, uint32_t *ret);
    IOACPIPlatformDevice *atk = nullptr;
    IOLock *lock = nullptr;
    int kbd = -1, charge = -1;
};
OSDefineMetaClassAndStructors(ZenbookAtk, IOService)

static ZenbookAtk *gSelf;

bool ZenbookAtk::wmi(uint32_t method, uint32_t id, uint32_t arg, uint32_t *ret)
{
    // WMNB(instance, method id, buffer { IIA0 .. IIA4 }): the BIOS reads IIA4 at offset 0x10, so the buffer is 20 bytes
    uint32_t a[5] = { id, arg, 0, 0, 0 };
    OSNumber *inst = OSNumber::withNumber(0ull, 32), *mid = OSNumber::withNumber((unsigned long long)method, 32);
    OSData *buf = OSData::withBytes(a, sizeof a);
    OSObject *o = nullptr; bool ok = false;
    if (inst && mid && buf && atk) {
        OSObject *p[3] = { inst, mid, buf };
        IOLockLock(lock);
        ok = atk->evaluateObject("WMNB", &o, p, 3) == kIOReturnSuccess;
        IOLockUnlock(lock);
    }
    OSNumber *n = o ? OSDynamicCast(OSNumber, o) : nullptr;
    if (ret) *ret = n ? n->unsigned32BitValue() : 0;
    ok = ok && n;
    if (o) o->release();
    if (inst) inst->release();
    if (mid) mid->release();
    if (buf) buf->release();
    return ok;
}

static int rpm(uint32_t id)
{
    uint32_t r = 0;
    if (!gSelf || !gSelf->wmi(DSTS, id, 0, &r) || !(r & 0x00010000)) return -1;
    return (int)(r & 0xffff);
}

static int sysctl_mode SYSCTL_HANDLER_ARGS
{
    uint32_t cur = 0;
    int v = (gSelf && gSelf->wmi(DSTS, ID_MODE, 0, &cur)) ? (int)(cur & 0xff) : -1;
    int e = sysctl_handle_int(oidp, &v, 0, req);
    if (e || !req->newptr || !gSelf) return e;
    if (v < 0 || v > 2) return EINVAL;
    uint32_t r = 0;
    if (!gSelf->wmi(DEVS, ID_MODE, (uint32_t)v, &r) || r != 1) return EIO;
    IOLog("ZenbookAtk: mode %d (%s)\n", v, v == 1 ? "performance" : v == 2 ? "whisper" : "standard");
    return 0;
}
static int sysctl_kbd SYSCTL_HANDLER_ARGS
{
    int v = gSelf ? gSelf->kbd : -1;
    int e = sysctl_handle_int(oidp, &v, 0, req);
    if (e || !req->newptr || !gSelf) return e;
    if (v < 0 || v > 3) return EINVAL;
    uint32_t r = 0;
    if (!gSelf->wmi(DEVS, ID_KBD, 0x80u | (uint32_t)v, &r) || r != 1) return EIO;
    gSelf->kbd = v;
    return 0;
}
static int sysctl_charge SYSCTL_HANDLER_ARGS
{
    int v = gSelf ? gSelf->charge : -1;
    int e = sysctl_handle_int(oidp, &v, 0, req);
    if (e || !req->newptr || !gSelf) return e;
    if (v < 20 || v > 100) return EINVAL;
    uint32_t r = 0;
    if (!gSelf->wmi(DEVS, ID_CHARGE, (uint32_t)v, &r)) return EIO;
    gSelf->charge = v;
    IOLog("ZenbookAtk: charge limit %d%%\n", v);
    return 0;
}
static int sysctl_status SYSCTL_HANDLER_ARGS
{
    char s[128]; uint32_t m = 0;
    int mode = (gSelf && gSelf->wmi(DSTS, ID_MODE, 0, &m)) ? (int)(m & 0xff) : -1;
    snprintf(s, sizeof s, "mode=%d kbd=%d charge=%d fan1raw=%d fan2raw=%d", mode, gSelf ? gSelf->kbd : -1,
             gSelf ? gSelf->charge : -1, rpm(ID_FAN1), rpm(ID_FAN2));
    return SYSCTL_OUT(req, s, strlen(s) + 1);
}

SYSCTL_NODE(_debug, OID_AUTO, zbatk, CTLFLAG_RW | CTLFLAG_LOCKED, 0, "Zenbook ATK");
SYSCTL_PROC(_debug_zbatk, OID_AUTO, mode, CTLTYPE_INT | CTLFLAG_RW | CTLFLAG_ANYBODY | CTLFLAG_LOCKED, 0, 0, sysctl_mode, "I",
            "0 standard, 1 performance, 2 whisper");
SYSCTL_PROC(_debug_zbatk, OID_AUTO, kbd, CTLTYPE_INT | CTLFLAG_RW | CTLFLAG_ANYBODY | CTLFLAG_LOCKED, 0, 0, sysctl_kbd, "I",
            "keyboard backlight 0..3");
SYSCTL_PROC(_debug_zbatk, OID_AUTO, charge, CTLTYPE_INT | CTLFLAG_RW | CTLFLAG_LOCKED, 0, 0, sysctl_charge, "I",
            "charge limit 20..100 %");
SYSCTL_PROC(_debug_zbatk, OID_AUTO, status, CTLTYPE_STRING | CTLFLAG_RD | CTLFLAG_LOCKED, 0, 0, sysctl_status, "A", "");

bool ZenbookAtk::start(IOService *provider)
{
    if (!IOService::start(provider)) return false;
    atk = OSDynamicCast(IOACPIPlatformDevice, provider);
    if (!atk || atk->validateObject("WMNB") != kIOReturnSuccess) return false;
    lock = IOLockAlloc();
    if (!lock) return false;
    uint32_t r = 0;
    wmi(INIT, 0, 0, &r);
    if (!wmi(DSTS, ID_MODE, 0, &r) || !(r & 0x00070000)) { IOLog("ZenbookAtk: no thermal policy here (%08x)\n", r); return false; }
    gSelf = this;
    sysctl_register_oid(&sysctl__debug_zbatk);
    sysctl_register_oid(&sysctl__debug_zbatk_mode);
    sysctl_register_oid(&sysctl__debug_zbatk_kbd);
    sysctl_register_oid(&sysctl__debug_zbatk_charge);
    sysctl_register_oid(&sysctl__debug_zbatk_status);
    IOLog("ZenbookAtk: up (mode %u, fan1 raw %d)\n", r & 0xff, rpm(ID_FAN1));
    registerService();
    return true;
}

void ZenbookAtk::stop(IOService *provider)
{
    if (gSelf == this) {
        sysctl_unregister_oid(&sysctl__debug_zbatk_status);
        sysctl_unregister_oid(&sysctl__debug_zbatk_charge);
        sysctl_unregister_oid(&sysctl__debug_zbatk_kbd);
        sysctl_unregister_oid(&sysctl__debug_zbatk_mode);
        sysctl_unregister_oid(&sysctl__debug_zbatk);
        gSelf = nullptr;
    }
    if (lock) { IOLockFree(lock); lock = nullptr; }
    IOService::stop(provider);
}
