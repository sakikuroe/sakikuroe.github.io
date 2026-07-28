// @ts-check
import { defineConfig } from 'astro/config';
import remarkMath from 'remark-math';
import rehypeKatex from 'rehype-katex';
import rehypeFigures from './src/plugins/rehype-figures.ts';

// sakikuroe.github.io (ユーザーページ) にデプロイするため base は不要。
// プロジェクトページ (https://<user>.github.io/<repo>/) にデプロイする
// 場合は base: '/<repo>' も設定すること。
export default defineConfig({
  site: 'https://sakikuroe.github.io',
  markdown: {
    shikiConfig: {
      themes: {
        light: 'github-light',
        dark: 'github-dark',
      },
    },
    remarkPlugins: [remarkMath],
    // rehypeFigures は rehypeKatex より前に置く。後ろにすると、キャプション
    // 判定に使う toText() が KaTeX の3通りの出力(MathML・LaTeX 注釈・表示用
    // HTML)をすべて拾い、同じ文字を3回返してしまう
    rehypePlugins: [rehypeFigures, rehypeKatex],
  },
  vite: {
    server: {
      // podman/docker で --host 0.0.0.0 起動すると、ブラウザ側の HMR
      // (自動リロード)クライアントが接続先ポートを誤認識し、変更検知は
      // 効いても自動リロードされないことがある。ポートを明示して固定する
      hmr: {
        clientPort: 4321,
      },
    },
  },
});
