"""Shows what enlarging does to small, hard-cropped and zoomed photos. See README.md.

    pip install torch numpy pillow pillow-heif opencv-python-headless
    python3 enlarge.py PHOTOS RESULTS [--zoom 3.46] [--apple]

Only reads PHOTOS. Nothing leaves the computer, only the models are fetched.
"""
import argparse
import hashlib
import subprocess
import tempfile
import time
import urllib.request
from pathlib import Path

import cv2
import numpy as np
import torch
from PIL import Image, ImageDraw, ImageOps
from torch import nn

ENLARGE = (
    "https://github.com/xinntao/Real-ESRGAN/releases/download/v0.2.5.0/realesr-general-x4v3.pth",
    "8dc7edb9ac80ccdc30c3a5dca6616509367f05fbc184ad95b731f05bece96292",
)
FACES = (
    "https://huggingface.co/opencv/face_detection_yunet/resolve/main/face_detection_yunet_2023mar.onnx",
    "8f2383e4dd3cfbb4553ea8718107fc0423210dc964f9f4280604804ed2552fa4",
)
WANTED = 2048  # A photo with fewer real pixels than this on the longer side has something to gain.
MOST = 3  # Never more than this many times the real size.
SMALLEST_FACE = 48  # Real pixels across. Below this the model starts to draw someone else.
LOST = 2  # Above this wander the result isn't the photo at all. Step 3 would hide it.
TILE, OVERLAP = 256, 16
APPLE_TILE, APPLE_OVERLAP = 1024, 32


class Enlarger(nn.Module):
    """SRVGGNetCompact from https://github.com/xinntao/Real-ESRGAN (BSD-3-Clause), four times."""

    def __init__(self, width=64, layers=32):
        super().__init__()
        body = [nn.Conv2d(3, width, 3, padding=1), nn.PReLU(width)]
        for _ in range(layers):
            body += [nn.Conv2d(width, width, 3, padding=1), nn.PReLU(width)]
        self.body = nn.Sequential(*body, nn.Conv2d(width, 48, 3, padding=1))

    def forward(self, photo):
        return nn.functional.pixel_shuffle(self.body(photo), 4) + nn.functional.interpolate(photo, scale_factor=4)


def fetched(model, folder):
    url, expected = model
    file = folder / url.split("/")[-1]
    if not file.exists():
        folder.mkdir(parents=True, exist_ok=True)
        urllib.request.urlretrieve(url, file)
    if hashlib.sha256(file.read_bytes()).hexdigest() != expected:
        raise SystemExit(f"{file} is not the model it should be. Delete it and try again.")
    return file


def resized(pixels, size, how=Image.LANCZOS):
    """Without rounding to whole numbers, so nothing is lost on the way."""
    planes = [Image.fromarray(pixels[..., i].astype(np.float32)).resize(size, how) for i in range(3)]
    return np.stack([np.asarray(plane) for plane in planes], -1)


def tiles(pixels, side, overlap):
    """Each tile with a border around it, so the seams don't show."""
    height, width = pixels.shape[:2]
    inner = side - 2 * overlap
    padded = np.pad(pixels, ((overlap, overlap + inner), (overlap, overlap + inner), (0, 0)), mode="symmetric")
    for y in range(0, height, inner):
        for x in range(0, width, inner):
            yield y, x, padded[y:y + side, x:x + side]


def assembled(pieces, shape, side, overlap):
    inner = side - 2 * overlap
    height, width = shape[:2]
    whole = np.zeros(((height + inner) * 4, (width + inner) * 4, 3), np.float32)
    for y, x, piece in pieces:
        whole[y * 4:(y + inner) * 4, x * 4:(x + inner) * 4] = piece[overlap * 4:(overlap + inner) * 4, overlap * 4:(overlap + inner) * 4]
    return whole[:height * 4, :width * 4]


def model_enlarged(photo, model, device):
    pieces = []
    with torch.inference_mode():
        for y, x, tile in tiles(photo, TILE, OVERLAP):
            given = torch.from_numpy(tile.copy()).permute(2, 0, 1)[None].float().to(device) / 255
            pieces.append((y, x, (model(given)[0].clamp(0, 1) * 255).permute(1, 2, 0).cpu().numpy()))
    return assembled(pieces, photo.shape, TILE, OVERLAP)


def apple_enlarged(photo):
    """Apple's own, through apple.swift. Needs macOS 26."""
    with tempfile.TemporaryDirectory() as folder:
        given, made = Path(folder) / "in", Path(folder) / "out"
        given.mkdir(), made.mkdir()
        places = []
        for number, (y, x, tile) in enumerate(tiles(photo, APPLE_TILE, APPLE_OVERLAP)):
            Image.fromarray(tile).save(given / f"{number}.png")
            places.append((y, x))
        subprocess.run(["swift", Path(__file__).with_name("apple.swift"), given, made], check=True)
        pieces = [(y, x, np.asarray(Image.open(made / f"{number}.png").convert("RGB"))) for number, (y, x) in enumerate(places)]
        return assembled(pieces, photo.shape, APPLE_TILE, APPLE_OVERLAP)


def faithful(photo, enlarged):
    """Shrunk again, the result must be the photo. What doesn't fit is put back, so the model only adds what the photo can't say."""
    height, width = photo.shape[:2]
    size = (enlarged.shape[1], enlarged.shape[0])
    for _ in range(2):
        enlarged = enlarged + resized(photo - resized(enlarged, (width, height)), size, Image.BICUBIC)
    return enlarged.clip(0, 255)


def wander(photo, enlarged):
    """How far the model went from the photo, against how much fine detail the photo has."""
    height, width = photo.shape[:2]
    real = photo.astype(np.float32)
    return np.abs(resized(enlarged, (width, height)) - real).mean() / (np.abs(real - cv2.GaussianBlur(real, (0, 0), 1.5)).mean() + 1)


def fall(photo, times, side=512):
    """How steeply detail falls off above what a photo with 1/times of the pixels could hold."""
    grey = np.asarray(Image.fromarray(photo).convert("L")).astype(np.float32)
    height, width = grey.shape
    side = min(side, height, width)
    window = np.outer(np.hanning(side), np.hanning(side))
    across = np.fft.fftfreq(side) * 2
    frequency = np.hypot(*np.meshgrid(across, across))
    power = np.zeros((side, side))
    for y in {0, (height - side) // 2, height - side}:
        for x in {0, (width - side) // 2, width - side}:
            part = grey[y:y + side, x:x + side]
            power += np.abs(np.fft.fft2((part - part.mean()) * window)) ** 2
    above = power[(frequency > 1.1 / times) & (frequency < min(1, 1.6 / times))].mean()
    below = power[(frequency > 0.5 / times) & (frequency < 0.8 / times)].mean()
    return float(np.log2(above / below))


def small_faces(photo, detector):
    """Boxes of faces with too few real pixels."""
    height, width = photo.shape[:2]
    detector.setInputSize((width, height))
    found = detector.detect(cv2.cvtColor(photo, cv2.COLOR_RGB2BGR))[1]
    widths = [] if found is None else [float(face[2]) for face in found]
    return widths, [face[:4] for face in ([] if found is None else found) if face[2] < SMALLEST_FACE]


def left_alone(plain, enlarged, boxes, times):
    """Faces that are too small stay as they were, with a soft edge."""
    mask = np.zeros(plain.shape[:2], np.float32)
    for x, y, width, height in boxes:
        centre = (int((x + width / 2) * times), int((y + height / 2) * times))
        cv2.ellipse(mask, centre, (int(width * 0.8 * times), int(height * 0.8 * times)), 0, 0, 360, 1, -1)
    mask = cv2.GaussianBlur(mask, (0, 0), 4 * times)[..., None]
    return enlarged * (1 - mask) + plain * mask


def picture(pixels):
    return Image.fromarray(pixels.round().clip(0, 255).astype(np.uint8))


def main():
    options = argparse.ArgumentParser()
    options.add_argument("photos", type=Path)
    options.add_argument("results", type=Path)
    options.add_argument("--zoom", type=float, help="use this zoom instead of the one in the file")
    options.add_argument("--apple", action="store_true", help="also try Apple's own enlarging")
    options.add_argument("--models", type=Path, default=Path.home() / ".cache/late-developer-enlarge")
    chosen = options.parse_args()
    if chosen.results.resolve().is_relative_to(chosen.photos.resolve()):
        options.error("RESULTS must be outside PHOTOS, or the sheets are enlarged next time.")
    try:
        from pillow_heif import register_heif_opener
        register_heif_opener()
    except ImportError:
        print("Without pillow-heif, HEIC photos are left out.")
    device = "mps" if torch.backends.mps.is_available() else "cpu"
    model = Enlarger().eval()
    model.load_state_dict(torch.load(fetched(ENLARGE, chosen.models), weights_only=True, map_location="cpu")["params"])
    model.to(device)
    detector = cv2.FaceDetectorYN.create(str(fetched(FACES, chosen.models)), "", (320, 320), 0.8)
    chosen.results.mkdir(parents=True, exist_ok=True)
    for file in sorted(chosen.photos.rglob("*")):
        if file.suffix.lower() not in {".jpg", ".jpeg", ".png", ".heic"}:
            continue
        try:
            opened = Image.open(file)
            zoom = chosen.zoom or max(1.0, float(opened.getexif().get_ifd(0x8769).get(0xA404) or 1))
            whole = ImageOps.exif_transpose(opened).convert("RGB")
        except OSError as problem:
            print(file.name, "can't be read:", problem)
            continue
        falls = " ".join(f"{times}:{fall(np.asarray(whole), times):.1f}" for times in (1.5, 2, 2.4, 3))
        real = max(whole.size) / zoom
        print(f"{file.name} {whole.size} zoom {zoom:.2f} real {real:.0f} px, detail {falls}")
        if real >= WANTED:
            print("  has enough real pixels, left alone")
            continue
        photo = np.asarray(whole.resize([round(side / zoom) for side in whole.size], Image.LANCZOS))
        times = min(MOST, max(WANTED, max(whole.size)) / real)
        size = (round(photo.shape[1] * times), round(photo.shape[0] * times))
        plain = resized(photo, size, Image.BICUBIC)
        widths, boxes = small_faces(photo, detector)
        shown = [("as it is", np.asarray(whole.resize(size, Image.BICUBIC)).astype(np.float32))]
        ways = [("model", lambda: model_enlarged(photo, model, device))]
        if chosen.apple:
            ways.append(("Apple", lambda: apple_enlarged(photo)))
        for name, way in ways:
            start = time.time()
            try:
                made = way()
            except (subprocess.CalledProcessError, OSError) as problem:
                print(f"  {name} failed: {problem}")
                continue
            took = time.time() - start
            strayed = wander(photo, made)
            print(f"  {name} {took:.1f} s, wander {strayed:.2f}")
            if strayed > LOST:
                print(f"  {name} didn't give the photo back, left out")
                continue
            shown.append((f"{name}, true to the photo", left_alone(plain, resized(faithful(photo, made), size), boxes, times)))
            if name == "Apple":
                shown.append(("Apple as it comes", resized(made, size)))
        print(f"  enlarged {times:.2f} times to {size}, faces (real px) {[round(width) for width in widths]}, left alone {len(boxes)}")
        sheet = Image.new("RGB", (len(shown) * (size[0] + 10), size[1] + 40), "white")
        for number, (name, pixels) in enumerate(shown):
            sheet.paste(picture(pixels), (number * (size[0] + 10), 40))
            ImageDraw.Draw(sheet).text((number * (size[0] + 10) + 5, 5), name, "black", font_size=26)
        name = "_".join(file.relative_to(chosen.photos).parts).replace(".", "-")
        sheet.save(chosen.results / f"{name}-zoom{zoom:.2f}.jpg", quality=93)


if __name__ == "__main__":
    main()
