import { defineCollection, z } from 'astro:content';
import { glob } from 'astro/loaders';

const pages = defineCollection({
  loader: glob({ pattern: '**/*.md', base: './content' }),
  schema: z.object({
    title: z.string().optional(),
    /** 対話的なツールを本文の後ろに差し込む場合に、その識別子を指定する。
     * 対応表は src/pages/[...slug].astro にある */
    tool: z.enum(['markdown-pdf', 'code-image']).optional(),
  }),
});

export const collections = { pages };
