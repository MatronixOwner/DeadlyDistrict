#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Люди для игры: собираются из материалов MakeHuman (CC0) программой MPFB внутри Blender.

    python tools/make_people.py [имя ...]

Что нужно:
  * Blender как модуль Python (pip install bpy);
  * MPFB (github.com/makehumancommunity/mpfb2) — папка src/mpfb, скопированная в
    ~/.config/blender/<версия>/extensions/user_default/mpfb (это делает сам скрипт из ~/.cache/dd2/mpfb2);
  * набор «MakeHuman system assets» (кожа, одежда, волосы; CC0), распакованный в ~/.cache/dd2/mh_assets.
    В песочницу его приносит сценарий .github/workflows/dd2-assets.yml (часть mh).

Каждый человек из PEOPLE — это фигура (пол, возраст, сложение), кожа, причёска и одежда.  MPFB подгоняет
одежду под фигуру и убирает тело под ней.  Скелет — «game_engine» (53 кости); в Godot он приводится к общему
виду (см. tools/make_bonemaps.gd), поэтому всем людям подходят одни и те же анимации.

Результат: assets/models/people/<имя>/<имя>.gltf, .bin и текстуры (уменьшенные).
"""
import json
import os
import shutil
import sys

import bpy
from mathutils import Matrix, Quaternion, Vector
from PIL import Image, ImageOps

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ASSETS = os.path.expanduser('~/.cache/dd2/mh_assets')
MPFB_SRC = os.path.expanduser('~/.cache/dd2/mpfb2/src/mpfb')
OUT = os.path.join(ROOT, 'assets', 'models', 'people')

# gender: 0 — женщина, 1 — мужчина; age: 0,5 — 25 лет, 0,75 — около 55, 1 — глубокий старик
PEOPLE = {
    # герой: куртка, джинсы, ботинки
    'hero': dict(gender=1.0, age=0.52, muscle=0.62, weight=0.5, height=0.55, race='caucasian',
                 skin='young_caucasian_male', hair='short04', brows='eyebrow001', eyes='brown',
                 clothes=['male_casualsuit05', 'shoes03']),
    # прохожие
    'suit': dict(gender=1.0, age=0.72, muscle=0.45, weight=0.62, height=0.5, race='caucasian',
                 skin='middleage_caucasian_male', hair='short01', brows='eyebrow004', eyes='grey', hair_tint=(0.75, 0.72, 0.7),
                 clothes=['male_elegantsuit01', 'shoes04']),
    'student': dict(gender=0.0, age=0.48, muscle=0.4, weight=0.42, height=0.5, race='caucasian',
                    skin='young_caucasian_female', hair='ponytail01', brows='eyebrow006', eyes='blue',
                    clothes=['female_casualsuit01', 'shoes05'],
                    # эмблема MakeHuman на футболке закрывается тканью со спины; сама футболка перекрашена
                    patch=[((0.20, 0.13, 0.38, 0.35), (0.69, 0.13, 0.87, 0.35))], tint=[((0.0, 0.0, 1.0, 0.42), (0.86, 0.82, 0.76)),
                                                                                         ((0.70, 0.55, 1.0, 0.86), (0.86, 0.82, 0.76))]),
    'denim': dict(gender=1.0, age=0.5, muscle=0.6, weight=0.48, height=0.58, race='african',
                  skin='young_african_male', hair='afro01', brows='eyebrow002', eyes='brown',
                  clothes=['male_casualsuit01', 'shoes01']),
    'office': dict(gender=0.0, age=0.66, muscle=0.4, weight=0.5, height=0.45, race='asian',
                   skin='middleage_asian_female', hair='bob01', brows='eyebrow008', eyes='brown',
                   clothes=['female_elegantsuit01', 'shoes02']),
    'worker': dict(gender=1.0, age=0.82, muscle=0.5, weight=0.6, height=0.45, race='caucasian',
                   skin='old_caucasian_male', hair='short02', brows='eyebrow003', eyes='lightblue', hair_tint=(0.82, 0.82, 0.84), hair_grey=0.85,
                   clothes=['male_worksuit01', 'shoes02']),
}


def enable_mpfb():
    ext = bpy.utils.user_resource('EXTENSIONS', path='user_default', create=True)
    dst = os.path.join(ext, 'mpfb')
    if not os.path.isdir(dst):
        shutil.copytree(MPFB_SRC, dst)
    bpy.ops.preferences.addon_enable(module='bl_ext.user_default.mpfb')
    from bl_ext.user_default.mpfb.services.locationservice import LocationService
    data = LocationService.get_user_data()
    for name in os.listdir(ASSETS):
        link = os.path.join(data, name)
        if not os.path.lexists(link):
            os.symlink(os.path.join(ASSETS, name), link)


def reference_directions():
    """Куда смотрят кости рук и ног в исходной позе набора анимаций (в осях Blender, левая сторона).

    Анимации переносятся на человека верно, только если его исходная поза — та же, что у набора.  Поэтому
    перед экспортом руки и ноги человека ставятся так же, как у манекена набора."""
    d = json.load(open(os.path.join(ROOT, 'assets', 'models', 'human', 'ual.gltf'), encoding='utf-8'))
    nodes = d['nodes']
    parent = {}
    for i, n in enumerate(nodes):
        for c in n.get('children', []):
            parent[c] = i

    def world(i):
        n = nodes[i]
        m = Matrix.LocRotScale(Vector(n.get('translation', (0, 0, 0))),
                               Quaternion((n['rotation'][3], n['rotation'][0], n['rotation'][1], n['rotation'][2])) if 'rotation' in n else Quaternion(),
                               Vector(n.get('scale', (1, 1, 1))))
        return world(parent[i]) @ m if i in parent else m

    pos = {n['name']: world(i).translation for i, n in enumerate(nodes) if n.get('name', '').startswith('DEF-')}
    out = {}
    for key, a, b in (('shoulder', 'shoulder', 'upper_arm'), ('upper_arm', 'upper_arm', 'forearm'), ('forearm', 'forearm', 'hand'),
                      ('hand', 'hand', 'f_middle.01'), ('thigh', 'thigh', 'shin'), ('shin', 'shin', 'foot'), ('foot', 'foot', 'toe')):
        v = (pos['DEF-%s.L' % b] - pos['DEF-%s.L' % a]).normalized()
        out[key] = Vector((v.x, -v.z, v.y))             # glTF (Y вверх) -> Blender (Z вверх)
    return out


def build(name, spec):
    from bl_ext.user_default.mpfb.services.humanservice import HumanService
    from bl_ext.user_default.mpfb.services.targetservice import TargetService
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.preferences.addon_enable(module='bl_ext.user_default.mpfb')
    macro = TargetService.get_default_macro_info_dict()
    for k in ('gender', 'age', 'muscle', 'weight', 'height', 'proportions', 'cupsize', 'firmness'):
        if k in spec:
            macro[k] = spec[k]
    macro['race'] = {r: (1.0 if r == spec['race'] else 0.0) for r in ('asian', 'caucasian', 'african')}
    # detailed_helpers=True обязательно: по «кубикам суставов» скелет подгоняется под фигуру.  Без них кости
    # встают по усреднённому человеку, мимо суставов, и руки при движении вытягиваются
    base = HumanService.create_human(mask_helpers=True, detailed_helpers=True, extra_vertex_groups=True,
                                     feet_on_ground=True, scale=0.1, macro_detail_dict=macro)
    rig = HumanService.add_builtin_rig(base, 'game_engine', import_weights=True)

    def add(path, kind):
        full = os.path.join(ASSETS, path)
        if not os.path.exists(full):
            print('  НЕТ ФАЙЛА', path)
            return None
        return HumanService.add_mhclo_asset(full, base, asset_type=kind, subdiv_levels=0, material_type='MAKESKIN')

    add('eyes/low-poly/low-poly.mhclo', 'Eyes')
    add('eyebrows/%s/%s.mhclo' % (spec['brows'], spec['brows']), 'Eyebrows')
    add('eyelashes/eyelashes01/eyelashes01.mhclo', 'Eyelashes')
    if spec.get('hair'):
        add('hair/%s/%s.mhclo' % (spec['hair'], spec['hair']), 'Hair')
    for c in spec['clothes']:
        add('clothes/%s/%s.mhclo' % (c, c), 'Clothes')
    HumanService.set_character_skin(os.path.join(ASSETS, 'skins/%s/%s.mhmat' % (spec['skin'], spec['skin'])), base,
                                    skin_type='GAMEENGINE', material_instances=False)
    TargetService.bake_targets(base)
    # Исходная поза MakeHuman — руки опущены под сорок градусов.  Анимации рассчитаны на позу «Т»
    # (руки в стороны), поэтому человек ставится в неё, и она становится исходной
    ref = reference_directions()
    chain = [('clavicle', 'upperarm', 'shoulder'), ('upperarm', 'lowerarm', 'upper_arm'), ('lowerarm', 'hand', 'forearm'),
             ('hand', 'middle_01', 'hand'), ('thigh', 'calf', 'thigh'), ('calf', 'foot', 'shin'), ('foot', 'ball', 'foot')]
    for side, sign in (('l', 1.0), ('r', -1.0)):
        for bone, child, key in chain:
            pb = rig.pose.bones['%s_%s' % (bone, side)]
            ch = rig.pose.bones['%s_%s' % (child, side)]
            d = (ch.head - pb.head).normalized()
            t = ref[key].copy()
            t.x *= sign
            q = d.rotation_difference(t)
            h = pb.head.copy()
            pb.matrix = Matrix.Translation(h) @ q.to_matrix().to_4x4() @ Matrix.Translation(-h) @ pb.matrix
            bpy.context.view_layer.update()
    bpy.context.view_layer.update()
    meshes = [o for o in bpy.data.objects if o.type == 'MESH']
    for o in meshes:
        bpy.ops.object.select_all(action='DESELECT')
        o.select_set(True)
        bpy.context.view_layer.objects.active = o
        for m in list(o.modifiers):
            if m.type == 'ARMATURE' and m.object == rig:
                bpy.ops.object.modifier_apply(modifier=m.name)
    bpy.ops.object.select_all(action='DESELECT')
    rig.select_set(True)
    bpy.context.view_layer.objects.active = rig
    bpy.ops.object.mode_set(mode='POSE')
    bpy.ops.pose.armature_apply(selected=False)
    bpy.ops.object.mode_set(mode='OBJECT')
    for o in meshes:
        m = o.modifiers.new('Armature', 'ARMATURE')
        m.object = rig
        bpy.ops.object.select_all(action='DESELECT')
        o.select_set(True)
        bpy.context.view_layer.objects.active = o
        bpy.ops.object.modifier_move_to_index(modifier=m.name, index=0)
    rig.name = 'Rig'
    rig.data.name = 'Rig'
    kinds = {}
    for o in [o for o in bpy.data.objects if o.type == 'MESH']:     # список заранее: имена меняются по ходу
        short = o.name.split('.', 1)[1] if '.' in o.name else 'body'
        kind = 'body'
        if short.startswith('low-poly'):
            kind = 'eyes'
        elif short.startswith('eyebrow'):
            kind = 'brows'
        elif short.startswith('eyelashes'):
            kind = 'lashes'
        elif spec.get('hair') and short.startswith(spec['hair']):
            kind = 'hair'
        elif short != 'body':
            kind = 'shoes' if short.startswith('shoes') else 'clothes'
        o.name = kind if kind not in kinds else '%s%d' % (kind, kinds[kind] + 1)
        kinds[kind] = kinds.get(kind, 0) + 1
        for s in o.material_slots:
            if s.material:
                s.material.name = o.name
    out = os.path.join(OUT, name)
    if os.path.isdir(out):
        for f in os.listdir(out):
            if not f.endswith('.import'):
                os.remove(os.path.join(out, f))
    os.makedirs(out, exist_ok=True)
    bpy.ops.object.select_all(action='SELECT')
    path = os.path.join(out, name + '.gltf')
    bpy.ops.export_scene.gltf(filepath=path, export_format='GLTF_SEPARATE', use_selection=True, export_apply=True,
                              export_yup=True, export_animations=False, export_cameras=False, export_lights=False,
                              export_image_format='AUTO', export_texture_dir='')
    finish(name, path, spec)


def rect(im, r):
    w, h = im.size
    return (int(r[0] * w), int(r[1] * h), int(r[2] * w), int(r[3] * h))


def finish(name, path, spec):
    """Материалы и текстуры после экспорта: Blender отдаёт всё «прозрачным» и с картинками 2–4 тысячи точек."""
    out = os.path.dirname(path)
    d = json.load(open(path, encoding='utf-8'))
    alpha = {'hair': ('MASK', 0.35), 'brows': ('MASK', 0.25), 'lashes': ('MASK', 0.25)}
    sizes = {'body': 1024, 'clothes': 1024, 'shoes': 512, 'hair': 512, 'eyes': 128, 'brows': 256, 'lashes': 256}
    use = {}                                        # номер картинки -> (вид материала, это карта нормалей)
    for m in d['materials']:
        kind = m['name'].rstrip('0123456789')
        if kind in alpha:
            m['alphaMode'], m['alphaCutoff'] = alpha[kind]
            m['doubleSided'] = True
        else:
            m.pop('alphaMode', None)
            m['doubleSided'] = kind == 'clothes'
        pbr = m.setdefault('pbrMetallicRoughness', {})
        pbr['metallicFactor'] = 0.0
        pbr['roughnessFactor'] = {'body': 0.55, 'eyes': 0.12, 'shoes': 0.5, 'hair': 0.6}.get(kind, 0.8)
        m.pop('occlusionTexture', None)
        m.pop('extensions', None)
        if 'baseColorTexture' in pbr:
            use[d['textures'][pbr['baseColorTexture']['index']]['source']] = (kind, False)
        if 'normalTexture' in m:
            if kind in ('brows', 'lashes', 'hair'):
                m.pop('normalTexture')
            else:
                use[d['textures'][m['normalTexture']['index']]['source']] = (kind, True)
    total = 0
    for i, img in enumerate(d['images']):
        src = os.path.join(out, img['uri'])
        if i not in use:
            os.remove(src)
            img['uri'] = ''
            continue
        kind, normal = use[i]
        im = Image.open(src)
        size = sizes.get(kind, 512)
        keep_alpha = kind in alpha and not normal
        if kind == 'eyes' and spec.get('eyes', 'brown') != 'brown':
            im = Image.open(os.path.join(ASSETS, 'eyes', 'materials', spec['eyes'] + '_eye.png'))
        im = im.convert('RGBA' if keep_alpha else 'RGB')
        if kind == 'clothes' and not normal:
            for src_r, dst_r in spec.get('patch', ()):
                piece = im.crop(rect(im, src_r))
                box = rect(im, dst_r)
                im.paste(piece.resize((box[2] - box[0], box[3] - box[1])), box[:2])
            for r, color in spec.get('tint', ()):
                box = rect(im, r)
                grey = ImageOps.autocontrast(im.crop(box).convert('L'), cutoff=1)
                tinted = Image.merge('RGB', [grey.point(lambda v, c=c: int(min(255, (0.25 + 0.75 * v / 255.0) * c * 255))) for c in color])
                im.paste(tinted, box[:2])
        if kind == 'hair' and (spec.get('hair_tint') or spec.get('hair_grey')):
            rgb = im.convert('RGB')
            if spec.get('hair_grey'):
                rgb = Image.blend(rgb, ImageOps.autocontrast(rgb.convert('L')).convert('RGB'), spec['hair_grey'])
            t = spec.get('hair_tint', (1, 1, 1))
            rgb = Image.merge('RGB', [ch.point(lambda v, c=c: int(min(255, v * c * 1.6 if spec.get('hair_grey') else v * c))) for ch, c in zip(rgb.split(), t)])
            a_ = im.getchannel('A') if im.mode == 'RGBA' else None
            im = rgb
            if a_ is not None:
                im.putalpha(a_)
        if im.size[0] > size:
            im = im.resize((size, size), Image.LANCZOS)
        new = '%s_%s%s.%s' % (name, kind, '_nor' if normal else '', 'png' if keep_alpha else 'jpg')
        if os.path.exists(os.path.join(out, new)) and new != img['uri']:
            new = '%s_%s%d%s.%s' % (name, kind, i, '_nor' if normal else '', 'png' if keep_alpha else 'jpg')
        os.remove(src)
        if keep_alpha:
            im.save(os.path.join(out, new), optimize=True)
        else:
            im.save(os.path.join(out, new), quality=90 if normal else 88)
        img['uri'] = new
        img['mimeType'] = 'image/png' if keep_alpha else 'image/jpeg'
        img.pop('name', None)
        total += os.path.getsize(os.path.join(out, new))
    # картинки, которые никто не использует, из описания убираются (номера остальных сдвигаются)
    keep = [i for i, img in enumerate(d['images']) if img['uri']]
    remap = {old: new for new, old in enumerate(keep)}
    d['images'] = [d['images'][i] for i in keep]
    d['textures'] = [t for t in d['textures'] if t['source'] in remap]
    tex_remap = {}
    k = 0
    old_textures = json.load(open(path, encoding='utf-8'))['textures']
    for i, t in enumerate(old_textures):
        if t['source'] in remap:
            tex_remap[i] = k
            k += 1
    for t in d['textures']:
        t['source'] = remap[t['source']]
    for m in d['materials']:
        pbr = m.get('pbrMetallicRoughness', {})
        if 'baseColorTexture' in pbr:
            pbr['baseColorTexture']['index'] = tex_remap[pbr['baseColorTexture']['index']]
        if 'normalTexture' in m:
            m['normalTexture']['index'] = tex_remap[m['normalTexture']['index']]
    json.dump(d, open(path, 'w', encoding='utf-8'), separators=(',', ':'))
    tris = 0
    for mesh in d['meshes']:
        for p in mesh['primitives']:
            tris += d['accessors'][p['indices']]['count'] // 3
    size = sum(os.path.getsize(os.path.join(out, f)) for f in os.listdir(out) if not f.endswith('.import'))
    print('%-10s %6d треугольников, %d материалов, %.2f МБ' % (name, tris, len(d['materials']), size / 1048576.0))


if __name__ == '__main__':
    enable_mpfb()
    names = [a for a in sys.argv[1:] if a in PEOPLE] or list(PEOPLE)
    for n in names:
        build(n, PEOPLE[n])
