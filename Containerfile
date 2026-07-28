# podman build 用のマルチステージ定義。
#   debug   … リポジトリ同梱のサブセット済みフォントをそのまま使う高速ビルド
#   release … フォントを配布元から取得してサブセットを作り直す本ビルド
# どちらも成果物は /app/dist に生成される。実行は ./build.sh を使うこと。

FROM docker.io/library/node:24-slim AS deps
WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci

# ---- debug ----
FROM deps AS debug
COPY . .
RUN npm run build

# ---- fonts: フォントのダウンロードとサブセット生成 ----
FROM docker.io/library/node:24-slim AS fonts
RUN apt-get update \
  && apt-get install -y --no-install-recommends ca-certificates curl unzip python3 python3-venv \
  && rm -rf /var/lib/apt/lists/*
RUN python3 -m venv /opt/venv && /opt/venv/bin/pip install --no-cache-dir fonttools brotli
ARG FONT_URL=https://github.com/sakikuroe/rounded-noto-sans-cjk/releases/download/v0.1.0/rounded-noto-sans-cjk-v0.1.0.zip
RUN curl -fsSL -o /tmp/fonts.zip "$FONT_URL" \
  && mkdir -p /tmp/fonts \
  && unzip -q /tmp/fonts.zip -d /tmp/fonts
# unicode-ranges.txt はスクリプトが自分と同じディレクトリから読むので一緒に置く
COPY scripts/subset-fonts.sh scripts/unicode-ranges.txt /opt/fontscripts/
# 全文字を unicode-range で分割して配信するので、走査対象を渡す必要はない。
# 本文の変更でこのレイヤーが無効化されないため、キャッシュも効きやすい
RUN PATH=/opt/venv/bin:$PATH bash /opt/fontscripts/subset-fonts.sh /tmp/fonts /fonts-out

# ---- release ----
FROM deps AS release
COPY . .
COPY --from=fonts /fonts-out/ src/assets/fonts/
RUN npm run build
