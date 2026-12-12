"""Generates cohesive 1-bit pixel art tileset/sprites and dry retro WAV SFX.

Uses pure Python stdlib (zlib, struct, wave, math) so no external packages
are needed. All tiles and sprites are 16x16 white-on-transparent/black
monochrome bitmaps designed for the 1-bit dither & accent shader pipeline.
"""

from __future__ import annotations

import math
import random
import struct
import wave
from pathlib import Path
import zlib

ROOT = Path(__file__).resolve().parents[1]
ART_DIR = ROOT / "assets" / "art"
AUDIO_DIR = ROOT / "assets" / "audio"


def write_png(path: Path, width: int, height: int, rgba_pixels: bytes) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    raw = bytearray()
    stride = width * 4
    for y in range(height):
        raw.append(0)  # filter type 0
        raw.extend(rgba_pixels[y * stride : (y + 1) * stride])

    def chunk(tag: bytes, data: bytes) -> bytes:
        crc = zlib.crc32(tag + data) & 0xFFFFFFFF
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", crc)

    ihdr = struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0)
    idat = zlib.compress(bytes(raw), level=9)
    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", idat) + chunk(b"IEND", b"")
    path.write_bytes(png)


class Canvas:
    def __init__(self, w: int, h: int) -> None:
        self.w = w
        self.h = h
        self.buf = bytearray(w * h * 4)

    def px(self, x: int, y: int, r: int, g: int, b: int, a: int = 255) -> None:
        if 0 <= x < self.w and 0 <= y < self.h:
            i = (y * self.w + x) * 4
            self.buf[i] = r
            self.buf[i + 1] = g
            self.buf[i + 2] = b
            self.buf[i + 3] = a

    def draw_bitmap(self, ox: int, oy: int, rows: list[str], fg=(240, 240, 232, 255), bg=None, accent=(235, 58, 58, 255)) -> None:
        for ry, row in enumerate(rows):
            for rx, ch in enumerate(row):
                if ch == "#":
                    self.px(ox + rx, oy + ry, *fg)
                elif ch == "!":
                    self.px(ox + rx, oy + ry, *accent)
                elif ch == "." and bg is not None:
                    self.px(ox + rx, oy + ry, *bg)


def build_tileset() -> None:
    # 8x2 grid of 16x16 tiles = 128x32
    # Row 0: 0=void, 1=floor, 2=wall, 3=door_closed, 4=door_open, 5=stairs_down, 6=shrine, 7=trap
    # Row 1: 8=chest, 9=player, 10=monster_melee, 11=monster_ranged, 12=monster_caster, 13=boss, 14=loot_pile, 15=corpse
    c = Canvas(128, 32)
    rng = random.Random(42)

    # 1: Floor (dark slate with subtle dither dots)
    for y in range(16):
        for x in range(16):
            val = 34 if (x + y) % 4 == 0 and rng.random() < 0.35 else 20
            c.px(16 + x, y, val, val, val, 255)

    # 2: Wall (brick pattern)
    for y in range(16):
        for x in range(16):
            mortar = (y % 4 == 0) or ((x + (4 if (y // 4) % 2 else 0)) % 8 == 0)
            v = 65 if mortar else 165
            c.px(32 + x, y, v, v, v - 6, 255)

    # 3: Door closed
    door_closed = [
        "################",
        "#..............#",
        "#..##########..#",
        "#..#..#..#..#..#",
        "#..#..#..#..#..#",
        "#..##########..#",
        "#..#..#..#..#..#",
        "#..#..#..#!##..#",
        "#..#..#..#..#..#",
        "#..##########..#",
        "#..#..#..#..#..#",
        "#..#..#..#..#..#",
        "#..#..#..#..#..#",
        "#..##########..#",
        "#..............#",
        "################",
    ]
    c.draw_bitmap(48, 0, door_closed, fg=(220, 215, 195, 255), bg=(35, 32, 30, 255))

    # 4: Door open
    door_open = [
        "###..........###",
        "#..............#",
        "#..............#",
        "##............##",
        "#..............#",
        "#..............#",
        "#..............#",
        "#..............#",
        "#..............#",
        "#..............#",
        "#..............#",
        "#..............#",
        "##............##",
        "#..............#",
        "#..............#",
        "###..........###",
    ]
    c.draw_bitmap(64, 0, door_open, fg=(160, 155, 145, 255), bg=(22, 22, 22, 255))

    # 5: Stairs down
    stairs = [
        "................",
        ".##############.",
        ".#............#.",
        ".#.##########.#.",
        ".#.#........#.#.",
        ".#.#.######.#.#.",
        ".#.#.#....#.#.#.",
        ".#.#.#.##.#.#.#.",
        ".#.#.#.##.#.#.#.",
        ".#.#.######.#.#.",
        ".#.#........#.#.",
        ".#.##########.#.",
        ".#............#.",
        ".##############.",
        "................",
        "................",
    ]
    c.draw_bitmap(80, 0, stairs, fg=(235, 235, 225, 255), bg=(20, 20, 20, 255))

    # 6: Shrine
    shrine = [
        "................",
        ".......##.......",
        "......####......",
        ".....#.##.#.....",
        "......####......",
        ".......##.......",
        ".....######.....",
        "....########....",
        ".....######.....",
        "......####......",
        "......####......",
        "....########....",
        "...##########...",
        "..############..",
        "................",
        "................",
    ]
    c.draw_bitmap(96, 0, shrine, fg=(240, 240, 230, 255), bg=(20, 20, 20, 255))

    # 7: Trap
    trap = [
        "................",
        "................",
        "..!..........!..",
        "..!!........!!..",
        "...!!......!!...",
        "....#......#....",
        ".....#....#.....",
        "......!..!......",
        "......!..!......",
        ".....#....#.....",
        "....#......#....",
        "...!!......!!...",
        "..!!........!!..",
        "..!..........!..",
        "................",
        "................",
    ]
    c.draw_bitmap(112, 0, trap, fg=(190, 190, 185, 255), bg=(20, 20, 20, 255))

    # Row 1
    # 8: Chest
    chest = [
        "................",
        "................",
        "...##########...",
        "..############..",
        "..#..........#..",
        "..############..",
        "..####.##.####..",
        "..####!##.####..",
        "..#..........#..",
        "..#..........#..",
        "..############..",
        "..############..",
        "................",
        "................",
        "................",
        "................",
    ]
    c.draw_bitmap(0, 16, chest, fg=(235, 230, 210, 255), bg=(20, 20, 20, 255))

    # 9: Player (cloak + torch)
    player = [
        "......####......",
        ".....######.....",
        ".....#.##.#.....",
        ".....######.....",
        "......####......",
        "...!########....",
        "..!!########....",
        "...#.##..##.#...",
        "...#.##..##.#...",
        "....########....",
        "....########....",
        "....###..###....",
        "....###..###....",
        "....##....##....",
        "...###....###...",
        "................",
    ]
    c.draw_bitmap(16, 16, player, fg=(248, 248, 240, 255), accent=(255, 196, 90, 255))

    # 10: Monster melee
    mon_melee = [
        ".....######.....",
        "....########....",
        "...##!####!##...",
        "...##########...",
        "....########....",
        ".....##..##.....",
        "...##########...",
        "..##.######.##..",
        "..#..######..#..",
        ".....######.....",
        "....###..###....",
        "....##....##....",
        "...###....###...",
        "...##......##...",
        "................",
        "................",
    ]
    c.draw_bitmap(32, 16, mon_melee, fg=(230, 225, 220, 255))

    # 11: Monster ranged
    mon_ranged = [
        "......####......",
        ".....######.....",
        "....##!##!##....",
        ".....######.....",
        "......####......",
        "..##.######.....",
        ".#.#.######.....",
        "#..#.######.....",
        ".#.#.######.....",
        "..##..####......",
        ".....##..##.....",
        ".....##..##.....",
        "....##....##....",
        "................",
        "................",
        "................",
    ]
    c.draw_bitmap(48, 16, mon_ranged, fg=(225, 225, 215, 255))

    # 12: Monster caster
    mon_caster = [
        "......####......",
        "....########....",
        "...###!##!###...",
        "....########....",
        ".....######.....",
        "....########..!.",
        "...##########.#.",
        "...##########.#.",
        "...##########.#.",
        "...##########.#.",
        "....########..#.",
        "....########....",
        ".....######.....",
        "....###..###....",
        "................",
        "................",
    ]
    c.draw_bitmap(64, 16, mon_caster, fg=(225, 220, 230, 255))

    # 13: Boss
    boss = [
        "..##..####..##..",
        "...##########...",
        "...##!####!##...",
        "..############..",
        "..####.##.####..",
        ".##############.",
        ".##.########.##.",
        ".##.########.##.",
        ".##.########.##.",
        "....########....",
        "...###.##.###...",
        "...##..##..##...",
        "..###......###..",
        "..###......###..",
        "................",
        "................",
    ]
    c.draw_bitmap(80, 16, boss, fg=(245, 235, 235, 255))

    # 14: Loot pile
    loot = [
        "................",
        "................",
        "................",
        "......####......",
        ".....#....#.....",
        "....########....",
        "....#..##..#....",
        "...##########...",
        "...#........#...",
        "..############..",
        "..############..",
        "................",
        "................",
        "................",
        "................",
        "................",
    ]
    c.draw_bitmap(96, 16, loot, fg=(240, 240, 210, 255))

    write_png(ART_DIR / "dungeon_atlas.png", 128, 32, bytes(c.buf))


def write_wav(path: Path, samples: list[float], sample_rate: int = 22050) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with wave.open(str(path), "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(sample_rate)
        pcm = bytearray()
        for s in samples:
            val = max(-1.0, min(1.0, s))
            pcm.extend(struct.pack("<h", int(val * 32767)))
        wf.writeframes(bytes(pcm))


def build_sfx() -> None:
    sr = 22050
    rng = random.Random(7)

    # Step: short dry click/thud
    step = []
    for i in range(int(sr * 0.055)):
        t = i / sr
        env = math.exp(-t * 65.0)
        noise = rng.uniform(-1, 1) * 0.4 + math.sin(2 * math.pi * (140 - t * 900) * t) * 0.6
        step.append(noise * env * 0.45)
    write_wav(AUDIO_DIR / "step.wav", step, sr)

    # Hit: crunchy impact
    hit = []
    for i in range(int(sr * 0.11)):
        t = i / sr
        env = math.exp(-t * 28.0)
        noise = rng.uniform(-1, 1) * 0.55 + math.sin(2 * math.pi * (220 - t * 1100) * t) * 0.5
        hit.append(noise * env * 0.65)
    write_wav(AUDIO_DIR / "hit.wav", hit, sr)

    # Crit: sharp metallic clang
    crit = []
    for i in range(int(sr * 0.18)):
        t = i / sr
        env = math.exp(-t * 18.0)
        tone = math.sin(2 * math.pi * 520 * t) * 0.5 + math.sin(2 * math.pi * 780 * t) * 0.3 + rng.uniform(-1, 1) * 0.25
        crit.append(tone * env * 0.6)
    write_wav(AUDIO_DIR / "crit.wav", crit, sr)

    # Hurt: low thump
    hurt = []
    for i in range(int(sr * 0.14)):
        t = i / sr
        env = math.exp(-t * 22.0)
        tone = math.sin(2 * math.pi * (110 - t * 250) * t) * 0.7 + rng.uniform(-1, 1) * 0.35
        hurt.append(tone * env * 0.65)
    write_wav(AUDIO_DIR / "hurt.wav", hurt, sr)

    # Pickup: crisp two-note chime
    pickup = []
    for i in range(int(sr * 0.14)):
        t = i / sr
        freq = 440 if t < 0.06 else 660
        env = math.exp(-(t if t < 0.06 else t - 0.06) * 26.0)
        pickup.append(math.sin(2 * math.pi * freq * t) * env * 0.45)
    write_wav(AUDIO_DIR / "pickup.wav", pickup, sr)

    # Level up: 3-note ascending chord
    lvl = []
    for i in range(int(sr * 0.32)):
        t = i / sr
        freq = 330 if t < 0.1 else (440 if t < 0.2 else 660)
        env = math.exp(-t * 6.0)
        lvl.append((math.sin(2 * math.pi * freq * t) + 0.3 * math.sin(4 * math.pi * freq * t)) * env * 0.4)
    write_wav(AUDIO_DIR / "levelup.wav", lvl, sr)

    # Death: descending dark toll
    death = []
    for i in range(int(sr * 0.45)):
        t = i / sr
        env = math.exp(-t * 4.5)
        tone = math.sin(2 * math.pi * (180 - t * 220) * t) * 0.65 + math.sin(2 * math.pi * 92 * t) * 0.35
        death.append(tone * env * 0.55)
    write_wav(AUDIO_DIR / "death.wav", death, sr)


if __name__ == "__main__":
    build_tileset()
    build_sfx()
    print("Generated 1-bit atlas and dry retro WAV SFX.")
