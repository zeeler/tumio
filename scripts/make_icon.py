#!/usr/bin/env python
"""Generate Tumio's logo and macOS app icon."""

from __future__ import annotations

import subprocess
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
ASSETS = ROOT / "Assets"
ASSETS.mkdir(parents=True, exist_ok=True)
S = 2048


def diagonal_gradient() -> Image.Image:
    stops = [
        (0.00, (14, 165, 233)),
        (0.34, (20, 184, 166)),
        (0.66, (34, 197, 94)),
        (1.00, (245, 158, 11)),
    ]
    y, x = np.mgrid[0:S, 0:S]
    t = (x / (S - 1) * 0.55 + y / (S - 1) * 0.45)
    out = np.zeros((S, S, 3), dtype=np.float32)
    for (p0, c0), (p1, c1) in zip(stops, stops[1:]):
        mask = (t >= p0) & (t <= p1)
        k = ((t - p0) / (p1 - p0))[..., None]
        out[mask] = (np.array(c0) * (1 - k) + np.array(c1) * k)[mask]
    out[t < stops[0][0]] = stops[0][1]
    out[t > stops[-1][0]] = stops[-1][1]
    return Image.fromarray(out.astype(np.uint8), "RGB").convert("RGBA")


def main() -> None:
    canvas = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    gradient = diagonal_gradient()

    # Rounded-square icon body with a transparent outer margin.
    mask = Image.new("L", (S, S), 0)
    ImageDraw.Draw(mask).rounded_rectangle((100, 100, S - 100, S - 100), radius=450, fill=255)
    canvas.paste(gradient, (0, 0), mask)

    # Gentle top-left light and bottom vignette.
    glow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    gd = ImageDraw.Draw(glow)
    gd.ellipse((-500, -650, 1250, 1050), fill=(255, 255, 255, 72))
    glow = glow.filter(ImageFilter.GaussianBlur(180))
    glow.putalpha(Image.composite(glow.getchannel("A"), Image.new("L", (S, S), 0), mask))
    canvas = Image.alpha_composite(canvas, glow)
    shade = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    sd = ImageDraw.Draw(shade)
    sd.rectangle((0, 1150, S, S), fill=(0, 0, 0, 50))
    shade = shade.filter(ImageFilter.GaussianBlur(180))
    shade.putalpha(Image.composite(shade.getchannel("A"), Image.new("L", (S, S), 0), mask))
    canvas = Image.alpha_composite(canvas, shade)

    overlay = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(overlay)

    # Sprout stem and two leaves above a camera-lens base.
    d.rounded_rectangle((995, 850, 1053, 1360), radius=29, fill=(240, 253, 244, 255))
    left = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ld = ImageDraw.Draw(left)
    ld.ellipse((620, 665, 1010, 880), fill=(217, 249, 157, 255))
    left = left.rotate(34, resample=Image.Resampling.BICUBIC, center=(895, 850))
    overlay = Image.alpha_composite(overlay, left)
    d = ImageDraw.Draw(overlay)
    right = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    rd = ImageDraw.Draw(right)
    rd.ellipse((1050, 590, 1490, 815), fill=(255, 255, 255, 255))
    right = right.rotate(-35, resample=Image.Resampling.BICUBIC, center=(1180, 780))
    overlay = Image.alpha_composite(overlay, right)
    d = ImageDraw.Draw(overlay)

    # Camera lens ring.
    d.ellipse((724, 1030, 1324, 1630), fill=(8, 51, 68, 170))
    d.ellipse((724, 1030, 1324, 1630), outline=(255, 255, 255, 255), width=74)
    d.ellipse((890, 1196, 1158, 1464), fill=(251, 191, 36, 255))
    d.ellipse((930, 1236, 1044, 1350), fill=(255, 255, 255, 150))

    # Soft shadow under the lens/illustration.
    shadow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(shadow).ellipse((690, 1570, 1358, 1710), fill=(0, 0, 0, 70))
    shadow = shadow.filter(ImageFilter.GaussianBlur(45))
    canvas = Image.alpha_composite(canvas, Image.composite(shadow, Image.new("RGBA", (S, S), (0, 0, 0, 0)), mask))
    canvas = Image.alpha_composite(canvas, overlay)

    # Inner rim highlight.
    rim = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(rim).rounded_rectangle((130, 130, S - 130, S - 130), radius=425, outline=(255, 255, 255, 55), width=12)
    canvas = Image.alpha_composite(canvas, rim)

    final = canvas.resize((1024, 1024), Image.Resampling.LANCZOS)
    logo = ASSETS / "logo.png"
    final.save(logo)

    iconset = ROOT / "Assets" / "AppIcon.iconset"
    if iconset.exists():
        for p in iconset.iterdir():
            p.unlink()
    iconset.mkdir(parents=True, exist_ok=True)
    for size in (16, 32, 128, 256, 512):
        for scale, suffix in ((1, ""), (2, "@2x")):
            px = size * scale
            name = f"icon_{size}x{size}{suffix}.png"
            final.resize((px, px), Image.Resampling.LANCZOS).save(iconset / name)
    subprocess.run(["iconutil", "-c", "icns", str(iconset), "-o", str(ASSETS / "AppIcon.icns")], check=True)
    print("written", logo, ASSETS / "AppIcon.icns")


if __name__ == "__main__":
    main()
