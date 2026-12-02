#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Текстура ветки с листьями для крон деревьев: собирается из отсканированных листьев ambientCG (CC0).

    python tools/make_foliage.py

На холсте рисуется несколько веточек, на каждой — листья из набора LeafSet024 под разными углами.
Кроны деревьев в игре сложены из плоскостей с этой картинкой: так дерево стоит пару тысяч треугольников,
а не миллион.  Результат: assets/textures/foliage/albedo.png (с прозрачностью) и normal.png.
"""
import math
import os
import random
import sys

from PIL import Image, ImageDraw, ImageFilter, ImageEnhance

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = sys.argv[1] if len(sys.argv) > 1 else os.path.expanduser('~/.cache/dd2/assets-tex/acg')
OUT = os.path.join(ROOT, 'assets', 'textures', 'foliage')
SIZE = 1024


def leaves(name, grid):
    """Листья набора по одному: картинки с прозрачностью, черешок внизу."""
    col = Image.open(os.path.join(SRC, name, name + '_1K-JPG_Color.jpg')).convert('RGB')
    op = Image.open(os.path.join(SRC, name, name + '_1K-JPG_Opacity.jpg')).convert('L')
    w, h = col.size
    out = []
    for gy in range(grid[1]):
        for gx in range(grid[0]):
            box = (gx * w // grid[0], gy * h // grid[1], (gx + 1) * w // grid[0], (gy + 1) * h // grid[1])
            a = op.crop(box)
            bb = a.point(lambda v: 255 if v > 40 else 0).getbbox()
            if not bb:
                continue
            leaf = col.crop(box).crop(bb).convert('RGBA')
            leaf.putalpha(a.crop(bb))
            out.append(leaf)
    return out


def main():
    rnd = random.Random(7)
    src = leaves('LeafSet024', (3, 3))
    canvas = Image.new('RGBA', (SIZE, SIZE), (0, 0, 0, 0))
    draw = ImageDraw.Draw(canvas)
    base = (SIZE * 0.5, SIZE * 0.98)
    # веточки расходятся веером от нижней середины холста
    stems = []
    for k in range(7):
        ang = math.radians(-90 + (k - 3) * 21 + rnd.uniform(-6, 6))
        length = SIZE * rnd.uniform(0.56, 0.8) * (1.0 - 0.34 * abs(k - 3) / 3.0)
        pts = []
        for i in range(13):
            t = i / 12.0
            bend = math.radians(rnd.uniform(-10, 10)) * t
            pts.append((base[0] + math.cos(ang + bend) * length * t, base[1] + math.sin(ang + bend) * length * t))
        stems.append(pts)
        draw.line(pts, fill=(62, 46, 30, 255), width=max(3, int(8 * (1.0 - 0.1 * abs(k - 3)))))
    # листья — от концов к основанию, чтобы ближние перекрывали дальние
    todo = []
    for pts in stems:
        for i in range(2, 13):
            for side in (-1, 1):
                if rnd.random() < 0.92:
                    todo.append((pts[i], pts[i - 1], side, i / 12.0))
    rnd.shuffle(todo)
    todo.sort(key=lambda q: -q[3])
    for (p, prev, side, t) in todo:
        leaf = rnd.choice(src)
        scale = rnd.uniform(0.62, 0.95) * (1.05 - 0.25 * t)
        leaf = leaf.resize((max(8, int(leaf.width * scale * 0.62)), max(8, int(leaf.height * scale * 0.62))), Image.LANCZOS)
        # оттенок: молодые листья светлее
        leaf_rgb = ImageEnhance.Brightness(leaf.convert('RGB')).enhance(rnd.uniform(0.78, 1.08))
        leaf_rgb = ImageEnhance.Color(leaf_rgb).enhance(rnd.uniform(0.85, 1.1))
        a = leaf.getchannel('A')
        leaf = leaf_rgb.convert('RGBA')
        leaf.putalpha(a)
        stem_ang = math.degrees(math.atan2(p[1] - prev[1], p[0] - prev[0]))
        ang = stem_ang + side * rnd.uniform(35, 75)
        # лист нарисован черешком вниз: поворачиваем его «вверх» вдоль ang
        rot = leaf.rotate(-ang - 90, expand=True, resample=Image.BICUBIC)
        r = leaf.height * 0.5
        cx = p[0] + math.cos(math.radians(ang)) * r
        cy = p[1] + math.sin(math.radians(ang)) * r
        canvas.alpha_composite(rot, (int(cx - rot.width / 2), int(cy - rot.height / 2))) if (0 <= int(cx - rot.width / 2) and 0 <= int(cy - rot.height / 2)
            and int(cx + rot.width / 2) < SIZE and int(cy + rot.height / 2) < SIZE) else None
    os.makedirs(OUT, exist_ok=True)
    # под прозрачными точками — цвет листвы: иначе на уменьшенных копиях по краям листьев проступит чёрная кайма
    solid = Image.new('RGBA', (SIZE, SIZE), (58, 84, 36, 255))
    blur = canvas.filter(ImageFilter.GaussianBlur(12))
    solid.alpha_composite(blur)
    solid.alpha_composite(canvas)
    alpha = canvas.getchannel('A')
    solid.putalpha(alpha)
    solid.save(os.path.join(OUT, 'albedo.png'), optimize=True)
    cover = sum(alpha.histogram()[128:]) / float(SIZE * SIZE)
    print('ветка: %d листьев, покрытие %.0f%%, файл %s' % (len(todo), cover * 100, os.path.relpath(os.path.join(OUT, 'albedo.png'), ROOT)))


if __name__ == '__main__':
    main()
