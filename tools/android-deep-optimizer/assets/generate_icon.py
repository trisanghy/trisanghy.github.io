"""Generate high-resolution app icons (PNG, Windows ICO, and macOS iconset)."""
from __future__ import annotations

import argparse
from pathlib import Path
from typing import Tuple

from PIL import Image, ImageDraw, ImageFilter


def _lerp_color(c1: Tuple[int, int, int], c2: Tuple[int, int, int], t: float) -> Tuple[int, int, int, int]:
    t = max(0.0, min(1.0, t))
    return (
        int(c1[0] + (c2[0] - c1[0]) * t),
        int(c1[1] + (c2[1] - c1[1]) * t),
        int(c1[2] + (c2[2] - c1[2]) * t),
        255,
    )


def _diagonal_gradient(size: int, c1: Tuple[int, int, int], c2: Tuple[int, int, int]) -> Image.Image:
    grad = Image.new("RGBA", (size, size))
    px = grad.load()
    denom = max(1, (size - 1) * 2)
    for y in range(size):
        for x in range(size):
            t = (x + y) / denom
            px[x, y] = _lerp_color(c1, c2, t)
    return grad


def render_master_icon(canvas_size: int = 1024) -> Image.Image:
    # Supersample 2x for razor-sharp anti-aliasing
    scale = 2
    s = canvas_size * scale
    img = Image.new("RGBA", (s, s), (0, 0, 0, 0))

    # macOS standard icon safe padding (~9.5% margin)
    pad = int(s * 0.095)
    radius = int(s * 0.195)
    rect = (pad, pad, s - pad, s - pad)

    # 1. Outer drop shadow
    shadow = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    sd = ImageDraw.Draw(shadow)
    sd.rounded_rectangle(
        (pad, pad + int(s * 0.018), s - pad, s - pad + int(s * 0.018)),
        radius=radius,
        fill=(0, 0, 0, 120),
    )
    shadow = shadow.filter(ImageFilter.GaussianBlur(radius=int(s * 0.025)))
    img = Image.alpha_composite(img, shadow)

    # 2. OMP Graphite Purple squircle background (#26252b -> #16141a)
    bg_grad = _diagonal_gradient(s, (38, 37, 43), (22, 20, 26))
    bg_mask = Image.new("L", (s, s), 0)
    ImageDraw.Draw(bg_mask).rounded_rectangle(rect, radius=radius, fill=255)
    bg_layer = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    bg_layer.paste(bg_grad, (0, 0), bg_mask)
    img = Image.alpha_composite(img, bg_layer)

    # 3. Restrained OMP slate-lavender ambient tint behind the shield
    glow = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    gd = ImageDraw.Draw(glow)
    cx, cy = s // 2, int(s * 0.49)
    gr = int(s * 0.25)
    gd.ellipse((cx - gr, cy - gr, cx + gr, cy + gr), fill=(161, 168, 204, 52))
    glow = glow.filter(ImageFilter.GaussianBlur(radius=int(s * 0.085)))
    glow_clipped = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    glow_clipped.paste(glow, (0, 0), bg_mask)
    img = Image.alpha_composite(img, glow_clipped)

    # 4. Crisp subtle inner border stroke
    border_layer = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    bd = ImageDraw.Draw(border_layer)
    bd.rounded_rectangle(
        (pad + 3, pad + 3, s - pad - 3, s - pad - 3),
        radius=radius - 3,
        outline=(255, 255, 255, 42),
        width=max(4, int(s * 0.006)),
    )
    img = Image.alpha_composite(img, border_layer)

    # 5. Center shield matching OMP Graphite Purple accent (#b8bedd -> #7f86ab)
    shield_pts = [
        (s * 0.50, s * 0.235),
        (s * 0.725, s * 0.320),
        (s * 0.725, s * 0.515),
        (s * 0.695, s * 0.615),
        (s * 0.615, s * 0.705),
        (s * 0.50, s * 0.775),
        (s * 0.385, s * 0.705),
        (s * 0.305, s * 0.615),
        (s * 0.275, s * 0.515),
        (s * 0.275, s * 0.320),
    ]
    shield_mask = Image.new("L", (s, s), 0)
    ImageDraw.Draw(shield_mask).polygon(shield_pts, fill=255)
    shield_grad = _diagonal_gradient(s, (184, 190, 221), (127, 134, 171))
    shield_layer = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    shield_layer.paste(shield_grad, (0, 0), shield_mask)
    img = Image.alpha_composite(img, shield_layer)

    # Subtle glossy highlight along top edge of shield
    hi = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    hd = ImageDraw.Draw(hi)
    hd.line(
        [
            (s * 0.285, s * 0.325),
            (s * 0.50, s * 0.245),
            (s * 0.715, s * 0.325),
        ],
        fill=(255, 255, 255, 130),
        width=max(4, int(s * 0.009)),
        joint="curve",
    )
    img = Image.alpha_composite(img, hi)

    # 6. Bold white checkmark inside the shield
    check_layer = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    cd = ImageDraw.Draw(check_layer)
    stroke = max(12, int(s * 0.048))
    p1 = (s * 0.395, s * 0.505)
    p2 = (s * 0.470, s * 0.580)
    p3 = (s * 0.618, s * 0.422)
    cd.line([p1, p2, p3], fill=(255, 255, 255, 255), width=stroke, joint="curve")
    # Rounded endcaps
    r = stroke / 2
    for px, py in (p1, p2, p3):
        cd.ellipse((px - r, py - r, px + r, py + r), fill=(255, 255, 255, 255))
    img = Image.alpha_composite(img, check_layer)

    return img.resize((canvas_size, canvas_size), Image.Resampling.LANCZOS)


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--out-dir", required=True)
    parser.add_argument("--iconset", action="store_true")
    args = parser.parse_args()

    out_dir = Path(args.out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)

    master = render_master_icon(1024)
    png_path = out_dir / "app_icon.png"
    master.save(png_path, format="PNG")

    ico_path = out_dir / "app_icon.ico"
    master.save(
        ico_path,
        format="ICO",
        sizes=[(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)],
    )

    if args.iconset:
        iconset_dir = out_dir / "app_icon.iconset"
        iconset_dir.mkdir(parents=True, exist_ok=True)
        for base in (16, 32, 128, 256, 512):
            master.resize((base, base), Image.Resampling.LANCZOS).save(
                iconset_dir / f"icon_{base}x{base}.png", format="PNG"
            )
            dbl = base * 2
            master.resize((dbl, dbl), Image.Resampling.LANCZOS).save(
                iconset_dir / f"icon_{base}x{base}@2x.png", format="PNG"
            )

    print(f"Generated icons in {out_dir}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
