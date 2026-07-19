---
title: Ownership
---

# 見出し1 (h1): Markdown デモ

このページは Markdown の全要素とシンタックスハイライトの表示確認用デモです。

## 見出し2 (h2)

### 見出し3 (h3)

#### 見出し4 (h4)

##### 見出し5 (h5)

###### 見出し6 (h6)

## インライン装飾

**太字**、*斜体*、~~取り消し線~~、`インラインコード`、***太字かつ斜体***。

[リンク (Astro 公式ドキュメント)](https://docs.astro.build/) と、脚注付きの文章です[^1]。

[^1]: これは脚注の本文です。ページ下部に表示されます。

## 箇条書き(ネスト)

- 所有権 (Ownership)
  - 各値はただ1つの所有者を持つ
  - 所有者がスコープを抜けると値は破棄される
    - `Drop` トレイトが呼ばれる
- 借用 (Borrowing)
  - 不変参照は複数持てる
  - 可変参照は同時に1つだけ

## 番号付きリスト(ネスト)

1. 値を束縛する
2. 所有権を移動する
   1. 関数に渡す
   2. 別の変数に代入する
3. スコープを抜けて破棄される

## タスクリスト

- [x] 所有権を理解する
- [x] 借用を理解する
- [ ] ライフタイムを理解する

## テーブル

| 概念 | キーワード | 同時に持てる数 |
| --- | --- | --- |
| 所有 | `let` | 1 |
| 不変借用 | `&T` | 複数 |
| 可変借用 | `&mut T` | 1 |

## コードブロック

### Rust

```rust
fn main() {
    let s = String::from("hello");
    takes_ownership(s);
    // ここで s はもう使えない(所有権が移動した)
}

fn takes_ownership(s: String) {
    println!("{s}");
}
```

### Python

```python
from dataclasses import dataclass

@dataclass
class Point:
    x: float
    y: float

    def norm(self) -> float:
        return (self.x ** 2 + self.y ** 2) ** 0.5

print(Point(3.0, 4.0).norm())  # 5.0
```

### Bash

```bash
#!/usr/bin/env bash
set -euo pipefail

for f in content/**/*.md; do
  echo "Processing: $f"
done
```

### JavaScript

```javascript
const items = await fetch('/api/items').then((r) => r.json());
const names = items
  .filter((item) => item.active)
  .map(({ name }) => name.toUpperCase());
console.log(names);
```

## 引用(ネスト含む)

> 所有権は Rust の最も特徴的な機能である。
>
> > メモリ安全性をガベージコレクタなしで保証する。
>
> — The Rust Programming Language

## 画像

![サンプル画像](/demo-image.svg)

## 水平線

---

以上でデモは終わりです。
