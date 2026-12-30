#!/usr/bin/env python3
"""Generate dark-studio icon (.ico) and Inno Setup 6 wizard bitmaps (.bmp).

Outputs:
  - app/assets/vdj-db-cleaner.ico  (16, 32, 48, 256 px PNG-in-ICO RGBA)
  - installer/assets/wizard-sidebar.bmp  (164x314 24-bit RGB BMP)
  - installer/assets/wizard-small.bmp    (55x58 24-bit RGB BMP)

Pass --preview <path.png> to also save a 256x256 PNG preview for visual QA.
"""

from __future__ import annotations

import argparse
import math
import struct
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter

REPO_ROOT = Path(__file__).resolve().parent.parent

# Dark studio palette with Blood crimson accent
BG_TOP = (13, 14, 20)
BG_BOT = (22, 16, 26)
RING_OUTER = (42, 45, 58)
RING_GROOVE = (26, 28, 38)
ACCENT = (225, 55, 76)       # Crimson blood accent
ACCENT_HI = (255, 112, 128)  # Highlight rim
ACCENT_DARK = (132, 24, 42)
INK = (242, 244, 248)
SLATE = (148, 155, 174)
EMERALD = (52, 211, 153)


def make_vertical_gradient(w: int, h: int, top: tuple[int, int, int], bot: tuple[int, int, int]) -> Image.Image:
    img = Image.new("RGBA", (w, h))
    px = img.load()
    for y in range(h):
        t = y / max(1, h - 1)
        r = int(round(top[0] + (bot[0] - top[0]) * t))
        g = int(round(top[1] + (bot[1] - top[1]) * t))
        b = int(round(top[2] + (bot[2] - top[2]) * t))
        for x in range(w):
            # Subtle radial studio glow near upper-center
            nx = (x / max(1, w - 1)) - 0.5
            ny = (y / max(1, h - 1)) - 0.35
            d = math.sqrt(nx * nx + ny * ny)
            glow = max(0.0, 1.0 - d * 1.8) * 18.0
            px[x, y] = (
                min(255, int(r + glow * 1.4)),
                min(255, int(g + glow * 0.3)),
                min(255, int(b + glow * 0.5)),
                255,
            )
    return img


def draw_emblem(size: int) -> Image.Image:
    """Render the vinyl-disc + database-stack + clean-sweep emblem at 2x supersampling."""
    ss = max(256, size * 4)
    img = Image.new("RGBA", (ss, ss), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img)

    pad = int(ss * 0.06)
    rad = int(ss * 0.22)

    # Rounded squircle dark studio tile
    bg = make_vertical_gradient(ss, ss, BG_TOP, BG_BOT)
    mask = Image.new("L", (ss, ss), 0)
    ImageDraw.Draw(mask).rounded_rectangle([pad, pad, ss - pad, ss - pad], radius=rad, fill=255)
    img.paste(bg, (0, 0), mask)

    # Subtle inner border ring
    draw.rounded_rectangle(
        [pad, pad, ss - pad, ss - pad],
        radius=rad,
        outline=(62, 66, 84, 210),
        width=max(2, int(ss * 0.016)),
    )

    cx, cy = ss * 0.5, ss * 0.49
    disc_r = ss * 0.33

    # Soft crimson aura under disc
    glow_layer = Image.new("RGBA", (ss, ss), (0, 0, 0, 0))
    gd = ImageDraw.Draw(glow_layer)
    gd.ellipse(
        [cx - disc_r * 1.05, cy - disc_r * 1.05, cx + disc_r * 1.05, cy + disc_r * 1.05],
        fill=(ACCENT[0], ACCENT[1], ACCENT[2], 70),
    )
    glow_layer = glow_layer.filter(ImageFilter.GaussianBlur(radius=ss * 0.065))
    img = Image.alpha_composite(img, glow_layer)
    draw = ImageDraw.Draw(img)

    # Vinyl disc body
    draw.ellipse(
        [cx - disc_r, cy - disc_r, cx + disc_r, cy + disc_r],
        fill=(18, 20, 28, 255),
        outline=RING_OUTER + (255,),
        width=max(2, int(ss * 0.018)),
    )

    # Concentric grooves
    for frac in (0.86, 0.74, 0.62, 0.50):
        gr = disc_r * frac
        draw.ellipse(
            [cx - gr, cy - gr, cx + gr, cy + gr],
            outline=RING_GROOVE + (255,),
            width=max(1, int(ss * 0.01)),
        )

    # Crimson waveform / sweep arc along bottom-right
    arc_r = disc_r * 0.80
    draw.arc(
        [cx - arc_r, cy - arc_r, cx + arc_r, cy + arc_r],
        start=205,
        end=345,
        fill=ACCENT + (255,),
        width=max(3, int(ss * 0.042)),
    )
    draw.arc(
        [cx - arc_r, cy - arc_r, cx + arc_r, cy + arc_r],
        start=30,
        end=145,
        fill=ACCENT_HI + (220,),
        width=max(2, int(ss * 0.024)),
    )

    # Center crimson label
    lbl_r = disc_r * 0.36
    draw.ellipse(
        [cx - lbl_r, cy - lbl_r, cx + lbl_r, cy + lbl_r],
        fill=ACCENT + (255,),
        outline=ACCENT_HI + (255,),
        width=max(2, int(ss * 0.014)),
    )

    # Spindle hole
    hole_r = disc_r * 0.11
    draw.ellipse(
        [cx - hole_r, cy - hole_r, cx + hole_r, cy + hole_r],
        fill=BG_TOP + (255,),
    )

    # Database cylinder badge in lower-right corner (clean/verified mark)
    bw = ss * 0.28
    bh = ss * 0.26
    bx0 = ss * 0.63
    by0 = ss * 0.62
    bx1 = bx0 + bw
    by1 = by0 + bh
    draw.rounded_rectangle(
        [bx0 - ss * 0.02, by0 - ss * 0.02, bx1 + ss * 0.02, by1 + ss * 0.02],
        radius=int(ss * 0.06),
        fill=(14, 15, 22, 245),
        outline=(68, 72, 92, 255),
        width=max(2, int(ss * 0.014)),
    )
    # Three crisp horizontal database bars inside badge
    bar_pad_x = bw * 0.16
    bar_h = max(3, int(bh * 0.14))
    for idx, (col, end_frac) in enumerate(((INK, 0.84), (SLATE, 0.84), (EMERALD, 0.56))):
        ry = by0 + bh * (0.20 + idx * 0.27)
        x_end = bx0 + bw * end_frac
        draw.rounded_rectangle(
            [bx0 + bar_pad_x, ry, x_end, ry + bar_h],
            radius=bar_h // 2,
            fill=col + (255,),
        )
    # Small checkmark dot at bottom-right of badge
    dot_r = ss * 0.032
    dx = bx1 - bar_pad_x - dot_r * 0.65
    dy = by0 + bh * 0.74 + bar_h * 0.5
    draw.ellipse([dx - dot_r, dy - dot_r, dx + dot_r, dy + dot_r], fill=EMERALD + (255,))

    return img.resize((size, size), Image.Resampling.LANCZOS)


def write_png_ico(out_path: Path, sizes: tuple[int, ...] = (16, 32, 48, 256)) -> Image.Image:
    """Write a PNG-compressed multi-resolution Windows .ico file."""
    import io

    frames: list[tuple[int, bytes]] = []
    preview: Image.Image | None = None
    for s in sizes:
        im = draw_emblem(s)
        if s == 256:
            preview = im
        buf = io.BytesIO()
        im.save(buf, format="PNG", optimize=True)
        frames.append((s, buf.getvalue()))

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
    out_path.write_bytes(bytes(header) + bytes(entries) + bytes(blobs))
    assert preview is not None
    return preview


def write_wizard_sidebar(out_path: Path, emblem: Image.Image) -> None:
    w, h = 164, 314
    canvas = make_vertical_gradient(w, h, (11, 12, 18), (24, 15, 24)).convert("RGBA")

    # Supersampled subtle alpha-blended soundwave lines
    ss = 2
    wave = Image.new("RGBA", (w * ss, h * ss), (0, 0, 0, 0))
    wd = ImageDraw.Draw(wave)
    for i in range(6):
        y0 = (196 + i * 18) * ss
        pts = []
        for x in range(0, w * ss + 1, 4):
            amp = (6.0 + i * 1.4) * ss
            phase = i * 0.65
            y = y0 + math.sin((x / (w * ss)) * math.pi * 2.5 + phase) * amp
            pts.append((x, y))
        alpha = 26 + i * 13
        wd.line(pts, fill=(ACCENT[0], ACCENT[1], ACCENT[2], alpha), width=2 * ss)
    canvas = Image.alpha_composite(canvas, wave.resize((w, h), Image.Resampling.LANCZOS))
    draw = ImageDraw.Draw(canvas)

    # Right hairline border separating sidebar from installer panel
    draw.line([(w - 1, 0), (w - 1, h)], fill=(58, 32, 42, 255), width=1)

    # Top crimson accent bar
    draw.rectangle([0, 0, w, 4], fill=ACCENT + (255,))

    # Centered emblem in upper half
    icon_sz = 104
    icon = emblem.resize((icon_sz, icon_sz), Image.Resampling.LANCZOS)
    canvas.alpha_composite(icon, ((w - icon_sz) // 2, 44))

    # Crisp minimal geometric wordmark bars below emblem (font-free & clean)
    bar_w = 88
    bx = (w - bar_w) // 2
    draw.rounded_rectangle([bx, 166, bx + bar_w, 169], radius=2, fill=ACCENT + (220,))
    draw.rounded_rectangle([bx + 18, 175, bx + bar_w - 18, 177], radius=1, fill=(140, 148, 170, 180))

    # Bottom safe-backup status bars motif
    for idx, (frac, col) in enumerate(((0.76, INK), (0.58, SLATE), (0.44, EMERALD))):
        y = 268 + idx * 10
        draw.rounded_rectangle([24, y, 24 + int(116 * frac), y + 4], radius=2, fill=col + (190,))

    out_path.parent.mkdir(parents=True, exist_ok=True)
    canvas.convert("RGB").save(out_path, format="BMP")


def write_wizard_small(out_path: Path, emblem: Image.Image) -> None:
    w, h = 55, 58
    canvas = Image.new("RGBA", (w, h), BG_TOP + (255,))
    icon_sz = 46
    icon = emblem.resize((icon_sz, icon_sz), Image.Resampling.LANCZOS)
    canvas.alpha_composite(icon, ((w - icon_sz) // 2, (h - icon_sz) // 2))
    out_path.parent.mkdir(parents=True, exist_ok=True)
    canvas.convert("RGB").save(out_path, format="BMP")


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--preview", type=Path, default=None, help="Optional 256x256 PNG preview path")
    args = ap.parse_args()

    ico_path = REPO_ROOT / "app" / "assets" / "vdj-db-cleaner.ico"
    sidebar_path = REPO_ROOT / "installer" / "assets" / "wizard-sidebar.bmp"
    small_path = REPO_ROOT / "installer" / "assets" / "wizard-small.bmp"

    emblem = write_png_ico(ico_path)
    write_wizard_sidebar(sidebar_path, emblem)
    write_wizard_small(small_path, emblem)

    if args.preview is not None:
        args.preview.parent.mkdir(parents=True, exist_ok=True)
        emblem.save(args.preview, format="PNG")

    print(f"wrote {ico_path} ({ico_path.stat().st_size} bytes)")
    print(f"wrote {sidebar_path} ({sidebar_path.stat().st_size} bytes)")
    print(f"wrote {small_path} ({small_path.stat().st_size} bytes)")


if __name__ == "__main__":
    main()
