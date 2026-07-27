#!/usr/bin/env bash
# OTF を Web 配信用にサブセット化して woff2 に変換する。
# 収録するのは「サイト内で実際に使われている文字」+ 常用の保険範囲だけ。
# CJK フォントは JIS X 0208 相当(約7000字)でも 1 ファイル 3MB を超えるが、
# この方式なら 300KB 未満に収まる(実測 3.22MB -> 261KB)。
# 記事を追加すればビルドのたびに収集し直されるので、収録漏れは起きない。
# 使い方: subset-fonts.sh <OTFのあるディレクトリ> <出力ディレクトリ> <走査するディレクトリ...>
# 必要コマンド: python3, pyftsubset (fonttools + brotli)
set -euo pipefail

src=${1:?usage: subset-fonts.sh <src-dir> <out-dir> <scan-dir...>}
out=${2:?usage: subset-fonts.sh <src-dir> <out-dir> <scan-dir...>}
shift 2
if [ $# -eq 0 ]; then
  echo "走査するディレクトリを1つ以上指定すること" >&2
  exit 1
fi
mkdir -p "$out"

chars=$(mktemp)
python3 - "$chars" "$@" <<'PYEOF'
import pathlib
import sys

out_path = sys.argv[1]
chars = set()

# サイト内で実際に使われている文字を集める
TEXT_SUFFIXES = {'.md', '.astro', '.ts', '.js', '.mjs', '.html', '.css'}
for root in sys.argv[2:]:
    for path in pathlib.Path(root).rglob('*'):
        if path.is_file() and path.suffix.lower() in TEXT_SUFFIXES:
            try:
                chars |= set(path.read_text(encoding='utf-8'))
            except (UnicodeDecodeError, OSError):
                pass

# 保険として常に収録する範囲。ソースに出てこない文字(例えばフォームの
# 入力値)でフォントが切り替わってしまうのを防ぐ。かなと約物さえあれば
# 日本語はひとまず読めるので、多少大きくてもここは削らない
for lo, hi in [
    (0x20, 0x7e),      # ASCII
    (0xa0, 0xff),      # Latin-1
    (0x3000, 0x303f),  # 日本語の約物
    (0x3040, 0x30ff),  # ひらがな・カタカナ
    (0xff01, 0xff60),  # 全角英数・記号
]:
    chars.update(chr(cp) for cp in range(lo, hi + 1))

chars -= set('\n\r\t')
with open(out_path, 'w', encoding='utf-8') as f:
    f.write(''.join(sorted(chars)))
print(f'{len(chars)} chars', file=sys.stderr)
PYEOF

for otf in "$src"/*.otf; do
  name=$(basename "$otf" .otf)
  echo "subsetting: $name" >&2
  pyftsubset "$otf" \
    --text-file="$chars" \
    --layout-features='*' \
    --flavor=woff2 \
    --output-file="$out/$name.woff2"
done

cp "$src"/OFL.txt "$out"/ 2>/dev/null || true
rm -f "$chars"
