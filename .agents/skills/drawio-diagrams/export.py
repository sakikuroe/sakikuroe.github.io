#!/usr/bin/env python3
"""draw.io ファイルからコンテナ経由で PNG または SVG を出力するスクリプト。"""

from __future__ import annotations

import argparse
import base64
import re
import struct
import subprocess
import sys
import tempfile
import urllib.parse
import xml.etree.ElementTree as ET
import zlib
from pathlib import Path
from xml.sax.saxutils import escape as xml_escape

SKILL_DIR = Path(__file__).resolve().parent
IMAGE_NAME = "drawio-export:latest"
SUPPORTED_EXTENSIONS = {".png": "png", ".svg": "svg"}
SUPPORTED_THEMES = ("auto", "light", "dark")
HEX_COLOR_RE = re.compile(
    r"^#([0-9a-fA-F]{2})([0-9a-fA-F]{2})([0-9a-fA-F]{2})([0-9a-fA-F]{2})?$"
)
PNG_SIGNATURE = b"\x89PNG\r\n\x1a\n"
PNG_IEND_CHUNK = b"\x00\x00\x00\x00IEND\xaeB`\x82"

COMPOSITE_BG_SCRIPT = """
import sys
from PIL import Image

path, r, g, b, a = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), int(sys.argv[4]), int(sys.argv[5])
fg = Image.open(path).convert("RGBA")
bg = Image.new("RGBA", fg.size, (r, g, b, a))
Image.alpha_composite(bg, fg).save(path)
""".strip()

POSTPROCESS_SVG_SCRIPT = """
import base64
import io
import re
import sys
import xml.etree.ElementTree as ET
from pathlib import Path
from fontTools.subset import Options, Subsetter
from fontTools.ttLib import TTFont

FONT_FAMILY = "Tsubura Sans R30"
REGULAR_TTF = Path("/usr/local/share/fonts/tsubura/TsuburaSans-R30-Regular.ttf")
BOLD_TTF = Path("/usr/local/share/fonts/tsubura/TsuburaSans-R30-Bold.ttf")
SKIP_TAGS = {"style", "script", "metadata", "title", "desc"}

svg_path = Path(sys.argv[1])
theme = sys.argv[2]
svg_text = svg_path.read_text(encoding="utf-8")

def local_tag(tag):
    return tag.rsplit("}", 1)[-1].lower()

def parse_style(style_str):
    props = {}
    for part in style_str.split(";"):
        if ":" in part:
            k, v = part.split(":", 1)
            props[k.strip().lower()] = v.strip()
    return props

def is_bold_weight(val):
    v = val.strip().lower()
    if v in ("bold", "bolder"):
        return True
    if v in ("normal", "lighter"):
        return False
    try:
        return int(v) >= 600
    except ValueError:
        return None

regular_cps = set()
bold_cps = set()

def collect(elem, in_font, bold):
    tag = local_tag(elem.tag)
    if tag in SKIP_TAGS:
        return
    style_props = parse_style(elem.attrib.get("style", ""))
    ff = style_props.get("font-family", elem.attrib.get("font-family"))
    if ff is not None:
        in_font = FONT_FAMILY.lower() in ff.lower()
    if tag in ("b", "strong"):
        bold = True
    fw = style_props.get("font-weight", elem.attrib.get("font-weight"))
    if fw is not None:
        parsed = is_bold_weight(fw)
        if parsed is not None:
            bold = parsed
    if in_font and elem.text:
        target = bold_cps if bold else regular_cps
        target.update(ord(ch) for ch in elem.text if ord(ch) >= 0x20)
    for child in elem:
        collect(child, in_font, bold)
        if in_font and child.tail:
            target = bold_cps if bold else regular_cps
            target.update(ord(ch) for ch in child.tail if ord(ch) >= 0x20)

root = ET.fromstring(svg_text)
collect(root, False, False)

def subset_woff2(ttf_path, cps):
    if not cps or not ttf_path.is_file():
        return None, set()
    font = TTFont(str(ttf_path))
    cmap = set(font.getBestCmap() or ())
    present = cps & cmap
    if not present:
        return None, set()
    opts = Options()
    opts.flavor = "woff2"
    opts.layout_features = ["kern", "palt", "liga", "clig", "calt", "ccmp", "locl"]
    subsetter = Subsetter(options=opts)
    subsetter.populate(unicodes=present)
    subsetter.subset(font)
    buf = io.BytesIO()
    font.save(buf)
    return base64.b64encode(buf.getvalue()).decode("ascii"), present

css_rules = []
reg_b64, _ = subset_woff2(REGULAR_TTF, regular_cps)
if reg_b64:
    css_rules.append(
        f"@font-face{{font-family:'{FONT_FAMILY}';font-weight:400;font-style:normal;"
        f"src:url('data:font/woff2;base64,{reg_b64}') format('woff2');}}"
    )
bold_b64, bold_present = subset_woff2(BOLD_TTF, bold_cps)
if bold_b64:
    css_rules.append(
        f"@font-face{{font-family:'{FONT_FAMILY}';font-weight:700;font-style:normal;"
        f"src:url('data:font/woff2;base64,{bold_b64}') format('woff2');}}"
    )
missing_bold = bold_cps - bold_present
if missing_bold:
    fb_b64, _ = subset_woff2(REGULAR_TTF, missing_bold)
    if fb_b64:
        css_rules.append(
            f"@font-face{{font-family:'{FONT_FAMILY}';font-weight:700;font-style:normal;"
            f"src:url('data:font/woff2;base64,{fb_b64}') format('woff2');}}"
        )
if theme == "auto":
    css_rules.append("@media print{:root,svg{color-scheme:light!important;}}")

if css_rules:
    style_tag = f'<style type="text/css">{"".join(css_rules)}</style>'
    updated, count = re.subn(r"<defs\\s*/>", lambda _: f"<defs>{style_tag}</defs>", svg_text, count=1)
    if count == 0:
        updated, count = re.subn(r"(<defs\\b[^>]*>)", lambda m: m.group(1) + style_tag, svg_text, count=1)
    if count == 0:
        updated, count = re.subn(r"(<svg\\b[^>]*>)", lambda m: m.group(1) + f"<defs>{style_tag}</defs>", svg_text, count=1)
    if count != 1:
        raise ValueError(f"<svg> 要素が見つかりません: {svg_path}")
    svg_path.write_text(updated, encoding="utf-8")
""".strip()


def _run_quiet(cmd: list[str]) -> None:
    result = subprocess.run(cmd, capture_output=True, text=True, check=False)
    if result.returncode != 0:
        if result.stdout:
            sys.stderr.write(result.stdout)
        if result.stderr:
            sys.stderr.write(result.stderr)
        raise subprocess.CalledProcessError(result.returncode, cmd)


def ensure_image(*, rebuild: bool = False) -> None:
    cmd = [
        "podman",
        "build",
        "-t",
        IMAGE_NAME,
        "-f",
        str(SKILL_DIR / "Containerfile"),
    ]
    if rebuild:
        cmd.append("--no-cache")
        cmd.append(str(SKILL_DIR))
        subprocess.run(cmd, check=True)
    else:
        cmd.extend(["-q", str(SKILL_DIR)])
        _run_quiet(cmd)


def _parse_hex_color(value: str) -> tuple[int, int, int, int]:
    match = HEX_COLOR_RE.fullmatch(value)
    if match is None:
        raise ValueError(
            f"--background は #RRGGBB または #RRGGBBAA 形式で指定してください（例: #ffffff, #ffe6c880, #00000000）: {value}"
        )
    r, g, b, a = match.groups()
    return (int(r, 16), int(g, 16), int(b, 16), int(a, 16) if a is not None else 255)


def _find_repo_root(path: Path) -> Path | None:
    resolved = path.resolve()
    candidates = (resolved, *resolved.parents) if resolved.is_dir() else resolved.parents
    for parent in candidates:
        if (parent / ".git").exists():
            return parent
    return None


def _source_reference(src: Path, page: int | None) -> str:
    base = _find_repo_root(src) or Path.cwd().resolve()
    try:
        rel = src.relative_to(base).as_posix()
    except ValueError:
        rel = src.name
    return f"{rel}#page={page or 1}"


def _embed_png_source(png_path: Path, source_ref: str) -> None:
    raw = png_path.read_bytes()
    if not raw.startswith(PNG_SIGNATURE) or not raw.endswith(PNG_IEND_CHUNK):
        raise ValueError(f"想定外の PNG 形式です: {png_path}")

    # PNG iTXt チャンク（UTF-8・非圧縮）: keyword\0 comp_flag comp_method lang\0 translated\0 text
    payload = b"Source\x00\x00\x00\x00\x00" + source_ref.encode("utf-8")
    crc = zlib.crc32(b"iTXt" + payload) & 0xFFFFFFFF
    chunk = struct.pack(">I", len(payload)) + b"iTXt" + payload + struct.pack(">I", crc)

    png_path.write_bytes(raw[: -len(PNG_IEND_CHUNK)] + chunk + PNG_IEND_CHUNK)


def _embed_svg_source(svg_path: Path, source_ref: str) -> None:
    text = svg_path.read_text(encoding="utf-8")
    metadata = f"<metadata><source>{xml_escape(source_ref)}</source></metadata>"
    updated, count = re.subn(r"(<svg\b[^>]*>)", rf"\1{metadata}", text, count=1)
    if count != 1:
        raise ValueError(f"<svg> 要素が見つかりません: {svg_path}")
    svg_path.write_text(updated, encoding="utf-8")


def _decode_diagram_xml(encoded: str) -> ET.Element:
    raw = base64.b64decode(encoded)
    xml_bytes = zlib.decompress(raw, -15)
    xml_str = urllib.parse.unquote(xml_bytes.decode("utf-8"))
    return ET.fromstring(xml_str)


def _count_pages(src: Path) -> int:
    tree = ET.parse(src)
    return len(tree.getroot().findall("diagram"))


def _write_drawio_with_background(src: Path, dst: Path, background: str) -> None:
    tree = ET.parse(src)
    root = tree.getroot()
    for diagram in root.findall("diagram"):
        model = diagram.find("mxGraphModel")
        if model is None and diagram.text and diagram.text.strip():
            model = _decode_diagram_xml(diagram.text.strip())
            diagram.text = None
            diagram.append(model)
        if model is not None:
            model.set("background", background)
    tree.write(dst, encoding="utf-8", xml_declaration=False)


def export(
    drawio_path: Path,
    output_path: Path,
    *,
    page: int | None = None,
    scale: float | None = None,
    width: int | None = None,
    height: int | None = None,
    padding: int | None = None,
    background: str | None = None,
    theme: str | None = None,
    rebuild: bool = False,
) -> None:
    src = drawio_path.resolve()
    if not src.is_file():
        raise FileNotFoundError(f"入力ファイルが見つかりません: {src}")

    out = output_path.resolve()
    out_fmt = SUPPORTED_EXTENSIONS.get(out.suffix.lower())
    if out_fmt is None:
        raise ValueError(
            f"出力ファイルの拡張子は .png または .svg を指定してください: {output_path}"
        )

    if theme is not None and theme not in SUPPORTED_THEMES:
        raise ValueError(
            f"--theme は auto / light / dark のいずれかを指定してください（指定値: {theme}）"
        )
    if out_fmt == "png" and theme == "auto":
        raise ValueError(
            "--theme auto は SVG 出力時のみ指定できます（PNG では light または dark を指定してください）"
        )
    effective_theme = theme or ("auto" if out_fmt == "svg" else "light")

    if out_fmt == "svg" and (scale is not None or width is not None or height is not None):
        raise ValueError("--scale / --width / --height は PNG 出力時のみ指定できます")
    if scale is not None and (width is not None or height is not None):
        raise ValueError("--scale は --width / --height と同時指定できません")
    if scale is not None and scale <= 0:
        raise ValueError("--scale は 0 より大きい値を指定してください")
    if width is not None and width <= 0:
        raise ValueError("--width は 1 以上の整数を指定してください")
    if height is not None and height <= 0:
        raise ValueError("--height は 1 以上の整数を指定してください")
    if padding is not None and padding < 0:
        raise ValueError("--padding は 0 以上の整数を指定してください")

    bg_rgba = _parse_hex_color(background) if background is not None else None

    page_count = _count_pages(src)
    if page is not None and not (1 <= page <= page_count):
        raise ValueError(
            f"--page は 1〜{page_count} の範囲で指定してください（指定値: {page}）"
        )

    ensure_image(rebuild=rebuild)

    out.parent.mkdir(parents=True, exist_ok=True)
    source_ref = _source_reference(src, page)

    # draw.io CLI は半透明背景の PNG を直接出せないため、0 < alpha < 255 の PNG は
    # 透過 PNG (-t) として書き出したあと Pillow で背景色とアルファ合成する。
    use_transparent = bg_rgba is not None and (
        bg_rgba[3] == 0 or (out_fmt == "png" and bg_rgba[3] < 255)
    )
    needs_png_composite = out_fmt == "png" and bg_rgba is not None and 0 < bg_rgba[3] < 255
    xml_background: str | None = None
    if bg_rgba is not None and not use_transparent:
        r, g, b, a = bg_rgba
        if a == 255:
            xml_background = f"#{r:02x}{g:02x}{b:02x}"
        else:
            xml_background = f"rgba({r}, {g}, {b}, {round(a / 255, 4)})"

    with tempfile.TemporaryDirectory(prefix="drawio_export_") as tmp_dir_str:
        if xml_background is not None:
            in_dir = Path(tmp_dir_str)
            tmp_src = in_dir / src.name
            _write_drawio_with_background(src, tmp_src, xml_background)
            in_name = tmp_src.name
        else:
            in_dir = src.parent
            in_name = src.name

        cmd = [
            "podman",
            "run",
            "--rm",
            "--init",
            "-v",
            f"{in_dir}:/in:ro",
            "-v",
            f"{out.parent}:/out",
            IMAGE_NAME,
            "xvfb-run",
            "-a",
            "drawio",
            "-x",
            "-f",
            out_fmt,
            "-o",
            f"/out/{out.name}",
            "--theme",
            effective_theme,
        ]
        if page is not None:
            cmd.extend(["-p", str(page)])
        if padding is not None:
            cmd.extend(["-b", str(padding)])
        if use_transparent:
            cmd.append("-t")
        if out_fmt == "png":
            if scale is not None:
                cmd.extend(["-s", str(scale)])
            if width is not None:
                cmd.extend(["--width", str(width)])
            if height is not None:
                cmd.extend(["--height", str(height)])
        cmd.extend([f"/in/{in_name}", "--no-sandbox", "--disable-dev-shm-usage"])
        _run_quiet(cmd)

    if needs_png_composite and bg_rgba is not None:
        r, g, b, a = bg_rgba
        _run_quiet(
            [
                "podman",
                "run",
                "--rm",
                "-v",
                f"{out.parent}:/out",
                IMAGE_NAME,
                "python3",
                "-c",
                COMPOSITE_BG_SCRIPT,
                f"/out/{out.name}",
                str(r),
                str(g),
                str(b),
                str(a),
            ]
        )

    if out_fmt == "svg":
        _run_quiet(
            [
                "podman",
                "run",
                "--rm",
                "-v",
                f"{out.parent}:/out",
                IMAGE_NAME,
                "python3",
                "-c",
                POSTPROCESS_SVG_SCRIPT,
                f"/out/{out.name}",
                effective_theme,
            ]
        )

    if out_fmt == "png":
        _embed_png_source(out, source_ref)
    else:
        _embed_svg_source(out, source_ref)


def parse_args(argv: list[str]) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="draw.io ファイルからコンテナ経由で PNG または SVG を出力する。",
    )
    parser.add_argument("input", type=Path, help="入力の .drawio ファイル")
    parser.add_argument(
        "--output",
        type=Path,
        required=True,
        help="出力ファイルパス（拡張子 .png または .svg で形式を自動判定）",
    )
    parser.add_argument(
        "--page",
        type=int,
        default=None,
        help="出力するページ番号（1 始まり、省略時は 1 ページ目）",
    )
    parser.add_argument(
        "--scale",
        type=float,
        default=None,
        help="PNG 出力の拡大倍率（例: 2 で 2 倍解像度、--width / --height と排他）",
    )
    parser.add_argument(
        "--width",
        type=int,
        default=None,
        help="PNG 出力の幅（px、アスペクト比維持）",
    )
    parser.add_argument(
        "--height",
        type=int,
        default=None,
        help="PNG 出力の高さ（px、アスペクト比維持）",
    )
    parser.add_argument(
        "--padding",
        type=int,
        default=None,
        help="図の周囲の余白（px、4 辺均等、0 以上、デフォルト 0）",
    )
    parser.add_argument(
        "--background",
        type=str,
        default=None,
        help="背景色（#RRGGBB または #RRGGBBAA 形式のみ。例: #ffffff, #ffe6c880, #00000000）",
    )
    parser.add_argument(
        "--theme",
        choices=SUPPORTED_THEMES,
        default=None,
        help="出力テーマ（auto / light / dark。省略時は SVG で auto、PNG で light。auto は SVG 専用）",
    )
    parser.add_argument(
        "--rebuild",
        action="store_true",
        help="キャッシュを使わず Containerfile から強制再ビルドする",
    )
    return parser.parse_args(argv)


def main() -> None:
    args = parse_args(sys.argv[1:])
    try:
        export(
            args.input,
            args.output,
            page=args.page,
            scale=args.scale,
            width=args.width,
            height=args.height,
            padding=args.padding,
            background=args.background,
            theme=args.theme,
            rebuild=args.rebuild,
        )
    except (FileNotFoundError, ValueError) as exc:
        print(f"error: {exc}", file=sys.stderr)
        sys.exit(2)


if __name__ == "__main__":
    main()
