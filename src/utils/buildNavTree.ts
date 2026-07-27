import type { CollectionEntry } from 'astro:content';

export interface PageLink {
  label: string;
  href: string;
}

/** ディレクトリのノード。1ノード = ツリー一覧ページ1枚に対応する */
export interface DirNode {
  /** コレクション上のパス (例: 'notes/linux') */
  slug: string;
  label: string;
  pages: PageLink[];
  dirs: DirNode[];
}

/** ヘッダーのトップレベル項目: 単体ページ、または一覧ページを持つディレクトリ */
export type NavItem =
  | { kind: 'page'; label: string; href: string }
  | { kind: 'dir'; label: string; href: string; node: DirNode };

/** frontmatter に title が無い場合、ファイル名/ディレクトリ名から表示名を導出する */
export function titleFromSlug(slug: string): string {
  return slug
    .replace(/[-_]+/g, ' ')
    .trim()
    .replace(/(^|\s)\S/g, (c) => c.toUpperCase());
}

function entryTitle(entry: CollectionEntry<'pages'>): string {
  if (entry.data.title) return entry.data.title;
  const lastSegment = entry.id.split('/').pop() ?? entry.id;
  return titleFromSlug(lastSegment);
}

function stripTrailingSlash(base: string): string {
  return base.replace(/\/$/, '');
}

interface MutableNode {
  pages: PageLink[];
  dirs: Map<string, MutableNode>;
}

function newNode(): MutableNode {
  return { pages: [], dirs: new Map() };
}

const compare = (a: string, b: string) => a.localeCompare(b, 'ja');

function toDirNode(name: string, slug: string, node: MutableNode): DirNode {
  const pages = [...node.pages].sort((a, b) => compare(a.label, b.label));
  const dirs = [...node.dirs.entries()]
    .map(([childName, child]) => toDirNode(childName, `${slug}/${childName}`, child))
    .sort((a, b) => compare(a.label, b.label));
  return { slug, label: titleFromSlug(name), pages, dirs };
}

/**
 * コンテンツ全エントリの id(パス)からヘッダーナビゲーションを構築する。
 * トップレベルの単体 md は直接リンク、ディレクトリは一覧ページへのリンクになる。
 */
export function buildNavTree(entries: CollectionEntry<'pages'>[], base: string): NavItem[] {
  const root = newNode();
  const prefix = stripTrailingSlash(base);

  for (const entry of entries) {
    const segments = entry.id.split('/');
    let node = root;
    for (const dir of segments.slice(0, -1)) {
      if (!node.dirs.has(dir)) node.dirs.set(dir, newNode());
      node = node.dirs.get(dir)!;
    }
    node.pages.push({ label: entryTitle(entry), href: `${prefix}/${entry.id}/` });
  }

  const items: NavItem[] = [];
  for (const page of root.pages) {
    items.push({ kind: 'page', label: page.label, href: page.href });
  }
  for (const [name, node] of root.dirs) {
    const dirNode = toDirNode(name, name, node);
    items.push({
      kind: 'dir',
      label: dirNode.label,
      href: `${prefix}/${name}/`,
      node: dirNode,
    });
  }
  items.sort((a, b) => compare(a.label, b.label));
  return items;
}

/** 中間階層を含む全ディレクトリノードを列挙する(一覧ページの生成用) */
export function collectDirNodes(items: NavItem[]): DirNode[] {
  const result: DirNode[] = [];
  const walk = (node: DirNode) => {
    result.push(node);
    node.dirs.forEach(walk);
  };
  for (const item of items) {
    if (item.kind === 'dir') walk(item.node);
  }
  return result;
}
