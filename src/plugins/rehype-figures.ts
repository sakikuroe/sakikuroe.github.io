import { visit } from 'unist-util-visit';
import { toText } from 'hast-util-to-text';
import type { Root, Element, ElementContent } from 'hast';

function isBlankText(node: ElementContent): boolean {
  return node.type === 'text' && node.value.trim() === '';
}

/** children[fromIndex] 以降で、改行などの空白テキストノードを飛ばして
 * 最初の意味のあるノードとそのインデックスを返す */
function nextMeaningfulSibling(
  children: ElementContent[],
  fromIndex: number,
): { node: ElementContent; index: number } | null {
  for (let i = fromIndex; i < children.length; i++) {
    if (!isBlankText(children[i])) return { node: children[i], index: i };
  }
  return null;
}

function imgToFigure(img: Element): Element {
  const alt = typeof img.properties?.alt === 'string' ? img.properties.alt.trim() : '';
  const children: ElementContent[] = [img];
  if (alt) {
    children.push({
      type: 'element',
      tagName: 'figcaption',
      properties: {},
      children: [{ type: 'text', value: alt }],
    });
  }
  return { type: 'element', tagName: 'figure', properties: {}, children };
}

/**
 * Markdown の画像とテーブルにキャプションを付ける rehype プラグイン。
 *
 * 画像: `![alt](src)` だけの段落を <figure><img><figcaption>alt</figcaption></figure>
 * に変換する(alt テキストがキャプションを兼ねる)。同じ段落に画像が複数
 * 並んでいる場合(`![a](1.png) ![b](2.png)`)は、各画像を個別の <figure> にした
 * うえで <div class="image-row"> で横に並べる。
 *
 * テーブル: 表の直後に `Table: キャプション文` という段落を置くと、
 * それを <caption> として表に取り込む(Pandoc の table caption 記法に準拠)。
 */
export default function rehypeFigures() {
  return (tree: Root) => {
    visit(tree, 'element', (node: Element, index, parent) => {
      if (node.tagName !== 'p' || !parent || index === null || index === undefined) return;

      const imgs = node.children.filter((c) => !isBlankText(c));
      if (imgs.length === 0 || !imgs.every((c) => c.type === 'element' && c.tagName === 'img')) {
        return;
      }

      const figures = (imgs as Element[]).map(imgToFigure);
      const replacement: Element =
        figures.length === 1
          ? figures[0]
          : { type: 'element', tagName: 'div', properties: { className: ['image-row'] }, children: figures };

      parent.children[index] = replacement;
    });

    visit(tree, 'element', (node: Element, index, parent) => {
      if (node.tagName !== 'table' || !parent || index === null || index === undefined) return;

      const found = nextMeaningfulSibling(parent.children, index + 1);
      if (!found || found.node.type !== 'element' || found.node.tagName !== 'p') return;

      const match = toText(found.node).trim().match(/^Table:\s*(.+)$/i);
      if (!match) return;

      // 判定にはテキスト化した結果を使うが、caption の中身は元のノードを
      // そのまま移す。match[1] の文字列で作り直すと、キャプション中の数式や
      // 強調・インラインコードがただの文字列に潰れてしまう
      // (`Table: $A$ の固有値` など)
      const captionChildren = found.node.children.filter((c) => !isBlankText(c));
      const first = captionChildren[0];
      if (first?.type === 'text') {
        first.value = first.value.replace(/^\s*Table:\s*/i, '');
        if (first.value === '') captionChildren.shift();
      }

      node.children.unshift({
        type: 'element',
        tagName: 'caption',
        properties: {},
        children: captionChildren,
      });
      parent.children.splice(found.index, 1);
    });
  };
}
