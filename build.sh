#!/usr/bin/env bash
# podman だけでビルド・開発できるエントリポイント。
#   ./build.sh fonts    Web フォントを生成 → src/assets/fonts/
#   ./build.sh debug    生成済みフォントで高速ビルド → dist/
#   ./build.sh release  フォントの生成込みの本ビルド → dist/
#   ./build.sh dev      開発サーバー (http://localhost:4321、ソースはライブ反映)
#
# フォントは全文字を unicode-range で分割した woff2 群で、合計数十 MB になるため
# git には入れていない (.gitignore)。debug と dev は無ければ自動で生成する。
# release は Containerfile の中で生成するのでローカルの生成物を使わない。
set -euo pipefail
cd "$(dirname "$0")"

build_fonts() {
  echo "フォントを生成します (数分かかります)..." >&2
  podman build --target fonts -t pico-astro:fonts -f Containerfile .
  local ctr
  ctr=$(podman create pico-astro:fonts)
  rm -rf src/assets/fonts
  mkdir -p src/assets/fonts
  podman cp "$ctr:/fonts-out/." src/assets/fonts/
  podman rm -f "$ctr" >/dev/null
  echo "完了: src/assets/fonts/ ($(find src/assets/fonts -name '*.woff2' | wc -l) ファイル)"
}

ensure_fonts() {
  if [ ! -f src/assets/fonts/fonts.css ]; then
    build_fonts
  fi
}

mode=${1:-debug}

case "$mode" in
  fonts)
    build_fonts
    ;;
  debug | release)
    if [ "$mode" = debug ]; then
      ensure_fonts
    fi
    podman build --target "$mode" -t "pico-astro:$mode" -f Containerfile .
    ctr=$(podman create "pico-astro:$mode")
    trap 'podman rm -f "$ctr" >/dev/null' EXIT
    rm -rf dist
    podman cp "$ctr:/app/dist" dist
    echo "完了: dist/ ($mode)"
    ;;
  dev)
    ensure_fonts
    # node_modules は podman volume で永続化しているが、その中の
    # node_modules/.astro/ (Content Layer のキャッシュ) はソースの
    # 変更を検知し損ねて古い結果を返すことがあるため、起動前に消す
    podman run --rm -it \
      -v "$PWD:/app" \
      -v pico-astro-node-modules:/app/node_modules \
      -w /app \
      -p 4321:4321 \
      docker.io/library/node:24-slim \
      sh -c "npm ci && rm -rf node_modules/.astro && npm run dev -- --host 0.0.0.0"
    ;;
  *)
    echo "usage: $0 {fonts|debug|release|dev}" >&2
    exit 1
    ;;
esac
