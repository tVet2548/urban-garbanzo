"""Fetch static assets from fixed upstream revisions, without running their code."""
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import shutil
import subprocess
from threading import Lock

from PIL import Image

PIXEL = ("osmanonurkoc/OEM_Wallpaper_Images/d16b0d9c950f9a19dd3be52ea137aaa867bab092"
         "/Pixel_Wallaper_Images/res/drawable-xxxhdpi-v4")
VIMIX = "vinceliuice/grub2-themes/4c5a77125b93f833edc9bf7b14a899faa8ac79c6"
# Variant order defines stable output numbers within each generation.
SETS = {
    5: [("", 12, "png")],
    6: [("", 6, "png"), ("a", 12, "png"), ("pro", 12, "png")],
    7: [("", 12, "png"), ("a", 10, "png")],
    8: [("", 8, "png"), ("a", 6, "jpg"), ("pro", 8, "png")],
    9: [("", 8, "jpeg"), ("pro", 8, "jpeg"), ("xl", 8, "jpeg"), ("fold", 4, "jpeg")],
    10: [("", 12, "jpeg")],
}


fetch_lock = Lock()


def download(source, dest):
    owner, repo, revision, path = source.split("/", 3)
    cache = Path("asset-cache") / revision
    if not cache.exists():
        result = subprocess.run(["curl", "--proto", "=https", "-fsSL", "--retry", "2",
                                 "--max-time", "90", "--max-filesize", "40000000",
                                 f"https://raw.githubusercontent.com/{source}", "-o", dest])
        if result.returncode == 0:
            return
    # A raw CDN outage must not change the asset revision. Share one checkout
    # across workers and publish it only once the pinned revision is ready.
    with fetch_lock:
        if not cache.exists():
            tmp = cache.with_suffix(".tmp")
            subprocess.run(["git", "init", "-q", tmp], check=True)
            git = ["git", "-C", tmp]
            subprocess.run(git + ["fetch", "--depth=1", f"https://github.com/{owner}/{repo}.git",
                                  revision], check=True)
            subprocess.run(git + ["checkout", revision, "--", path.split("/")[0]
                                  if owner == "osmanonurkoc" else "."], check=True)
            tmp.rename(cache)
    shutil.copyfile(cache / path, dest)


def wallpaper(pair):
    source, dest = pair
    tmp = dest.with_suffix(".part")
    download(f"{PIXEL}/{source}", tmp)
    with Image.open(tmp, formats=["JPEG", "PNG"]) as image:
        image.load()
        if min(image.size) < 720:
            raise ValueError(f"Unexpected thumbnail: {source}")
        if image.format == "JPEG":
            tmp.rename(dest)
        else:
            image.convert("RGB").save(dest, quality=95, subsampling=0)
            tmp.unlink()
        return f"{source} {dest.name} {image.width}x{image.height}"


def main():
    Path("pixel").mkdir()
    pairs = []
    for gen, variants in SETS.items():
        index = 0
        for variant, count, extension in variants:
            for n in range(1, count + 1):
                index += 1
                ext = "PNG" if gen == 7 and variant == "a" and n <= 4 else extension
                pairs.append((f"pixel{gen}{variant}_{n}.{ext}",
                              Path(f"pixel/Pixel_{gen:02}_{index:02}.jpg")))
    with ThreadPoolExecutor(max_workers=4) as pool:
        for line in pool.map(wallpaper, pairs):
            print(line, flush=True)

    theme = Path("vimix")
    (theme / "icons").mkdir(parents=True)
    files = {
        "theme.txt": "config/theme-1080p.txt",
        "background.jpg": "backgrounds/1080p/background-vimix.jpg",
        "info.png": "assets/info-1080p.png",
        "LICENSE": "LICENSE",
    }
    for icon in ["android", "linux"]:
        files[f"icons/{icon}.png"] = f"assets/assets-color/icons-1080p/{icon}.png"
    for part in "cew":
        files[f"select_{part}.png"] = f"assets/assets-select/select-1080p/select_{part}.png"
    for font in ["dejavu_sans_16", "terminus-14"]:
        files[f"{font}.pf2"] = f"common/{font}.pf2"
    for dest, source in files.items():
        download(f"{VIMIX}/{source}", theme / dest)
        if dest.endswith((".jpg", ".png")):
            with Image.open(theme / dest) as image:
                image.load()


if __name__ == "__main__":
    main()
