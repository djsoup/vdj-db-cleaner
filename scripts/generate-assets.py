#!/usr/bin/env python3
"""Generate dark-studio HiDPI Windows icon (.ico) and Inno Setup 6 wizard bitmaps (.bmp).

Outputs:
  - app/assets/vdj-db-cleaner.ico         (16, 20, 24, 32, 40, 48, 64, 128 DIB + 256 PNG)
  - installer/assets/wizard-sidebar.bmp   (164x314 24-bit RGB BMP)
  - installer/assets/wizard-small.bmp     (55x58 24-bit RGB BMP)

Pass --preview <path.png> to save a 256x256 PNG preview, or
--contact-sheet <path.png> to save a light/dark QA strip covering all 9 sizes.
"""

from __future__ import annotations

import argparse
import io
import math
import struct
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont

REPO_ROOT = Path(__file__).resolve().parent.parent

ICON_SIZES: tuple[int, ...] = (16, 20, 24, 32, 40, 48, 64, 128, 256)

# Dark studio palette with Blood crimson accent and emerald verified mark
BG_TOP = (22, 25, 36)
BG_BOT = (34, 21, 36)
RIM_LARGE = (104, 112, 140)
RIM_SMALL = (128, 138, 170)
RING_OUTER = (64, 70, 92)
RING_GROOVE = (34, 38, 52)
ACCENT = (235, 58, 82)       # Crimson blood accent
ACCENT_HI = (255, 128, 144)  # Highlight rim
ACCENT_DARK = (140, 24, 44)
INK = (244, 246, 250)
SLATE = (156, 164, 186)
EMERALD = (43, 217, 153)
EMERALD_SOFT = (52, 211, 153)
BADGE_BG = (18, 22, 34)
BADGE_CUTOUT = (20, 23, 34)

BOLD_FONT_CANDIDATES: tuple[str, ...] = (
    "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
    "/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf",
    "C:/Windows/Fonts/segoeuib.ttf",
    "C:/Windows/Fonts/arialbd.ttf",
)

REGULAR_FONT_CANDIDATES: tuple[str, ...] = (
    "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
    "/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf",
    "C:/Windows/Fonts/segoeui.ttf",
    "C:/Windows/Fonts/arial.ttf",
)


def load_font(size: int, bold: bool = False) -> ImageFont.FreeTypeFont | None:
    """Load a clean sans-serif TrueType font across Linux and Windows, or return None."""
    candidates = BOLD_FONT_CANDIDATES if bold else REGULAR_FONT_CANDIDATES
    for path_str in candidates:
        p = Path(path_str)
        if p.is_file():
            try:
                return ImageFont.truetype(str(p), size=size)
            except OSError:
                continue
    return None


def make_vertical_gradient(
    w: int,
    h: int,
    top: tuple[int, int, int],
    bot: tuple[int, int, int],
) -> Image.Image:
    """Build a dark studio vertical gradient with a subtle upper-center crimson glow."""
    img = Image.new("RGBA", (w, h))
    px = img.load()
    inv_w = 1.0 / max(1, w - 1)
    inv_h = 1.0 / max(1, h - 1)
    for y in range(h):
        t = y * inv_h
        r = top[0] + (bot[0] - top[0]) * t
        g = top[1] + (bot[1] - top[1]) * t
        b = top[2] + (bot[2] - top[2]) * t
        ny = t - 0.34
        for x in range(w):
            nx = (x * inv_w) - 0.5
            d = math.sqrt(nx * nx + ny * ny)
            glow = max(0.0, 1.0 - d * 1.75) * 20.0
            px[x, y] = (
                min(255, int(round(r + glow * 1.35))),
                min(255, int(round(g + glow * 0.32))),
                min(255, int(round(b + glow * 0.58))),
                255,
            )
    return img


def draw_checkmark(
    draw: ImageDraw.ImageDraw,
    cx: float,
    cy: float,
    span: float,
    color: tuple[int, int, int, int],
    width: int,
) -> None:
    """Draw a crisp rounded checkmark centered visually inside a badge."""
    p0 = (cx - span * 0.42, cy + span * 0.02)
    p1 = (cx - span * 0.10, cy + span * 0.34)
    p2 = (cx + span * 0.44, cy - span * 0.30)
    draw.line([p0, p1, p2], fill=color, width=width, joint="curve")
    r = max(1.0, width * 0.48)
    for px, py in (p0, p1, p2):
        draw.ellipse([px - r, py - r, px + r, py + r], fill=color)


def draw_emblem(size: int) -> Image.Image:
    """Render the optically tuned vinyl-disc + clean/verified badge emblem."""
    small = size <= 24
    ss = max(512, size * 4) if not small else max(256, size * 8)

    img = Image.new("RGBA", (ss, ss), (0, 0, 0, 0))
    pad = int(round(ss * (0.04 if small else 0.055)))
    rad = int(round(ss * 0.22))
    box = [pad, pad, ss - pad, ss - pad]

    # Rounded dark-studio squircle tile
    bg = make_vertical_gradient(ss, ss, BG_TOP, BG_BOT)
    mask = Image.new("L", (ss, ss), 0)
    ImageDraw.Draw(mask).rounded_rectangle(box, radius=rad, fill=255)
    img.paste(bg, (0, 0), mask)

    # Subtle clipped top-rim edge sheen along the flat upper squircle border
    if not small:
        sheen_top = Image.new("RGBA", (ss, ss), (0, 0, 0, 0))
        std_draw = ImageDraw.Draw(sheen_top)
        rim_est = max(4, int(round(ss * 0.022)))
        top_y = pad + rim_est
        std_draw.line(
            [(pad + int(rad * 0.72), top_y), (ss - pad - int(rad * 0.72), top_y)],
            fill=(255, 255, 255, 72),
            width=max(2, int(round(ss * 0.008))),
        )
        sheen_masked = Image.new("RGBA", (ss, ss), (0, 0, 0, 0))
        sheen_masked.paste(sheen_top, (0, 0), mask)
        img = Image.alpha_composite(img, sheen_masked)

    draw = ImageDraw.Draw(img)
    rim_col = RIM_SMALL if small else RIM_LARGE
    rim_w = max(4, int(round(ss * (0.042 if small else 0.022))))
    draw.rounded_rectangle(box, radius=rad, outline=rim_col + (245,), width=rim_w)

    cx = ss * 0.49
    cy = ss * 0.48
    disc_r = ss * (0.35 if small else 0.335)

    # Soft crimson studio aura beneath the vinyl disc
    glow_layer = Image.new("RGBA", (ss, ss), (0, 0, 0, 0))
    gd = ImageDraw.Draw(glow_layer)
    gd.ellipse(
        [cx - disc_r * 1.08, cy - disc_r * 1.08, cx + disc_r * 1.08, cy + disc_r * 1.08],
        fill=(ACCENT[0], ACCENT[1], ACCENT[2], 95 if small else 80),
    )
    glow_layer = glow_layer.filter(ImageFilter.GaussianBlur(radius=ss * 0.055))
    glow_clipped = Image.new("RGBA", (ss, ss), (0, 0, 0, 0))
    glow_clipped.paste(glow_layer, (0, 0), mask)
    img = Image.alpha_composite(img, glow_clipped)
    draw = ImageDraw.Draw(img)

    # Vinyl disc base
    draw.ellipse(
        [cx - disc_r, cy - disc_r, cx + disc_r, cy + disc_r],
        fill=(15, 17, 25, 255),
        outline=RING_OUTER + (255,),
        width=max(3, int(round(ss * (0.028 if small else 0.018)))),
    )

    # Opposing studio specular sheen wedges on vinyl platter
    sheen = Image.new("RGBA", (ss, ss), (0, 0, 0, 0))
    sd = ImageDraw.Draw(sheen)
    disc_box = [cx - disc_r * 0.96, cy - disc_r * 0.96, cx + disc_r * 0.96, cy + disc_r * 0.96]
    sd.pieslice(disc_box, start=208, end=258, fill=(220, 230, 255, 26))
    sd.pieslice(disc_box, start=28, end=78, fill=(220, 230, 255, 20))
    img = Image.alpha_composite(img, sheen)
    draw = ImageDraw.Draw(img)

    # Concentric grooves omitted on <=24px to prevent subpixel mud
    if not small:
        for frac in (0.87, 0.76, 0.65, 0.54):
            gr = disc_r * frac
            draw.ellipse(
                [cx - gr, cy - gr, cx + gr, cy + gr],
                outline=RING_GROOVE + (255,),
                width=max(2, int(round(ss * 0.009))),
            )

    # Bold crimson playback / sweep arcs
    arc_r = disc_r * (0.76 if small else 0.79)
    arc_box = [cx - arc_r, cy - arc_r, cx + arc_r, cy + arc_r]
    draw.arc(
        arc_box,
        start=202,
        end=346,
        fill=ACCENT + (255,),
        width=max(4, int(round(ss * (0.072 if small else 0.048)))),
    )
    draw.arc(
        arc_box,
        start=32,
        end=146,
        fill=ACCENT_HI + (240,),
        width=max(3, int(round(ss * (0.046 if small else 0.028)))),
    )

    # Center crimson record label
    lbl_r = disc_r * (0.40 if small else 0.365)
    draw.ellipse(
        [cx - lbl_r, cy - lbl_r, cx + lbl_r, cy + lbl_r],
        fill=ACCENT + (255,),
        outline=ACCENT_HI + (255,),
        width=max(3, int(round(ss * (0.022 if small else 0.015)))),
    )

    # Spindle hole
    hole_r = disc_r * (0.14 if small else 0.115)
    draw.ellipse(
        [cx - hole_r, cy - hole_r, cx + hole_r, cy + hole_r],
        fill=BG_TOP + (255,),
    )

    if small:
        # High-clarity circular emerald badge with bold checkmark for 16/20/24px
        bcx = ss * 0.74
        bcy = ss * 0.73
        br = ss * 0.215
        ring = br + ss * 0.055
        draw.ellipse(
            [bcx - ring, bcy - ring, bcx + ring, bcy + ring],
            fill=BADGE_CUTOUT + (255,),
        )
        draw.ellipse(
            [bcx - br, bcy - br, bcx + br, bcy + br],
            fill=EMERALD + (255,),
        )
        draw_checkmark(
            draw,
            cx=bcx,
            cy=bcy,
            span=br * 1.18,
            color=(10, 26, 22, 255),
            width=max(4, int(round(ss * 0.068))),
        )
    else:
        # Crisp rounded-square dark badge with emerald border, DB stack rows, and checkmark
        bw = ss * 0.315
        bh = ss * 0.295
        bx0 = ss * 0.600
        by0 = ss * 0.608
        bx1 = bx0 + bw
        by1 = by0 + bh
        cut_pad = ss * 0.024
        badge_rad = int(round(ss * 0.065))

        draw.rounded_rectangle(
            [bx0 - cut_pad, by0 - cut_pad, bx1 + cut_pad, by1 + cut_pad],
            radius=badge_rad + int(round(cut_pad * 0.5)),
            fill=BADGE_CUTOUT + (248,),
        )
        draw.rounded_rectangle(
            [bx0, by0, bx1, by1],
            radius=badge_rad,
            fill=BADGE_BG + (255,),
            outline=EMERALD_SOFT + (255,),
            width=max(3, int(round(ss * 0.018))),
        )

        # Two crisp mini database rows in upper half of badge
        row_x0 = bx0 + bw * 0.16
        row_h = max(4, int(round(bh * 0.125)))
        for idx, (col, end_frac) in enumerate(((INK, 0.84), (SLATE, 0.66))):
            ry = by0 + bh * (0.20 + idx * 0.21)
            rx1 = bx0 + bw * end_frac
            draw.rounded_rectangle(
                [row_x0, ry, rx1, ry + row_h],
                radius=max(2, row_h // 2),
                fill=col + (255,),
            )

        # Bold emerald checkmark centered along lower row of badge
        chk_cx = bx0 + bw * 0.50
        chk_cy = by0 + bh * 0.72
        draw_checkmark(
            draw,
            cx=chk_cx,
            cy=chk_cy,
            span=bw * 0.42,
            color=EMERALD + (255,),
            width=max(4, int(round(ss * 0.026))),
        )

    return img.resize((size, size), Image.Resampling.LANCZOS)


def encode_dib_ico_entry(im: Image.Image) -> bytes:
    """Encode an RGBA Pillow image as a 32-bit bottom-up BGRA ICO DIB + 1-bit AND mask."""
    rgba = im.convert("RGBA")
    w, h = rgba.size
    px = rgba.load()

    and_stride = ((w + 31) // 32) * 4
    xor_bytes = bytearray(w * h * 4)
    and_bytes = bytearray(and_stride * h)

    xor_off = 0
    for y in range(h - 1, -1, -1):
        row_and_off = (h - 1 - y) * and_stride
        for x in range(w):
            r, g, b, a = px[x, y]
            xor_bytes[xor_off] = b
            xor_bytes[xor_off + 1] = g
            xor_bytes[xor_off + 2] = r
            xor_bytes[xor_off + 3] = a
            xor_off += 4
            if a == 0:
                byte_idx = row_and_off + (x >> 3)
                and_bytes[byte_idx] |= 0x80 >> (x & 7)

    size_image = len(xor_bytes) + len(and_bytes)
    bih = struct.pack(
        "<IiiHHIIiiII",
        40,          # biSize (BITMAPINFOHEADER)
        w,           # biWidth
        h * 2,       # biHeight (XOR + AND)
        1,           # biPlanes
        32,          # biBitCount
        0,           # biCompression (BI_RGB)
        size_image,  # biSizeImage
        0,           # biXPelsPerMeter
        0,           # biYPelsPerMeter
        0,           # biClrUsed
        0,           # biClrImportant
    )
    return bih + bytes(xor_bytes) + bytes(and_bytes)


def encode_png_ico_entry(im: Image.Image) -> bytes:
    """Encode an RGBA Pillow image as an optimized PNG payload for 256px ICO entries."""
    buf = io.BytesIO()
    im.convert("RGBA").save(buf, format="PNG", optimize=True)
    return buf.getvalue()


def write_multi_ico(
    out_path: Path,
    sizes: tuple[int, ...] = ICON_SIZES,
) -> dict[int, Image.Image]:
    """Write a 9-size Windows HiDPI .ico (32-bit BGRA DIB for <256, PNG for 256)."""
    rendered: dict[int, Image.Image] = {}
    frames: list[tuple[int, bytes]] = []

    for s in sizes:
        im = draw_emblem(s)
        rendered[s] = im
        payload = encode_png_ico_entry(im) if s >= 256 else encode_dib_ico_entry(im)
        frames.append((s, payload))

    out_path.parent.mkdir(parents=True, exist_ok=True)
    header = struct.pack("<HHH", 0, 1, len(frames))
    offset = 6 + 16 * len(frames)
    entries = bytearray()
    blobs = bytearray()
    for s, data in frames:
        dim = 0 if s >= 256 else s
        entries += struct.pack("<BBBBHHII", dim, dim, 0, 0, 1, 32, len(data), offset)
        blobs += data
        offset += len(data)
    out_path.write_bytes(header + bytes(entries) + bytes(blobs))
    return rendered


def draw_centered_text(
    draw: ImageDraw.ImageDraw,
    w: int,
    y: int,
    text: str,
    font: ImageFont.FreeTypeFont,
    fill: tuple[int, int, int, int],
) -> int:
    """Draw horizontally centered text at top coordinate y and return its bottom y."""
    bbox = draw.textbbox((0, 0), text, font=font)
    tw = bbox[2] - bbox[0]
    th = bbox[3] - bbox[1]
    tx = (w - tw) / 2.0 - bbox[0]
    ty = y - bbox[1]
    draw.text((tx, ty), text, font=font, fill=fill)
    return y + th


def write_wizard_sidebar(out_path: Path, emblem: Image.Image) -> None:
    """Write the 164x314 24-bit RGB Inno Setup wizard sidebar bitmap."""
    w, h = 164, 314
    canvas = make_vertical_gradient(w, h, (13, 15, 22), (28, 17, 29)).convert("RGBA")

    # Supersampled acoustic waveforms along the lower half
    ss = 2
    wave = Image.new("RGBA", (w * ss, h * ss), (0, 0, 0, 0))
    wd = ImageDraw.Draw(wave)
    for i in range(6):
        y0 = (224 + i * 15) * ss
        pts = []
        for x in range(0, w * ss + 1, 4):
            amp = (5.0 + i * 1.2) * ss
            phase = i * 0.65
            y = y0 + math.sin((x / (w * ss)) * math.pi * 2.5 + phase) * amp
            pts.append((x, y))
        alpha = 24 + i * 11
        wd.line(pts, fill=(ACCENT[0], ACCENT[1], ACCENT[2], alpha), width=2 * ss)
    canvas = Image.alpha_composite(canvas, wave.resize((w, h), Image.Resampling.LANCZOS))
    draw = ImageDraw.Draw(canvas)

    # Top crimson accent bar and subtle hairline right edge
    draw.rectangle([0, 0, w, 4], fill=ACCENT + (255,))
    draw.line([(w - 1, 0), (w - 1, h)], fill=(70, 38, 50, 255), width=1)

    # Centered emblem in upper third
    icon_sz = 96
    icon = emblem.resize((icon_sz, icon_sz), Image.Resampling.LANCZOS)
    canvas.alpha_composite(icon, ((w - icon_sz) // 2, 34))

    title_font = load_font(19, bold=True)
    sub_font = load_font(9, bold=False)

    if title_font is not None and sub_font is not None:
        next_y = draw_centered_text(draw, w, 146, "VDJ DB", title_font, INK + (255,))
        next_y = draw_centered_text(draw, w, next_y + 3, "CLEANER", title_font, ACCENT_HI + (255,))
        # Thin divider rule
        div_w = 52
        div_x = (w - div_w) // 2
        draw.rounded_rectangle([div_x, next_y + 9, div_x + div_w, next_y + 11], radius=1, fill=ACCENT + (225,))
        draw_centered_text(draw, w, next_y + 18, "VIRTUALDJ UTILITY", sub_font, SLATE + (230,))
    else:
        # Geometric fallback when no TrueType fonts are available
        bar_w = 88
        bx = (w - bar_w) // 2
        draw.rounded_rectangle([bx, 152, bx + bar_w, 156], radius=2, fill=ACCENT + (225,))
        draw.rounded_rectangle([bx + 18, 164, bx + bar_w - 18, 167], radius=1, fill=SLATE + (190,))

    # Subtle bottom verified status lines motif
    for idx, (frac, col) in enumerate(((0.76, INK), (0.58, SLATE), (0.44, EMERALD))):
        y = 278 + idx * 9
        draw.rounded_rectangle([24, y, 24 + int(116 * frac), y + 4], radius=2, fill=col + (185,))

    out_path.parent.mkdir(parents=True, exist_ok=True)
    canvas.convert("RGB").save(out_path, format="BMP")


def write_wizard_small(out_path: Path, emblem: Image.Image) -> None:
    """Write the 55x58 24-bit RGB Inno Setup wizard top-right small bitmap."""
    w, h = 55, 58
    canvas = Image.new("RGBA", (w, h), (20, 22, 32, 255))
    icon_sz = 48
    icon = emblem.resize((icon_sz, icon_sz), Image.Resampling.LANCZOS)
    canvas.alpha_composite(icon, ((w - icon_sz) // 2, (h - icon_sz) // 2))
    out_path.parent.mkdir(parents=True, exist_ok=True)
    canvas.convert("RGB").save(out_path, format="BMP")


def write_contact_sheet(out_path: Path, rendered: dict[int, Image.Image]) -> None:
    """Render all icon sizes side-by-side on dark and light strips plus a 256px preview."""
    sizes = tuple(sorted(rendered.keys()))
    label_font = load_font(12, bold=True) or ImageFont.load_default()
    small_font = load_font(11, bold=False) or ImageFont.load_default()

    # Width computed from summed icon widths + padding on the right of the 256px hero
    gap = 18
    strip_w = max(860, 24 + sum(max(s, 36) + gap for s in sizes) + 16)
    strip_h = 300
    hero_h = 304
    total_h = 44 + strip_h + hero_h

    sheet = Image.new("RGB", (strip_w, total_h), (14, 16, 22))
    draw = ImageDraw.Draw(sheet)
    draw.text((24, 14), "VDJ DB Cleaner — 9-Size HiDPI Icon QA Contact Sheet", font=label_font, fill=INK)

    # Dark Windows 11 titlebar strip & Light Explorer strip
    strips = (
        ("Dark Titlebar (#1E2028)", (30, 32, 40), (226, 232, 240), 44),
        ("Light Explorer (#F3F4F6)", (243, 244, 246), (30, 35, 48), 44 + strip_h // 2),
    )
    band_h = strip_h // 2
    for title, bg_col, txt_col, y0 in strips:
        draw.rectangle([0, y0, strip_w, y0 + band_h], fill=bg_col)
        draw.text((24, y0 + 10), title, font=small_font, fill=txt_col)
        x = 24
        baseline_y = y0 + band_h - 32
        for s in sizes:
            slot_w = max(s, 36)
            im = rendered[s]
            ix = x + (slot_w - s) // 2
            iy = baseline_y - s
            if s == 256:
                # Fit 256px frame proportionally inside the strip band so it doesn't clip
                thumb_sz = 92
                thumb = im.resize((thumb_sz, thumb_sz), Image.Resampling.LANCZOS)
                slot_w = thumb_sz
                ix = x
                iy = baseline_y - thumb_sz
                sheet.paste(thumb, (ix, iy), thumb)
                lbl = "256→92"
            else:
                sheet.paste(im, (ix, iy), im)
                lbl = f"{s}"
            bbox = draw.textbbox((0, 0), lbl, font=small_font)
            lw = bbox[2] - bbox[0]
            draw.text((x + (slot_w - lw) // 2, baseline_y + 8), lbl, font=small_font, fill=txt_col)
            x += slot_w + gap

    # Lower hero panel showing native 256x256 icon on dark and 16px/24px/32px zoomed 4x
    hy = 44 + strip_h
    draw.rectangle([0, hy, strip_w, total_h], fill=(20, 22, 30))
    hero = rendered[256]
    sheet.paste(hero, (28, hy + 24), hero)
    draw.text((312, hy + 28), "Full-size 256×256 PNG-in-ICO", font=label_font, fill=INK)
    draw.text((312, hy + 52), "4× Pixel Zoom (16, 20, 24, 32 px DIBs)", font=small_font, fill=SLATE)
    zx = 312
    for s in (16, 20, 24, 32):
        zoomed = rendered[s].resize((s * 4, s * 4), Image.Resampling.NEAREST)
        sheet.paste(zoomed, (zx, hy + 84), zoomed)
        draw.text((zx, hy + 88 + s * 4 + 4), f"{s}px ×4", font=small_font, fill=SLATE)
        zx += s * 4 + 26

    out_path.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(out_path, format="PNG")


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--preview", type=Path, default=None, help="Optional 256x256 PNG preview path")
    ap.add_argument(
        "--contact-sheet",
        type=Path,
        default=None,
        help="Optional QA contact sheet PNG showing all sizes on dark & light backgrounds",
    )
    args = ap.parse_args()

    ico_path = REPO_ROOT / "app" / "assets" / "vdj-db-cleaner.ico"
    sidebar_path = REPO_ROOT / "installer" / "assets" / "wizard-sidebar.bmp"
    small_path = REPO_ROOT / "installer" / "assets" / "wizard-small.bmp"

    rendered = write_multi_ico(ico_path, ICON_SIZES)
    emblem_256 = rendered[256]
    write_wizard_sidebar(sidebar_path, emblem_256)
    write_wizard_small(small_path, emblem_256)

    if args.preview is not None:
        args.preview.parent.mkdir(parents=True, exist_ok=True)
        emblem_256.save(args.preview, format="PNG")

    if args.contact_sheet is not None:
        write_contact_sheet(args.contact_sheet, rendered)
        print(f"wrote {args.contact_sheet} ({args.contact_sheet.stat().st_size} bytes)")

    print(f"wrote {ico_path} ({ico_path.stat().st_size} bytes)")
    print(f"wrote {sidebar_path} ({sidebar_path.stat().st_size} bytes)")
    print(f"wrote {small_path} ({small_path.stat().st_size} bytes)")


if __name__ == "__main__":
    main()
