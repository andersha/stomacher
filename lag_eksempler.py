#!/usr/bin/env python3
"""Lager de innebygde eksempelmønstrene i Stomacher/Examples/.

Alle motivene er egne tegninger av gamle, tradisjonelle motiver (åttebladrose,
kryss, romber og border) og ikke kopier av design fra butikker eller designere.

Bruk: python3 lag_eksempler.py [--png mappe]
  --png lager også forhåndsvisninger som PNG (krever Pillow).
"""
import json
import sys
import uuid
from pathlib import Path

ROOT = Path(__file__).resolve().parent
OUT = ROOT / "Stomacher" / "Examples"

# Standardpaletten (PaletteSwatch.defaultPalette), så eksemplene åpner uten oppsett.
PALETTE = [
    ("Hvit", "#F8F4EA"), ("Burgunder", "#7A1834"), ("Rosa", "#C86A86"), ("Sort", "#151515"),
    ("Gull", "#B99A2C"), ("Grønn", "#1F6A45"), ("Blå", "#244B9B"), ("Rød", "#B3262E"),
    ("Lys rød", "#E36B6F"), ("Gul", "#F1C84B"), ("Lys grønn", "#8BCF8B"), ("Lys blå", "#78B7E5"),
]
SWATCHES = [
    {"id": f"00000000-0000-0000-0000-{i + 1:012d}", "name": n, "hex": h, "symbol": chr(65 + i)}
    for i, (n, h) in enumerate(PALETTE)
]
ID = {s["name"]: s["id"] for s in SWATCHES}
HVIT, SORT, GULL, GRONN, BLA, ROD, BURG, GUL = "Hvit", "Sort", "Gull", "Grønn", "Blå", "Rød", "Burgunder", "Gul"


class Grid:
    def __init__(self, w, h):
        self.w, self.h = w, h
        self.cells = {}
        self.mask = None  # mengde ruter det er lov å tegne i (None = hele arket)
        self.outline = []

    def set(self, x, y, color):
        if 0 <= x < self.w and 0 <= y < self.h and (self.mask is None or (x, y) in self.mask):
            self.cells[(x, y)] = color

    def rect(self, x0, y0, x1, y1, color):
        for y in range(y0, y1 + 1):
            for x in range(x0, x1 + 1):
                self.set(x, y, color)

    def frame(self, x0, y0, x1, y1, color, thickness=1):
        for t in range(thickness):
            for x in range(x0 + t, x1 - t + 1):
                self.set(x, y0 + t, color)
                self.set(x, y1 - t, color)
            for y in range(y0 + t, y1 - t + 1):
                self.set(x0 + t, y, color)
                self.set(x1 - t, y, color)

    def diamond(self, cx, cy, r, color, outline=None, clip=None):
        """Fylt rombe med radius r; valgfri kantfarge."""
        for dy in range(-r, r + 1):
            for dx in range(-r, r + 1):
                d = abs(dx) + abs(dy)
                if d <= r and (clip is None or clip(cx + dx, cy + dy)):
                    self.set(cx + dx, cy + dy, outline if outline and d == r else color)

    def rose(self, cx, cy, n, petal, outline, center, clip=None):
        """Åttebladrose: åtte parallellogram-blader mellom akser og diagonaler.

        Bladet i første oktant er avgrenset av y>=1, y<=n, x>=y+1, x<=y+n.
        Akse- og diagonallinjene står tomme, så bladene skilles fra hverandre.
        Midten er en liten rombe.
        """
        def in_petal(ax, ay):
            a, b = max(ax, ay), min(ax, ay)  # speil til første oktant
            return 1 <= b <= n and b + 1 <= a <= b + n

        R = 2 * n
        for dy in range(-R, R + 1):
            for dx in range(-R, R + 1):
                x, y = cx + dx, cy + dy
                if clip and not clip(x, y):
                    continue
                ax, ay = abs(dx), abs(dy)
                if not in_petal(ax, ay):
                    continue
                edge = any(not in_petal(abs(dx + ex), abs(dy + ey)) and
                           (abs(dx + ex), abs(dy + ey)) != (0, 0)
                           for ex, ey in ((1, 0), (-1, 0), (0, 1), (0, -1)))
                self.set(x, y, outline if edge else petal)
        self.diamond(cx, cy, max(1, n // 4), center)

    def cross(self, cx, cy, arm, half_width, color, outline):
        """Likearmet kors med kant."""
        def inside(dx, dy):
            return (abs(dx) <= half_width and abs(dy) <= arm) or (abs(dy) <= half_width and abs(dx) <= arm)
        for dy in range(-arm, arm + 1):
            for dx in range(-arm, arm + 1):
                if inside(dx, dy):
                    edge = any(not inside(dx + ex, dy + ey) for ex, ey in ((1, 0), (-1, 0), (0, 1), (0, -1)))
                    self.set(cx + dx, cy + dy, outline if edge else color)

    def zigzag_band(self, x0, x1, y0, height, fg, bg, flip=False):
        """Sagtannborde: trekanter med spissen inn mot midten (flip for nederste kant)."""
        period = 2 * (height - 1)
        for x in range(x0, x1 + 1):
            p = (x - x0) % period
            top = abs(p - (height - 1))
            for k in range(height):
                self.set(x, y0 + (height - 1 - k if flip else k), fg if k >= top else bg)


def document(title, description, grid, technique="beads", block=10):
    outline = [{"x": x, "y": y} for x, y in sorted(grid.outline, key=lambda c: (c[1], c[0]))]
    cells = []
    for (x, y), color in sorted(grid.cells.items(), key=lambda kv: (kv[0][1], kv[0][0])):
        cells += [{"x": x, "y": y}, ID[color]]
    return {
        "fileFormatVersion": 1,
        "id": str(uuid.uuid5(uuid.NAMESPACE_URL, "stomacher-eksempel:" + title)).upper(),
        "title": title,
        "description": description,
        "technique": technique,
        "width": grid.w,
        "height": grid.h,
        "gridBlockSize": block,
        "paletteID": "10000000-0000-0000-0000-000000000001",
        "paletteName": "Standard",
        "palette": SWATCHES,
        "cells": cells,
        "outlineCells": outline,
        "hideUnusedArea": bool(outline),
        "isProtected": False,
        "createdAt": "2026-12-11T12:00:00Z",
        "updatedAt": "2026-12-11T12:00:00Z",
    }


def bordered_field(w, h, ground):
    """Perlebringeduk-ramme: sort ytterkant, sagtannborde, sort indre linje, fylt bunn."""
    g = Grid(w, h)
    g.rect(0, 0, w - 1, h - 1, ground)
    g.frame(0, 0, w - 1, h - 1, SORT, 2)
    g.zigzag_band(2, w - 3, 2, 5, HVIT, GRONN)
    g.zigzag_band(2, w - 3, h - 7, 5, HVIT, GRONN, flip=True)
    for y in range(7, h - 7):  # sidekanter med samme farger, rett stripe
        for x in (2, 3, 4, w - 3, w - 4, w - 5):
            g.set(x, y, GRONN if x in (2, w - 3) or y % 4 else HVIT)
    g.frame(5, 7, w - 6, h - 8, SORT)
    return g


def skra_bringeduk(w, rect_rows, bottom_width, ground, bands):
    """Bringeduk med skrå bunn: rektangel øverst, så kantene skrår 1:1 innover nedover
    til en flat bunn (en ufullstendig trekant). Hjørnene nede er skjult under bunaden
    og perles ikke. Formen lagres som appens egen ytterkant med «Skjul ubrukt område».

    `bands` er fargene innenfra kanten og inn (første = ytterkantrutene).
    Etterpå er `g.mask` satt til feltet innenfor bordene, så motiver klippes av formen.
    """
    slope_rows = (w - bottom_width) // 2
    h = rect_rows + slope_rows
    inside = {(x, y) for y in range(h) for x in range(w)
              if y < rect_rows or y - rect_rows + 1 <= x <= w - 1 - (y - rect_rows + 1)}
    # Avstand fra utsiden (8-naboer), så bordene følger skråkanten jevnt.
    dist, frontier = {}, [c for c in inside if any(
        (c[0] + ex, c[1] + ey) not in inside for ex, ey in ((1, 0), (-1, 0), (0, 1), (0, -1)))]
    for c in frontier:
        dist[c] = 1
    d = 1
    while frontier:
        d += 1
        nxt = []
        for x, y in frontier:
            for ex in (-1, 0, 1):
                for ey in (-1, 0, 1):
                    n = (x + ex, y + ey)
                    if n in inside and n not in dist:
                        dist[n] = d
                        nxt.append(n)
        frontier = nxt
    g = Grid(w, h)
    g.outline = [c for c, v in dist.items() if v == 1]
    for c, v in dist.items():
        g.cells[c] = bands[v - 1] if v <= len(bands) else ground
    g.mask = {c for c, v in dist.items() if v > len(bands)}
    return g


def stjernerute(lx, ly, radius, c):
    """Farge i en rombeformet rute (|lx|+|ly| <= radius) med åttebladstjerne.
    Bladene er hvite med kant og «øye», mellomrommene fylles med `star_ground`."""
    n = (radius - 1) // 2
    ax, ay = abs(lx), abs(ly)

    def petal(px, py):
        a, b = max(px, py), min(px, py)
        return 1 <= b <= n and b + 1 <= a <= b + n

    if ax + ay <= max(1, n // 4):
        return c["center"]
    if petal(ax, ay):
        a, b = max(ax, ay), min(ax, ay)
        rim = any(not petal(abs(lx + ex), abs(ly + ey)) and (abs(lx + ex), abs(ly + ey)) != (0, 0)
                  for ex, ey in ((1, 0), (-1, 0), (0, 1), (0, -1)))
        eye = n // 3 <= b <= n - n // 3 and n // 3 + 1 <= a - b <= n - n // 3
        return c["rim"] if rim else (c["eye"] if eye else c["petal"])
    if ax + ay == radius:
        return c["rim"]
    return c["star_ground"]


def blomsterute(lx, ly, radius, c):
    """Farge i en rombeformet rute med en firebladet blomst på lys bunn: kors langs
    aksene, fire fylte blader langs diagonalene og små romber ved korsarmene."""
    ax, ay = abs(lx), abs(ly)
    d = ax + ay
    if d == radius:
        return c["ring"]
    if d <= max(1, radius // 8):
        return c["center"]
    thick = radius // 20
    if min(ax, ay) <= thick and d <= radius - 2:
        return c["cross"]
    m, size = radius * 2 // 5, max(2, radius // 4)
    leaf = abs(ax - m) + abs(ay - m)  # fylt blad (rombe) midt i hver kvadrant
    if leaf < size:
        return c["leaf"]
    if leaf == size:
        return c["dot"]
    dot = abs(max(ax, ay) - radius * 2 // 3) + min(ax, ay)  # små romber ved korset
    if 2 <= min(ax, ay) and dot <= 1 + radius // 10:
        return c["dot"]
    return c["flower_ground"]


def diagonal_ruter(g, cx, cy, period, band, c):
    """Fyller feltet (g.mask) med et diagonalt rutenett, slik skrå bringeduker ofte er bygd:
    45°-roterte ruter skilt av bånd. Ruta i (cx, cy) og annenhver rute har stjerne,
    de andre har blomst. `c` er fargene, se stjernerute/blomsterute og band_*.
    """
    half = period // 2
    for (x, y) in list(g.mask):
        u, v = (x - cx) + (y - cy), (x - cx) - (y - cy)
        du = abs((u + half) % period - half)  # avstand til rutens midtlinje
        dv = abs((v + half) % period - half)
        if max(du, dv) > half - band:  # i et bånd mellom rutene
            along = v if du > dv else u
            if max(du, dv) == half - band + 1:
                color = c["band_edge"]
            elif max(du, dv) == half and along % 4 == 0:
                color = c["band_dot"]
            elif max(du, dv) == half and along % 4 == 2:
                color = c["band_dot2"]
            else:
                color = c["band"]
        else:
            pu = u - ((u + half) % period - half)
            pv = v - ((v + half) % period - half)
            lx, ly = x - (cx + (pu + pv) // 2), y - (cy + (pu - pv) // 2)
            kind = (pu // period + pv // period) % 2
            color = (stjernerute if kind == 0 else blomsterute)(lx, ly, half - band, c)
        g.cells[(x, y)] = color


# Fargesett for diagonale ruter (alle fra standardpaletten).
BLA_GRONN = {
    "petal": HVIT, "rim": GRONN, "eye": SORT, "center": BURG, "star_ground": GULL,
    "flower_ground": HVIT, "cross": BLA, "leaf": BLA, "dot": SORT, "ring": BURG,
    "band_edge": BLA, "band": HVIT, "band_dot": SORT, "band_dot2": BURG,
}
ROD_ROSA = {
    "petal": HVIT, "rim": SORT, "eye": "Rosa", "center": GULL, "star_ground": BURG,
    "flower_ground": HVIT, "cross": BURG, "leaf": "Rosa", "dot": SORT, "ring": ROD,
    "band_edge": SORT, "band": "Rosa", "band_dot": HVIT, "band_dot2": BURG,
}


def toppborde(g, y0, w, ground, a, b, line):
    """Smal bord øverst: små romber vekselvis i to farger, med en linje under."""
    for y in range(y0, y0 + 5):
        for x in range(w):
            g.set(x, y, ground)
    for i, x in enumerate(range(w // 2 % 6, w, 6)):
        g.diamond(x, y0 + 2, 2, a if i % 2 else b)
    for x in range(w):
        g.set(x, y0 + 5, line)
    g.mask = {(x, y) for (x, y) in g.mask if y > y0 + 5}


def stjerneruter_perler():
    w = 121
    g = skra_bringeduk(w, 26, 21, HVIT, [SORT, BLA, HVIT, BLA])
    toppborde(g, 4, w, HVIT, BLA, BURG, BURG)
    diagonal_ruter(g, w // 2, 40, 56, 3, BLA_GRONN)
    return document(
        "Stjerneruter med skrå bunn",
        "Eksempel: perlebringeduk med rett topp og skrå kanter innover nedover. Hjørnene nede havner under bunaden og "
        "trenger ikke perles, så formen er laget med Ytterkant og «Skjul ubrukt område». "
        "Feltet er et diagonalt rutenett med store åttebladstjerner og firebladede blomster i annenhver rute, "
        "i hvitt, blått, grønt og gull, og en smal bord øverst. Eksempelet «Belte til Stjerneruter» viser et matchende belte. 121 × 76 perler.",
        g,
    )


def belte_stjerneruter():
    """Belte som matcher «Stjerneruter med skrå bunn»: samme farger og de samme
    blomsterrutene på rad, med triangler mellom, slik belte og duk ofte lages."""
    w, h = 400, 21
    c = BLA_GRONN
    g = Grid(w, h)
    for x in range(w):
        for y, color in ((0, SORT), (1, BLA), (2, HVIT), (h - 3, HVIT), (h - 2, BLA), (h - 1, SORT)):
            g.set(x, y, color)
    cy, radius, step = h // 2, 7, 16
    for x in range(w):
        for y in range(3, h - 3):
            k = round((x - 8) / step)
            lx, ly = x - (8 + k * step), y - cy
            d = abs(lx) + abs(ly)
            if d <= radius:
                color = blomsterute(lx, ly, radius, c)
            elif d == radius + 1:
                color = c["rim"]
            else:  # triangler mellom rutene
                color = c["star_ground"]
            g.set(x, y, color)
    return document(
        "Belte til Stjerneruter",
        "Eksempel: belte som matcher «Stjerneruter med skrå bunn». Samme farger og de samme blomsterrutene som i duken "
        "gjentas på rad, slik perlebelter ofte lages i stil med bringeduken. 400 × 21 perler, omtrent 80 cm.",
        g,
    )


def stjerne_korssting():
    w = 101
    g = skra_bringeduk(w, 20, 25, ROD, [SORT, SORT])
    toppborde(g, 2, w, BURG, HVIT, "Rosa", SORT)
    diagonal_ruter(g, w // 2, 36, 52, 3, ROD_ROSA)
    return document(
        "Stjerne i korssting med skrå bunn",
        "Eksempel i korssting: skrå bringedukform med en stor åttebladstjerne midt i et diagonalt rutenett "
        "med blomsterruter rundt, i rødt, rosa, hvitt og svart. Formen er laget med Ytterkant og «Skjul ubrukt område», "
        "så hjørnene som skjules av bunaden står tomme. 101 × 58 sting.",
        g,
        technique="stitches",
    )


def attebladrose():
    w, h = 99, 109
    g = bordered_field(w, h, ROD)
    cx, cy = w // 2, h // 2
    g.rose(cx, cy, 10, HVIT, SORT, GULL)
    g.diamond(cx, cy, 24, ROD, outline=GULL, clip=lambda x, y: g.cells.get((x, y)) == ROD)
    for sx in (-1, 1):
        for sy in (-1, 1):
            g.rose(cx + sx * 33, cy + sy * 38, 4, GRONN, GRONN, GULL)
            g.diamond(cx + sx * 33, cy, 3, GULL, outline=SORT)
        g.diamond(cx, cy + sx * 38, 3, GULL, outline=SORT)
    return document(
        "Åttebladrose",
        "Eksempel: perlebringeduk i Hardanger-stil med en stor åttebladrose i midten og små roser i hjørnene. "
        "Hvitt, svart, grønt og gull på rød bunn, med sagtannborde i kanten. "
        "Åttebladrosen er et gammelt motiv fra korssting og perlesaum. 99 × 109 perler, omtrent 20 × 23 cm med små perler.",
        g,
    )


def kryss_og_roser():
    w, h = 99, 109
    g = bordered_field(w, h, ROD)
    # Bord øverst i feltet: rad med små romber
    fx0, fy0, fx1, fy1 = 6, 8, w - 7, h - 9
    count = (fx1 - fx0 - 2) // 8
    start = (fx0 + fx1) // 2 - (count - 1) * 4
    for k in range(count):
        g.diamond(start + 8 * k, fy0 + 3, 2, GULL, outline=SORT)
    g.frame(fx0, fy0 + 6, fx1, fy0 + 6, SORT)
    top = fy0 + 7

    def in_field(x, y):
        return fx0 <= x <= fx1 and top <= y <= fy1

    cx, cy = w // 2, (top + fy1) // 2
    g.rose(cx, cy, 8, HVIT, SORT, GULL)
    for sx in (-1, 1):
        g.cross(cx + sx * 30, cy, 11, 3, GRONN, SORT)
        g.diamond(cx + sx * 30, cy, 1, GULL)
    for x in (cx - 30, cx, cx + 30):  # halve roser kuttet av feltkanten
        g.rose(x, top - 1, 5, HVIT, SORT, BLA, clip=in_field)
        g.rose(x, fy1 + 1, 5, HVIT, SORT, BLA, clip=in_field)
    return document(
        "Kryss og roser",
        "Eksempel: to store grønne kryss rammer inn en hel åttebladrose i midten og seks halve roser langs kantene, "
        "med en bord av små romber øverst. Komposisjonen er inspirert av gamle perlebringeduker fra Hardanger og Voss. "
        "Prøv Marker og Speil: det meste av mønsteret er speilsymmetrisk. 99 × 109 perler.",
        g,
    )


def forste_bringeduk():
    w, h = 41, 41
    g = Grid(w, h)
    g.frame(0, 0, w - 1, h - 1, ROD)
    g.frame(2, 2, w - 3, h - 3, ROD)
    for x, y in ((1, 1), (w - 2, 1), (1, h - 2), (w - 2, h - 2)):
        g.set(x, y, GULL)
    g.rose(w // 2, h // 2, 7, HVIT, ROD, GULL)
    return document(
        "Første bringeduk",
        "Eksempel: et lite og enkelt første prosjekt. Én åttebladrose i en dobbel ramme, med fire farger og tom bunn. "
        "Fint for å prøve verktøyene: tegn, fyll inn, marker og speil. 41 × 41 perler.",
        g,
    )


def kors_og_rombe():
    w, h = 81, 57
    g = Grid(w, h)
    g.frame(0, 0, w - 1, h - 1, SORT)
    g.frame(2, 2, w - 3, h - 3, ROD)
    step = 12
    for j, cy in enumerate(range(10, h - 6, step)):
        for i, cx in enumerate(range(10, w - 6, step)):
            color = ROD if (i + j) % 2 == 0 else GRONN
            g.diamond(cx, cy, 5, None, outline=color)
            # lite kors i midten
            for d in range(-2, 3):
                g.set(cx + d, cy, SORT)
                g.set(cx, cy + d, SORT)
            # små prikker i mellomrommene mellom rombene
            if cx + step < w - 6 and cy + step < h - 6:
                g.set(cx + step // 2, cy + step // 2, SORT)
    # Fjern rombenes «None»-fyll (tomt innvendig)
    g.cells = {k: v for k, v in g.cells.items() if v is not None}
    return document(
        "Kors og rombe",
        "Eksempel i korssting: et geometrisk gittermønster av romber med kors i midten, i rødt, grønt og svart. "
        "Slike kors- og rombemønstre er gamle og finnes i mye folkekunst. "
        "Viser at appen også kan brukes til korssting og plattsøm. 81 × 57 sting.",
        g,
        technique="stitches",
    )


def belteborde():
    w, h = 150, 17
    g = Grid(w, h)
    g.rect(0, 0, w - 1, h - 1, ROD)
    g.frame(0, 0, w - 1, h - 1, SORT)
    for x in range(1, w - 1):
        g.set(x, 1, GULL if x % 2 else SORT)
        g.set(x, h - 2, GULL if x % 2 else SORT)
    cy = h // 2
    period = 18
    for i, cx in enumerate(range(9, w - 4, period)):
        g.rose(cx, cy, 3, HVIT, HVIT, GULL)
        if cx + period // 2 < w - 4:
            g.diamond(cx + period // 2, cy, 3, GRONN, outline=SORT)
    return document(
        "Belteborde",
        "Eksempel: en lang, smal bord til belte, i samme farger som Åttebladrose. "
        "Små roser og grønne romber gjentas langs hele beltet. Perlebelter lages ofte i stil med bringeduken. "
        "150 × 17 perler, omtrent 30 cm; bruk Fliselegg for å forlenge.",
        g,
    )


EXAMPLES = [
    ("Åttebladrose", attebladrose),
    ("Kryss og roser", kryss_og_roser),
    ("Første bringeduk", forste_bringeduk),
    ("Stjerneruter med skrå bunn", stjerneruter_perler),
    ("Belte til Stjerneruter", belte_stjerneruter),
    ("Stjerne i korssting med skrå bunn", stjerne_korssting),
    ("Kors og rombe", kors_og_rombe),
    ("Belteborde", belteborde),
]


def render_png(doc, path, cell=6):
    from PIL import Image, ImageDraw
    hexes = {s["id"]: s["hex"] for s in SWATCHES}
    img = Image.new("RGB", (doc["width"] * cell, doc["height"] * cell), "#E8E2D4")
    d = ImageDraw.Draw(img)
    cells = doc["cells"]
    for c in doc["outlineCells"]:
        d.rectangle([c["x"] * cell, c["y"] * cell, c["x"] * cell + cell - 1, c["y"] * cell + cell - 1], outline="#4060FF")
    for c, sid in zip(cells[0::2], cells[1::2]):
        x, y = c["x"] * cell, c["y"] * cell
        if doc["technique"] == "beads":
            d.ellipse([x + 1, y + 1, x + cell - 1, y + cell - 1], fill=hexes[sid])
        else:
            d.line([x + 1, y + 1, x + cell - 2, y + cell - 2], fill=hexes[sid], width=2)
            d.line([x + cell - 2, y + 1, x + 1, y + cell - 2], fill=hexes[sid], width=2)
    img.save(path)


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    png_dir = Path(sys.argv[sys.argv.index("--png") + 1]) if "--png" in sys.argv else None
    for name, make in EXAMPLES:
        doc = make()
        # Selvsjekk: alle celler innenfor arket og med gyldig farge.
        cells = doc["cells"]
        assert all(0 <= c["x"] < doc["width"] and 0 <= c["y"] < doc["height"] for c in cells[0::2])
        assert all(sid in ID.values() for sid in cells[1::2])
        path = OUT / f"{name}.stom"
        path.write_text(json.dumps(doc, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
        print(f"{path.relative_to(ROOT)}: {len(cells) // 2} ruter")
        if png_dir:
            png_dir.mkdir(parents=True, exist_ok=True)
            render_png(doc, png_dir / f"{name}.png")


if __name__ == "__main__":
    main()
