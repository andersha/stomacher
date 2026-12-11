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

    def set(self, x, y, color):
        if 0 <= x < self.w and 0 <= y < self.h:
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
        "outlineCells": [],
        "hideUnusedArea": False,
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
    ("Kors og rombe", kors_og_rombe),
    ("Belteborde", belteborde),
]


def render_png(doc, path, cell=6):
    from PIL import Image, ImageDraw
    hexes = {s["id"]: s["hex"] for s in SWATCHES}
    img = Image.new("RGB", (doc["width"] * cell, doc["height"] * cell), "#E8E2D4")
    d = ImageDraw.Draw(img)
    cells = doc["cells"]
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
