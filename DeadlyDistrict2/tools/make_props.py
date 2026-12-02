#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Уличные предметы из моделей Poly Haven (CC0) -> лёгкие модели игры.

    python tools/make_props.py [имя ...]        нужен Blender как модуль Python (pip install bpy)

Модели Poly Haven сделаны для кино: у фонаря тридцать тысяч треугольников, у гидранта — восемьдесят.
Здесь каждая упрощается до пары тысяч, текстуры уменьшаются, а результат кладётся в
assets/models/props/<имя>/ (модель .gltf, сетка .bin и три текстуры).  Исходники приносит сценарий
dd2-assets.yml; по умолчанию они ищутся в ~/.cache/dd2/assets-models*/ph_models.
"""
import glob
import os
import sys

import bpy

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = [os.path.expanduser('~/.cache/dd2/assets-models/ph_models'), os.path.expanduser('~/.cache/dd2/assets-models2/ph_models')]
OUT = os.path.join(ROOT, 'assets', 'models', 'props')

# имя в игре: (исходник, сколько треугольников оставить, размер текстур, какие узлы брать (пусто — все))
PROPS = {
    'lamp': ('street_lamp_01', 2600, 512, []),
    'hydrant': ('fire_hydrant', 2200, 512, ['#0']),
    'bin': ('metal_trash_can', 1800, 512, ['#0']),
    'bench': ('painted_wooden_bench', 700, 512, []),
    'box': ('utility_box_01', 1200, 512, []),
    'bag': ('trashbag', 900, 256, []),
}


def find(src):
    for root in SRC:
        p = os.path.join(root, src, src + '.gltf')
        if os.path.exists(p):
            return p
    return None


def tri_count(o):
    return sum(len(p.vertices) - 2 for p in o.data.polygons)


def make(name, src, target, tex, pick):
    path = find(src)
    if path is None:
        print('НЕТ ИСХОДНИКА:', name, src)
        return
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=path)
    meshes = sorted([o for o in bpy.data.objects if o.type == 'MESH'], key=lambda o: o.name)
    info = ['%s %dтр (%.2f×%.2f×%.2f @%.1f,%.1f)' % (o.name[-18:], tri_count(o), o.dimensions.x, o.dimensions.y, o.dimensions.z,
                                                       o.matrix_world.translation.x, o.matrix_world.translation.y) for o in meshes]
    if pick:
        keep = []
        for sel in pick:
            if sel.startswith('#'):
                keep.append(meshes[int(sel[1:])])
            else:
                keep += [o for o in meshes if sel in o.name]
        for o in meshes:
            if o not in keep:
                bpy.data.objects.remove(o, do_unlink=True)
        meshes = keep
    bpy.ops.object.select_all(action='DESELECT')
    for o in meshes:
        o.select_set(True)
    bpy.context.view_layer.objects.active = meshes[0]
    if len(meshes) > 1:
        bpy.ops.object.join()
    o = bpy.context.view_layer.objects.active
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    # предмет стоит на земле, посередине
    xs = [v.co.x for v in o.data.vertices]
    ys = [v.co.y for v in o.data.vertices]
    zs = [v.co.z for v in o.data.vertices]
    cx, cy, z0 = (min(xs) + max(xs)) / 2, (min(ys) + max(ys)) / 2, min(zs)
    for v in o.data.vertices:
        v.co.x -= cx
        v.co.y -= cy
        v.co.z -= z0
    before = tri_count(o)
    if before > target:
        md = o.modifiers.new('dec', 'DECIMATE')
        md.ratio = target / float(before)
        bpy.ops.object.modifier_apply(modifier=md.name)
    o.name = name
    o.data.name = name
    for img in bpy.data.images:
        if img.size[0] > tex:
            img.scale(tex, tex)
    out = os.path.join(OUT, name)
    os.makedirs(out, exist_ok=True)
    for f in glob.glob(os.path.join(out, '*')):
        if not f.endswith('.import'):
            os.remove(f)
    bpy.ops.export_scene.gltf(filepath=os.path.join(out, name + '.gltf'), export_format='GLTF_SEPARATE', use_selection=True,
                              export_apply=True, export_yup=True, export_image_format='JPEG', export_jpeg_quality=88,
                              export_animations=False, export_cameras=False, export_lights=False)
    size = sum(os.path.getsize(f) for f in glob.glob(os.path.join(out, '*')) if not f.endswith('.import'))
    print('%-12s %-26s %6d -> %5d тр, %.2f×%.2f×%.2f м, %.2f МБ | в исходнике: %s' % (
        name, src, before, tri_count(o), o.dimensions.x, o.dimensions.y, o.dimensions.z, size / 1048576.0, '; '.join(info)[:300]))
    with open(os.path.join(out, 'SOURCE.txt'), 'w', encoding='utf-8') as fh:
        fh.write('https://polyhaven.com/a/%s (CC0), упрощено tools/make_props.py\n' % src)


if __name__ == '__main__':
    names = [a for a in sys.argv[1:] if a in PROPS] or list(PROPS)
    for n in names:
        make(n, *PROPS[n])
