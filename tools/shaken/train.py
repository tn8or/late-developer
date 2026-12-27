"""Makes the judge in Shaken.swift and Shaken.kt, and says how good it is. See README.md.

    pip install numpy pandas pillow pyarrow scipy scikit-learn
    python3 train.py FOLDER

FOLDER holds coco.parquet, openimages/, faces.txt, realblur/ and scenes/, see README.md.
"""
import io
import re
import sys
import zlib
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import numpy as np
import pandas as pd
from PIL import Image
from scipy.ndimage import gaussian_filter, uniform_filter1d
from scipy.signal import fftconvolve
from sklearn.ensemble import HistGradientBoostingClassifier

READ_AT, LONGEST, FIELDS, REACH = 1024, 512, 8, 4
SHAKEN = {"shaken", "unfocused", "real shaken", "scene motion", "scene defocused"}
RESAMPLERS = [Image.BILINEAR, Image.LANCZOS, Image.BOX, Image.BICUBIC, Image.HAMMING]


def measure(pixels):
    """The same numbers as `Shaken.measure` in the apps."""
    light = pixels.astype(np.float64) @ [0.2126, 0.7152, 0.0722]
    height, width = light.shape
    rows = [REACH + (height - 2 * REACH) * i // FIELDS for i in range(FIELDS + 1)]
    columns = [REACH + (width - 2 * REACH) * i // FIELDS for i in range(FIELDS + 1)]
    sizes = np.outer(np.diff(rows), np.diff(columns))
    here = light[REACH:height - REACH, REACH:width - REACH]
    change = np.zeros((4, 3, FIELDS * FIELDS))
    for direction, (down, right) in enumerate([(0, 1), (1, 0), (1, 1), (1, -1)]):
        for i, step in enumerate([1, 2, 4]):
            there = light[REACH + down * step:height - REACH + down * step, REACH + right * step:width - REACH + right * step]
            squares = np.add.reduceat((there - here) ** 2, [y - REACH for y in rows[:-1]], 0)
            squares = np.add.reduceat(squares, [x - REACH for x in columns[:-1]], 1)
            change[direction, i] = (squares / sizes).ravel()
    near, middle, far = change[:, 0], change[:, 1], change[:, 2]
    contrast = far.max(0)
    telling = contrast > 60
    share = telling.mean()
    if telling.sum() < 3:
        telling = np.argsort(-contrast, kind="stable")[:3]
    sharpness = (near / (far + 4))[:, telling]
    least, most = sharpness.min(0), sharpness.max(0)
    least_over_two = (middle / (far + 4))[:, telling].min(0)
    over_one = (near.sum(0) / (far.sum(0) + 16))[telling]
    over_two = (middle.sum(0) / (far.sum(0) + 16))[telling]
    uneven = (most + 0.01) / (least + 0.01)
    shares = [np.percentile(values, [10, 50, 80, 95]) for values in (least, most, over_one, over_two, least_over_two)]
    return [*np.concatenate(shares), np.median(uneven), share, contrast.mean()]


def averaged(photo):
    """The same as `Picture.shrunk` in the apps."""
    pixels = np.asarray(photo).astype(np.int64)
    height, width = pixels.shape[:2]
    if max(height, width) <= LONGEST:
        return photo
    for axis, side in enumerate((height, width)):
        new = max(1, side * LONGEST // max(height, width))
        starts = np.arange(new) * side // new
        ends = np.maximum(starts + 1, np.arange(1, new + 1) * side // new)
        sums = np.concatenate([np.zeros_like(pixels.take([0], axis)), pixels.cumsum(axis)], axis)
        pixels = sums.take(ends, axis) - sums.take(starts, axis)
        if axis == 0:
            rows = ends - starts
        else:
            pixels = pixels // (rows[:, None, None] * (ends - starts)[None, :, None])
    return Image.fromarray(pixels.astype(np.uint8))


def shrunk(photo, random):
    """Read in one of many ways, because each phone has its own, and then averaged as in the apps."""
    photo = photo.convert("RGB")
    scale = READ_AT / max(photo.size)
    if scale < 1:
        size = [max(1, round(side * scale)) for side in photo.size]
        photo = photo.resize(size, RESAMPLERS[random.integers(5)], reducing_gap=1.5 if random.random() < 0.3 else None)
    return averaged(photo)


def smeared(photo, kernel):
    """In linear light, as in a camera."""
    pad = kernel.shape[0] // 2
    light = np.pad((np.asarray(photo) / 255.0) ** 2.2, ((pad, pad), (pad, pad), (0, 0)), mode="reflect")
    return np.clip(fftconvolve(light, kernel[..., None], mode="same")[pad:-pad, pad:-pad], 0, 1) ** (1 / 2.2) * 255


def hand(random):
    """The smooth, random way a hand moves while a picture is taken."""
    speed = np.cumsum(random.normal(size=(64, 2)), 0) * random.uniform(0, 0.35) + random.normal(size=2) * 3
    way = np.cumsum(speed, 0)
    way = (way - way.mean(0)) * random.uniform(4, 26) / max(np.ptp(way[:, 0]), np.ptp(way[:, 1]))
    kernel = np.zeros((33, 33))
    for x, y in way:
        kernel[int(np.clip(round(y + 16), 0, 32)), int(np.clip(round(x + 16), 0, 32))] += 1
    kernel = gaussian_filter(kernel, 0.5)
    return kernel / kernel.sum()


def disc(random):
    radius = random.uniform(2, 9)
    half = int(radius) + 2
    y, x = np.mgrid[-half:half + 1, -half:half + 1]
    kernel = np.clip(radius + 0.5 - np.hypot(x, y), 0, 1)
    return kernel / kernel.sum()


def noisy(pixels, random):
    return pixels + random.normal(size=pixels.shape) * random.uniform(0, 5)


def behind(photo, box, blurred):
    """The subject stays sharp in front of a blurred background."""
    height, width = blurred.shape[:2]
    left, top, right, bottom = box
    y, x = np.mgrid[0:height, 0:width]
    across = (x / width - (left + right) / 2) / ((right - left) / 2)
    down = (y / height - (top + bottom) / 2) / ((bottom - top) / 2)
    mask = gaussian_filter((across ** 2 + down ** 2 < 0.9).astype(float), 3)[..., None]
    return np.asarray(photo) * mask + blurred * (1 - mask)


def examples(item):
    name, kind, group, data, box = item
    random = np.random.default_rng(zlib.crc32(name.encode()))
    photo = shrunk(Image.open(io.BytesIO(data) if data else name), random)
    made = [(kind, np.asarray(photo))]
    if kind in ("sharp", "person"):
        pixels = np.asarray(photo).astype(float)
        made.append((f"grainy {kind}", pixels + random.normal(size=pixels.shape) * random.uniform(3, 15)))
        made.append((f"a little soft {kind}", noisy(gaussian_filter(pixels, (*[random.uniform(0.4, 0.8)] * 2, 0)), random)))
        made.append(("shaken", noisy(smeared(photo, hand(random)), random)))
        made.append(("unfocused", noisy(smeared(photo, disc(random)), random)))
        if box:
            made.append(("soft background", behind(photo, box, smeared(photo, disc(random)))))
            panned = uniform_filter1d(np.asarray(photo).astype(float), int(random.integers(9, 40)), axis=1)
            made.append(("panned", behind(photo, box, uniform_filter1d(panned, 5, axis=1))))
    return [(k, group, *measure(np.clip(p, 0, 255).astype(np.uint8))) for k, p in made]


def items(folder):
    for row in pd.read_parquet(folder / "coco.parquet", columns=["image_id", "image", "objects"]).itertuples():
        width, height = Image.open(io.BytesIO(row.image["bytes"])).size
        boxes = [[b[0] / width, b[1] / height, b[2] / width, b[3] / height] for b in row.objects["bbox"]]
        box = next((b for b in boxes if 0.06 < (b[2] - b[0]) * (b[3] - b[1]) < 0.4), None)
        yield f"coco {row.image_id}", "sharp", f"coco {row.image_id}", row.image["bytes"], box
    faces = set((folder / "faces.txt").read_text().split())
    for file in sorted((folder / "openimages").glob("*.jpg")):
        yield str(file), "person" if file.stem in faces else "sharp", file.stem, None, None
    for file in sorted((folder / "realblur").glob("**/blur/*.png"))[::3]:
        scene = file.parent.parent.name
        yield str(file), "real shaken", scene, None, None
        yield str(file.parent.parent / "gt" / file.name.replace("blur", "gt")), "real sharp", scene, None, None
    for file in sorted((folder / "scenes").glob("*.parquet")):
        for row in pd.read_parquet(file).itertuples():
            name = row.image["path"]
            yield name, "scene " + name.split("_")[0], re.search(r"_(\d+)_", name)[1], row.image["bytes"], None


def judge():
    return HistGradientBoostingClassifier(max_iter=60, learning_rate=0.15, max_leaf_nodes=8, min_samples_leaf=30)


def words(nodes, i=0):
    node = nodes[i]
    if node["is_leaf"]:
        return [f"={node['value']:.4g}"]
    return [f"{node['feature_idx']}<{node['num_threshold']:.4g}", *words(nodes, node["left"]), *words(nodes, node["right"])]


if __name__ == "__main__":
    with ProcessPoolExecutor() as pool:
        table = pd.DataFrame([e for some in pool.map(examples, items(Path(sys.argv[1])), chunksize=8) for e in some])
    kinds, groups, numbers = table[0], table[1], table.iloc[:, 2:].to_numpy(float)
    answers = kinds.isin(SHAKEN).to_numpy()
    is_scene = kinds.str.startswith("scene").to_numpy()
    folds = np.array([zlib.crc32(group.encode()) % 5 for group in groups])
    # Photos that really were shaken teach more than made ones, and there are few of them.
    weights = np.where(is_scene | kinds.str.startswith("real").to_numpy(), 5.0, 1.0)

    # Each photo is judged by a judge that hasn't seen its scene. The one in the apps has seen them all.
    chance = np.zeros(len(answers))
    for fold in range(5):
        others, own = folds != fold, folds == fold
        chance[own] = judge().fit(numbers[others], answers[others], weights[others]).predict_proba(numbers[own])[:, 1]
    final = judge().fit(numbers, answers, weights)
    print(pd.DataFrame({"kind": kinds, "called shaken": chance > 0.5}).groupby("kind").agg(["size", "mean"]).round(3))
    scenes = pd.DataFrame({"scene": groups, "kind": kinds, "chance": chance})[is_scene].pivot_table(index="scene", columns="kind", values="chance").dropna()
    print("the sharp one of three wins:", (scenes["scene sharp"] < scenes[["scene motion", "scene defocused"]].min(axis=1)).mean().round(3))

    print("start =", f"{final._baseline_prediction.item():.4g}")
    Path("trees.txt").write_text("\n".join(" ".join(words(step[0].nodes)) for step in final._predictors) + "\n")
