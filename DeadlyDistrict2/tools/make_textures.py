#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Наборы текстур игры из исходников Poly Haven и ambientCG (оба — CC0).

    python tools/make_textures.py [ПАПКА_С_ИСХОДНИКАМИ]

Исходники приносит сценарий .github/workflows/dd2-assets.yml (ссылка refs/dd2-tools/assets-tex); по умолчанию
они ищутся в ~/.cache/dd2/assets-tex.  На выходе у каждого набора три файла в assets/textures/<имя>/:
albedo.jpg (цвет), normal.jpg (рельеф, зелёный канал вверх) и arm.jpg (затенение, шероховатость, металл — R, G, B).
Рядом пишутся файлы .import: сжатие для видеокарты и уменьшенные копии (без них мелкий рисунок вдали рябит).
"""
import glob
import os
import sys

from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = sys.argv[1] if len(sys.argv) > 1 else os.path.expanduser('~/.cache/dd2/assets-tex')
OUT = os.path.join(ROOT, 'assets', 'textures')
SIZE = 1024

# имя в игре -> (сайт, идентификатор)
SETS = {
    'asphalt': ('acg', 'Asphalt031'),
    'yard': ('acg', 'Asphalt025C'),
    'paving': ('ph', 'large_floor_tiles_02'),
    'plaza': ('acg', 'PavingStones151'),
    'concrete': ('acg', 'Concrete034'),
    'grass': ('acg', 'Grass004'),
    'roof': ('acg', 'Gravel043'),
    'plaster': ('ph', 'painted_plaster_wall'),
    'brick': ('ph', 'red_brick_03'),
    'brick_yellow': ('acg', 'Bricks105'),
    'sand': ('ph', 'aerial_beach_01'),
}

IMPORT = '''[remap]

importer="texture"
type="CompressedTexture2D"

[deps]

source_file="res://assets/textures/{name}/{file}"

[params]

compress/mode=2
compress/high_quality={hq}
compress/lossy_quality=0.7
compress/uastc_level=0
compress/rdo_quality_loss=0.0
compress/hdr_compression=1
compress/normal_map={nm}
compress/channel_pack=0
mipmaps/generate=true
mipmaps/limit=-1
roughness/mode=0
roughness/src_normal=""
process/channel_remap/red=0
process/channel_remap/green=1
process/channel_remap/blue=2
process/channel_remap/alpha=3
process/fix_alpha_border=true
process/premult_alpha=false
process/normal_map_invert_y=false
process/hdr_as_srgb=false
process/hdr_clamp_exposure=false
process/size_limit=0
detect_3d/compress_to=0
'''


def first(pattern):
    g = sorted(glob.glob(pattern))
    return g[0] if g else None


def load(path, mode):
    im = Image.open(path).convert(mode)
    if im.size != (SIZE, SIZE):
        im = im.resize((SIZE, SIZE), Image.LANCZOS)
    return im


def main():
    credits = []
    for name, (site, ident) in sorted(SETS.items()):
        if site == 'ph':
            d = os.path.join(SRC, 'ph_tex', ident)
            col, nor = first(d + '/*_diff.jpg'), first(d + '/*_nor.jpg')
            arm = load(first(d + '/*_arm.jpg'), 'RGB') if first(d + '/*_arm.jpg') else None
        else:
            d = os.path.join(SRC, 'acg', ident)
            col = first(d + '/*_Color.jpg') or first(d + '/*_Color.png')
            nor = first(d + '/*_NormalGL.jpg') or first(d + '/*_NormalGL.png')
            rough = first(d + '/*_Roughness.jpg')
            ao = first(d + '/*_AmbientOcclusion.jpg')
            metal = first(d + '/*_Metalness.jpg')
            white = Image.new('L', (SIZE, SIZE), 255)
            black = Image.new('L', (SIZE, SIZE), 0)
            arm = Image.merge('RGB', (load(ao, 'L') if ao else white, load(rough, 'L') if rough else white,
                                      load(metal, 'L') if metal else black))
        if not col or not nor:
            print('НЕТ ИСХОДНИКА:', name, site, ident)
            continue
        out = os.path.join(OUT, name)
        os.makedirs(out, exist_ok=True)
        load(col, 'RGB').save(os.path.join(out, 'albedo.jpg'), quality=92)
        load(nor, 'RGB').save(os.path.join(out, 'normal.jpg'), quality=95)
        (arm or Image.new('RGB', (SIZE, SIZE), (255, 255, 0))).save(os.path.join(out, 'arm.jpg'), quality=90)
        for f, nm, hq in (('albedo.jpg', 0, 'false'), ('normal.jpg', 1, 'false'), ('arm.jpg', 0, 'false')):
            with open(os.path.join(out, f + '.import'), 'w', encoding='utf-8') as fh:
                fh.write(IMPORT.format(name=name, file=f, nm=nm, hq=hq))
        size = sum(os.path.getsize(os.path.join(out, f)) for f in ('albedo.jpg', 'normal.jpg', 'arm.jpg'))
        print('%-14s %-10s %-24s %.2f МБ' % (name, 'Poly Haven' if site == 'ph' else 'ambientCG', ident, size / 1048576.0))
        credits.append((name, site, ident))
    with open(os.path.join(OUT, 'SOURCES.txt'), 'w', encoding='utf-8') as fh:
        fh.write('Наборы текстур и их исходники (все — CC0).  Файл пишет tools/make_textures.py.\n\n')
        for name, site, ident in credits:
            url = ('https://polyhaven.com/a/' + ident) if site == 'ph' else ('https://ambientcg.com/a/' + ident)
            fh.write('%-14s %s\n' % (name, url))


if __name__ == '__main__':
    main()
