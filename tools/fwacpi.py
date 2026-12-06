#!/usr/bin/env python3
"""Extract ACPI tables from a UEFI image by brute force:
decompress every LZMA GUID-defined section (recursively), then carve
checksum-valid ACPI tables out of every blob."""
import re, sys, lzma, struct, os, hashlib
LZMA_GUID = bytes.fromhex('98584eee143959429d6edc7bd79403cf')
SIGS = [b'DSDT', b'SSDT', b'FACP', b'APIC', b'HPET', b'MCFG', b'IVRS', b'VFCT', b'ECDT', b'FIDT', b'PCCT', b'SDEV', b'CRAT', b'CDIT', b'WSMT', b'BGRT', b'TPM2', b'UEFI', b'MSDM', b'ABLT']
def lzma_sections(blob):
    p = 0
    while True:
        p = blob.find(LZMA_GUID, p)
        if p < 0: return
        for hdr in (4, 8):
            s = p - hdr
            if s < 0 or blob[s+3] != 0x02: continue
            off = struct.unpack_from('<H', blob, p + 16)[0]
            d = blob[s+off:]
            try:
                out = lzma.LZMADecompressor(lzma.FORMAT_ALONE).decompress(d)
                if out: yield s, out; break
            except Exception: pass
        p += 16
def walk(blob, tag, seen, out):
    h = hashlib.sha1(blob).digest()
    if h in seen: return
    seen.add(h); out.append((tag, blob))
    for s, sub in lzma_sections(blob):
        walk(sub, f'{tag}/lzma@{s:x}', seen, out)
def carve(blob):
    for sig in SIGS:
        p = 0
        while True:
            p = blob.find(sig, p)
            if p < 0: break
            if p + 36 <= len(blob):
                ln = struct.unpack_from('<I', blob, p + 4)[0]
                if 36 <= ln <= 0x80000 and p + ln <= len(blob) and sum(blob[p:p+ln]) & 0xff == 0 and blob[p+8] < 8:
                    yield sig, p, blob[p:p+ln]
            p += 4
img = open(sys.argv[1], 'rb').read(); outdir = sys.argv[2]
blobs = []; walk(img, 'img', set(), blobs)
print(len(blobs), 'blobs'); done = set(); n = {}
for tag, b in blobs:
    for sig, p, t in carve(b):
        h = hashlib.sha1(t).hexdigest()
        if h in done: continue
        done.add(h)
        oem = t[10:16].decode('latin1').strip(); tid = re.sub(r'[^A-Za-z0-9_-]', '', t[16:24].decode('latin1'))
        k = sig.decode(); n[k] = n.get(k, 0) + 1
        fn = f'{k}-{n[k]:02d}-{tid or "x"}.aml'
        open(os.path.join(outdir, fn), 'wb').write(t)
        print(f'{fn:34s} len={len(t):6d} oem={oem:8s} from {tag}@{p:x}')
