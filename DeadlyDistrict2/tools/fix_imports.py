#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Настройки импорта текстур: сжатие для видеокарты и уменьшенные копии (мип-уровни).

    python tools/fix_imports.py      запускать после первого импорта проекта в Godot, потом импортировать ещё раз

Godot, встретив новую картинку, импортирует её «как есть»: без сжатия и без мип-уровней.  Для текстур мира
это плохо вдвойне: память видеокарты тратится впятеро, а мелкий рисунок вдали рябит при каждом движении
камеры.  Этот скрипт правит файлы .import всех картинок в assets/: включает сжатие и мип-уровни,
а картам нормалей (имя с nor / normal) ставит их особый формат.
"""
import glob
import os
import re

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def main():
    changed = 0
    for p in sorted(glob.glob(os.path.join(ROOT, 'assets', '**', '*.import'), recursive=True)):
        if not re.search(r'\.(png|jpg|jpeg|webp)\.import$', p):
            continue
        s = open(p, encoding='utf-8').read()
        if 'importer="texture"' not in s:
            continue
        t = s.replace('compress/mode=0', 'compress/mode=2').replace('mipmaps/generate=false', 'mipmaps/generate=true')
        name = os.path.basename(p).lower()
        if re.search(r'(_nor[_.]|normal)', name):
            t = t.replace('compress/normal_map=0', 'compress/normal_map=1')
        if t != s:
            open(p, 'w', encoding='utf-8').write(t)
            changed += 1
    print('исправлено файлов импорта:', changed)


if __name__ == '__main__':
    main()
