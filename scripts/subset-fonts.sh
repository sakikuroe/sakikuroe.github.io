#!/usr/bin/env bash
# OTF を Web 配信用の woff2 に変換する。
#
# フォントが収録する全文字を unicode-range で分割して配信する。ブラウザは
# ページに出てくる文字を含むファイルだけを取得するため、全字を配信しても実際の
# 転送量は小さい (Google Fonts の日本語フォントと同じ方式)。
#
# 以前は「ソースに出現する文字だけ」を1ファイルに詰めていた。それだと記事に
# 書いていない漢字 (本文に一度も出てこない「橋」など) がフォントに無く、
# ブラウザのフォールバックで角ゴシックが描かれてしまう。分割配信ならこの
# 収録漏れが原理的に起きない。
#
# 分割の境界は scripts/unicode-ranges.txt (Google Fonts が Noto Sans JP に
# 使っている定義) に従う。単純にコードポイント順で切ると、よく使う漢字が
# 多数のファイルに散ってほぼ全部をダウンロードすることになるが、この定義は
# 使用頻度でまとまっているため少数のファイルで済む。
#
# 併せて @font-face 群を書いた fonts.css も生成する。この CSS が woff2 を
# 相対パスで参照するので、Vite がハッシュ付き URL に解決してくれる。
#
# 使い方: subset-fonts.sh <OTFのあるディレクトリ> <出力ディレクトリ>
# 必要コマンド: python3 (fonttools + brotli)
set -euo pipefail

src=${1:?usage: subset-fonts.sh <src-dir> <out-dir>}
out=${2:?usage: subset-fonts.sh <src-dir> <out-dir>}
ranges_file="$(cd "$(dirname "$0")" && pwd)/unicode-ranges.txt"
mkdir -p "$out"

python3 - "$src" "$out" "$ranges_file" <<'PYEOF'
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from fontTools.ttLib import TTFont

src_dir, out_dir, ranges_path = (Path(p) for p in sys.argv[1:4])

# ファイル名から @font-face の font-family / font-weight を決める
FACES = {
    'RoundedNotoSansCJKJP-Regular': ('Rounded Noto Sans CJK JP', 400),
    'RoundedNotoSansCJKJP-Bold': ('Rounded Noto Sans CJK JP', 700),
    'RoundedNotoCodeCJKJP-Regular': ('Rounded Noto Code CJK JP', 400),
    'RoundedNotoCodeCJKJP-Bold': ('Rounded Noto Code CJK JP', 700),
}

# 先頭に必ず置くチャンク。和文の本文は必ずこの範囲を使うので、この 1 ファイルは
# どのページでも取得される (だから preload の対象にできる)。ファイル名も固定
BASE_RANGES = [
    (0x20, 0x7e),      # ASCII
    (0xa0, 0xff),      # Latin-1
    (0x2000, 0x206f),  # 一般句読点 (ダッシュ・引用符など)
    (0x3000, 0x303f),  # 日本語の約物
    (0x3040, 0x30ff),  # ひらがな・カタカナ
    (0xff01, 0xff60),  # 全角英数・記号
]


def parse_ranges(text):
    """`U+3000-303F,U+3041` 形式をコードポイントの集合にする"""
    cps = set()
    for part in text.split(','):
        part = part.strip().removeprefix('U+').removeprefix('u+')
        if not part:
            continue
        if '-' in part:
            lo, hi = part.split('-')
            cps.update(range(int(lo, 16), int(hi, 16) + 1))
        else:
            cps.add(int(part, 16))
    return cps


def to_ranges(cps):
    """連続するコードポイントを (lo, hi) の並びにまとめる"""
    out = []
    for cp in sorted(cps):
        if out and cp == out[-1][1] + 1:
            out[-1][1] = cp
        else:
            out.append([cp, cp])
    return out


def fmt_unicode_range(cps):
    return ','.join(
        f'U+{lo:X}' if lo == hi else f'U+{lo:X}-{hi:X}' for lo, hi in to_ranges(cps)
    )


groups = [
    parse_ranges(line)
    for line in ranges_path.read_text(encoding='utf-8').splitlines()
    if line.strip() and not line.startswith('#')
]
base = {cp for lo, hi in BASE_RANGES for cp in range(lo, hi + 1)}

jobs = []  # (otf, ラベル, コードポイント集合)
chunks_of = {}  # otf.stem -> [(ラベル, コードポイント集合)]
cmap_of = {}  # otf.stem -> フォントが収録する全コードポイント
for otf in sorted(src_dir.glob('*.otf')):
    if otf.stem not in FACES:
        print(f'スキップ (対象外): {otf.stem}', file=sys.stderr)
        continue
    cps = set(TTFont(otf).getBestCmap())
    # assigned は「どれかのチャンクに割り当て済み」の集合。チャンクに入れる方を
    # コピーしておくこと。同じ集合オブジェクトを共有すると、後段の
    # assigned |= ... がチャンクの中身まで書き換えてしまう
    chunks = [('base', set(cps & base))]
    assigned = set(cps & base)
    for i, g in enumerate(groups):
        c = (cps & g) - assigned
        if c:
            chunks.append((str(i), c))
            assigned |= c
    # 上のどれにも入らなかった文字 (簡体字・ハングルなど)。日本語のページでは
    # ダウンロードされないが、収録漏れを絶対に出さないため最後にまとめて置く
    rest = cps - assigned
    if rest:
        chunks.append(('rest', rest))
    print(f'{otf.stem}: 収録 {len(cps)} 字 → {len(chunks)} ファイル', file=sys.stderr)
    chunks_of[otf.stem] = chunks
    cmap_of[otf.stem] = cps
    jobs += [(otf, label, c) for label, c in chunks]


def build(job):
    otf, label, cps = job
    dest = out_dir / f'{otf.stem}.{label}.woff2'
    unicodes = out_dir / f'.{otf.stem}.{label}.txt'
    unicodes.write_text('\n'.join(f'{lo:X}-{hi:X}' for lo, hi in to_ranges(cps)))
    subprocess.run(
        [
            'pyftsubset', str(otf),
            f'--unicodes-file={unicodes}',
            # 横書きの本文に必要な機能だけ残す。既定では縦書き用の字形 (vert /
            # vrt2) まで保持され、その代替グリフを引き込んでファイルが 2 倍以上に
            # 膨らむ。このサイトは横書きしか使わない
            '--layout-features=kern,palt,liga,clig,calt,ccmp,locl',
            '--flavor=woff2',
            f'--output-file={dest}',
        ],
        check=True,
    )
    unicodes.unlink()
    return dest, len(cps)


print(f'{len(jobs)} 個のサブセットを生成します...', file=sys.stderr)
with ThreadPoolExecutor(max_workers=8) as pool:
    results = dict(pool.map(build, jobs))

total = sum(p.stat().st_size for p in results)
print(f'生成しました: {len(results)} ファイル / 合計 {total // 1024 // 1024} MB', file=sys.stderr)

css = [
    '/* このファイルは scripts/subset-fonts.sh が生成する。手で編集しないこと。',
    '   フォントが収録する全文字を unicode-range で分割し、ページに出てくる',
    '   文字を含むファイルだけがダウンロードされるようにしている */',
    '',
]


def face(family, weight, file, cps):
    return [
        '@font-face {',
        f"  font-family: '{family}';",
        f"  src: url('./{file}') format('woff2');",
        f'  font-weight: {weight};',
        '  font-style: normal;',
        '  font-display: swap;',
        f'  unicode-range: {fmt_unicode_range(cps)};',
        '}',
    ]


for otf, label, cps in jobs:
    family, weight = FACES[otf.stem]
    css += face(family, weight, f'{otf.stem}.{label}.woff2', cps)

# Bold に収録が無い文字は、Regular のファイルを font-weight: 700 として登録し、
# ブラウザに太字を合成させる。この補いが無いと、Bold に無い漢字は @font-face の
# どの unicode-range にも当たらず、指定の効かない次のフォント (OS の角ゴシック)
# で描かれてしまう。合成太字なら少なくとも書体は本文と揃う
for family in {f for f, _ in FACES.values()}:
    pair = {w: s for s, (f, w) in FACES.items() if f == family}
    regular, bold = pair.get(400), pair.get(700)
    if not regular or not bold or regular not in cmap_of or bold not in cmap_of:
        continue
    missing = cmap_of[regular] - cmap_of[bold]
    if not missing:
        continue
    print(
        f'{family}: Bold に無い {len(missing)} 字は Regular から太字を合成する',
        file=sys.stderr,
    )
    for label, cps in chunks_of[regular]:
        m = cps & missing
        if m:
            css += face(family, 700, f'{regular}.{label}.woff2', m)

(out_dir / 'fonts.css').write_text('\n'.join(css) + '\n', encoding='utf-8')
print('fonts.css を生成しました', file=sys.stderr)
PYEOF

cp "$src"/OFL.txt "$out"/ 2>/dev/null || true
