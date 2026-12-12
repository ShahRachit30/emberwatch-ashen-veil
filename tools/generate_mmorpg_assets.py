"""Generates rich multi-frame 24x24 pixel-art RPG spritesheets and 16x16 tileset."""

from __future__ import annotations

import random
import struct
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
ART_DIR = ROOT / "assets" / "art"


def write_png(path: Path, width: int, height: int, rgba_pixels: bytes) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    raw = bytearray()
    stride = width * 4
    for y in range(height):
        raw.append(0)
        raw.extend(rgba_pixels[y * stride : (y + 1) * stride])

    def chunk(tag: bytes, data: bytes) -> bytes:
        crc = zlib.crc32(tag + data) & 0xFFFFFFFF
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", crc)

    ihdr = struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0)
    idat = zlib.compress(bytes(raw), level=9)
    path.write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", idat) + chunk(b"IEND", b""))


class Canvas:
    def __init__(self, w: int, h: int) -> None:
        self.w = w
        self.h = h
        self.buf = bytearray(w * h * 4)

    def px(self, x: int, y: int, c: tuple[int, int, int, int]) -> None:
        if 0 <= x < self.w and 0 <= y < self.h:
            i = (y * self.w + x) * 4
            self.buf[i] = c[0]
            self.buf[i + 1] = c[1]
            self.buf[i + 2] = c[2]
            self.buf[i + 3] = c[3]

    def rect(self, x: int, y: int, w: int, h: int, c: tuple[int, int, int, int]) -> None:
        for yy in range(y, y + h):
            for xx in range(x, x + w):
                self.px(xx, yy, c)


def build_tileset() -> None:
    # 8x3 of 16x16 = 128x48
    c = Canvas(128, 48)
    rng = random.Random(101)

    def draw_stone_floor(tx: int, ty: int, base: tuple[int, int, int], accent: tuple[int, int, int], crack: tuple[int, int, int]) -> None:
        ox, oy = tx * 16, ty * 16
        for y in range(16):
            for x in range(16):
                r, g, b = base
                if (x + y * 3) % 7 == 0 and rng.random() < 0.4:
                    r, g, b = accent
                if x == 0 or y == 0 or (x == 8 and y >= 8) or (y == 8 and x < 8):
                    r, g, b = crack
                c.px(ox + x, oy + y, (r, g, b, 255))

    def draw_wall(tx: int, ty: int, top: tuple[int, int, int], face: tuple[int, int, int], mortar: tuple[int, int, int]) -> None:
        ox, oy = tx * 16, ty * 16
        for y in range(16):
            for x in range(16):
                if y < 6:
                    col = mortar if (y in (0, 5) or (x % 8 == 0)) else top
                else:
                    col = mortar if (y in (6, 10, 15) or ((x + (4 if y > 10 else 0)) % 8 == 0)) else face
                c.px(ox + x, oy + y, (*col, 255))

    # Row 0: Floors
    draw_stone_floor(1, 0, (78, 76, 82), (92, 90, 96), (52, 50, 56))       # cobble hub
    draw_stone_floor(2, 0, (56, 54, 60), (68, 65, 72), (38, 36, 42))       # crypt stone
    draw_stone_floor(3, 0, (44, 62, 50), (60, 86, 62), (30, 42, 34))       # fungal moss
    draw_stone_floor(4, 0, (38, 34, 46), (58, 46, 72), (24, 20, 30))       # obsidian
    # Water/lava pool (5,0)
    for y in range(16):
        for x in range(16):
            wave = 14 if ((x + y) % 5 == 0) else 0
            c.px(5 * 16 + x, y, (32 + wave, 68 + wave, 118 + wave, 255))
    # Road trim (6,0)
    draw_stone_floor(6, 0, (98, 86, 72), (112, 98, 84), (66, 56, 46))
    # Carpet hub (7,0)
    draw_stone_floor(7, 0, (112, 36, 42), (132, 46, 52), (76, 22, 26))

    # Row 1: Walls & Props
    draw_wall(0, 1, (145, 140, 132), (105, 100, 94), (62, 58, 56))         # citadel wall
    draw_wall(1, 1, (112, 108, 104), (78, 74, 72), (44, 42, 42))           # ruin wall
    draw_wall(2, 1, (82, 104, 84), (54, 74, 58), (32, 46, 36))             # moss wall
    draw_wall(3, 1, (74, 64, 88), (48, 40, 62), (24, 20, 34))              # obsidian wall

    # Pillar (4,1)
    c.rect(4 * 16 + 4, 16 + 2, 8, 12, (130, 126, 120, 255))
    c.rect(4 * 16 + 3, 16 + 1, 10, 3, (165, 160, 152, 255))
    c.rect(4 * 16 + 3, 16 + 12, 10, 3, (95, 92, 88, 255))

    # Brazier (5,1)
    c.rect(5 * 16 + 4, 16 + 8, 8, 6, (90, 88, 92, 255))
    c.rect(5 * 16 + 5, 16 + 4, 6, 4, (245, 140, 42, 255))
    c.rect(5 * 16 + 6, 16 + 2, 4, 3, (255, 225, 95, 255))

    # Portal (6,1)
    for y in range(16):
        for x in range(16):
            d = (x - 7.5) ** 2 + (y - 7.5) ** 2
            if 18 <= d <= 44:
                c.px(6 * 16 + x, 16 + y, (90, 200, 255, 255))
            elif d < 18:
                c.px(6 * 16 + x, 16 + y, (190, 240, 255, 255))

    # Chest (7,1)
    c.rect(7 * 16 + 2, 16 + 5, 12, 8, (148, 96, 44, 255))
    c.rect(7 * 16 + 2, 16 + 7, 12, 2, (220, 185, 72, 255))
    c.rect(7 * 16 + 7, 16 + 7, 2, 3, (250, 220, 100, 255))

    # Row 2: Loot Bag (0,2), Anvil (1,2), Sign (2,2), Torch (3,2)
    c.rect(4, 32 + 5, 8, 8, (176, 134, 68, 255))
    c.rect(6, 32 + 3, 4, 3, (218, 178, 92, 255))
    c.rect(5, 32 + 6, 6, 1, (245, 215, 110, 255))

    c.rect(16 + 3, 32 + 6, 10, 4, (110, 114, 124, 255))
    c.rect(16 + 5, 32 + 10, 6, 4, (82, 86, 94, 255))

    c.rect(32 + 3, 32 + 3, 10, 8, (150, 108, 62, 255))
    c.rect(32 + 7, 32 + 11, 2, 4, (104, 72, 40, 255))
    c.rect(32 + 5, 32 + 5, 6, 2, (235, 220, 175, 255))

    write_png(ART_DIR / "rpg_tiles.png", 128, 48, bytes(c.buf))


def draw_humanoid(
    c: Canvas,
    ox: int,
    oy: int,
    cloak: tuple[int, int, int],
    armour: tuple[int, int, int],
    helm: tuple[int, int, int],
    weapon: tuple[int, int, int],
    step: int,
    attack: bool,
    staff: bool = False,
) -> None:
    outline = (18, 18, 24, 255)
    skin = (232, 192, 158, 255)
    bob = -1 if step in (1, 3) else 0
    leg_l = 1 if step == 1 else (-1 if step == 3 else 0)
    leg_r = -leg_l

    # Shadow
    c.rect(ox + 7, oy + 20, 10, 2, (0, 0, 0, 95))
    # Legs
    c.rect(ox + 8, oy + 16 + leg_l, 3, 4, outline)
    c.rect(ox + 13, oy + 16 + leg_r, 3, 4, outline)
    c.rect(ox + 9, oy + 16 + leg_l, 2, 3, (*armour, 255))
    c.rect(ox + 13, oy + 16 + leg_r, 2, 3, (*armour, 255))
    # Torso / Cloak
    c.rect(ox + 6, oy + 9 + bob, 12, 8, outline)
    c.rect(ox + 7, oy + 10 + bob, 10, 6, (*cloak, 255))
    c.rect(ox + 9, oy + 10 + bob, 6, 5, (*armour, 255))
    # Head / Helm
    c.rect(ox + 7, oy + 3 + bob, 10, 7, outline)
    c.rect(ox + 8, oy + 4 + bob, 8, 5, (*helm, 255))
    c.rect(ox + 9, oy + 6 + bob, 6, 2, skin)
    c.px(ox + 10, oy + 6 + bob, outline)
    c.px(ox + 13, oy + 6 + bob, outline)
    # Weapon
    if attack:
        c.rect(ox + 17, oy + 9 + bob, 6, 2, (*weapon, 255))
        c.rect(ox + 16, oy + 8 + bob, 2, 4, (220, 190, 90, 255))
    elif staff:
        c.rect(ox + 17, oy + 4 + bob, 2, 14, (132, 86, 48, 255))
        c.rect(ox + 16, oy + 2 + bob, 4, 3, (*weapon, 255))
    else:
        c.rect(ox + 17, oy + 7 + bob, 2, 8, (*weapon, 255))
        c.rect(ox + 16, oy + 12 + bob, 4, 2, (200, 175, 85, 255))


def build_characters() -> None:
    # 8x5 of 24x24 = 192x120
    c = Canvas(192, 120)
    classes = [
        ((156, 48, 48), (180, 184, 194), (195, 200, 210), (235, 240, 250), False),   # Warden
        ((48, 108, 72), (68, 74, 82), (56, 124, 82), (185, 235, 195), False),        # Rogue
        ((62, 72, 148), (88, 54, 126), (92, 102, 182), (255, 145, 58), True),        # Arcanist
        ((126, 42, 34), (110, 82, 62), (146, 134, 126), (225, 105, 82), False),      # Berserker
    ]
    for row, (cloak, arm, helm, wpn, staff) in enumerate(classes):
        for col in range(8):
            step = col % 4 if col < 6 else 0
            atk = col >= 6
            draw_humanoid(c, col * 24, row * 24, cloak, arm, helm, wpn, step, atk, staff)

    # Row 4: NPCs (Quest, Smith, Trainer, AI Ally) x 2 frames
    npcs = [
        ((165, 135, 54), (120, 124, 138), (190, 165, 82), (245, 220, 110), False),
        ((130, 68, 42), (94, 98, 108), (120, 86, 62), (190, 195, 205), False),
        ((96, 56, 132), (76, 62, 98), (126, 86, 164), (145, 215, 255), True),
        ((58, 124, 164), (145, 150, 162), (168, 174, 184), (220, 235, 245), False),
    ]
    for ni, (cloak, arm, helm, wpn, staff) in enumerate(npcs):
        for f in range(2):
            draw_humanoid(c, (ni * 2 + f) * 24, 4 * 24, cloak, arm, helm, wpn, f, False, staff)

    write_png(ART_DIR / "rpg_characters.png", 192, 120, bytes(c.buf))


def build_monsters() -> None:
    # 6x4 of 24x24 = 144x96
    c = Canvas(144, 96)
    outline = (16, 14, 20, 255)

    def draw_creature(col: int, row: int, body: tuple[int, int, int], eye: tuple[int, int, int], horn: bool = False, big: bool = False) -> None:
        ox, oy = col * 24, row * 24
        bob = -1 if (col % 2 == 1) else 0
        c.rect(ox + 6, oy + 20, 12, 2, (0, 0, 0, 95))
        if big:
            c.rect(ox + 4, oy + 4 + bob, 16, 16, outline)
            c.rect(ox + 5, oy + 5 + bob, 14, 14, (*body, 255))
            c.rect(ox + 7, oy + 9 + bob, 3, 3, (*eye, 255))
            c.rect(ox + 14, oy + 9 + bob, 3, 3, (*eye, 255))
            c.rect(ox + 8, oy + 14 + bob, 8, 2, (235, 230, 215, 255))
            if horn:
                c.rect(ox + 4, oy + 1 + bob, 3, 4, (220, 205, 165, 255))
                c.rect(ox + 17, oy + 1 + bob, 3, 4, (220, 205, 165, 255))
        else:
            c.rect(ox + 7, oy + 8 + bob, 10, 11, outline)
            c.rect(ox + 8, oy + 9 + bob, 8, 9, (*body, 255))
            c.rect(ox + 9, oy + 11 + bob, 2, 2, (*eye, 255))
            c.rect(ox + 13, oy + 11 + bob, 2, 2, (*eye, 255))
            if horn:
                c.rect(ox + 7, oy + 5 + bob, 2, 3, (215, 200, 165, 255))
                c.rect(ox + 15, oy + 5 + bob, 2, 3, (215, 200, 165, 255))

    specs = [
        # Row 0: beast, spider, hound
        [(132, 92, 72), (255, 80, 60), False, False],
        [(62, 54, 74), (165, 245, 90), False, False],
        [(112, 74, 64), (255, 180, 60), True, False],
        # Row 1: undead, sentinel, brute
        [(98, 124, 96), (255, 225, 110), False, False],
        [(128, 134, 146), (255, 110, 40), False, True],
        [(138, 112, 96), (255, 65, 65), True, True],
        # Row 2: ranged, caster, imp
        [(84, 118, 72), (255, 220, 75), False, False],
        [(92, 62, 132), (110, 240, 255), True, False],
        [(186, 62, 48), (255, 235, 95), True, False],
        # Row 3: Boss 1 (Marrow Warden), Boss 2 (Ashen Archon), Fungal
        [(195, 185, 162), (255, 45, 55), True, True],
        [(142, 36, 48), (255, 195, 45), True, True],
        [(72, 138, 92), (215, 255, 120), False, False],
    ]
    for idx, (body, eye, horn, big) in enumerate(specs):
        row = idx // 3
        pair = idx % 3
        draw_creature(pair * 2, row, body, eye, horn, big)
        draw_creature(pair * 2 + 1, row, body, eye, horn, big)

    write_png(ART_DIR / "rpg_monsters.png", 144, 96, bytes(c.buf))


if __name__ == "__main__":
    build_tileset()
    build_characters()
    build_monsters()
    print("Generated 2D pixel-art MMORPG spritesheets and tileset.")
