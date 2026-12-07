#!/bin/bash
# 共有のシェーダーキャッシュ（/Library/GPUBundles/nvmtl/seed）に、各プロセスのキャッシュで溜まったものを集める（root）。
# LaunchDaemon com.zenbook.nmx-seed が起動 10 分後と 6 時間ごとに実行。手で: sudo bash /Library/NullMoth/nmx-seed-harvest.sh
# 対象: aircache の索引（idx2-*.plist）、spvcache（AIR→SPIR-V）、mesa（RADV の機械語、multi-file キャッシュ）。
# 採用条件: 別々のキャッシュ 2 か所以上に、同じ名前で中身も同じものがある（1 つのアプリだけが書いたものは配らない）。
# 名前はどれも入力のハッシュ。Mesa は読み込み時に CRC とドライバの鍵も確かめる。新しく入れたものがあれば .gen を更新し、
# 各プロセスは次の起動時に足りない分だけを APFS クローンで受け取る（nvmtl_seed_dir、plugin-seed.patch）。
set -uo pipefail
[ "$(id -u)" = 0 ] || { echo "root で実行してください"; exit 1; }
exec /usr/bin/python3 -I - <<'PY'
import collections, glob, hashlib, os, shutil, subprocess, time
SEED = '/Library/GPUBundles/nvmtl/seed'
U = [u for u in glob.glob('/Users/*') if os.path.isdir(u + '/Library')]
SRC = {
    'aircache': [f'{u}/Library/Caches/nvmtl/aircache' for u in U] +
                [c for u in U for c in glob.glob(f'{u}/Library/Containers/*/Data/Library/Caches/nvmtl/aircache')],
    'spvcache': [f'{u}/Library/Caches/nvmtl/spvcache' for u in U] +
                [c for u in U for c in glob.glob(f'{u}/Library/Containers/*/Data/Library/Caches/nvmtl/spvcache')],
    'mesa': [f'{u}/.cache/mesa_shader_cache' for u in U] +
            [c for u in U for c in glob.glob(f'{u}/Library/Containers/*/Data/.cache/mesa_shader_cache')] +
            glob.glob('/private/var/folders/*/*/C/nvmtl-mesa/mesa_shader_cache'),
}
def wanted(kind, rel):
    b = os.path.basename(rel)
    if b.startswith('.') or rel == 'index': return False
    if kind == 'aircache': return b.startswith('idx2-') and b.endswith('.plist')
    if kind == 'mesa': return rel.count('/') == 1
    return '/' not in rel
log = []
for kind, srcs in SRC.items():
    seen = collections.defaultdict(dict); nsrc = 0
    for s in srcs:
        if not os.path.isdir(s): continue
        try:
            nsrc += 1
            for root, dirs, files in os.walk(s):
                for f in files:
                    p = os.path.join(root, f); rel = os.path.relpath(p, s)
                    if not wanted(kind, rel) or os.path.getsize(p) > 16 << 20: continue
                    with open(p, 'rb') as fh: seen[rel][s] = hashlib.sha256(fh.read()).hexdigest()
        except OSError as e:
            log.append(f'{kind}: {s}: {e.strerror}')
    dst = f'{SEED}/{kind}'; os.makedirs(dst, exist_ok=True); added = 0
    for rel, by in seen.items():
        if len(by) < 2 or len(set(by.values())) != 1: continue
        t = os.path.join(dst, rel)
        if os.path.exists(t): continue
        os.makedirs(os.path.dirname(t), exist_ok=True)
        src = next(iter(by))
        subprocess.run(['/bin/cp', '-c', os.path.join(src, rel), t], check=False)
        if os.path.exists(t): os.chmod(t, 0o644); added += 1
    total = sum(len(fs) for _, _, fs in os.walk(dst)) - (1 if os.path.exists(dst + '/.gen') else 0)
    if added or not os.path.exists(dst + '/.gen'):
        h = hashlib.sha256()
        for root, _, fs in sorted(os.walk(dst)):
            for f in sorted(fs):
                if not f.startswith('.'): h.update(os.path.relpath(os.path.join(root, f), dst).encode())
        open(dst + '/.gen', 'w').write(h.hexdigest()[:16] + '\n')
    for root, ds, fs in os.walk(dst):
        os.chmod(root, 0o755)
    log.append(f'{kind}: {nsrc} caches, {len(seen)} entries, +{added} new, seed {total}')
print(time.strftime('%F %T'), ' | '.join(log), flush=True)
PY
