import type { CollectionEntry } from 'astro:content';

/** ドロップダウン内の1行: サブディレクトリ見出し(非リンク)またはページリンク */
export type NavRow =
  | { kind: 'heading'; label: string; depth: number }
  | { kind: 'link'; label: string; href: string; depth: number };

/** ヘッダーのトップレベル項目: 単体ページ、または一覧ページを持つディレクトリ */
export type NavItem =
  | { kind: 'page'; label: string; href: string }
  | { kind: 'dir'; label: string; href: string; slug: string; rows: NavRow[] };

interface TreeNode {
  pages: { label: string; href: string }[];
  dirs: Map<string, TreeNode>;
}

/** frontmatter に title が無い場合、ファイル名から表示名を導出する */
export function titleFromSlug(slug: string): string {
  const words = slug.replace(/[-_]+/g, ' ').trim();
  return words.charAt(0).toUpperCase() + words.slice(1);
}

function entryTitle(entry: CollectionEntry<'pages'>): string {
  if (entry.data.title) return entry.data.title;
  const lastSegment = entry.id.split('/').pop() ?? entry.id;
  return titleFromSlug(lastSegment);
}

function entryHref(entry: CollectionEntry<'pages'>, base: string): string {
  return `${base.replace(/\/$/, '')}/${entry.id}/`;
}

function newNode(): TreeNode {
  return { pages: [], dirs: new Map() };
}

/** ツリーを深さ優先でフラットな行リストに変換する(直下ページ→サブディレクトリの順) */
function flatten(node: TreeNode, depth: number, rows: NavRow[]): void {
  const pages = [...node.pages].sort((a, b) => a.label.localeCompare(b.label));
  for (const page of pages) {
    rows.push({ kind: 'link', label: page.label, href: page.href, depth });
  }
  const dirNames = [...node.dirs.keys()].sort((a, b) => a.localeCompare(b));
  for (const name of dirNames) {
    rows.push({ kind: 'heading', label: name, depth });
    flatten(node.dirs.get(name)!, depth + 1, rows);
  }
}

/**
 * コンテンツ全エントリの id(パス)からヘッダーナビゲーションを構築する。
 * トップレベルの単体 md は直接リンク、ディレクトリは配下全階層の行リストを持つ。
 */
export function buildNavTree(entries: CollectionEntry<'pages'>[], base: string): NavItem[] {
  const root = newNode();

  for (const entry of entries) {
    const segments = entry.id.split('/');
    let node = root;
    for (const dir of segments.slice(0, -1)) {
      if (!node.dirs.has(dir)) node.dirs.set(dir, newNode());
      node = node.dirs.get(dir)!;
    }
    node.pages.push({ label: entryTitle(entry), href: entryHref(entry, base) });
  }

  const items: NavItem[] = [];
  for (const page of root.pages) {
    items.push({ kind: 'page', label: page.label, href: page.href });
  }
  for (const [name, node] of root.dirs) {
    const rows: NavRow[] = [];
    flatten(node, 0, rows);
    items.push({
      kind: 'dir',
      label: name,
      href: `${base.replace(/\/$/, '')}/${name}/`,
      slug: name,
      rows,
    });
  }
  items.sort((a, b) => a.label.localeCompare(b.label));
  return items;
}
