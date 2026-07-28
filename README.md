# sakikuroe.github.io

Astro + Pico.css による個人サイト。`content/` 配下に Markdown を置くと、
ナビゲーション付きのページとして自動的に公開される。

- 直下の単体 `.md` → そのままページ(例: `content/about.md` → `/about/`)
- ディレクトリ → 一覧ツリーページに自動変換(例: `content/notes/`)
- Shiki によるシンタックスハイライト、KaTeX による数式、画像/表の
  キャプションに対応

ナビゲーションはこの `content/` の構造から `src/utils/buildNavTree.ts`
が自動生成する。ページを追加・削除してもコードの変更は不要。

## 必要環境

[podman](https://podman.io/) のみ。Node を直接インストールする必要はない。

## ローカル開発

```sh
./build.sh dev
```

`http://localhost:4321` でライブリロード付きの開発サーバーが起動する。

## ビルド

```sh
./build.sh debug    # 生成済みフォントを使う高速ビルド → dist/
./build.sh release  # フォントの生成込みの本ビルド → dist/
```

## Web フォント

本文は [Rounded Noto Sans/Code CJK JP](https://github.com/sakikuroe/rounded-noto-sans-cjk)
を自前配信する。フォントが収録する全文字を `unicode-range` で分割した woff2 群
(`scripts/subset-fonts.sh` が生成) を置き、ブラウザにはページに出てくる文字を含む
ファイルだけを取得させる。分割の境界は Google Fonts が Noto Sans JP に使っている
定義 (`scripts/unicode-ranges.txt`) に従う。使用頻度でまとまっているため、
普通の日本語のページなら数ファイルで足りる。

全字を配信するのは、記事に何を書いても本文と同じ書体で表示されるようにするため。
以前は「ソースに出現する文字だけ」を収録していたが、それだと本文に一度も
出てこない漢字がフォントに無く、ブラウザのフォールバックで角ゴシックが混ざった。

生成物は合計数十 MB になるため git には入れていない (`.gitignore`)。
`./build.sh debug` と `./build.sh dev` は無ければ自動で生成する。
明示的に作り直すには:

```sh
./build.sh fonts
```

## デプロイ

`main` ブランチに push すると `.github/workflows/deploy.yml` が
GitHub Actions 上でビルドし、GitHub Pages に公開する
(ローカルの `./build.sh release` と同等の手順をネイティブに実行)。
