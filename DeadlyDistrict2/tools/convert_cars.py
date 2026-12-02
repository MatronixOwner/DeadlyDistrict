#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Машины из набора Stunt Rally (исходники Blender) -> модели игры (.glb) и текстуры.

    python tools/convert_cars.py [имя ...]

Нужен Blender как модуль Python (pip install bpy) и две копии репозиториев Stunt Rally:
  ~/.cache/dd2/sr_blend  — github.com/stuntrally/blendfiles (папка cars)
  ~/.cache/dd2/sr3       — github.com/stuntrally/stuntrally3 (data/cars — текстуры, data/carsim — размеры)
У каждой машины в наборе свой автор и своя лицензия — они перечислены в CARS и в CREDITS.md.

В игре у машины перёд смотрит вдоль +Z, левый борт — +X, колёса стоят на земле (y = 0).  Узлы модели:
Body, Glass, Interior, WheelFL, WheelFR, WheelRL, WheelRR (колёса — отдельно: их крутит физика).
"""
import math
import os
import re
import sys

import bpy
from mathutils import Matrix, Vector
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BLEND = os.path.expanduser('~/.cache/dd2/sr_blend/cars')
SR3 = os.path.expanduser('~/.cache/dd2/sr3/data')
OUT = os.path.join(ROOT, 'assets', 'models', 'cars')

CARS = {
    # имя в игре: откуда брать и как повернуть
    'hatch': dict(src='HI', blend='hi.blend', wheel='hi-wheel.blend', wheel_objs=['HI_wheel', 'HI_disk'],
                  body=['HI_body'], glass=['HI_glass'], interior=['HI_interior'], front='-x', up='-z',
                  wheel_out='+x', interior_ratio=0.55, wheel_ratio=0.3,
                  credit='Hyundai i20 — ANDREO12, CC-BY 4.0; подготовка для Stunt Rally — CryHam'),
    'focus': dict(src='FN', blend='Focus.blend', wheel='Focus wheel.blend', wheel_objs=['FN_wheel'],
                  body=['body'], glass=['glass'], interior=['interior'], front='+x', up='+z',
                  wheel_out='+x', interior_ratio=0.6, wheel_ratio=0.5,
                  credit='Ford Focus — Neubi, CC-BY-SA; подготовка для Stunt Rally — CryHam'),
    'bmw': dict(src='XZ', blend='bmw_m3_gt3.blend', wheel='bmw_m3_gt3_wheel.blend', wheel_objs=['XZ_wheel', 'XZ_brake'],
                body=['XZ_body'], glass=['XZ_glass'], interior=['XZ_interior'], front='+x', up='+z',
                wheel_out='+x', interior_ratio=0.6, wheel_ratio=0.5, interior_squeeze=0.78,
                credit='BMW M3 GT3 (E92) — Neubi, CC Zero; подготовка для Stunt Rally — CryHam'),
}


def axis(name):
    v = Vector((0, 0, 0))
    v['xyz'.index(name[1])] = 1.0 if name[0] == '+' else -1.0
    return v


def orient(front, up):
    """Поворот, который ставит ось front исходника вдоль -Y, а ось up — вдоль +Z."""
    f, u = axis(front), axis(up)
    left = u.cross(f)
    src = Matrix((left, f, u)).transposed()                 # столбцы: влево, вперёд, вверх (в исходнике)
    dst = Matrix(((1, 0, 0), (0, -1, 0), (0, 0, 1))).transposed()
    return (dst @ src.inverted()).to_4x4()


def car_file(src):
    """Колёса из описания машины Stunt Rally: {FL: (вправо, вперёд, вверх)}, радиус."""
    text = open(os.path.join(SR3, 'carsim', 'normal', 'cars', src + '.car'), encoding='utf-8', errors='replace').read()
    wheels = {}
    for name in ('FL', 'FR', 'RL', 'RR'):
        m = re.search(r'\[ wheel-%s \]\s*\n\s*position\s*=\s*([-\d.]+)\s*,\s*([-\d.]+)\s*,\s*([-\d.]+)' % name, text)
        wheels[name] = tuple(float(x) for x in m.groups())
    r = float(re.search(r'\[ tire-both \][^\[]*?radius\s*=\s*([-\d.]+)', text, re.S).group(1))
    return wheels, r


def join(names, new_name):
    objs = [bpy.data.objects[n] for n in names if n in bpy.data.objects]
    if not objs:
        return None
    bpy.ops.object.select_all(action='DESELECT')
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    if len(objs) > 1:
        bpy.ops.object.join()
    o = bpy.context.view_layer.objects.active
    o.name = new_name
    # анимация исходника (бывает у моделей из Sketchfab) при экспорте вернёт старый поворот — убираем
    if o.animation_data is not None:
        o.animation_data_clear()
    return o


def set_material(o, name, color=(0.8, 0.8, 0.8, 1.0)):
    mat = bpy.data.materials.get(name) or bpy.data.materials.new(name)
    mat.use_nodes = False
    mat.diffuse_color = color
    o.data.materials.clear()
    o.data.materials.append(mat)


def split_roof(o):
    """Стёкла в этих моделях — вся надстройка кабины, включая крышу (она просвечивает).
    Почти горизонтальные грани (сама крыша) отводим в отдельный объект с материалом кузова;
    заодно чиним вывернутые нормали (у «Фокуса» всё стекло смотрит внутрь)."""
    import bmesh
    import mathutils
    bm = bmesh.new()
    bm.from_mesh(o.data)
    centre = mathutils.Vector()
    for v in bm.verts:
        centre += v.co
    centre /= max(len(bm.verts), 1)
    outward = inward = 0
    for f in bm.faces:
        if (f.calc_center_median() - centre).dot(f.normal) > 0:
            outward += 1
        else:
            inward += 1
    if inward > outward:
        for f in bm.faces:
            f.normal_flip()
        print('  стекло: нормали смотрели внутрь, развернул')
    bm.to_mesh(o.data)
    bm.free()
    up = o.data.copy()
    bm = bmesh.new()
    bm.from_mesh(up)
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.normal.z <= 0.8], context='FACES')
    bm.to_mesh(up)
    bm.free()
    if not len(up.polygons):
        return
    roof = bpy.data.objects.new('Roof', up)
    bpy.context.scene.collection.objects.link(roof)
    set_material(roof, 'body', (0.7, 0.1, 0.1, 1.0))
    bm = bmesh.new()
    bm.from_mesh(o.data)
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.normal.z > 0.8], context='FACES')
    bm.to_mesh(o.data)
    bm.free()
    print('  крыша: %d треугольников отведено в отдельный объект' % len(up.polygons))


def decimate(o, ratio):
    if ratio >= 0.999:
        return
    bpy.ops.object.select_all(action='DESELECT')
    o.select_set(True)
    bpy.context.view_layer.objects.active = o
    md = o.modifiers.new('dec', 'DECIMATE')
    md.ratio = ratio
    bpy.ops.object.modifier_apply(modifier=md.name)


def apply(o, matrix):
    o.data.transform(matrix @ o.matrix_world)
    o.matrix_world = Matrix.Identity(4)
    o.data.update()


def convert(name, spec):
    wheels, radius = car_file(spec['src'])
    bpy.ops.wm.open_mainfile(filepath=os.path.join(BLEND, spec['src'], spec['blend']))
    body = join(spec['body'], 'Body')
    glass = join(spec['glass'], 'Glass')
    interior = join(spec['interior'], 'Interior')
    # колесо — из отдельного файла
    wpath = os.path.join(BLEND, spec['src'], spec['wheel'])
    with bpy.data.libraries.load(wpath) as (src, dst):
        dst.objects = [n for n in src.objects if n in spec['wheel_objs']]
    for o in dst.objects:
        bpy.context.scene.collection.objects.link(o)
    wheel = join([o.name for o in dst.objects], 'WheelSrc')
    # Blender: перёд машины должен смотреть вдоль -Y (после экспорта это +Z), верх — +Z, левый борт — +X.
    # В исходниках машины лежат как попало (эта — вверх колёсами), поэтому оси заданы в CARS
    rot = orient(spec['front'], spec.get('up', '+z'))
    for o in (body, glass, interior):
        if o is not None:
            apply(o, rot)
    # земля: по колёсам из описания машины (ось колеса и радиус); корпус сдвигается так, чтобы шины стояли на y = 0
    zs = [w[2] for w in wheels.values()]
    ground = min(zs) - radius
    lift = Matrix.Translation((0, 0, -ground))
    for o in (body, glass, interior):
        if o is not None:
            apply(o, lift)
    # Начало координат кузова в исходнике не обязано совпадать с тем, от которого заданы колёса.
    # Меряем по колёсным аркам: над шиной до кромки крыла должно оставаться сантиметров семь
    gaps = []
    for key, (right, fwd, up) in wheels.items():
        lat, lon, zc = -right, -fwd, up - ground
        zs_ = [v.co.z for v in body.data.vertices
               if abs(v.co.x - lat) < 0.2 and abs(v.co.y - lon) < 0.07 and v.co.z > zc + radius * 0.5]
        if zs_:
            gaps.append(min(zs_) - (zc + radius))
    if gaps:
        gaps.sort()
        gap = gaps[len(gaps) // 2]
        if gap >= 0.02:                # кузов заметно выше шин — опускаем; иначе арки уже облегают шину
            drop = Matrix.Translation((0, 0, -(gap - 0.07)))
            for o in (body, glass, interior):
                if o is not None:
                    apply(o, drop)
            print('  арки: зазор над шиной был %.2f м, кузов сдвинут на %+.2f м' % (gap, -(gap - 0.07)))
    set_material(body, 'body', (0.7, 0.1, 0.1, 1.0))
    if glass is not None:
        set_material(glass, 'glass', (0.1, 0.12, 0.14, 0.4))
        split_roof(glass)
    if interior is not None:
        set_material(interior, 'interior', (0.2, 0.2, 0.2, 1.0))
        decimate(interior, spec.get('interior_ratio', 1.0))
        # у части машин «подкрылки» салона шире кузова и торчат над арками — сжимаем
        squeeze = spec.get('interior_squeeze', 0.0)
        if squeeze > 0.0:
            for v in interior.data.vertices:
                v.co.x *= squeeze
    # колесо: ось вдоль X, наружная сторона — к +X (для левого борта); у правых — развёрнуто
    apply(wheel, Matrix.Identity(4) if spec['wheel_out'] == '+x' else Matrix.Rotation(math.pi, 4, 'Z'))
    set_material(wheel, 'wheel', (0.1, 0.1, 0.1, 1.0))
    decimate(wheel, spec.get('wheel_ratio', 1.0))
    made = []
    for key, (right, fwd, up) in wheels.items():
        o = wheel.copy()
        o.data = wheel.data
        bpy.context.scene.collection.objects.link(o)
        o.name = 'Wheel' + key
        left = key.endswith('L')
        # описание: (вправо, вперёд, вверх) -> Blender: X = влево, Y = назад
        o.matrix_world = Matrix.Translation((-right, -fwd, up - ground)) @ (Matrix.Identity(4) if left else Matrix.Rotation(math.pi, 4, 'Z'))
        made.append(o)
    bpy.data.objects.remove(wheel, do_unlink=True)
    keep = [o for o in (body, glass, interior) if o is not None] + made
    bpy.ops.object.select_all(action='DESELECT')
    for o in keep:
        o.select_set(True)
    out_dir = os.path.join(OUT, name)
    os.makedirs(out_dir, exist_ok=True)
    path = os.path.join(out_dir, name + '.glb')
    bpy.ops.export_scene.gltf(filepath=path, export_format='GLB', use_selection=True, export_apply=True,
                              export_yup=True, export_texcoords=True, export_normals=True, export_tangents=False,
                              export_materials='EXPORT', export_image_format='NONE', export_animations=False,
                              export_cameras=False, export_lights=False)
    tris = {o.name: sum(len(p.vertices) - 2 for p in o.data.polygons) for o in keep}
    print('%s: %s; колёса %s, радиус %.2f; треугольников %s' % (name, os.path.relpath(path, ROOT), wheels, radius, tris))
    # текстуры
    tex = os.path.join(SR3, 'cars', spec['src'], 'textures')
    for src_name, dst_name, size, mode in ((spec['src'] + '_body_red.png', 'body_ao.png', 1024, 'L'),
                                           (spec['src'] + '_interior.png', 'interior.png', 1024, 'RGB'),
                                           (spec['src'] + '_wheel.png', 'wheel.png', 512, 'RGB')):
        p = os.path.join(tex, src_name)
        if os.path.exists(p):
            im = Image.open(p).convert(mode)
            if im.size[0] > size:
                im = im.resize((size, size), Image.LANCZOS)
            im.save(os.path.join(out_dir, dst_name), optimize=True)
    with open(os.path.join(out_dir, 'SOURCE.txt'), 'w', encoding='utf-8') as fh:
        fh.write(spec['credit'] + '\nИсходник: github.com/stuntrally/blendfiles, cars/%s\n' % spec['src'])


if __name__ == '__main__':
    names = [a for a in sys.argv[1:] if a in CARS] or list(CARS)
    for n in names:
        convert(n, CARS[n])
