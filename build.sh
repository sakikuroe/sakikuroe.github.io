#!/usr/bin/env bash
# podman だけでビルド・開発できるエントリポイント。
#   ./build.sh debug    同梱フォントで高速ビルド → dist/
#   ./build.sh release  フォントのDL+サブセット込みの本ビルド → dist/
#   ./build.sh dev      開発サーバー (http://localhost:4321、ソースはライブ反映)
set -euo pipefail
cd "$(dirname "$0")"

mode=${1:-debug}

case "$mode" in
  debug | release)
    podman build --target "$mode" -t "pico-astro:$mode" -f Containerfile .
    ctr=$(podman create "pico-astro:$mode")
    trap 'podman rm -f "$ctr" >/dev/null' EXIT
    rm -rf dist
    podman cp "$ctr:/app/dist" dist
    echo "完了: dist/ ($mode)"
    ;;
  dev)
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
    echo "usage: $0 {debug|release|dev}" >&2
    exit 1
    ;;
esac
