#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Пистолет Poly Haven «Service Pistol» (CC0) -> модель игры (.glb) с текстурами.

    python tools/make_pistol.py

В игре у оружия ствол смотрит вдоль +Z, рукоять вниз (−Y), начало координат — посередине рукояти,
примерно там, где рука её держит.  Исходник лежит стволом вдоль +X, верхом (+Y).
"""
import os

import bpy
from mathutils import Matrix

SRC = os.path.expanduser('~/.cache/dd2/assets-extra/ph_models/service_pistol/service_pistol.gltf')
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, 'assets', 'models', 'weapons', 'pistol')
KEEP = ['service_pistol_pistol_a', 'service_pistol_slide_a', 'service_pistol_hammer_a', 'service_pistol_trigger_a']


def convert() -> None:
    bpy.ops.wm.read_homefile(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=SRC)
    keep = []
    for o in bpy.data.objects:
        if o.type != 'MESH':
            continue
        if o.name in KEEP:
            keep.append(o)
        else:
            bpy.data.objects.remove(o, do_unlink=True)
    assert len(keep) == 4, keep
    # ствол: +X -> -Y (перёд в Blender), верх +Y -> +Z
    rot = Matrix.Rotation(-1.5707963, 4, 'Z')
    for o in keep:
        o.matrix_world = rot @ o.matrix_world
        o.select_set(True)
    for im in bpy.data.images:
        if im.size[0] > 512:
            im.scale(512, 512)
    # рукоять: начало координат — там, где рука держит пистолет (середина рукояти)
    bpy.context.view_layer.objects.active = keep[0]
    bpy.context.scene.cursor.location = (0.0, -0.02, -0.01)
    bpy.ops.object.origin_set(type='ORIGIN_CURSOR')
    os.makedirs(OUT, exist_ok=True)
    path = os.path.join(OUT, 'pistol.glb')
    bpy.ops.export_scene.gltf(filepath=path, export_format='GLB', use_selection=True, export_apply=True,
                              export_yup=True, export_texcoords=True, export_normals=True, export_tangents=True,
                              export_materials='EXPORT', export_image_format='JPEG', export_animations=False)
    tris = sum(len(p.vertices) - 2 for o in keep for p in o.data.polygons)
    box = [o.matrix_world @ __import__('mathutils').Vector(c) for c in keep[0].bound_box]
    print('пистолет: %s, треугольников %d' % (os.path.relpath(path, ROOT), tris))
    with open(os.path.join(OUT, 'SOURCE.txt'), 'w', encoding='utf-8') as fh:
        fh.write('Service Pistol — Poly Haven, CC0.  Исходник: polyhaven.com/a/service_pistol\n')


if __name__ == '__main__':
    convert()
