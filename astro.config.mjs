// @ts-check
import { defineConfig } from 'astro/config';

// GitHub Pages のプロジェクトページ (https://<user>.github.io/<repo>/) に
// デプロイする場合は site と base を設定すること:
//   site: 'https://<user>.github.io',
//   base: '/<repo>',
// ユーザーページ (<user>.github.io リポジトリ) や独自ドメインなら base は不要。
export default defineConfig({
  markdown: {
    shikiConfig: {
      themes: {
        light: 'github-light',
        dark: 'github-dark',
      },
    },
  },
});
