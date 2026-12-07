#!/usr/bin/env python3
"""Assemble the OpenCore EFI for ASUS Zenbook S 16 UM5606WA (Ryzen AI 9 HX 370)."""
import plistlib, shutil, os, subprocess, uuid, secrets, sys
R = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TARGET = sys.argv[1] if len(sys.argv) > 1 else 'DEBUG'
# Fresh build if present, otherwise the binaries committed under prebuilt/
BUILD = f'{R}/src/audk/Build/OpenCorePkg/{TARGET}_GCC/X64'
if not os.path.exists(f'{BUILD}/OpenCore.efi'):
    BUILD = f'{R}/prebuilt/{TARGET}_GCC/X64'
OCPKG = f'{R}/src/OpenCorePkg'
SAMPLE = f'{OCPKG}/Docs/Sample.plist' if os.path.exists(f'{OCPKG}/Docs/Sample.plist') else f'{R}/prebuilt/Sample.plist'
MACSERIAL = f'{OCPKG}/Utilities/macserial/macserial' if os.path.exists(f'{OCPKG}/Utilities/macserial/macserial') else f'{R}/prebuilt/macserial'
X = f'{R}/dl/x'
OUT = f'{R}/EFI'
CORES = 12
shutil.rmtree(OUT, ignore_errors=True)
for d in ('BOOT', 'OC/ACPI', 'OC/Drivers', 'OC/Kexts', 'OC/Tools', 'OC/Resources'):
    os.makedirs(f'{OUT}/{d}')
shutil.copy(f'{BUILD}/Bootstrap.efi', f'{OUT}/BOOT/BOOTx64.efi')
shutil.copy(f'{BUILD}/OpenCore.efi', f'{OUT}/OC/OpenCore.efi')
for d in ('OpenRuntime.efi', 'ResetNvramEntry.efi'):
    shutil.copy(f'{BUILD}/{d}', f'{OUT}/OC/Drivers/{d}')
shutil.copy(f'{R}/dl/HfsPlus.efi', f'{OUT}/OC/Drivers/HfsPlus.efi')
shutil.copy(f'{BUILD}/Shell.efi', f'{OUT}/OC/Tools/OpenShell.efi')
ssdts = ['SSDT-ACPSR.aml', 'SSDT-EC-USBX.aml', 'SSDT-PLUG-ALT.aml', 'SSDT-PTS5.aml', 'SSDT-XOSI.aml']
for s in ssdts + ['SSDT-S0IDLE.aml']:
    shutil.copy(f'{R}/acpi-src/{s}', f'{OUT}/OC/ACPI/{s}')

# (source dir, bundle path inside Kexts, enabled, comment)
KEXTS = [
    ('Lilu/Lilu.kext', 'Lilu.kext', 'Patching engine'),
    ('VirtualSMC/Kexts/VirtualSMC.kext', 'VirtualSMC.kext', 'SMC emulation'),
    ('VirtualSMC/Kexts/SMCBatteryManager.kext', 'SMCBatteryManager.kext', 'Battery'),
    ('ECEnabler/ECEnabler.kext', 'ECEnabler.kext', 'Allow >8-bit EC fields (battery)'),
    ('ForgedInvariant/ForgedInvariant.kext', 'ForgedInvariant.kext', 'TSC sync'),
    ('RestrictEvents/RestrictEvents.kext', 'RestrictEvents.kext', 'CPU name, sbvmm'),
    ('NVMeFix/NVMeFix.kext', 'NVMeFix.kext', 'NVMe power management'),
    ('MCE/AppleMCEReporterDisabler.kext', 'AppleMCEReporterDisabler.kext', 'AMD: disable MCE reporter'),
    ('BrightnessKeys/BrightnessKeys.kext', 'BrightnessKeys.kext', 'Brightness keys'),
    ('VoodooPS2/VoodooPS2Controller.kext', 'VoodooPS2Controller.kext', 'PS/2 keyboard (ATK3001)'),
    (None, 'VoodooPS2Controller.kext/Contents/PlugIns/VoodooPS2Keyboard.kext', 'PS/2 keyboard'),
    ('VoodooI2C/VoodooI2C.kext', 'VoodooI2C.kext/Contents/PlugIns/VoodooInput.kext', 'Multitouch'),
    (None, 'VoodooI2C.kext/Contents/PlugIns/VoodooGPIO.kext', 'GPIO'),
    (None, 'VoodooI2C.kext/Contents/PlugIns/VoodooI2CServices.kext', 'I2C services'),
    (None, 'VoodooI2C.kext', 'AMD I2C controller AMDI0010 (I2CC)'),
    ('VoodooI2C/VoodooI2CHID.kext', 'VoodooI2CHID.kext', 'Touchpad ASUP1207 (I2C HID, polling)'),
    # Strix xHCI (1022:151x) raise their single MSI vector only for interrupter 0, but Apple's
    # driver puts all transfer events on interrupter 1: they are picked up every 2.048 s.
    # ItlXhciKick (thanhnndev/ga403wm-hackintosh v2.1, Clear BSD) signals the event source every ms.
    ('ItlXhciKick/ItlXhciKick.kext', 'ItlXhciKick.kext', 'USB: service secondary xHCI event rings (AMD Strix)'),
]
kadd = []
for src, bundle, comment in KEXTS:
    if src:
        top = bundle.split('/')[0]
        if not os.path.exists(f'{OUT}/OC/Kexts/{top}'):
            shutil.copytree(f'{X}/{src}', f'{OUT}/OC/Kexts/{top}', symlinks=True)
    info = plistlib.load(open(f'{OUT}/OC/Kexts/{bundle}/Contents/Info.plist', 'rb'))
    exe = info.get('CFBundleExecutable')
    assert not exe or os.path.exists(f'{OUT}/OC/Kexts/{bundle}/Contents/MacOS/{exe}'), bundle
    kadd.append(dict(Arch='x86_64', BundlePath=bundle, Comment=comment, Enabled=True,
                     ExecutablePath=f'Contents/MacOS/{exe}' if exe else '', MaxKernel='', MinKernel='',
                     PlistPath='Contents/Info.plist'))

# VoodooI2CHID's sensor hub driver attaches to a USB HID device here and panics in
# IOHIDDevice::didTerminate at shutdown. The touchpad does not need it.
ip = f'{OUT}/OC/Kexts/VoodooI2CHID.kext/Contents/Info.plist'
info = plistlib.load(open(ip, 'rb'))
for k in ('Sensor Hub Event Driver', 'Intel ACPI Sensor Hub Enabler'):
    del info['IOKitPersonalities'][k]
plistlib.dump(info, open(ip, 'wb'))

c = plistlib.load(open(SAMPLE, 'rb'))
for k in [k for k in c if k.startswith('#')]:
    del c[k]

# ---- ACPI
c['ACPI']['Add'] = [dict(Comment=s, Enabled=True, Path=s) for s in ssdts]
c['ACPI']['Delete'] = []
c['ACPI']['Patch'] = [dict(Base='', BaseSkip=0, Comment='_OSI to XOSI (pairs with SSDT-XOSI)', Count=0, Enabled=True,
                           Find=b'_OSI', Limit=0, Mask=b'', OemTableId=b'', Replace=b'XOSI', ReplaceMask=b'',
                           Skip=0, TableLength=0, TableSignature=b''),
    # AC0._PSR fails in AMD ALIB on every poll under macOS: rename it, SSDT-ACPSR replaces it.
    # (Patching ALIB itself does not work: the live table has the same length as the image
    # but neither the method header nor its body bytes are found in it.)
    dict(Base='', BaseSkip=0, Comment='AC0._PSR to XPSR (pairs with SSDT-ACPSR)', Count=1, Enabled=True,
         Find=bytes.fromhex('1447075F50535200'), Limit=0, Mask=b'', OemTableId=b'',
         Replace=bytes.fromhex('1447075850535200'), ReplaceMask=b'',
         Skip=0, TableLength=75694, TableSignature=b'DSDT'),
    # The firmware still declares _S3, but Strix cannot resume from it: macOS idle-sleeps into S3
    # and never comes back (installer froze unless the touchpad was kept busy). With XS3 macOS
    # reports "S4 S5" only and refuses sleep, as on the GA403WM whose firmware ships XS3.
    dict(Base='', BaseSkip=0, Comment='_S3 to XS3 (no S3 resume on Strix; disables S3 sleep)', Count=1, Enabled=True,
         Find=bytes.fromhex('085F53335F'), Limit=0, Mask=b'', OemTableId=b'',
         Replace=bytes.fromhex('085853335F'), ReplaceMask=b'',
         Skip=0, TableLength=75694, TableSignature=b'DSDT'),
    # Shutdown re-power fix from the GA403WM (same topology): clears PME_En on USB/USB4 at _PTS(5).
    dict(Base='', BaseSkip=0, Comment='_PTS to ZPTS (pairs with SSDT-PTS5)', Count=1, Enabled=True,
         Find=bytes.fromhex('5F50545301'), Limit=0, Mask=b'', OemTableId=b'',
         Replace=bytes.fromhex('5A50545301'), ReplaceMask=b'',
         Skip=0, TableLength=75694, TableSignature=b'DSDT')]
# ---- Booter
# Firmware exposes 5 runtime MMIO regions (from Linux "efi: ... MMIO range"):
#   0xE0000000 256MB, 0xFD000000 30MB, 0xFEE00000 4KB, 0xFEE01000 17MB, 0x880000000 514MB.
# Keep the four below 4 GB as runtime; DevirtualiseMmio drops only the 514 MB one above 4 GB,
# which otherwise stalls the hand-off to the kernel at EXITBS:START.
c['Booter']['MmioWhitelist'] = [dict(Address=a, Comment=cm, Enabled=True) for a, cm in (
    (0xE0000000, 'PCI ECAM (256 MB)'), (0xFD000000, 'FCH/SPI/HPET etc. (30 MB)'),
    (0xFEE00000, 'Local APIC (4 KB)'), (0xFEE01000, 'up to 4 GB incl. flash (17 MB)'))]
c['Booter']['Patch'] = []
c['Booter']['Quirks'].update(AvoidRuntimeDefrag=True, DevirtualiseMmio=True, EnableSafeModeSlide=True,
    EnableWriteUnprotector=False, ProvideCustomSlide=True, RebuildAppleMemoryMap=True,
    SetupVirtualMap=False, SyncRuntimePermissions=True, ResizeAppleGpuBars=-1)
# ---- DeviceProperties
c['DeviceProperties']['Add'] = {}; c['DeviceProperties']['Delete'] = {}
# ---- Kernel
c['Kernel']['Add'] = kadd
c['Kernel']['Block'] = []; c['Kernel']['Force'] = []
amd = plistlib.load(open(f'{R}/dl/amd_patches.plist', 'rb'))['Kernel']['Patch']
n = 0
for p in amd:
    if 'cpuid_cores_per_package' in p['Comment']:
        r = bytearray(p['Replace']); assert r[1] == 0 and r[0] in (0xB8, 0xBA), r.hex()
        r[1] = CORES; p['Replace'] = bytes(r); n += 1
assert n == 4
amd.append(dict(Arch='x86_64', Base='__ZN11IOPCIBridge13probeBusGatedEP14probeBusParams',
    Comment='Strix | IOPCIFamily probeBusGated | Disable 10 bit tags (26.x: bt ebx,0x11; jae -> jmp)',
    Count=1, Enabled=True, Find=bytes.fromhex('0FBAE311734A488B4178488B4020F6404201'),
    Identifier='com.apple.iokit.IOPCIFamily', Limit=0, Mask=b'', MaxKernel='25.99.99', MinKernel='25.0.0',
    Replace=bytes.fromhex('0FBAE311EB4A488B4178488B4020F6404201'), ReplaceMask=b'', Skip=0))
c['Kernel']['Patch'] = amd
c['Kernel']['Emulate'].update(DummyPowerManagement=True, Cpuid1Data=b'', Cpuid1Mask=b'')
c['Kernel']['Quirks'].update(AppleCpuPmCfgLock=False, AppleXcpmCfgLock=False, DisableIoMapper=False,
    DisableLinkeditJettison=True, PanicNoKextDump=True, PowerTimeoutKernelPanic=True,
    ProvideCurrentCpuInfo=True, XhciPortLimit=False, SetApfsTrimTimeout=0)
# ---- Misc
c['Misc']['Boot'].update(HideAuxiliary=False, PickerMode='Builtin', ShowPicker=True, Timeout=5,
    PollAppleHotKeys=True, LauncherOption='Disabled')
c['Misc']['Debug'].update(AppleDebug=True, ApplePanic=True, DisableWatchDog=True, DisplayLevel=2147483650, Target=67)
c['Misc']['Security'].update(AllowSetDefault=True, ScanPolicy=0, SecureBootModel='Disabled', Vault='Optional',
    ExposeSensitiveData=0xE, BlacklistAppleUpdate=True)   # 0x8: boot-path, so post-install scripts find the ESP booted from
c['Misc']['Entries'] = []
c['Misc']['Tools'] = [dict(Arguments='', Auxiliary=True, Comment='UEFI Shell', Enabled=True, Flavour='OpenShell:UEFIShell:Shell',
    FullNvramAccess=False, Name='UEFI Shell', Path='OpenShell.efi', RealPath=False, TextMode=False)]
# ---- NVRAM
A = '7C436110-AB2A-4BBB-A880-FE41995C9F82'; B = '4D1FDA02-38C7-4A6A-9CC6-4BCCA8B30102'; U = '4D1EDE05-38C7-4A6A-9CC6-4BCCA8B38C14'
c['NVRAM']['Add'] = {
    U: {'DefaultBackgroundColor': bytes(4)},
    B: {'revpatch': 'sbvmm,cpuname', 'revcpu': 1, 'revcpuname': 'AMD Ryzen AI 9 HX 370', 'rtc-blacklist': b''},
    A: {'boot-args': '-v keepsyms=1 debug=0x100 -vi2c-force-polling slide=167 msgbuf=1048576 -FIOff', 'csr-active-config': bytes(4),
        'prev-lang:kbd': b'', 'run-efi-updater': 'No', 'ForceDisplayRotationInEFI': 0},
}
c['NVRAM']['Delete'] = {k: list(v) for k, v in c['NVRAM']['Add'].items()}
c['NVRAM']['WriteFlash'] = True
# ---- PlatformInfo (kept stable across rebuilds)
idf = f'{R}/tools/smbios.plist'
if os.path.exists(idf):
    ids = plistlib.load(open(idf, 'rb'))
else:
    line = subprocess.check_output([MACSERIAL, '-m', 'MacBookPro16,2', '-n', '1'], text=True)
    sn, mlb = [x.strip() for x in line.strip().split('|')][-2:]
    ids = dict(SystemSerialNumber=sn, MLB=mlb, SystemUUID=str(uuid.uuid4()).upper(), ROM=secrets.token_bytes(6))
    plistlib.dump(ids, open(idf, 'wb'))
g = c['PlatformInfo']['Generic']
g.update(SystemProductName='MacBookPro16,2', **ids)
c['PlatformInfo'].update(Automatic=True, UpdateSMBIOSMode='Create')
# ---- UEFI
c['UEFI']['Drivers'] = [dict(Arguments=a, Comment='', Enabled=True, HideVerbose=False, LoadEarly=False, Path=p)
                        for p, a in (('OpenRuntime.efi', ''), ('HfsPlus.efi', ''), ('ResetNvramEntry.efi', '--preserve-boot'))]
c['UEFI']['Output'].update(UIScale=2, Resolution='Max', ProvideConsoleGop=True, TextRenderer='BuiltinGraphics')
c['UEFI']['Quirks'].update(RequestBootVarRouting=True, ReleaseUsbOwnership=False, EnableVectorAcceleration=True, ResizeGpuBars=-1)
c['UEFI']['ReservedMemory'] = []
plistlib.dump(c, open(f'{OUT}/OC/config.plist', 'wb'), sort_keys=True)
print('EFI written:', OUT, '| kexts:', len(kadd), '| kernel patches:', len(amd))

# ---- Optional layers: extra config files next to config.plist, selected after install with
# post-install/switch-config.sh. The kexts are always copied; only these configs load them.
import copy
def add_kexts(cfg, items):
    for src, bundle, comment, minkernel in items:
        top = bundle.split('/')[0]
        if not os.path.exists(f'{OUT}/OC/Kexts/{top}'):
            shutil.copytree(f'{X}/{src}', f'{OUT}/OC/Kexts/{top}', symlinks=True)
        info = plistlib.load(open(f'{OUT}/OC/Kexts/{bundle}/Contents/Info.plist', 'rb'))
        exe = info.get('CFBundleExecutable')
        assert not exe or os.path.exists(f'{OUT}/OC/Kexts/{bundle}/Contents/MacOS/{exe}'), bundle
        cfg['Kernel']['Add'].append(dict(Arch='x86_64', BundlePath=bundle, Comment=comment, Enabled=True,
            ExecutablePath=f'Contents/MacOS/{exe}' if exe else '', MaxKernel='', MinKernel=minkernel,
            PlistPath='Contents/Info.plist'))
def add_bootargs(cfg, extra):
    cfg['NVRAM']['Add'][A]['boot-args'] += ' ' + extra

# Wi-Fi + Bluetooth: MediaTek MT7925 (PCI 14c3:7925, BT USB 13d3:3608), thanhnndev/mt7925-macos
# v2.0-beta.1 / bt-v1.2 (Clear BSD; firmware under LICENCE.mediatek). WPA2/open only, no 6 GHz.
plistlib.dump(c, open(f'{OUT}/OC/config-base.plist', 'wb'), sort_keys=True)   # same as config.plist
wifi = copy.deepcopy(c)
add_kexts(wifi, [
    ('mt7925/itlmt7925.kext', 'itlmt7925.kext', 'Wi-Fi MT7925 core (must precede Native)', ''),
    ('mt7925/itlmt7925Native.kext', 'itlmt7925Native.kext', 'Wi-Fi MT7925 native IO80211 front end', '25.0.0'),
])
# itlmt_m1=0 is required: without it the core never loads the firmware (wifi-state stays "off"; upstream GUIDE omits it).
add_bootargs(wifi, 'itlmt_m1=0 itlmt_native=1 itlmt_native_if=1 itlmt_native_dp=1 itlmt_fast=6')
wifi['NVRAM']['Delete'] = {k: list(v) for k, v in wifi['NVRAM']['Add'].items()}
plistlib.dump(wifi, open(f'{OUT}/OC/config-wifi.plist', 'wb'), sort_keys=True)
print('layer: config-wifi.plist | kexts:', len(wifi['Kernel']['Add']))

bt = copy.deepcopy(wifi)
add_kexts(bt, [
    ('mt7925/MtkBtFw.kext', 'MtkBtFw.kext', 'Bluetooth MT7925 firmware loader', ''),
    ('BrcmPatchRAM/BlueToolFixup.kext', 'BlueToolFixup.kext', 'Bluetooth: bluetoothd fixups', '21.0.0'),
    ('mt7925/BtLeDlFix.kext', 'BtLeDlFix.kext', 'Bluetooth LE connect fix (Lilu plugin)', ''),
])
# MtkBtFw matches by USB id and then checks the chip id; this machine's id is not in the release.
ip = f'{OUT}/OC/Kexts/MtkBtFw.kext/Contents/Info.plist'
info = plistlib.load(open(ip, 'rb'))
pers = copy.deepcopy(info['IOKitPersonalities']['MtkBtFw'])
pers.update(idVendor=0x13d3, idProduct=0x3608)
info['IOKitPersonalities']['MtkBtFw-13d3-3608'] = pers
plistlib.dump(info, open(ip, 'wb'))
bt['NVRAM']['Add'][A].update(bluetoothExternalDongleFailed=bytes(1), bluetoothInternalControllerInfo=bytes(14))
bt['NVRAM']['Delete'] = {k: list(v) for k, v in bt['NVRAM']['Add'].items()}
plistlib.dump(bt, open(f'{OUT}/OC/config-bt.plist', 'wb'), sort_keys=True)
print('layer: config-bt.plist | kexts:', len(bt['Kernel']['Add']))

# GPU: Radeon 890M via Shrewdzl/strix-point-radeon-macos v1.0-preview (PhxBringup 1.0.83).
# This layer only provides the boot-side prerequisites; the userspace stack is installed on
# macOS from post-install/gpu. csr 0x87F lets the auxiliary kexts load and the system volume
# be modified. Kill switches: -strixfboff, -phxfboff, -phxbringupoff (see post-install/README.md).
gpu = copy.deepcopy(bt)
add_kexts(gpu, [
    ('AMFIPass/AMFIPass.kext', 'AMFIPass.kext', 'AMFI relaxation for the GPU userspace (needs -amfipassbeta on 26)', ''),
    ('PhxBringup/PhxBringup.kext', 'PhxBringup.kext', 'Radeon 890M bring-up (1002:150E)', ''),
])
add_bootargs(gpu, '-amfipassbeta ipc_control_port_options=0 phxdebug=1')
gpu['NVRAM']['Add'][A]['csr-active-config'] = bytes.fromhex('7F080000')
# Picker entry "No GPU (switch + reboot)": a second OpenShell whose startup.nsh copies config-nogpu.plist over
# config.plist on the ESP it was started from (%homefilesystem%, needs RealPath) and reboots. For when config-gpu
# no longer reaches the desktop; no other OS needed.
os.makedirs(f'{OUT}/OC/Tools/NoGpu', exist_ok=True)
shutil.copy(f'{BUILD}/Shell.efi', f'{OUT}/OC/Tools/NoGpu/OpenShell.efi')
shutil.copy(f'{R}/post-install/nogpu-startup.nsh', f'{OUT}/OC/Tools/NoGpu/startup.nsh')
gpu['Misc']['Tools'].append(dict(Arguments='', Auxiliary=False, Comment='Switch to config-nogpu.plist and reboot',
    Enabled=True, Flavour='OpenShell:UEFIShell:Shell', FullNvramAccess=False, Name='No GPU (switch config + reboot)',
    Path='NoGpu\\OpenShell.efi', RealPath=True, TextMode=True))
plistlib.dump(gpu, open(f'{OUT}/OC/config-gpu.plist', 'wb'), sort_keys=True)
print('layer: config-gpu.plist | kexts:', len(gpu['Kernel']['Add']))

# Same as config-gpu without the GPU driver: PhxBringup off, every kill switch of the stack set (the AuxKC kexts
# PhxAccel / StrixAMDFB from the macOS-side install may still be there), phxdebug dropped. SIP stays 0x87F so going
# back to config-gpu needs no SIP change. (The GPU install never touches the sealed system volume: PhxGPU's folder is
# an Apple firmlink into the data volume.)
nogpu = copy.deepcopy(gpu)
for k in nogpu['Kernel']['Add']:
    if k['BundlePath'] == 'PhxBringup.kext':
        k['Enabled'] = False
ba = nogpu['NVRAM']['Add'][A]['boot-args'].split()
ba = [a for a in ba if a != 'phxdebug=1'] + ['-phxbringupoff', '-phxacceloff', '-phxfboff', '-strixfboff']
nogpu['NVRAM']['Add'][A]['boot-args'] = ' '.join(ba)
nogpu['Misc']['Tools'] = [t for t in nogpu['Misc']['Tools'] if not t['Path'].startswith('NoGpu')]
plistlib.dump(nogpu, open(f'{OUT}/OC/config-nogpu.plist', 'wb'), sort_keys=True)
print('layer: config-nogpu.plist | kexts:', sum(k['Enabled'] for k in nogpu['Kernel']['Add']))

# GPU (second stack): thanhnndev's 890M port (NMXGPU = Linux amdgpu through FreeBSD LinuxKPI, NMXAccel, Mesa RADV,
# NVMTLDriver Metal plugin), built from source by post-install/nmx/build.sh and installed by post-install/nmx-install.sh.
# NMXGPU attaches to the 890M only with nmxamd=1, so config-nogpu (no nmxamd) is also this stack's kill switch.
# StrixVFCT.kext hands the VBIOS (ACPI VFCT) to NMXGPU; it carries this machine's VBIOS, so it is not in the repo:
# nmx-install.sh --efi builds it from a local dump into EFI/OC/Kexts. OpenCore skips the entry while it is absent.
# amfi_get_out_of_my_way=0x1 amfi=0x80: the ad hoc signed plugin is loaded into WindowServer (as upstream).
nmx = copy.deepcopy(bt)
nmx['Kernel']['Add'].append(dict(Arch='x86_64', BundlePath='StrixVFCT.kext',
    Comment='890M VBIOS (VFCT) for NMXGPU - machine specific, built by post-install/nmx-install.sh --efi',
    Enabled=True, ExecutablePath='', MaxKernel='', MinKernel='25.0.0', PlistPath='Contents/Info.plist'))
add_bootargs(nmx, 'nmxamd=1 amfi_get_out_of_my_way=0x1 amfi=0x80 ipc_control_port_options=0')
nmx['NVRAM']['Add'][A]['csr-active-config'] = bytes.fromhex('7F080000')
# As upstream: the boot framebuffer (IONDRVFramebuffer, ".Display_boot") otherwise takes display index 0, and NMXAccel
# refuses a pipe that drives a framebuffer other than NMXAMDFB ("none of ours -- refusing"), so WindowServer crashes in a
# loop once the accelerator is in. No IONDRV means no screen if NMXGPU fails: config-nogpu (picker "No GPU") keeps it.
nmx['Kernel']['Block'].append(dict(Arch='Any', Comment='boot framebuffer IONDRVFramebuffer steals index 0 from NMXAMDFB',
    Enabled=True, Identifier='com.apple.iokit.IONDRVSupport', MaxKernel='', MinKernel='', Strategy='Exclude'))
nmx['DeviceProperties']['Add']['PciRoot(0x0)/Pci(0x8,0x1)/Pci(0x0,0x0)'] = {
    'IOName': '#display', 'name': b'#display\x00', 'model': 'AMD Radeon 890M',
    'VRAM,totalMB': (4096).to_bytes(4, 'little'), 'VRAM,totalsize': (4096 << 20).to_bytes(8, 'little')}   # = BIOS UMA (display only)
nmx['Misc']['Tools'] = copy.deepcopy(gpu['Misc']['Tools'])   # includes "No GPU (switch config + reboot)"
plistlib.dump(nmx, open(f'{OUT}/OC/config-nmx.plist', 'wb'), sort_keys=True)
print('layer: config-nmx.plist | kexts:', len(nmx['Kernel']['Add']))

# S0 (Modern Standby) sleep, from thanhnndev/ga403wm-hackintosh v2.1 (Clear BSD), tested there only on
# macOS 25G241 / 25G332. SSDT-S0IDLE makes macOS use S0 idle; StrixS0ix supplies the CPU halt AMD lacks
# (without it the halt is cli;hlt forever). AmdCppc: CPPC/EPP and sensors, gated to family 1Ah model 24h.
# Independent of the Wi-Fi/BT/GPU chain: built on the base config.
s0 = copy.deepcopy(c)
s0['ACPI']['Add'].append(dict(Comment='SSDT-S0IDLE.aml (\\_SB.LPS0 = 1 under Darwin)', Enabled=True, Path='SSDT-S0IDLE.aml'))
add_kexts(s0, [
    ('Strix/AmdCppc.kext', 'AmdCppc.kext', 'AMD CPPC / EPP, Tctl and package power (Strix Point)', ''),
    ('Strix/StrixS0ix.kext', 'StrixS0ix.kext', 'S0 idle system sleep: CPU halt + Modern Standby _DSM', '25.0.0'),
])
plistlib.dump(s0, open(f'{OUT}/OC/config-s0ix.plist', 'wb'), sort_keys=True)
print('layer: config-s0ix.plist | kexts:', len(s0['Kernel']['Add']))

# Wi-Fi on macOS 15 Sequoia: MT7925 from thanhnndev/mt7925-macos v1.1 (branch sequoia, Clear BSD).
# The native front end is built for 24H32 (15.8.1) only; MaxKernel keeps both off Tahoe, whose
# kexts of the same name live in config-wifi.plist. Folders are renamed (-15) so both sets fit.
w15 = copy.deepcopy(c)
for src, bundle, comment in (
        ('mt7925-sequoia/itlmt7925.kext', 'itlmt7925-15.kext', 'Wi-Fi MT7925 core, Sequoia v1.1 (must precede Native)'),
        ('mt7925-sequoia/itlmt7925Native.kext', 'itlmt7925Native-15.kext', 'Wi-Fi MT7925 native front end, Sequoia 24H32 ABI')):
    if not os.path.exists(f'{OUT}/OC/Kexts/{bundle}'):
        shutil.copytree(f'{X}/{src}', f'{OUT}/OC/Kexts/{bundle}', symlinks=True)
    exe = plistlib.load(open(f'{OUT}/OC/Kexts/{bundle}/Contents/Info.plist', 'rb'))['CFBundleExecutable']
    assert os.path.exists(f'{OUT}/OC/Kexts/{bundle}/Contents/MacOS/{exe}'), bundle
    w15['Kernel']['Add'].append(dict(Arch='x86_64', BundlePath=bundle, Comment=comment, Enabled=True,
        ExecutablePath=f'Contents/MacOS/{exe}', MaxKernel='24.99.99', MinKernel='24.0.0', PlistPath='Contents/Info.plist'))
add_bootargs(w15, 'itlmt_m1=0 itlmt_native=1 itlmt_native_if=1 itlmt_native_dp=1 itlmt_fast=6')
w15['NVRAM']['Delete'] = {k: list(v) for k, v in w15['NVRAM']['Add'].items()}
plistlib.dump(w15, open(f'{OUT}/OC/config-wifi15.plist', 'wb'), sort_keys=True)
print('layer: config-wifi15.plist | kexts:', len(w15['Kernel']['Add']))
