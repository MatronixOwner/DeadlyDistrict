#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Анимации передвижения из реального мокапа (CMU, public domain) на скелет манекена.

    python tools/make_mocap.py [имя_клипа ...]

Берёт BVH-записи из ~/.cache/dd2/mocap (ходьба, бег, прыжок; адреса в CREDITS.md),
переносит их на скелет манекена (assets/models/human/ual.gltf, кости DEF-*). Способ:
поворот кости мокапа относительно её позы покоя пересчитывается в систему кости
манекена и прикладывается к её покою, поэтому пропорции и оси манекена сохраняются.
Клипы шага и бега вырезаются на целое число шагов (автокорреляция) и «садятся на
беговую дорожку»: дрейф бёдер убирается, поза начала и конца совпадает. Все прежние
клипы библиотеки сохраняются; результат — обновлённые ual.gltf и ual.bin.
"""
import math
import os
import sys

import bpy
import numpy as np
from mathutils import Matrix, Quaternion, Vector

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
GLTF = os.path.join(ROOT, 'assets', 'models', 'human', 'ual.gltf')
MOCAP = os.path.expanduser('~/.cache/dd2/mocap')

# сустав мокапа -> кость манекена
MAP = {
    'Hips': 'DEF-hips', 'LowerBack': 'DEF-spine.001', 'Spine': 'DEF-spine.002', 'Spine1': 'DEF-spine.003',
    'Neck': 'DEF-neck', 'Head': 'DEF-head',
    'LeftShoulder': 'DEF-shoulder.L', 'LeftArm': 'DEF-upper_arm.L', 'LeftForeArm': 'DEF-forearm.L',
    'LeftHand': 'DEF-hand.L', 'LThumb': 'DEF-thumb.01.L', 'LeftFingerBase': 'DEF-f_index.01.L',
    'LeftHandIndex1': 'DEF-f_index.02.L',
    'RightShoulder': 'DEF-shoulder.R', 'RightArm': 'DEF-upper_arm.R', 'RightForeArm': 'DEF-forearm.R',
    'RightHand': 'DEF-hand.R', 'RThumb': 'DEF-thumb.01.R', 'RightFingerBase': 'DEF-f_index.01.R',
    'RightHandIndex1': 'DEF-f_index.02.R',
    'LeftUpLeg': 'DEF-thigh.L', 'LeftLeg': 'DEF-shin.L', 'LeftFoot': 'DEF-foot.L', 'LeftToeBase': 'DEF-toe.L',
    'RightUpLeg': 'DEF-thigh.R', 'RightLeg': 'DEF-shin.R', 'RightFoot': 'DEF-foot.R', 'RightToeBase': 'DEF-toe.R',
}
# сустав мокапа -> следующий сустав (куда смотрит кость): только структурные связи;
# у остальных костей (голова, кисти, пальцы, носок) ориентация берётся из мокапа напрямую
CHILD = {
    'LowerBack': 'Spine', 'Spine': 'Spine1', 'Spine1': 'Neck', 'Neck': 'Head',
    'LeftShoulder': 'LeftArm', 'LeftArm': 'LeftForeArm', 'LeftForeArm': 'LeftHand',
    'LeftUpLeg': 'LeftLeg', 'LeftLeg': 'LeftFoot', 'LeftFoot': 'LeftToeBase',
    'RightShoulder': 'RightArm', 'RightArm': 'RightForeArm', 'RightForeArm': 'RightHand',
    'RightUpLeg': 'RightLeg', 'RightLeg': 'RightFoot', 'RightFoot': 'RightToeBase',
}
LEAF = ('Spine1', 'Head', 'LThumb', 'LeftFingerBase', 'LeftHandIndex1', 'LeftToeBase',
        'RThumb', 'RightFingerBase', 'RightHandIndex1', 'RightToeBase')
# кисти в BVH нулевой длины — наводим их на запястье->основание пальцев
LOOK = {'LeftHand': 'LeftFingerBase', 'RightHand': 'RightFingerBase'}

# кости-пальцы манекена, повторяющие указательный (в мокапе отдельной записи на них нет)
FOLLOW = {}
for s in ('L', 'R'):
    FOLLOW['DEF-f_index.03.%s' % s] = 'DEF-f_index.02.%s' % s
    for f in ('middle', 'pinky', 'ring'):
        for n in ('01', '02', '03'):
            FOLLOW['DEF-f_%s.%s.%s' % (f, n, s)] = 'DEF-f_index.%s.%s' % (n, s)

# клипы: имя в gltf (суффикс _Loop Godot превращает в зацикливание), файл мокапа, окно
CLIPS = {
    'Walk_Loop': dict(bvh='35_01.bvh', title='ровная ходьба', seconds=(1.8, 3.4)),
    'Jog_Fwd_Loop': dict(bvh='02_03.bvh', title='бег трусцой', seconds=(1.3, 2.4)),
    'Sprint_Loop': dict(bvh='16_56.bvh', title='спринт', seconds=(1.1, 2.0)),
    'Jump': dict(bvh='49_04.bvh', title='прыжок с разбега', air=True),
}

BVH_FPS = 120.0        # fps источника захвата
TARGET_FPS = 120.0     # fps манекена и экспорта
FPS_RATIO = 1.0        # TARGET_FPS / BVH_FPS, кадры ключей растягиваются под него
KEY_EVERY = 2          # ключи каждый N-й кадр источника (для 120 к/с итог 60 к/с)


def quat_between(v0, v1):
    """Короткий поворот, переводящий вектор v0 в v1."""
    v0 = v0.normalized()
    v1 = v1.normalized()
    d = max(-1.0, min(1.0, v0.dot(v1)))
    if d > 1.0 - 1e-7:
        return Quaternion((1.0, 0.0, 0.0), 0.0)
    if d < -1.0 + 1e-7:
        perp = Vector((1.0, 0.0, 0.0)).cross(v1)
        if perp.length < 1e-6:
            perp = Vector((0.0, 1.0, 0.0)).cross(v1)
        return Quaternion(perp.normalized(), math.pi)
    c = v0.cross(v1)
    return Quaternion(c.normalized(), math.acos(d))


def load_scene():
    """Манекен в чистой сцене."""
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.scene.render.fps = int(TARGET_FPS)   # кадры ключей растянуты под TARGET_FPS / fps источника
    bpy.ops.import_scene.gltf(filepath=GLTF)
    return [o for o in bpy.context.scene.objects if o.type == 'ARMATURE'][0]


def load_bvh(path):
    bpy.ops.import_anim.bvh(filepath=path)
    return [o for o in bpy.context.scene.objects
            if o.type == 'ARMATURE' and o.name != 'Rig'][-1]


def sample(bvh, frames):
    """Мировые повороты и положения суставов BVH по кадрам."""
    sc = bpy.context.scene
    rot, head, tail = {}, {}, {}
    joints = [b.name for b in bvh.pose.bones]
    mw = bvh.matrix_world
    for f in frames:
        sc.frame_set(f)
        bpy.context.view_layer.update()
        for j in joints:
            pb = bvh.pose.bones[j]
            m = mw @ pb.matrix
            rot.setdefault(j, []).append(m.to_quaternion())
            head.setdefault(j, []).append(mw @ pb.head)
            tail.setdefault(j, []).append(mw @ pb.tail)
    return rot, head, tail


def autocorr_period(sig, lo_f, hi_f):
    """Период сигнала в кадрах в диапазоне [lo_f, hi_f]."""
    x = np.asarray(sig, dtype=float)
    if np.std(x) < 1e-6:
        return None
    x = x - x.mean()
    n = len(x)
    best, best_v = None, -1e18
    for lag in range(int(lo_f), min(n - 2, int(hi_f)) + 1):
        v = float(np.dot(x[:n - lag], x[lag:]))
        if v > best_v:
            best_v, best = v, lag
    return best


def pose_dist(rot, f1, f2):
    """Различие поз двух кадров по ключевым костям (рад)."""
    d = 0.0
    for j in ('Hips', 'LeftUpLeg', 'RightUpLeg', 'LeftArm', 'RightArm', 'LeftLeg', 'RightLeg'):
        d += abs(rot[j][f1].rotation_difference(rot[j][f2]).angle)
    return d


def cut_loop(rot, head, tail, n, seconds, lo=0.30):
    """Окно [a, b): целое число шагов, позы концов совпадают."""
    motion = (head['Hips'][n - 1] - head['Hips'][0])
    motion.z = 0.0
    if motion.length < 1e-6:
        motion = Vector((0.0, -1.0, 0.0))
    motion.normalize()
    sig = [(tail['LeftUpLeg'][i] - head['LeftUpLeg'][i]).dot(motion) for i in range(n)]
    p = autocorr_period(sig, lo * BVH_FPS, min(1.45 * BVH_FPS, n // 2)) or int(1.0 * BVH_FPS)
    want = (seconds[0] + seconds[1]) / 2.0
    cycles = max(2, min(4, int(round(want * BVH_FPS / p))))
    span = int(round(cycles * p))
    while span > n - 4 and cycles > 2:
        cycles -= 1
        span = int(round(cycles * p))
    span = min(span, n - 4)
    best, best_v = 1, 1e18
    for f0 in range(1, n - span):
        v = pose_dist(rot, f0, f0 + span)
        if v < best_v:
            best_v, best = v, f0
    print('  шаг %.2f с (%d кадров), %d цикла, окно %d..%d, расхождение %.3f рад' % (p / BVH_FPS, p, cycles, best, best + span, best_v))
    return best, best + span


def cut_air(head, n):
    """Окно полёта прыжка: бёдра заметно выше обычного."""
    ys = np.array([h.z for h in head['Hips']])
    base = float(np.percentile(ys, 20))
    top = float(ys.max())
    above = [i for i in range(n) if ys[i] > base + (top - base) * 0.45]
    a = max(0, above[0] - 9)
    b = min(n - 1, above[-1] + 12)
    print('  полёт: кадры %d..%d' % (a, b))
    return a, b


def apply_bases(rig, basis, hips, hips_loc):
    """Применить локальные базисы к позе (для самопроверки)."""
    for name_, bb in basis.items():
        pb = rig.pose.bones[name_]
        if name_ == 'DEF-hips':
            pb.matrix_basis = Matrix.LocRotScale(hips_loc, bb, None)
        else:
            pb.matrix_basis = Matrix.LocRotScale(None, bb, None)


def retarget(rig, bvh, out_name, spec):
    """Запечь один клип мокапа на манекен. Возвращает (секунды, м_с)."""
    n = int(bvh.animation_data.action.frame_range[1])
    frames = list(range(1, n + 1))
    rot, head, tail = sample(bvh, frames)

    # масштаб: высота бёдер манекена против мокапа в стойке
    rest_z = float(np.median([head['Hips'][i].z for i in range(min(30, n))]))
    rig_hips = rig.pose.bones['DEF-hips']
    rig_rest_h = rig_hips.bone.matrix_local.translation.z
    scale = rig_rest_h / rest_z
    print('  масштаб %.4f (мокап %.1f ед, манекен %.2f м)' % (scale, rest_z, rig_rest_h))

    # доворот, чтобы движение шло вдоль -Y (куда смотрит манекен).
    # In Place-клипы (Mixamo): бёдра стоят, mv — шум и даёт ложный поворот на 90°;
    # тогда направление берём по маховой ноге — стопа в воздухе летит вперёд.
    if spec.get('full'):
        a, b = 1, n - 1    # сэмпл индексируется до n-1; у Mixamo последний кадр == первому
    else:
        a, b = (cut_air(head, n) if spec.get('air') else cut_loop(rot, head, tail, n, spec['seconds'], lo=spec.get('period_lo', 0.30)))
    mv = head['Hips'][b] - head['Hips'][a]
    mv.z = 0.0
    if mv.length < scale * 0.5:
        best = Vector((0.0, 0.0, 0.0))
        for foot in ('LeftFoot', 'RightFoot'):
            zlist = [head[foot][i].z for i in range(a, b + 1)]
            if max(zlist) - min(zlist) < 1e-6:
                continue
            th = min(zlist) + 0.5 * (max(zlist) - min(zlist))
            air = [i for i in range(a, b + 1) if head[foot][i].z > th]
            if len(air) > 2:
                d = head[foot][air[-1]] - head[foot][air[0]]
                d.z = 0.0
                if d.length > best.length:
                    best = d
        if best.length > 1e-6:
            mv = best
            print('  In Place: направление по маховой ноге')
    yaw = math.atan2(mv.x, -mv.y)
    ryaw = Quaternion((0.0, 0.0, 1.0), -yaw)
    print('  доворот %.1f°' % math.degrees(yaw))

    idx = list(range(a, b + 1, spec.get('key_every', KEY_EVERY)))
    if idx[-1] != b:
        idx.append(b)
    secs = (b - a) / BVH_FPS

    xs = np.array([head['Hips'][i].x for i in range(a, b + 1)], dtype=float)
    ys_ = np.array([head['Hips'][i].y for i in range(a, b + 1)], dtype=float)
    t = np.arange(b - a + 1, dtype=float)
    vx = float(np.polyfit(t, xs, 1)[0])
    vy = float(np.polyfit(t, ys_, 1)[0])
    speed = math.hypot(vx, vy) * BVH_FPS * scale
    if speed < 0.3:
        # In Place: бёдра стоят; скорость тела = скорость стопы в опоре (знаконезависимо —
        # захват может разворачиваться на месте, тогда ось «вперёд» фиксированная врёт)
        for foot in ('LeftFoot', 'RightFoot'):
            zs = [head[foot][i].z for i in range(a, b + 1)]
            th = min(zs) + 0.30 * (max(zs) - min(zs))
            stance = [i for i in range(a, b) if head[foot][i].z < th]
            if len(stance) > 4:
                vv = []
                for j in stance[:-1]:
                    d = head[foot][j + 1] - head[foot][j]
                    d.z = 0.0
                    vv.append(d.length * BVH_FPS * scale)
                vv.sort()
                med = vv[len(vv) // 2]
                if os.environ.get('MOCAP_SPEED_DBG'):
                    print('    [spd] %s: stance %d, медиана %.2f, макс %.2f' % (foot, len(stance), med, vv[-1]))
                speed = max(speed, med)
    print('  скорость захвата %.2f м/с, длина %.2f с, ключей %d' % (speed, secs, len(idx)))

    # мировой покой обеих сторон (объекты identity, но на всякий случай через matrix_world)
    ow = rig.matrix_world
    bw = bvh.matrix_world
    rest = {}
    for j, dname in MAP.items():
        pb = bvh.pose.bones.get(j)
        db = rig.pose.bones.get(dname)
        if pb is None or db is None:
            print('  нет пары %s -> %s' % (j, dname))
            continue
        Rj = bw @ pb.bone.matrix_local
        Rd = ow @ db.bone.matrix_local
        d0m = (Rj.to_3x3() @ ((pb.bone.tail_local - pb.bone.head_local))).normalized()
        d0d = (Rd.to_3x3() @ ((db.bone.tail_local - db.bone.head_local))).normalized()
        zero = (pb.bone.tail_local - pb.bone.head_local).length < 1e-6
        rest[j] = dict(qs=Rj.to_quaternion(), qd=Rd.to_quaternion(), d0m=d0m, d0d=d0d, db=db, zero=zero)

    act = bpy.data.actions.new(out_name)
    slot = act.slots.new(id_type='OBJECT', name=rig.name)
    rig.animation_data.action = act
    rig.animation_data.action_slot = slot
    for pb in rig.pose.bones:
        pb.rotation_mode = 'QUATERNION'

    rig_inv_rot = ow.inverted().to_quaternion()      # мир -> арматура манекена
    hips_R = rig_hips.bone.matrix_local
    hips_rest_t = hips_R.translation.copy()
    hips_Ri = hips_R.to_quaternion().inverted()
    hips_rest_w = (ow @ hips_R).translation           # мировой покой бёдер

    for k, i in enumerate(idx):
        f = int(round((i - a) * FPS_RATIO)) + 1
        dx = xs[i - a] - xs[0] - vx * (i - a)
        dy = ys_[i - a] - ys_[0] - vy * (i - a)
        dz = head['Hips'][i].z - head['Hips'][a].z
        delta_w = ryaw @ Vector((dx, dy, dz)) * scale          # мировой сдвиг «беговой дорожки»
        hips_w = hips_rest_w + delta_w                          # куда встали бёдра

        # мировые цели суставов: относительно бёдер захвата, с масштабом и доворотом
        pos_w = {}
        for j in rest:
            off = ryaw @ ((head[j][i] - head['Hips'][i]) * scale)
            pos_w[j] = hips_w + off

        # таз: вбок = (левое бедро - правое бедро), вверх = мировая вертикаль _|_ вбок;
        # тот же рецепт в покое манекена -> сопряжение даёт поворот таза без вырождения
        x_cap = (pos_w['LeftUpLeg'] - pos_w['RightUpLeg']).normalized()
        up_c = (Vector((0, 0, 1)) - Vector((0, 0, 1)).dot(x_cap) * x_cap).normalized()
        fwd_c = x_cap.cross(up_c).normalized()
        Mc = Matrix(((x_cap.x, up_c.x, fwd_c.x), (x_cap.y, up_c.y, fwd_c.y), (x_cap.z, up_c.z, fwd_c.z))).to_quaternion()
        x_d = (rest['LeftUpLeg']['db'].bone.head_local - rig_hips.bone.head_local).normalized()
        up_d = (Vector((0, 0, 1)) - Vector((0, 0, 1)).dot(x_d) * x_d).normalized()
        fwd_d = x_d.cross(up_d).normalized()
        Mr = Matrix(((x_d.x, up_d.x, fwd_d.x), (x_d.y, up_d.y, fwd_d.y), (x_d.z, up_d.z, fwd_d.z))).to_quaternion()
        qw = {'DEF-hips': Mc @ Mr.inverted()}

        # ---- построение позы: повороты решаются сверху вниз из смещений к дочерним суставам
        # (не зависит от конвенции осей костей; суставы встают в захваченные позиции)
        # q_o[j]: направление «голова кости -> дочерний сустав» в локале кости (по покою)
        # P[name]: поворот кости в арматурном пространстве
        P = {}
        basis = {}
        # таз может иметь родителя вне MAP (DEF-root): композиция через всю цепочку до таза
        _rot = rig_inv_rot @ qw['DEF-hips']
        _anc = rig_hips.parent
        while _anc is not None and _anc.name not in P:
            _RC = (_anc.bone.matrix_local.inverted() @ rig_hips.bone.matrix_local) if _anc == rig_hips.parent else None
            _rot = ((ow @ _anc.bone.matrix_local).to_quaternion() @ _RC.to_quaternion() @ _rot) if _RC else _rot
            P[_anc.name] = _rot
            _anc = _anc.parent
        P[rig_hips.name] = _rot
        basis[rig_hips.name] = qw['DEF-hips']
        for j, r in rest.items():
            dname = r['db'].name
            if dname == rig_hips.name:
                continue
            db = r['db']
            parent = db.parent
            RC = (parent.bone.matrix_local.inverted() @ db.bone.matrix_local) if parent else db.bone.matrix_local
            RC_rot = RC.to_quaternion()
            Pp = P.get(parent.name) if parent else None
            if Pp is None:
                Pp = (ow @ parent.bone.matrix_local).to_quaternion() if parent else Quaternion((1, 0, 0, 0))
            pRot = (Pp @ RC_rot)
            q_world_leaf = None
            if j in LOOK:
                v = pos_w[LOOK[j]] - pos_w[j]
                if v.length > 1e-6:
                    q_world_leaf = quat_between(r['d0d'], v.normalized()) @ r['qd']
                else:
                    C = r['qd'] @ r['qs'].inverted()
                    q_rel_m = ryaw @ (rot[j][i] @ r['qs'].inverted()) @ ryaw.inverted()
                    q_world_leaf = (C @ q_rel_m @ C.inverted()) @ r['qd']
            elif j in LEAF or j not in CHILD or r['zero']:
                C = r['qd'] @ r['qs'].inverted()
                q_rel_m = ryaw @ (rot[j][i] @ r['qs'].inverted()) @ ryaw.inverted()
                q_world_leaf = (C @ q_rel_m @ C.inverted()) @ r['qd']
            if q_world_leaf is not None:
                # лист: задан мировой поворот -> локальный базис через родителя
                B = pRot.inverted() @ q_world_leaf
                P[dname] = pRot @ B
                basis[dname] = B
                continue
            # структурная: навести локальное смещение к дочернему суставу на захваченное направление
            child_j = CHILD[j]
            child_db = rig.pose.bones.get(MAP.get(child_j, ''))
            if child_db is None:
                B = Quaternion((1, 0, 0, 0))
            else:
                q_o = (db.bone.matrix_local.to_quaternion().inverted()
                       @ (child_db.bone.head_local - db.bone.head_local))
                u = pos_w[child_j] - pos_w[j]
                if u.length < 1e-6 or q_o.length < 1e-6:
                    B = Quaternion((1, 0, 0, 0))
                else:
                    # B действует в локале кости: q_o -> (pRot^-1 * u)
                    B = quat_between(q_o.normalized(), (pRot.inverted() @ u).normalized())
            P[dname] = pRot @ B
            basis[dname] = B
        for fname, src in FOLLOW.items():
            if src in basis:
                basis[fname] = basis[src]

        if os.environ.get('MOCAP_CHECK') and k in (1, len(idx) // 2, len(idx) - 1):
            bpy.context.scene.frame_set(f)
            apply_bases(rig, basis, rig_hips, hips_Ri @ (rig_inv_rot @ delta_w))
            bpy.context.view_layer.update()
            worst = 0.0
            for j in ('Hips', 'LowerBack', 'Neck', 'LeftUpLeg', 'LeftLeg', 'LeftFoot'):
                if j not in pos_w:
                    continue
                db = rig.pose.bones.get(MAP.get(j, ''))
                if db is None:
                    continue
                got = (rig.matrix_world @ db.matrix).translation
                want = pos_w[j]
                err = (got - want).length
                worst = max(worst, err)
                print('    кадр %d %s: got (%.2f %.2f %.2f) want (%.2f %.2f %.2f) |d|=%.2f' % (
                    f, j, got.x, got.y, got.z, want.x, want.y, want.z, err))
            print('  проверка кадра %d: худшее отклонение сустава %.2f м' % (f, worst))
            if os.environ.get('MOCAP_DEBUG'):
                th = rig.pose.bones['DEF-thigh.L']
                hp = rig.pose.bones['DEF-hips']
                RC_rot = (hp.bone.matrix_local.inverted() @ th.bone.matrix_local).to_quaternion()
                print('    P[hips]      ', tuple(round(x, 3) for x in P['DEF-hips']))
                print('    фактическая hips rot', tuple(round(x, 3) for x in (rig.matrix_world @ hp.matrix).to_quaternion()))
                pRot = P['DEF-hips'] @ RC_rot
                q_o = (th.bone.matrix_local.to_quaternion().inverted()
                       @ (rig.pose.bones['DEF-shin.L'].bone.head_local - th.bone.head_local))
                v = pRot @ q_o
                u = (pos_w['LeftLeg'] - pos_w['LeftUpLeg']).normalized()
                print('    v (покой+P): (%.2f %.2f %.2f)' % (v.x, v.y, v.z))
                print('    u (захват):  (%.2f %.2f %.2f)' % (u.x, u.y, u.z))
                print('    B            ', tuple(round(x, 3) for x in basis['DEF-thigh.L']))
                print('    фактический span: (%.2f %.2f %.2f)' % tuple(x for x in ((rig.matrix_world @ rig.pose.bones['DEF-shin.L'].matrix).translation - (rig.matrix_world @ th.matrix).translation)))

        loc_arm = hips_rest_t + rig_inv_rot @ delta_w
        loc_bone = hips_Ri @ (loc_arm - hips_rest_t)
        rig_hips.matrix_basis = Matrix.LocRotScale(loc_bone, basis['DEF-hips'], None)
        rig_hips.keyframe_insert('location', frame=f)
        rig_hips.keyframe_insert('rotation_quaternion', frame=f)
        for name_, bb in basis.items():
            if name_ == 'DEF-hips':
                continue
            pb = rig.pose.bones[name_]
            pb.matrix_basis = Matrix.LocRotScale(None, bb, None)
            pb.keyframe_insert('rotation_quaternion', frame=f)

    track = rig.animation_data.nla_tracks.new()
    track.name = out_name
    s0, s1 = act.frame_range
    track.strips.new(out_name, int(s0), act)
    rig.animation_data.action = None      # иначе действие попадёт в экспорт дважды
    return secs, speed


REPLACED = ('Walk_Loop', 'Jog_Fwd_Loop', 'Sprint_Loop', 'Jump_Loop')


def remove_replaced(rig):
    """Прежние клипы передвижения заменяются мокапом: убрать старые действия."""
    for track in list(rig.animation_data.nla_tracks):
        for strip in list(track.strips):
            if strip.action and strip.action.name in REPLACED:
                bpy.data.actions.remove(strip.action)
                track.strips.remove(strip)
        if len(track.strips) == 0:          # пустая дорожка экспортировалась бы как пустой клип
            rig.animation_data.nla_tracks.remove(track)
    for name_ in REPLACED:
        act = bpy.data.actions.get(name_)
        if act and act.users == 0:
            bpy.data.actions.remove(act)


def main():
    names = [a for a in sys.argv[1:] if a in CLIPS] or list(CLIPS)
    rig = load_scene()
    remove_replaced(rig)
    made = {}
    for name in names:
        spec = CLIPS[name]
        path = os.path.join(MOCAP, spec['bvh'])
        if not os.path.exists(path):
            print('нет файла мокапа: %s' % path)
            continue
        print('%s — %s (%s)' % (name, spec['title'], spec['bvh']))
        bvh = load_bvh(path)
        made[name] = retarget(rig, bvh, name, spec)
        bpy.data.objects.remove(bvh, do_unlink=True)
    bpy.ops.outliner.orphans_purge(do_local_ids=True, do_linked_ids=True, do_recursive=True)
    bpy.ops.export_scene.gltf(filepath=GLTF, export_format='GLTF_SEPARATE', export_animations=True,
                              export_animation_mode='NLA_TRACKS',
                              export_apply=False, export_texcoords=False, export_normals=True,
                              export_tangents=False, export_cameras=False,
                              export_lights=False, export_skins=True)
    print('экспорт: %s' % GLTF)
    for k, (s, v) in made.items():
        print('%s: %.2f с, %.2f м/с' % (k, s, v))


if __name__ == '__main__':
    main()
