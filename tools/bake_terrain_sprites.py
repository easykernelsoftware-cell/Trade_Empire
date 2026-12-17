"""Build 20 transparent terrain sprites and their geographic placements.

Requires Pillow and pyshp. Pass the directory containing these source archives:
https://naturalearth.s3.amazonaws.com/50m_physical/ne_50m_geography_regions_polys.zip
https://storage.googleapis.com/teow2016/Ecoregions2017.zip

Forest locations use the forest biomes of RESOLVE Ecoregions 2017 (CC BY 4.0),
adapted into sparse illustrative markers rather than a map of observed tree cover.
"""

import argparse
import json
import math
import random
from pathlib import Path

import shapefile
from PIL import Image, ImageDraw

from bake_land_details import COASTAL_RANGES, SIZE, parts, project, range_centers


ROOT = Path(__file__).resolve().parents[1]
CELL = (160, 112)
OVERSAMPLE = 3
PEAKS = [
    [(0, 0, 54, 75)],
    [(-28, -4, 31, 46), (22, 0, 38, 66)],
    [(-36, -1, 25, 37), (5, -7, 33, 72), (38, 3, 28, 45)],
    [(-35, 1, 31, 43), (0, -5, 44, 62), (39, 2, 25, 38)],
    [(-30, 0, 37, 74), (27, 3, 39, 62)],
    [(-43, -1, 22, 40), (-14, -7, 30, 69), (21, -4, 30, 56), (46, 4, 20, 33)],
    [(-28, -6, 33, 36), (23, 0, 44, 49)],
    [(-36, -3, 29, 60), (3, 0, 32, 54), (40, 3, 27, 66)],
    [(-24, -1, 36, 48), (21, 4, 42, 79)],
    [(-35, -3, 29, 35), (2, 0, 38, 61), (36, 3, 29, 51)],
]
GROVES = [
    [(-25, -5, 43, "round"), (18, -1, 52, "round"), (-4, 7, 34, "round")],
    [(-34, -4, 47, "pine"), (1, -8, 61, "pine"), (35, 3, 42, "pine")],
    [(-34, -7, 52, "round"), (5, -8, 61, "round"), (39, 1, 44, "round"), (-7, 9, 36, "round")],
    [(-35, -5, 40, "round"), (-8, -9, 65, "pine"), (30, 4, 54, "round")],
    [(-24, -2, 50, "column"), (19, 4, 59, "column")],
    [(-42, -2, 38, "round"), (-13, -8, 61, "pine"), (20, -3, 52, "pine"), (43, 6, 39, "round")],
    [(-36, -3, 40, "column"), (-3, -7, 61, "round"), (32, 4, 51, "column")],
    [(-31, -2, 45, "pine"), (31, -1, 49, "pine"), (0, 9, 43, "round")],
    [(-27, -3, 65, "round"), (26, 1, 57, "round")],
    [(-44, -2, 38, "pine"), (-16, -7, 55, "pine"), (12, -8, 62, "pine"), (39, 4, 47, "pine")],
]
FOREST_DENSITY = {1: .89, 2: .67, 3: .53, 4: .76, 5: .64, 6: .65, 12: .42}
FOREST_VARIANTS = {
    1: (10, 12, 14, 16, 18), 2: (10, 12, 14, 16, 18), 3: (11, 13, 15, 17, 19),
    4: (10, 12, 13, 15, 16, 17, 18), 5: (11, 13, 15, 17, 19),
    6: (11, 13, 15, 17, 19), 12: (10, 13, 14, 16, 18),
}
COASTAL_PEAK_VARIANTS = (4, 2, 6, 3, 5, 7, 9)


def draw_peak(pen, peak, variant, layer):
    x, y, width, height = peak
    x, y = x + 80, y + 95
    skew = (-0.12, 0.04, 0.15)[(variant + layer) % 3]
    tip = x + skew * width
    hull = [(x - width, y), (x - .67 * width, y - .22 * height),
            (tip - .27 * width, y - .72 * height), (tip, y - height),
            (tip + .22 * width, y - .87 * height), (x + .62 * width, y - .29 * height), (x + width, y)]
    outline = (92, 112, 73)
    lit = [(173, 187, 126), (164, 182, 124), (184, 190, 132)][variant % 3]
    shade = [(117, 145, 99), (121, 148, 106), (132, 151, 108)][variant % 3]
    pen.polygon(scaled(hull), fill=lit)
    pen.polygon(scaled([*hull[3:], (x + .23 * width, y - .10 * height),
                        (tip + .06 * width, y - .38 * height), (tip - .08 * width, y - .64 * height)]),
                fill=shade)
    if variant in (4, 5, 8) and height >= 64:
        pen.polygon(scaled([hull[2], hull[3], hull[4], (tip + .27 * width, y - .65 * height),
                            (tip + .03 * width, y - .72 * height), (tip - .12 * width, y - .65 * height)]),
                    fill=(219, 225, 184))
    pen.line(scaled(hull), fill=outline, width=5, joint="curve")
    pen.line(scaled([(x - .77 * width, y - 2), (x - .37 * width, y - .13 * height),
                     (x - .12 * width, y - .32 * height)]), fill=(146, 161, 108), width=4)


def scaled(points):
    return [(round(x * OVERSAMPLE), round(y * OVERSAMPLE)) for x, y in points]


def draw_tree(pen, tree, variant, layer):
    x, y, height, shape = tree
    x, y = x + 80, y + 93
    canopy = [(123, 157, 101), (108, 147, 103), (143, 169, 106)][(variant + layer) % 3]
    shade = (86, 129, 91)
    outline = (60, 105, 77)
    width = height * (0.30 if shape == "round" else 0.21)
    pen.line(scaled([(x, y), (x, y - height * .43)]), fill=(111, 85, 55), width=9)
    if shape == "pine":
        hull = [(x, y - height), (x - width * .69, y - height * .61),
                (x - width * .43, y - height * .61), (x - width, y - height * .27),
                (x, y - height * .19), (x + width, y - height * .27),
                (x + width * .45, y - height * .61), (x + width * .72, y - height * .61)]
    else:
        hull = [(x, y - height), (x - width * .58, y - height * .94), (x - width * .87, y - height * .77),
                (x - width, y - height * .51), (x - width * .72, y - height * .30),
                (x, y - height * .19), (x + width * .76, y - height * .29),
                (x + width, y - height * .51), (x + width * .85, y - height * .75),
                (x + width * .44, y - height * .94)]
    pen.polygon(scaled(hull), fill=canopy)
    pen.polygon(scaled([hull[0], *hull[5:], (x + width * .14, y - height * .51)]), fill=shade)
    pen.line(scaled(hull + [hull[0]]), fill=outline, width=5, joint="curve")


def bake_atlas():
    atlas = Image.new("RGBA", (CELL[0] * 5, CELL[1] * 4))
    for index, group in enumerate([*PEAKS, *GROVES]):
        sprite = Image.new("RGBA", tuple(dimension * OVERSAMPLE for dimension in CELL))
        pen = ImageDraw.Draw(sprite)
        for layer, item in enumerate(group):
            if index < len(PEAKS):
                draw_peak(pen, item, index, layer)
            else:
                draw_tree(pen, item, index - len(PEAKS), layer)
        atlas.paste(sprite.resize(CELL, Image.Resampling.LANCZOS),
                    (index % 5 * CELL[0], index // 5 * CELL[1]))
    atlas.save(ROOT / "assets/art/map/terrain_sprites.png", optimize=True)


def make_biome_mask(path):
    mask = Image.new("L", SIZE)
    pen = ImageDraw.Draw(mask)
    with shapefile.Reader(str(path), encodingErrors="replace") as reader:
        for row in reader.iterShapeRecords(fields=["BIOME_NUM"]):
            biome = int(row.record[0])
            if biome not in FOREST_DENSITY or not row.shape.points:
                continue
            for ring in parts(row.shape):
                if len(ring) < 4 or max(p[0] for p in ring) - min(p[0] for p in ring) > 180:
                    continue
                pen.polygon([project(*point) for point in ring], fill=biome)
    return mask


def bake_locations(source):
    randomizer = random.Random(1602)
    land = Image.open(ROOT / "data/baked/land_sdf_4k.png").getchannel("R")
    ports = json.loads((ROOT / "data/ports.json").read_text(encoding="utf-8"))["ports"]
    port_positions = [project(row["anchorage"]["lon"], row["anchorage"]["lat"]) for row in ports]
    river = Image.open(ROOT / "data/baked/land_details.png").convert("L")
    placed, output = [], []

    def place(center, variant, scale):
        x, y = center
        ix, iy = round(x), round(y)
        forest = variant >= 10
        if not (5 <= ix < SIZE[0] - 5 and 5 <= iy < SIZE[1] - 5):
            return
        if any(land.getpixel((ix + dx, iy + dy)) <= 145
               for dx, dy in [(0, 0), (-4, 0), (4, 0), (0, -3), (0, 3)]):
            return
        if any(math.dist(center, port) < 8 for port in port_positions):
            return
        if any(math.dist(center, previous) < (11 if forest else 13) for previous in placed):
            return
        if forest and river.getpixel((ix // 2, iy // 2)) > 75:
            return
        placed.append(center)
        output.append([round(90 - y * 180 / SIZE[1], 4), round(x * 360 / SIZE[0] - 180, 4),
                       variant, round(scale, 2)])

    for (lon, lat, scale), variant in zip(COASTAL_RANGES, COASTAL_PEAK_VARIANTS):
        place(project(lon, lat), variant, scale + .28)
    with shapefile.Reader(str(source / "ne_50m_geography_regions_polys.zip")) as reader:
        for row in reader.iterShapeRecords():
            if row.record["FEATURECLA"] == "Range/mtn" and row.shape.points:
                west, south, east, north = row.shape.bbox
                regional = west < 151 and east > 64 and north > -11 and south < 56
                spacing = 16 if regional else 33
                for center in range_centers(row.shape, randomizer, spacing):
                    place(center, randomizer.randrange(10), randomizer.uniform(.64, 1.04))
    biome_mask = make_biome_mask(source / "Ecoregions2017.zip")

    def plant(center, density_scale):
        biome = biome_mask.getpixel(center)
        if randomizer.random() < FOREST_DENSITY.get(biome, 0) * density_scale:
            place(center, randomizer.choice(FOREST_VARIANTS[biome]), randomizer.uniform(.54, .82))

    for y in range(8, SIZE[1] - 30, 20):
        lat = 90 - y * 180 / SIZE[1]
        stride = max(21, round(23 / max(.33, math.cos(math.radians(lat)))))
        for x in range(8, SIZE[0] - stride, stride):
            plant((x + randomizer.randrange(stride), y + randomizer.randrange(20)), 1.0)
    west, north = map(round, project(65, 55))
    east, south = map(round, project(150, -10))
    for y in range(north, south - 14, 14):
        for x in range(west, east - 16, 16):
            plant((x + randomizer.randrange(16), y + randomizer.randrange(14)), .52)
    path = ROOT / "data/baked/terrain_locations.json"
    data = {"mountains": "Natural Earth physical labels",
            "forests": "RESOLVE Ecoregions 2017, Dinerstein et al., CC BY 4.0, adapted biome placement",
            "placements": output}
    path.write_text(json.dumps(data, separators=(",", ":")) + "\n", encoding="utf-8")
    print(f"Baked {sum(row[2] < 10 for row in output)} mountain and "
          f"{sum(row[2] >= 10 for row in output)} forest locations")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    args = parser.parse_args()
    bake_atlas()
    bake_locations(args.source)


if __name__ == "__main__":
    main()
