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
COPY scripts/subset-fonts.sh /usr/local/bin/subset-fonts
# サイトで実際に使われている文字だけを収録するため、本文とテンプレートを
# 走査対象として渡す
COPY content/ /scan/content/
COPY src/ /scan/src/
RUN PATH=/opt/venv/bin:$PATH subset-fonts /tmp/fonts /fonts-out /scan

# ---- release ----
FROM deps AS release
COPY . .
COPY --from=fonts /fonts-out/ src/assets/fonts/
RUN npm run build
