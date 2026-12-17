"""Bake the globe's decorative river masks.

Run: python tools/bake_land_details.py <Natural Earth zip directory>
Requires Pillow, NumPy, SciPy and pyshp. Supply the public-domain archive from:
https://naturalearth.s3.amazonaws.com/10m_physical/ne_10m_rivers_lake_centerlines.zip
The globe shader applies color and clips the river coverage to the display land SDF.
"""

import argparse
import math
from pathlib import Path

import numpy as np
import shapefile
from PIL import Image, ImageDraw, ImageFilter
from scipy.ndimage import distance_transform_edt


SIZE = (4096, 2048)
SCALE = 2
OUTPUT = Path(__file__).resolve().parents[1] / "data/baked/land_details.png"
ASIA_SIZE = (4096, 2048)
ASIA_OUTPUT = OUTPUT.with_name("land_details_asia.png")

# Small coastal ranges that are absent or too small in the regional polygons.
COASTAL_RANGES = [
    (128.35, 37.47, 0.48),  # Taebaek
    (127.73, 35.85, 0.44),  # Sobaek
    (131.13, 32.73, 0.42),  # Kyushu Mountains
    (133.63, 33.79, 0.45),  # Shikoku Mountains
    (137.63, 36.23, 0.63),  # Japanese Alps
    (140.18, 39.42, 0.45),  # Ou Mountains
    (120.96, 23.79, 0.42),  # Central Mountain Range, Taiwan
]


def project(lon, lat):
    return (lon + 180) * SIZE[0] / 360, (90 - lat) * SIZE[1] / 180


class DetailRaster:
    def __init__(self, size, bounds):
        self.draw_size = tuple(dimension * SCALE for dimension in size)
        self.left, self.top = project(bounds[0], bounds[3])
        self.right, self.bottom = project(bounds[2], bounds[1])
        self.x_scale = self.draw_size[0] / (self.right - self.left)
        self.y_scale = self.draw_size[1] / (self.bottom - self.top)

    def point(self, x, y):
        return (x - self.left) * self.x_scale, (y - self.top) * self.y_scale


def parts(shape):
    starts = list(shape.parts) + [len(shape.points)]
    return (shape.points[start:end] for start, end in zip(starts, starts[1:]))


def unwrap(points):
    """Keep segments that cross the antimeridian short."""
    result = [points[0]]
    for lon, lat in points[1:]:
        previous = result[-1][0]
        lon = previous + (lon - previous + 180) % 360 - 180
        result.append((lon, lat))
    return result


def bake_rivers(path, raster):
    mask = Image.new("L", raster.draw_size)
    pen = ImageDraw.Draw(mask)
    with shapefile.Reader(str(path)) as reader:
        rivers = sorted(reader.iterShapeRecords(), key=lambda row: -row.record["scalerank"])
    for row in rivers:
        record = row.record
        if record["featurecla"] != "River" or not row.shape.points:
            continue
        west, south, east, north = row.shape.bbox
        asian_detail = east >= 68 and west <= 146 and north >= 0 and south <= 48
        rank = record["scalerank"]
        if rank > (8 if asian_detail else 6) and record["name_en"] != "Tumen":
            continue
        width = round((1.9 if rank <= 3 else 1.2) * SCALE)
        for segment in parts(row.shape):
            if len(segment) < 2:
                continue
            points = [project(*point) for point in unwrap(segment)]
            for offset in (-SIZE[0], 0, SIZE[0]):
                pen.line([raster.point(x + offset, y) for x, y in points],
                         fill=255, width=width, joint="curve")
    return mask.filter(ImageFilter.GaussianBlur(0.55))


def range_centers(shape, randomizer, spacing):
    west, south, east, north = shape.bbox
    left, top = project(west, north)
    right, bottom = project(east, south)
    if right - left > SIZE[0] / 2:
        return
    region = Image.new("1", (math.ceil(right - left) + 1, math.ceil(bottom - top) + 1))
    pen = ImageDraw.Draw(region)
    for ring in parts(shape):
        pen.polygon([(x - left, y - top) for x, y in map(lambda p: project(*p), ring)], fill=1)
    for y in range(0, region.height, spacing):
        for x in range(0, region.width, spacing):
            for _ in range(5):
                px = randomizer.randrange(x, min(x + spacing, region.width))
                py = randomizer.randrange(y, min(y + spacing, region.height))
                if region.getpixel((px, py)):
                    yield left + px, top + py
                    break


def save_asia_rivers(rivers, output, size):
    # Encode a narrow signed distance band in green for close range and keep
    # ordinary antialiased coverage in red for mipmapped views.
    inside = np.asarray(rivers) >= 75
    distance = distance_transform_edt(~inside).astype(np.float32)
    distance -= distance_transform_edt(inside).astype(np.float32)
    distance -= np.where(inside, -0.5, 0.5)
    encoded = np.clip(128.0 + distance * (127.0 / (3.0 * SCALE)), 0, 255).astype(np.uint8)
    field = Image.fromarray(encoded).resize(size, Image.Resampling.BILINEAR)
    coverage = rivers.resize(size, Image.Resampling.LANCZOS)
    Image.merge("RGB", (coverage, field, Image.new("L", size))).save(output, optimize=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    args = parser.parse_args()
    maps = [
        (OUTPUT, DetailRaster(SIZE, (-180, -90, 180, 90)), (2048, 1024)),
        # The regional bounds are shared with globe.gdshader.
        (ASIA_OUTPUT, DetailRaster(ASIA_SIZE, (65, -10, 150, 55)), ASIA_SIZE),
    ]
    for output, raster, output_size in maps:
        rivers = bake_rivers(args.source / "ne_10m_rivers_lake_centerlines.zip", raster)
        if output == ASIA_OUTPUT:
            save_asia_rivers(rivers, output, output_size)
        else:
            rivers.resize(output_size, Image.Resampling.LANCZOS).save(output, optimize=True)
        print(f"Baked {output}")


if __name__ == "__main__":
    main()
