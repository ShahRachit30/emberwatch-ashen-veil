#!/usr/bin/env python3
"""Generate crisp dark-fantasy Android adaptive launcher icons for Emberwatch: Ashen Veil."""

import os
from PIL import Image, ImageDraw

OUT_DIR = os.path.join("assets", "icons")
os.makedirs(OUT_DIR, exist_ok=True)


def make_background(size: int) -> Image.Image:
    img = Image.new("RGBA", (size, size), (14, 12, 18, 255))
    draw = ImageDraw.Draw(img)
    cx, cy = size // 2, size // 2
    for r in range(size // 2, 0, -6):
        t = 1.0 - (r / (size / 2))
        col = (
            int(14 + 34 * t),
            int(12 + 16 * t),
            int(18 + 20 * t),
            255,
        )
        draw.ellipse([cx - r, cy - r, cx + r, cy + r], fill=col)
    # Subtle bronze border square in safe zone
    pad = int(size * 0.14)
    draw.rectangle([pad, pad, size - pad, size - pad], outline=(110, 88, 56, 120), width=max(2, size // 128))
    return img


def make_foreground(size: int, monochrome: bool = False) -> Image.Image:
    img = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img)
    cx, cy = size // 2, size // 2

    gold = (255, 255, 255, 255) if monochrome else (238, 198, 108, 255)
    ember = (255, 255, 255, 230) if monochrome else (232, 78, 42, 255)
    core = (255, 255, 255, 255) if monochrome else (255, 232, 150, 255)
    steel = (255, 255, 255, 200) if monochrome else (175, 182, 196, 255)

    # Outer veil diamond (safe 66% zone for adaptive icon mask)
    r_outer = int(size * 0.27)
    diamond = [(cx, cy - r_outer), (cx + r_outer, cy), (cx, cy + r_outer), (cx - r_outer, cy)]
    draw.polygon(diamond, outline=gold, width=max(4, size // 48))

    # Torch / sword vertical shaft
    sw = max(4, size // 36)
    draw.rectangle([cx - sw, cy - int(size * 0.20), cx + sw, cy + int(size * 0.21)], fill=steel)
    # Crossguard
    gw = int(size * 0.11)
    gh = max(4, size // 48)
    draw.rectangle([cx - gw, cy + int(size * 0.06), cx + gw, cy + int(size * 0.06) + gh], fill=gold)

    # Glowing ember flame atop torch blade
    fr = int(size * 0.095)
    flame_y = cy - int(size * 0.06)
    draw.ellipse([cx - fr, flame_y - fr, cx + fr, flame_y + fr], fill=ember)
    cr = int(fr * 0.55)
    draw.ellipse([cx - cr, flame_y - cr, cx + cr, flame_y + cr], fill=core)
    return img


def main() -> None:
    bg = make_background(432)
    fg = make_foreground(432, monochrome=False)
    mono = make_foreground(432, monochrome=True)
    combined = Image.alpha_composite(bg, fg)

    bg.save(os.path.join(OUT_DIR, "ic_launcher_background.png"))
    fg.save(os.path.join(OUT_DIR, "ic_launcher_foreground.png"))
    mono.save(os.path.join(OUT_DIR, "ic_launcher_monochrome.png"))
    combined.resize((192, 192), Image.Resampling.LANCZOS).save(os.path.join(OUT_DIR, "icon_192.png"))
    combined.resize((512, 512), Image.Resampling.LANCZOS).save(os.path.join(OUT_DIR, "icon_512.png"))
    print("Generated Android adaptive icons in", OUT_DIR)


if __name__ == "__main__":
    main()
