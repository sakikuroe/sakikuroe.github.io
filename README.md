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
./build.sh debug    # リポジトリ同梱のフォントを使う高速ビルド → dist/
./build.sh release  # フォントを配布元から取得しなおす本ビルド → dist/
```

## デプロイ

`main` ブランチに push すると `.github/workflows/deploy.yml` が
GitHub Actions 上でビルドし、GitHub Pages に公開する
(ローカルの `./build.sh release` と同等の手順をネイティブに実行)。
