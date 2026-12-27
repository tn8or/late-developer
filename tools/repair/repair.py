"""Shows what the two repair models do to shaken and out-of-focus photos. See README.md.

    pip install torch tensorflow numpy pillow pillow-heif
    python3 repair.py PHOTOS RESULTS [--sizes 1024] [--models FOLDER]

Only reads PHOTOS. Nothing leaves the computer, only the models are fetched.
"""
import argparse
import hashlib
import time
import urllib.request
from pathlib import Path

import numpy as np
import tensorflow
import torch
from PIL import Image, ImageDraw, ImageOps
from torch import nn

SHAKE = (
    "https://huggingface.co/nyanko7/nafnet-models/resolve/08e8c701eb662688cccda3bf3074e90e902bcd3b/NAFNet-REDS-width64.pth",
    "175fe8b3cdf3abedfbc87769779c3d9f491e05bb2e73ea9d627883f90a4b2df3",
)
GENTLE = "https://huggingface.co/google/maxim-s3-deblurring-realblur-j/resolve/a5bfc0906d1cf4bb10b84bacf924053c4d60ceb2/"
GENTLE_FILES = {
    "saved_model.pb": "b343f876570a524c65e82cad4e87b41dc2358f09f4406427c14d28b2a1abb41a",
    "variables/variables.data-00000-of-00001": "243b03a3d668eee60a2aca4688f6c6bfeb21701187a63c273d74682e72be8780",
    "variables/variables.index": "df7193e7f91e10a3764075662e302abf6d17e4440e755c773487838515d61b19",
}
OVERLAP = 64


class Norm(nn.Module):
    def __init__(self, channels):
        super().__init__()
        self.weight = nn.Parameter(torch.ones(channels))
        self.bias = nn.Parameter(torch.zeros(channels))

    def forward(self, x):
        mean = x.mean(1, keepdim=True)
        spread = ((x - mean) ** 2).mean(1, keepdim=True)
        return (x - mean) / (spread + 1e-6).sqrt() * self.weight[:, None, None] + self.bias[:, None, None]


class Block(nn.Module):
    def __init__(self, c):
        super().__init__()
        self.conv1, self.conv2, self.conv3 = nn.Conv2d(c, 2 * c, 1), nn.Conv2d(2 * c, 2 * c, 3, padding=1, groups=2 * c), nn.Conv2d(c, c, 1)
        self.sca = nn.Sequential(nn.AdaptiveAvgPool2d(1), nn.Conv2d(c, c, 1))
        self.conv4, self.conv5 = nn.Conv2d(c, 2 * c, 1), nn.Conv2d(c, c, 1)
        self.norm1, self.norm2 = Norm(c), Norm(c)
        self.beta, self.gamma = nn.Parameter(torch.zeros(1, c, 1, 1)), nn.Parameter(torch.zeros(1, c, 1, 1))

    def forward(self, x):
        a, b = self.conv2(self.conv1(self.norm1(x))).chunk(2, 1)
        x = x + self.conv3(a * b * self.sca(a * b)) * self.beta
        a, b = self.conv4(self.norm2(x)).chunk(2, 1)
        return x + self.conv5(a * b) * self.gamma


class NAFNet(nn.Module):
    """https://github.com/megvii-research/NAFNet (MIT), width 64, with the names its weights have."""

    def __init__(self, c=64):
        super().__init__()
        self.intro, self.ending = nn.Conv2d(3, c, 3, padding=1), nn.Conv2d(c, 3, 3, padding=1)
        self.encoders, self.downs, self.ups, self.decoders = (nn.ModuleList() for _ in range(4))
        for count in [1, 1, 1, 28]:
            self.encoders.append(nn.Sequential(*[Block(c) for _ in range(count)]))
            self.downs.append(nn.Conv2d(c, 2 * c, 2, 2))
            c *= 2
        self.middle_blks = nn.Sequential(Block(c))
        for _ in range(4):
            self.ups.append(nn.Sequential(nn.Conv2d(c, 2 * c, 1, bias=False), nn.PixelShuffle(2)))
            c //= 2
            self.decoders.append(nn.Sequential(Block(c)))

    def forward(self, photo):
        x, seen = self.intro(photo), []
        for encoder, down in zip(self.encoders, self.downs):
            seen.append(encoder(x))
            x = down(seen[-1])
        x = self.middle_blks(x)
        for up, decoder in zip(self.ups, self.decoders):
            x = decoder(up(x) + seen.pop())
        return self.ending(x) + photo


def fetched(url, expected, file):
    if not file.exists():
        file.parent.mkdir(parents=True, exist_ok=True)
        urllib.request.urlretrieve(url, file)
    with file.open("rb") as opened:
        found = hashlib.file_digest(opened, "sha256").hexdigest()
    if found != expected:
        raise SystemExit(f"{file} is not the model it should be. Delete it and try again.")
    return file


def shake_model(folder):
    device = "mps" if torch.backends.mps.is_available() else "cpu"
    model = NAFNet().eval()
    model.load_state_dict(torch.load(fetched(*SHAKE, folder / "NAFNet-REDS-width64.pth"), weights_only=True, map_location="cpu")["params"])
    model.to(device)

    def run(tile):
        with torch.no_grad():
            return model(torch.from_numpy(tile).to(device)).cpu().numpy()
    return run, 384


def gentle_model(folder):
    for name, expected in GENTLE_FILES.items():
        fetched(GENTLE + name, expected, folder / "maxim" / name)
    model = tensorflow.saved_model.load(str(folder / "maxim")).signatures["serving_default"]

    def run(tile):
        # The model gives nine pictures: three sizes at each of three steps. This is the last and largest.
        found = model(input_1=tensorflow.constant(tile.transpose(0, 2, 3, 1)))["tf.__operators__.add_395"].numpy().transpose(0, 3, 1, 2)
        # It shifts the colours a little, so only the light is taken from it.
        return tile + ((found - tile) * np.float32([[[[0.2126]], [[0.7152]], [[0.0722]]]])).sum(1, keepdims=True)
    return run, 256


def repaired(photo, model):
    """In tiles that overlap and fade into each other."""
    run, side = model
    pixels = np.asarray(photo).astype(np.float32) / 255
    height, width = pixels.shape[:2]
    down, right = max(height, side), max(width, side)
    pixels = np.pad(pixels, ((0, down - height), (0, right - width), (0, 0)), mode="symmetric")
    edge = np.minimum(np.arange(side) + 1, side - np.arange(side)).clip(max=OVERLAP) / OVERLAP
    weight = np.outer(edge, edge)[..., None].astype(np.float32)
    total, weights = np.zeros_like(pixels), np.zeros((down, right, 1), np.float32)
    starts = [sorted({min(at, length - side) for at in range(0, length, side - OVERLAP)}) for length in (down, right)]
    for y in starts[0]:
        for x in starts[1]:
            tile = pixels[y:y + side, x:x + side].transpose(2, 0, 1)[None]
            total[y:y + side, x:x + side] += run(tile)[0].transpose(1, 2, 0) * weight
            weights[y:y + side, x:x + side] += weight
    return Image.fromarray((np.clip(total / weights, 0, 1) * 255 + 0.5).astype(np.uint8)[:height, :width])


def main():
    options = argparse.ArgumentParser()
    options.add_argument("photos", type=Path)
    options.add_argument("results", type=Path)
    options.add_argument("--sizes", type=int, nargs="+", default=[1024])
    options.add_argument("--models", type=Path, default=Path.home() / ".cache/late-developer-repair")
    chosen = options.parse_args()
    try:
        from pillow_heif import register_heif_opener
        register_heif_opener()
    except ImportError:
        print("Without pillow-heif, HEIC photos are left out.")
    models = {"shake": shake_model(chosen.models), "gentle": gentle_model(chosen.models)}
    chosen.results.mkdir(parents=True, exist_ok=True)
    for file in sorted(chosen.photos.rglob("*")):
        if file.suffix.lower() not in {".jpg", ".jpeg", ".png", ".heic"}:
            continue
        try:
            whole = ImageOps.exif_transpose(Image.open(file)).convert("RGB")
        except OSError as problem:
            print(file.name, "can't be read:", problem)
            continue
        for size in chosen.sizes:
            photo = whole.copy()
            photo.thumbnail((size, size), Image.LANCZOS)
            row, times = [("before", photo)], []
            for name, model in models.items():
                start = time.time()
                row.append((name, repaired(photo, model)))
                times.append(f"{name} {time.time() - start:.1f} s")
            sheet = Image.new("RGB", (photo.width * 3 + 20, photo.height + 30), "white")
            for i, (name, picture) in enumerate(row):
                sheet.paste(picture, (i * (photo.width + 10), 30))
                ImageDraw.Draw(sheet).text((i * (photo.width + 10) + 5, 5), f"{name}, {size} px", "black", font_size=18)
            sheet.save(chosen.results / f"{file.stem}-{size}.jpg", quality=92)
            print(file.name, size, *times, flush=True)


if __name__ == "__main__":
    main()
