"""Замена передвижения на Mixamo-захватку (FBX/GLB с mixamorig-скелетом).

Файлы кладутся в ~/.cache/dd2/mixamo/ (имена в MIXCLIPS). Запуск:
    python tools/make_mixamo.py            # все клипы, экспорт в ual.gltf
    python tools/make_mixamo.py Walk_Loop  # один клип
    OUT=/tmp/mix/test.glb python ...       # экспорт в другой файл (проба)

Ретаргет тот же, что в make_mocap.py (offset-solve): суставы встают в захваченные
позиции, скелет Mixamo (T-покой, рост ~170 см) маппится на манекен напрямую.
"""
import bpy
import os
import sys
import math
import importlib.util

HERE = os.path.dirname(os.path.abspath(__file__))
_spec = importlib.util.spec_from_file_location('mm', os.path.join(HERE, 'make_mocap.py'))
mm = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(mm)
from mathutils import Quaternion  # noqa: E402

MIXDIR = os.path.expanduser('~/.cache/dd2/mixamo')
P = 'mixamorig:'

# сустав mixamo -> кость манекена (имена костей после снятия префикса)
MAP_M = {
    'Hips': 'DEF-hips', 'Spine': 'DEF-spine.001', 'Spine1': 'DEF-spine.002',
    'Spine2': 'DEF-spine.003', 'Neck': 'DEF-neck', 'Head': 'DEF-head',
    'LeftShoulder': 'DEF-shoulder.L', 'LeftArm': 'DEF-upper_arm.L',
    'LeftForeArm': 'DEF-forearm.L', 'LeftHand': 'DEF-hand.L',
    'LeftHandThumb1': 'DEF-thumb.01.L',
    'LeftHandIndex1': 'DEF-f_index.01.L', 'LeftHandIndex2': 'DEF-f_index.02.L',
    'RightShoulder': 'DEF-shoulder.R', 'RightArm': 'DEF-upper_arm.R',
    'RightForeArm': 'DEF-forearm.R', 'RightHand': 'DEF-hand.R',
    'RightHandThumb1': 'DEF-thumb.01.R',
    'RightHandIndex1': 'DEF-f_index.01.R', 'RightHandIndex2': 'DEF-f_index.02.R',
    'LeftUpLeg': 'DEF-thigh.L', 'LeftLeg': 'DEF-shin.L',
    'LeftFoot': 'DEF-foot.L', 'LeftToeBase': 'DEF-toe.L',
    'RightUpLeg': 'DEF-thigh.R', 'RightLeg': 'DEF-shin.R',
    'RightFoot': 'DEF-foot.R', 'RightToeBase': 'DEF-toe.R',
}
CHILD_M = {
    'Spine': 'Spine1', 'Spine1': 'Spine2', 'Spine2': 'Neck', 'Neck': 'Head',
    'LeftShoulder': 'LeftArm', 'LeftArm': 'LeftForeArm', 'LeftForeArm': 'LeftHand',
    'LeftUpLeg': 'LeftLeg', 'LeftLeg': 'LeftFoot', 'LeftFoot': 'LeftToeBase',
    'RightShoulder': 'RightArm', 'RightArm': 'RightForeArm', 'RightForeArm': 'RightHand',
    'RightUpLeg': 'RightLeg', 'RightLeg': 'RightFoot', 'RightFoot': 'RightToeBase',
}
LEAF_M = ('Head', 'LeftToeBase', 'RightToeBase',
          'LeftHandIndex1', 'RightHandIndex1', 'LeftHandThumb1', 'RightHandThumb1')
LOOK_M = {'LeftHand': 'LeftHandIndex1', 'RightHand': 'RightHandIndex1'}

# клипы: файл в MIXDIR, действие (для glb) или первое действие fbx,
# fps источника, окно (full — весь клип), key_every
# full: Mixamo-циклы бесшовные целиком (окно = весь клип; дрейф снимается treadmill)
MIXCLIPS = {
    'Walk_Loop': dict(file='Xbot.glb', action='walk', key_every=2, full=True),
    'Jog_Fwd_Loop': dict(file='Xbot.glb', action='run', key_every=2, full=True),
    'Sprint_Loop': dict(file='Xbot.glb', action='run', key_every=2, full=True),
    'Jump': dict(file='jump_run_fix.glb', action='Armature|mixamo.com|Layer0.001', key_every=2, full=True),
}


def load_src(path):
    """Импорт FBX/GLB с mixamo-скелетом; вернуть арматуру."""
    print('импорт:', path)
    if path.lower().endswith('.fbx'):
        bpy.ops.import_scene.fbx(filepath=path)
    else:
        bpy.ops.import_scene.gltf(filepath=path)
    arm = [o for o in bpy.context.scene.objects if o.type == 'ARMATURE' and o.name != 'Rig'][-1]
    for pb in arm.pose.bones:          # 'mixamorig:Hips' -> 'Hips' (карты без префикса)
        if pb.bone.name.startswith(P):
            pb.bone.name = pb.bone.name[len(P):]
    return arm


def set_action(arm, name):
    """Глушим NLA источника и ставим нужное действие — иначе смешаются все клипы."""
    for tr in arm.animation_data.nla_tracks:
        tr.mute = True
    act = bpy.data.actions.get(name)
    if act is None:
        for a in bpy.data.actions:
            if a.name.startswith(name):
                act = a
                break
    assert act is not None, 'нет действия %s' % name
    arm.animation_data.action = act
    if len(act.slots):
        arm.animation_data.action_slot = act.slots[0]
    return act


def main():
    names = [a for a in sys.argv[1:] if not a.startswith('-') and a in MIXCLIPS] or list(MIXCLIPS)
    rig = mm.load_scene()
    mm.remove_replaced(rig)
    made = {}
    src_cache = {}
    for name in names:
        spec = dict(MIXCLIPS[name])
        path = os.path.join(MIXDIR, spec['file'])
        if not os.path.exists(path):
            print('нет файла: %s' % path)
            continue
        print('%s — %s' % (name, spec['file']))
        if path not in src_cache:
            src_cache[path] = load_src(path)
        arm = src_cache[path]
        if 'action' in spec:
            set_action(arm, spec['action'])
        else:
            for tr in arm.animation_data.nla_tracks:   # fbx: одно действие, глушим NLA
                tr.mute = True
        # подмена карт и fps источника
        mm.MAP = MAP_M
        mm.CHILD = CHILD_M
        mm.LEAF = LEAF_M
        mm.LOOK = LOOK_M
        mm.BVH_FPS = mm.TARGET_FPS      # импортёр пересчитал секундную анимацию в кадры по fps сцены
        mm.FPS_RATIO = 1.0
        made[name] = mm.retarget(rig, arm, name, spec)
    # убрать источники целиком (арматура + скинутый меш), чтобы не попали в экспорт
    for path, arm in src_cache.items():
        meshes = [c for c in arm.children if c.type == 'MESH']
        bpy.data.objects.remove(arm, do_unlink=True)
        for m in meshes:
            bpy.data.objects.remove(m, do_unlink=True)
    bpy.ops.outliner.orphans_purge(do_local_ids=True, do_linked_ids=True, do_recursive=True)
    out = os.environ.get('OUT', mm.GLTF)
    bpy.ops.export_scene.gltf(filepath=out, export_format='GLTF_SEPARATE' if out.endswith('.gltf') else 'GLB',
                              export_animation_mode='NLA_TRACKS', export_animations=True,
                              export_apply=False, export_texcoords=False, export_normals=True,
                              export_tangents=False, export_cameras=False, export_lights=False,
                              export_skins=True)
    print('экспорт: %s' % out)
    for k, (s, v) in made.items():
        print('%s: %.2f с, %.2f м/с' % (k, s, v))


if __name__ == '__main__':
    main()
