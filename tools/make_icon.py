#!/usr/bin/env python3
"""アプリのアイコン（1024×1024、透明なし）を作る。使い方: python3 tools/make_icon.py
黒い盤面に目盛りと 2 本の針、オレンジの秒針。実在の時計やブランドの形は使っていない。"""
import math
from PIL import Image, ImageDraw

S = 4                       # 4 倍で描いて縮める（線をなめらかにするため）
N = 1024 * S
im = Image.new("RGB", (N, N), "#0C0C0D")
d = ImageDraw.Draw(im)
cx = cy = N // 2
for i in range(12):
    a = math.radians(i * 30)
    outer, inner = 400 * S, (330 if i % 3 == 0 else 360) * S
    d.line((cx + math.sin(a) * inner, cy - math.cos(a) * inner, cx + math.sin(a) * outer, cy - math.cos(a) * outer),
           fill="#F2F2F0", width=(22 if i % 3 == 0 else 10) * S)

def hand(angle, length, width, color, tail=0):
    a = math.radians(angle)
    d.line((cx - math.sin(a) * tail, cy + math.cos(a) * tail, cx + math.sin(a) * length, cy - math.cos(a) * length),
           fill=color, width=width)
    r = width // 2
    for x, y in ((cx + math.sin(a) * length, cy - math.cos(a) * length), (cx - math.sin(a) * tail, cy + math.cos(a) * tail)):
        d.ellipse((x - r, y - r, x + r, y + r), fill=color)

hand(304.5, 210 * S, 44 * S, "#F2F2F0")
hand(54, 300 * S, 32 * S, "#F2F2F0")
hand(200, 340 * S, 10 * S, "#FF5A1F", tail=60 * S)
d.ellipse((cx - 30 * S, cy - 30 * S, cx + 30 * S, cy + 30 * S), fill="#FF5A1F")
d.ellipse((cx - 11 * S, cy - 11 * S, cx + 11 * S, cy + 11 * S), fill="#0C0C0D")
icon = im.resize((1024, 1024), Image.LANCZOS)
for folder in ("iOS", "Watch"):
    icon.save(f"{folder}/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png")
