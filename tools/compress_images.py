#!/usr/bin/env python3
"""Kecilkan gambar ACPM: PNG -> WebP + downscale (v1.0.0+14).

Produk 1120-1920px -> maks 800px, WebP q82. Kategori 1024px -> maks
800px, WebP q80. Logo 2355px -> maks 1200px, WebP q85 (alpha dipertahankan).
File PNG asli DIHAPUS setelah konversi; aslinya tetap ada di git history
(commit 17 Nov 2026) bila suatu saat dibutuhkan lagi.
Jalankan dari root repo: python3 tools/compress_images.py
"""
import glob
import os
import sys

from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def convert(src, max_side, quality):
    im = Image.open(src)
    im.thumbnail((max_side, max_side), Image.LANCZOS)
    dst = os.path.splitext(src)[0] + ".webp"
    im.save(dst, "WEBP", quality=quality, method=6)
    before = os.path.getsize(src)
    after = os.path.getsize(dst)
    os.remove(src)
    return before, after


def main():
    total_before = total_after = 0
    jobs = []
    for f in sorted(glob.glob(os.path.join(ROOT, "assets/products/*.png"))):
        jobs.append((f, 800, 82))
    for f in sorted(glob.glob(os.path.join(ROOT, "assets/category_*.png"))):
        jobs.append((f, 800, 80))
    jobs.append((os.path.join(ROOT, "assets/logo_full.png"), 1200, 85))
    for src, max_side, quality in jobs:
        before, after = convert(src, max_side, quality)
        total_before += before
        total_after += after
        print(
            f"{os.path.basename(src)}: {before // 1024} KB -> "
            f"{after // 1024} KB"
        )
    print(
        f"TOTAL: {total_before // 1024} KB -> {total_after // 1024} KB "
        f"({100 * total_after // total_before}% dari semula)"
    )


if __name__ == "__main__":
    sys.exit(main())
