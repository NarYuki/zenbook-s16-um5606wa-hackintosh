#!/usr/bin/env python3
import sys, re
sys.path.insert(0, __import__('os').path.dirname(__import__('os').path.abspath(__file__)))
import lzma, struct, hashlib
LZMA_GUID = bytes.fromhex('98584eee143959429d6edc7bd79403cf')
def secs(blob):
    p = 0
    while (p := blob.find(LZMA_GUID, p)) >= 0:
        for hdr in (4, 8):
            s = p - hdr
            if s < 0 or blob[s+3] != 2: continue
            off = struct.unpack_from('<H', blob, p+16)[0]
            try:
                out = lzma.LZMADecompressor(lzma.FORMAT_ALONE).decompress(blob[s+off:])
                if out: yield out; break
            except Exception: pass
        p += 16
def walk(b, seen, out):
    h = hashlib.sha1(b).digest()
    if h in seen: return
    seen.add(h); out.append(b)
    for s in secs(b): walk(s, seen, out)
blobs = []; walk(open(sys.argv[1], 'rb').read(), set(), blobs)
pats = [w.encode('utf-16le') for w in sys.argv[2:]]
found = set()
for b in blobs:
    for pat in pats:
        for m in re.finditer(re.escape(pat), b, re.I):
            s = m.start()
            while s >= 2 and 0x20 <= b[s-2] < 0x7f and b[s-1] == 0: s -= 2
            e = m.end()
            while e + 1 < len(b) and 0x20 <= b[e] < 0x7f and b[e+1] == 0: e += 2
            found.add(b[s:e].decode('utf-16le'))
for f in sorted(found): print(f[:110])
