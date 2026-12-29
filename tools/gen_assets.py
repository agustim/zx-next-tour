#!/usr/bin/env python3
"""Generador d'assets per al joc TOUR (ZX Spectrum Next).

Genera, sense dependencies externes:
  assets/bg.rle       el mateix fons comprimit amb PackBits
  assets/l2_pal.bin   paleta Layer 2 (256 entrades x 2 bytes, format 0x44)
  assets/spr_pal.bin  paleta d'sprites (16 esquemes x 16 colors)
  assets/spr_pat.bin  patrons 16x16x8bpp (slots 0..7)
  assets/font.bin     tipus de lletra 8x8 1bpp (ASCII 32..95, 64 glifs)
  assets/tile_pal.bin paleta del tilemap (32 entrades: parells transparent/color)
  assets/copper.bin   programa de copper (degradat del sol per linies)
  assets/gap_y.bin    taula gap(0..255 metres) -> coordenada Y de pantalla
  tools/out/*.png     previsualitzacions (no necessaries per compilar)

Els PNG es generen amb zlib pur (sense PIL).
"""
import math
import os
import struct
import zlib

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
ASSETS = os.path.join(ROOT, "assets")
OUT = os.path.join(HERE, "out")
os.makedirs(ASSETS, exist_ok=True)
os.makedirs(OUT, exist_ok=True)

W, H = 256, 192

# ---------------------------------------------------------------------------
# Paleta Layer 2 (9-bit RGB333)
# ---------------------------------------------------------------------------
l2_pal = [(0, 0, 0)] * 256


def c9(r, g, b):
    return ((r & 7) << 6) | ((g & 7) << 3) | (b & 7)


def set_l2(idx, r, g, b):
    l2_pal[idx] = (r, g, b)


def add_l2(r, g, b, start=24, reserved=(240, 241, 242, 243, 244, 245, 246, 247)):
    """Assigna un index de paleta nou (color RGB333) a partir de `start`."""
    global _l2_next
    try:
        nxt = _l2_next
    except NameError:
        nxt = start
    while nxt in reserved:
        nxt += 1
    set_l2(nxt, r, g, b)
    _l2_next = nxt + 1
    return nxt


SKY = []
# 24 bandes de 4 files (0..95) d'indigo fosc a taronja/daurat de posta de sol
_sky_keys = [
    (0, (0, 0, 3)),
    (36, (2, 2, 6)),
    (60, (5, 3, 6)),
    (76, (7, 3, 5)),
    (87, (7, 5, 3)),
    (95, (7, 6, 2)),
]


def _lerp_key(keys, y):
    for i in range(len(keys) - 1):
        y0, c0 = keys[i]
        y1, c1 = keys[i + 1]
        if y0 <= y <= y1:
            t = 0 if y1 == y0 else (y - y0) / (y1 - y0)
            return tuple(round(c0[k] + (c1[k] - c0[k]) * t) for k in range(3))
    return keys[-1][1]


for i in range(24):
    y = i * 4 + 1.5
    col = _lerp_key(_sky_keys, y)
    set_l2(i, *col)
    SKY.append(i)

# Entrades especials: sol (240 cos, 241 halo, 242 glow) via copper
set_l2(240, 7, 7, 4)
set_l2(241, 7, 6, 3)
set_l2(242, 7, 5, 4)

COL = {}


def defcol(name, r, g, b):
    COL[name] = add_l2(r, g, b)


defcol("far_lit", 3, 2, 5)
defcol("far_shade", 2, 1, 4)
defcol("snow", 7, 6, 6)
defcol("snow_shade", 5, 4, 6)
defcol("mid_light", 0, 4, 4)
defcol("mid_body", 0, 3, 3)
defcol("mid_dark", 0, 2, 2)
defcol("hill_light", 1, 4, 2)
defcol("hill_body", 0, 3, 1)
defcol("hill_dark", 0, 2, 1)
defcol("grass_1", 2, 5, 2)
defcol("grass_2", 1, 4, 1)
defcol("grass_3", 0, 4, 1)
defcol("grass_4", 0, 3, 0)
defcol("grass_5", 0, 2, 0)
defcol("road_1", 3, 3, 4)
defcol("road_2", 4, 4, 5)
defcol("road_3", 5, 5, 5)
defcol("road_4", 5, 5, 6)
defcol("line_white", 7, 7, 6)
defcol("kerb_red", 6, 1, 1)
defcol("kerb_white", 6, 6, 6)
defcol("flower_y", 7, 6, 2)
defcol("flower_w", 7, 7, 7)
defcol("flower_r", 6, 2, 3)
defcol("tree_bg", 1, 3, 1)
defcol("far_glow", 7, 4, 3)

# ---------------------------------------------------------------------------
# Fons 256x192
# ---------------------------------------------------------------------------
bg = [[0] * W for _ in range(H)]
HORIZON = 96


def far_ridge(x):
    verts = [
        (0, 88), (12, 76), (26, 86), (42, 66), (56, 84), (72, 58),
        (86, 80), (102, 70), (120, 56), (136, 78), (154, 60), (170, 83),
        (188, 68), (204, 80), (220, 56), (236, 82), (250, 74), (255, 86),
    ]
    for i in range(len(verts) - 1):
        x0, y0 = verts[i]
        x1, y1 = verts[i + 1]
        if x0 <= x <= x1:
            t = (x - x0) / (x1 - x0)
            return y0 + (y1 - y0) * t
    return 90


def mid_ridge(x):
    verts = [
        (0, 97), (18, 91), (44, 95), (74, 88), (104, 95), (134, 89),
        (166, 96), (196, 90), (226, 95), (255, 91),
    ]
    for i in range(len(verts) - 1):
        x0, y0 = verts[i]
        x1, y1 = verts[i + 1]
        if x0 <= x <= x1:
            t = (x - x0) / (x1 - x0)
            return y0 + (y1 - y0) * t
    return 95


def near_ridge(x):
    return 100 + 3 * math.sin(x / 23.0) + 2 * math.sin(x / 9.0 + 1.3)


# Cel
for y in range(96):
    idx = SKY[min(23, y // 4)]
    for x in range(W):
        bg[y][x] = idx

# Sol: halo exterior, halo (copper), cos (copper)
SUN_X, SUN_Y = 188, 86
for y in range(40, 112):
    for x in range(140, 240):
        d = math.hypot(x - SUN_X, y - SUN_Y)
        if d <= 27:
            if d <= 15:
                bg[y][x] = 240
            elif d <= 20:
                bg[y][x] = 241
            else:
                bg[y][x] = 242

# Muntanyes llunyanes (amb neu i cares il·luminades)
for x in range(W):
    ry = far_ridge(x)
    lry = far_ridge(max(0, x - 1))
    rry = far_ridge(min(W - 1, x + 1))
    lit = rry < lry  # cara que puja cap a la dreta
    for y in range(int(ry), HORIZON + 4):
        if y >= H:
            break
        peak = max(0.0, 72 - ry)
        cap = 2 + peak * 0.55
        if y - ry <= cap:
            bg[y][x] = COL["snow"] if not lit else COL["snow_shade"]
        else:
            bg[y][x] = COL["far_lit"] if lit else COL["far_shade"]

# Turons mitjans
for x in range(W):
    ry = mid_ridge(x)
    for y in range(int(ry), HORIZON + 6):
        if y >= H:
            break
        if y - ry < 1.5:
            bg[y][x] = COL["mid_light"]
        elif y - ry < 6:
            bg[y][x] = COL["mid_body"]
        else:
            bg[y][x] = COL["mid_dark"]

# Turons propers
for x in range(W):
    ry = near_ridge(x)
    for y in range(int(ry), HORIZON + 8):
        if y >= H:
            break
        if y - ry < 1.5:
            bg[y][x] = COL["hill_light"]
        elif y - ry < 5:
            bg[y][x] = COL["hill_body"]
        else:
            bg[y][x] = COL["hill_dark"]

# Terreny (gespa) amb bandes de perspectiva
def grass_col(y):
    if y < 108:
        return COL["grass_1"]
    if y < 124:
        return COL["grass_2"]
    if y < 144:
        return COL["grass_3"]
    if y < 168:
        return COL["grass_4"]
    return COL["grass_5"]


for y in range(HORIZON, H):
    gc = grass_col(y)
    for x in range(W):
        bg[y][x] = gc

# Carretera en perspectiva
def road_hw(y):
    # half width de la carretera a la fila y (96..191)
    return int(round(4 + (y - HORIZON) * (112 - 4) / (H - 1 - HORIZON)))


def road_col(y):
    if y < 112:
        return COL["road_1"]
    if y < 136:
        return COL["road_2"]
    if y < 168:
        return COL["road_3"]
    return COL["road_4"]


for y in range(HORIZON, H):
    hw = road_hw(y)
    rc = road_col(y)
    x1 = 128 - hw
    x2 = 128 + hw
    for x in range(max(0, x1), min(W, x2 + 1)):
        bg[y][x] = rc
    # linies de vora blanques (din 1..2px)
    for off in (1, 2):
        for x in (x1 + off, x2 - off):
            if 0 <= x < W and y >= 99:
                bg[y][x] = COL["line_white"]
    # vorades vermelles/blanques a partir de y=126
    if y >= 126:
        kw = max(2, min(5, 1 + hw // 22))
        seg = ((y - 126) // 6) % 2
        kc = COL["kerb_red"] if seg == 0 else COL["kerb_white"]
        for k in range(kw):
            for x in (x1 - 1 - k, x2 + 1 + k):
                if 0 <= x < W:
                    bg[y][x] = kc

# Flors / detalls a la gespa (deterministes, fora de la carretera)
seed = 12345


def rnd():
    global seed
    seed = (seed * 1103515245 + 12345) & 0x7FFFFFFF
    return seed


for i in range(120):
    y = 120 + rnd() % 72
    x = rnd() % W
    hw = road_hw(y) + 8
    if abs(x - 128) < hw:
        continue
    r = rnd() % 3
    bg[y][x] = (COL["flower_y"], COL["flower_w"], COL["flower_r"])[r]

# Petits detalls al fons: casetes blanques/vermelles als turons
for cx, cy, cw in [(36, 93, 5), (98, 91, 4), (205, 92, 5), (238, 95, 4)]:
    for yy in range(cy - 2, cy):
        for xx in range(cx - cw // 2, cx + cw // 2 + 1):
            if 0 <= xx < W and 0 <= yy < H:
                bg[yy][xx] = COL["kerb_white"] if yy == cy - 2 else COL["kerb_red"]

bg_flat = bytes(bg[y][x] for y in range(H) for x in range(W))

# ---------------------------------------------------------------------------
# Compressio PackBits
# ---------------------------------------------------------------------------
def packbits(data):
    out = bytearray()
    i = 0
    n = len(data)
    while i < n:
        # run?
        j = i + 1
        while j < n and data[j] == data[i] and j - i < 128:
            j += 1
        run = j - i
        if run >= 3:
            out.append(0x80 | (run - 1))
            out.append(data[i])
            i = j
            continue
        # literal fins a un run de >=3 o 128 bytes
        start = i
        i += 1
        while i < n and i - start < 128:
            if i + 2 < n and data[i] == data[i + 1] == data[i + 2]:
                break
            i += 1
        lit = data[start:i]
        out.append(len(lit) - 1)
        out.extend(lit)
    return bytes(out)


bg_rle = packbits(bg_flat)
with open(os.path.join(ASSETS, "bg.rle"), "wb") as f:
    f.write(bg_rle)
print(f"bg raw={len(bg_flat)} rle={len(bg_rle)} ({100*len(bg_rle)/len(bg_flat):.1f}%)")

# ---------------------------------------------------------------------------
# Paleta Layer 2 en format 0x44 (2 bytes per entrada)
# ---------------------------------------------------------------------------
def colour9_bytes(r, g, b):
    # byte0 = RRRGGGBB; byte1 = P000000B (bit0 = blue LSB)
    b3 = b  # 0..7
    return ((r & 7) << 5) | ((g & 7) << 2) | (b3 >> 1), (b3 & 1)


for i, (r, g, b) in enumerate(l2_pal):
    lo, hi = colour9_bytes(r, g, b)
    # guardem els bytes a l'array l2_pal_bytes
l2_pal_bytes = bytearray()
for r, g, b in l2_pal:
    lo, hi = colour9_bytes(r, g, b)
    l2_pal_bytes.append(lo)
    l2_pal_bytes.append(hi)
with open(os.path.join(ASSETS, "l2_pal.bin"), "wb") as f:
    f.write(l2_pal_bytes)

# ---------------------------------------------------------------------------
# Paleta d'sprites: 16 esquemes de 16 colors
# ---------------------------------------------------------------------------
spr_pal = [(0, 0, 0)] * 256


def scheme(idx, mapping):
    """mapping: dict index dins del bloc (0..15) -> (r,g,b)"""
    base = idx * 16
    for k in range(16):
        r, g, b = mapping.get(k, (0, 0, 0))
        spr_pal[base + k] = (r, g, b)


COMMON = {
    1: (0, 0, 0),      # contorn negre
    2: (1, 1, 2),      # ombra
    3: (1, 1, 2),      # pneumatic
    4: (3, 3, 4),      # metall
    5: (6, 6, 6),      # metall clar
    6: (5, 3, 2),      # pell ombra
    7: (7, 5, 4),      # pell
    13: (0, 0, 1),     # mallot curt fosc
    14: (7, 7, 7),     # blanc
}


def rider_scheme(idx, jersey_s, jersey_m, jersey_h, helmet_m, helmet_h, accent):
    m = dict(COMMON)
    m.update({
        8: jersey_s,
        9: jersey_m,
        10: jersey_h,
        11: helmet_m,
        12: helmet_h,
        15: accent,
    })
    scheme(idx, m)


# Esquema 0: props (arbres, tanques, senyals, linies)
scheme(0, {
    1: (0, 0, 0),
    2: (0, 2, 0),      # fulla ombra
    3: (0, 4, 1),      # fulla mitja
    4: (1, 5, 2),      # fulla clara
    5: (3, 1, 0),      # tronc fosc
    6: (4, 2, 0),      # tronc clar
    7: (7, 7, 7),      # blanc
    8: (7, 7, 3),      # crema
    9: (6, 1, 1),      # vermell
    10: (7, 4, 1),     # taronja
    11: (1, 3, 6),     # blau
    12: (7, 7, 7),     # blanc
    13: (3, 3, 3),     # gris
    14: (1, 1, 2),     # gris fosc
    15: (7, 6, 1),     # groc
})
# Esquemes 1..9: mallots
rider_scheme(1, (5, 4, 0), (7, 6, 0), (7, 7, 3), (5, 0, 0), (7, 2, 2), (0, 0, 1))  # groc (lider)
rider_scheme(2, (0, 4, 0), (1, 6, 1), (3, 7, 3), (7, 7, 7), (4, 4, 5), (7, 6, 0))  # verd
rider_scheme(3, (4, 0, 0), (6, 1, 1), (7, 3, 3), (7, 7, 7), (4, 4, 5), (7, 7, 7))  # vermell
rider_scheme(4, (0, 1, 4), (0, 3, 6), (2, 5, 7), (7, 7, 7), (4, 4, 5), (7, 6, 0))  # blau
rider_scheme(5, (4, 4, 4), (6, 6, 6), (7, 7, 7), (6, 1, 1), (7, 3, 3), (7, 6, 0))  # blanc
rider_scheme(6, (5, 2, 0), (7, 4, 0), (7, 6, 2), (0, 0, 0), (3, 3, 4), (7, 7, 7))  # taronja
rider_scheme(7, (0, 3, 3), (0, 5, 6), (2, 7, 7), (7, 7, 7), (4, 4, 5), (7, 6, 0))  # cian
rider_scheme(8, (5, 1, 3), (7, 3, 5), (7, 5, 6), (7, 7, 7), (4, 4, 5), (7, 7, 7))  # rosa
rider_scheme(9, (1, 0, 2), (2, 1, 4), (4, 3, 6), (7, 6, 1), (7, 7, 3), (7, 7, 7))  # lila
for s in range(10, 16):
    rider_scheme(s, (2, 2, 2), (4, 4, 4), (6, 6, 6), (5, 5, 5), (7, 7, 7), (7, 6, 0))

spr_pal_bytes = bytearray()
for r, g, b in spr_pal:
    lo, hi = colour9_bytes(r, g, b)
    spr_pal_bytes.append(lo)
    spr_pal_bytes.append(hi)
with open(os.path.join(ASSETS, "spr_pal.bin"), "wb") as f:
    f.write(spr_pal_bytes)

# ---------------------------------------------------------------------------
# Patrons de sprites 16x16 (valors hex 0-f; 0 = transparent)
# ---------------------------------------------------------------------------
def normalize_pattern(rows):
    assert len(rows) == 16, (len(rows), rows)
    out = []
    for r in rows:
        assert len(r) == 16, (len(r), repr(r))
        out.append([0 if ch == "." else int(ch, 16) for ch in r])
    return out


RIDER_A = normalize_pattern([
    ".....BBBBBB.....",
    "....BBBBBBBB....",
    "....BCCCCCCB....",
    ".....677776.....",
    "...99AAAAAA99...",
    "..899AAAAAA998..",
    "..6899AAAA9986..",
    "..689999999986..",
    "..769999999967..",
    ".45576999967554.",
    "....DDDDDDDD....",
    "...DDDDDDDDDD...",
    "..DDD..33..DDD..",
    "..DD6..34..DDD..",
    "..EE...34.......",
    "..EE...33.......",
])
RIDER_B = normalize_pattern([
    ".....BBBBBB.....",
    "....BBBBBBBB....",
    "....BCCCCCCB....",
    ".....677776.....",
    "...99AAAAAA99...",
    "..899AAAAAA998..",
    "..6899AAAA9986..",
    "..689999999986..",
    "..769999999967..",
    ".45576999967554.",
    "....DDDDDDDD....",
    "...DDDDDDDDDD...",
    "..DDD..43..DDD..",
    "..DDD..34..6DD..",
    ".......34...EE..",
    ".......33...EE..",
])

TREE = normalize_pattern([
    ".......33.......",
    "......3223......",
    "......4323......",
    ".....342223.....",
    ".....433223.....",
    "....34422223....",
    "....43332223....",
    "...3443322223...",
    "...4333222223...",
    "..344332222223..",
    "..433322222223..",
    ".34433222222223.",
    ".33322222222223.",
    "......6556......",
    "......6556......",
    "......6556......",
])

TREE2 = normalize_pattern([
    "......3443......",
    "....34443343....",
    "...3444333223...",
    "..344433322223..",
    "..443332222223..",
    ".34433322222223.",
    ".44333222222223.",
    ".44332222222223.",
    "..433222222223..",
    "..333222222223..",
    "...3322222223...",
    "....33222223....",
    "......6446......",
    "......6556......",
    "......6556......",
    "......6556......",
])

DASH = normalize_pattern([
    "................",
    "................",
    "................",
    "................",
    ".......77.......",
    ".......77.......",
    ".......77.......",
    ".......77.......",
    "................",
    "................",
    "................",
    "................",
    "................",
    "................",
    "................",
    "................",
])

SIGN = normalize_pattern([
    "................",
    "..999999999999..",
    "..9aaaaaaaaaa9..",
    "..9a77777777a9..",
    "..9a7aa7aa7aa9..",  # tarja de km abstracta
    "..9a7777777aa9..",
    "..9aaaaaaaaaa9..",
    "..999999999999..",
    ".......56.......",
    ".......56.......",
    ".......56.......",
    ".......56.......",
    ".......56.......",
    ".......56.......",
    ".......56.......",
    ".......56.......",
])

SPECTATOR = normalize_pattern([
    "..7..........7..",
    "..7...9999...7..",
    "..7..9cccc9..7..",
    "..7..9c99c9..7..",
    "..7...9999...7..",
    "..7....77....7..",
    "..7...9cc9...7..",
    "..9...9cc9...9..",
    "..9..99cc99..9..",
    "..9..9cccc9..9..",
    "..9..9cccc9..9..",
    "..9..9cccc9..9..",
    "..9..9cccc9..9..",
    "..9..9cccc9..9..",
    "..9..9cccc9..9..",
    "..9..9cccc9..9..",
])

FLAG = normalize_pattern([
    "................",
    "..6.............",
    "..699999999.....",
    "..699ccc9999....",
    "..69cccccc99....",
    "..699ccc999.....",
    "..6999999.......",
    "..6.............",
    "..6.............",
    "..6.............",
    "..6.............",
    "..6.............",
    "..6.............",
    "..6.............",
    "..6.............",
    "..6.............",
])

PATTERNS = [RIDER_A, RIDER_B, TREE, TREE2, DASH, SIGN, SPECTATOR, FLAG]
with open(os.path.join(ASSETS, "spr_pat.bin"), "wb") as f:
    for p in PATTERNS:
        for row in p:
            f.write(bytes(row))

# ---------------------------------------------------------------------------
# Font 8x8 1bpp per al tilemap (ASCII 32..95 = 64 glifs, 8 bytes cadascun)
# ---------------------------------------------------------------------------
FONT5X7 = {
    " ": ["     "] * 7,
    "!": ["  #  ", "  #  ", "  #  ", "  #  ", "  #  ", "     ", "  #  "],
    "#": [" # # ", " # # ", "#####", " # # ", "#####", " # # ", " # # "],
    "%": ["##  #", "## # ", "   # ", "  #  ", " #   ", " # ##", "#  ##"],
    "-": ["     ", "     ", "     ", "#####", "     ", "     ", "     "],
    ".": ["     ", "     ", "     ", "     ", "     ", " ##  ", " ##  "],
    "/": ["    #", "    #", "   # ", "  #  ", " #   ", "#    ", "#    "],
    ":": ["     ", " ##  ", " ##  ", "     ", " ##  ", " ##  ", "     "],
    "0": [" ### ", "#   #", "#  ##", "# # #", "##  #", "#   #", " ### "],
    "1": ["  #  ", " ##  ", "  #  ", "  #  ", "  #  ", "  #  ", " ### "],
    "2": [" ### ", "#   #", "    #", "   # ", "  #  ", " #   ", "#####"],
    "3": ["#### ", "    #", "    #", " ### ", "    #", "    #", "#### "],
    "4": ["   # ", "  ## ", " # # ", "#  # ", "#####", "   # ", "   # "],
    "5": ["#####", "#    ", "#### ", "    #", "    #", "#   #", " ### "],
    "6": [" ### ", "#    ", "#    ", "#### ", "#   #", "#   #", " ### "],
    "7": ["#####", "    #", "   # ", "  #  ", " #   ", " #   ", " #   "],
    "8": [" ### ", "#   #", "#   #", " ### ", "#   #", "#   #", " ### "],
    "9": [" ### ", "#   #", "#   #", " ####", "    #", "    #", " ### "],
    "A": [" ### ", "#   #", "#   #", "#####", "#   #", "#   #", "#   #"],
    "B": ["#### ", "#   #", "#   #", "#### ", "#   #", "#   #", "#### "],
    "C": [" ### ", "#   #", "#    ", "#    ", "#    ", "#   #", " ### "],
    "D": ["###  ", "#  # ", "#   #", "#   #", "#   #", "#  # ", "###  "],
    "E": ["#####", "#    ", "#    ", "#### ", "#    ", "#    ", "#####"],
    "F": ["#####", "#    ", "#    ", "#### ", "#    ", "#    ", "#    "],
    "G": [" ### ", "#   #", "#    ", "# ###", "#   #", "#   #", " ####"],
    "H": ["#   #", "#   #", "#   #", "#####", "#   #", "#   #", "#   #"],
    "I": [" ### ", "  #  ", "  #  ", "  #  ", "  #  ", "  #  ", " ### "],
    "J": ["  ###", "   # ", "   # ", "   # ", "   # ", "#  # ", " ##  "],
    "K": ["#   #", "#  # ", "# #  ", "##   ", "# #  ", "#  # ", "#   #"],
    "L": ["#    ", "#    ", "#    ", "#    ", "#    ", "#    ", "#####"],
    "M": ["#   #", "## ##", "# # #", "# # #", "#   #", "#   #", "#   #"],
    "N": ["#   #", "##  #", "# # #", "# # #", "#  ##", "#   #", "#   #"],
    "O": [" ### ", "#   #", "#   #", "#   #", "#   #", "#   #", " ### "],
    "P": ["#### ", "#   #", "#   #", "#### ", "#    ", "#    ", "#    "],
    "Q": [" ### ", "#   #", "#   #", "#   #", "# # #", "#  # ", " ## #"],
    "R": ["#### ", "#   #", "#   #", "#### ", "# #  ", "#  # ", "#   #"],
    "S": [" ####", "#    ", "#    ", " ### ", "    #", "    #", "#### "],
    "T": ["#####", "  #  ", "  #  ", "  #  ", "  #  ", "  #  ", "  #  "],
    "U": ["#   #", "#   #", "#   #", "#   #", "#   #", "#   #", " ### "],
    "V": ["#   #", "#   #", "#   #", "#   #", "#   #", " # # ", "  #  "],
    "W": ["#   #", "#   #", "#   #", "# # #", "# # #", "## ##", "#   #"],
    "X": ["#   #", "#   #", " # # ", "  #  ", " # # ", "#   #", "#   #"],
    "Y": ["#   #", "#   #", " # # ", "  #  ", "  #  ", "  #  ", "  #  "],
    "Z": ["#####", "    #", "   # ", "  #  ", " #   ", "#    ", "#####"],
}
font = bytearray()
for code in range(32, 96):
    ch = chr(code)
    rows = FONT5X7.get(ch, ["     "] * 7)
    for r in range(8):
        if r < 7:
            line = rows[r]
            bits = 0
            for c in range(5):
                if line[c] == "#":
                    bits |= 0x80 >> c
            font.append(bits)
        else:
            font.append(0)
with open(os.path.join(ASSETS, "font.bin"), "wb") as f:
    f.write(font)

# ---------------------------------------------------------------------------
# Paleta del tilemap: parells (transparent, color) per a 16 colors de text
# ---------------------------------------------------------------------------
HUD_COLORS = [
    (7, 7, 7),  # 0 blanc
    (7, 7, 2),  # 1 groc
    (2, 7, 2),  # 2 verd
    (7, 2, 2),  # 3 vermell
    (2, 6, 7),  # 4 cian
    (7, 5, 1),  # 5 taronja
    (5, 5, 5),  # 6 gris clar
    (2, 2, 2),  # 7 gris fosc
    (7, 7, 7),
    (7, 7, 7),
    (7, 7, 7),
    (7, 7, 7),
    (7, 7, 7),
    (7, 7, 7),
    (7, 7, 7),
    (7, 7, 7),
]
tile_pal_bytes = bytearray()
TRANSP_9 = 0x1C6  # >>1 = 0xE3 (color de transparencia global per defecte)
for c in range(16):
    # entrada parell (fons) = transparent; entrada senar = color del text
    for col in (None, HUD_COLORS[c]):
        if col is None:
            val = TRANSP_9
            lo = (val >> 6 & 7) << 5 | (val >> 3 & 7) << 2 | (val & 7) >> 1
            hi = val & 1
        else:
            r, g, b = col
            lo, hi = colour9_bytes(r, g, b)
        tile_pal_bytes.append(lo)
        tile_pal_bytes.append(hi)
with open(os.path.join(ASSETS, "tile_pal.bin"), "wb") as f:
    f.write(tile_pal_bytes)

# ---------------------------------------------------------------------------
# Programa de copper: degradat del sol per linies 66..99
# Entrada 240 = cos del sol, 241 = halo (auto-increment en escriure 0x44)
# ---------------------------------------------------------------------------
copper = bytearray()
first_line = 66
last_line = 100
for line in range(first_line, last_line):
    # WAIT line, dot 0: 1hhhhhhv vvvvvvvv  (h=0)
    copper.append(0x80 | ((line >> 8) & 1))
    copper.append(line & 0xFF)
    # MOVE 0x40, 240 (index de paleta)
    copper.append(0x40)
    copper.append(240)
    # color del cos del sol: de groc clar a dalt a taronja a baix
    t = (line - first_line) / max(1, last_line - 1 - first_line)
    body_r = 7
    body_g = round(7 - 2 * t)
    body_b = round(5 - 3 * t)
    lo, hi = colour9_bytes(body_r, body_g, body_b)
    copper += bytes([0x44, lo, 0x44, hi])
    # halo: taronja/vermell més fosc
    halo_r = round(7 - 1 * t)
    halo_g = round(5 - 3 * t)
    halo_b = round(4 - 2 * t)
    lo, hi = colour9_bytes(halo_r, halo_g, halo_b)
    copper += bytes([0x44, lo, 0x44, hi])
copper += bytes([0xFF, 0xFF])  # HALT
with open(os.path.join(ASSETS, "copper.bin"), "wb") as f:
    f.write(copper)
print(f"copper={len(copper)} bytes")

# ---------------------------------------------------------------------------
# Taula gap -> Y de pantalla (0..255 metres per davant del jugador)
# y = 96 + 1056 / (gap + 24)
# ---------------------------------------------------------------------------
gap_y = bytearray()
for gap in range(256):
    y = int(96 + 1056 // (gap + 24))
    gap_y.append(min(255, y))
with open(os.path.join(ASSETS, "gap_y.bin"), "wb") as f:
    f.write(gap_y)

# ---------------------------------------------------------------------------
# Previsualitzacions PNG (sense dependencies)
# ---------------------------------------------------------------------------
def write_png(path, width, height, pixels):
    """pixels: llista de files de tuples (r,g,b)."""
    raw = bytearray()
    for row in pixels:
        raw.append(0)
        for (r, g, b) in row:
            raw += bytes((r, g, b))
    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(
            ">I", zlib.crc32(tag + data) & 0xFFFFFFFF)
    png = b"\x89PNG\r\n\x1a\n"
    png += chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(bytes(raw), 9))
    png += chunk(b"IEND", b"")
    with open(path, "wb") as f:
        f.write(png)


def rgb_of(col):
    r, g, b = col
    return (round(r * 255 / 7), round(g * 255 / 7), round(b * 255 / 7))


# preview del fons a 2x
SCALE = 2
pix = []
for y in range(H):
    row = []
    for x in range(W):
        c = rgb_of(l2_pal[bg[y][x]])
        row.extend([c] * SCALE)
    for _ in range(SCALE):
        pix.append(row)
write_png(os.path.join(OUT, "bg_preview.png"), W * SCALE, H * SCALE, pix)

# preview d'sprites: graella de patrons amb l'esquema 1 (lider) i 0 per props
PS = 4
cols = len(PATTERNS)
sheet = [[(30, 30, 40)] * (cols * 16 * PS) for _ in range(16 * PS * 3)]
for idx, pat in enumerate(PATTERNS):
    schemes_to_show = [0] if idx >= 2 else [1, 2, 3]
    for si, sch in enumerate(schemes_to_show):
        oy = si * 16 * PS
        ox = idx * 16 * PS
        for py in range(16):
            for px in range(16):
                v = pat[py][px]
                if v == 0:
                    continue
                base = sch * 16 + v
                r, g, b = spr_pal[base]
                c = rgb_of((r, g, b))
                for dy in range(PS):
                    for dx in range(PS):
                        sheet[oy + py * PS + dy][ox + px * PS + dx] = c
write_png(os.path.join(OUT, "sprites_preview.png"),
          cols * 16 * PS, 16 * PS * 3, sheet)

# preview de la font
fpix = [[(0, 0, 20)] * (64 * 9 * 2) for _ in range(8 * 2)]
for gi in range(64):
    for r in range(8):
        byte = font[gi * 8 + r]
        for c in range(8):
            if byte & (0x80 >> c):
                for dy in range(2):
                    for dx in range(2):
                        fpix[r * 2 + dy][(gi * 9 + c) * 2 + dx] = (255, 255, 255)
write_png(os.path.join(OUT, "font_preview.png"), 64 * 9 * 2, 16, fpix)

print("assets OK")
