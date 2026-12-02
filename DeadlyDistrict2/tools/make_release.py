#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Сборка Deadly District 2 для Windows: экспорт из Godot и архив для скачивания.

    python tools/make_release.py

Нужен Godot 4.7.2 (переменная GODOT или ~/.cache/dd2/godot/godot) и шаблоны экспорта в стандартной папке
(~/.local/share/godot/export_templates/4.7.2.stable).  В «песочнице» всё это ставит tools/sandbox/setup.sh.
Архив — release/DeadlyDistrict2-win64.zip.
"""
import os
import shutil
import subprocess
import sys
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
GODOT = os.environ.get('GODOT') or os.path.expanduser('~/.cache/dd2/godot/godot')
OUT = os.path.join(ROOT, 'build', 'win')
ZIP = os.path.join(ROOT, 'release', 'DeadlyDistrict2-win64.zip')
NAME = 'DeadlyDistrict2'

SAFE_BAT = ('@echo off\r\n'
            'rem Zapusk na starom OpenGL: esli obychnyj zapusk ne otkryvaetsya ili kartinka mercaet.\r\n'
            'cd /d "%~dp0"\r\n'
            'start "" "DeadlyDistrict2.exe" --rendering-method gl_compatibility\r\n')
LOG_BAT = ('@echo off\r\n'
           'rem Zapusk s oknom zhurnala: tekst iz etogo okna pomogaet najti oshibku.\r\n'
           'cd /d "%~dp0"\r\n'
           '"DeadlyDistrict2.console.exe"\r\n'
           'pause\r\n')
README = '''Deadly District 2 — ранняя версия {version}

Запуск: DeadlyDistrict2.exe (рядом должен лежать DeadlyDistrict2.pck).

Если игра не открывается, сразу закрывается или картинка мерцает:
  1. «Безопасный запуск.bat» — тот же запуск на старом OpenGL (подходит почти любой видеокарте).
  2. «Запуск с журналом.bat» — игра с окном журнала; текст из него помогает найти ошибку.
  3. Журнал прошлого запуска: %APPDATA%\\DeadlyDistrict2\\logs\\godot.log

Управление: WASD — идти, Shift — бежать, Alt — шагом, пробел — прыжок, мышь — камера,
F — сесть в машину и выйти, в машине W/S — газ и тормоз, A/D — руль, пробел — ручник, H — фары,
T — промотать время на час, Esc — пауза и настройки.

Настройки графики: Esc -> «Настройки».  Наборы «Минимум», «Среднее», «Ультра» и свои значения,
ограничение 60 / 120 / 180 / 240 кадров в секунду, счётчик кадров.

Игра сделана на Godot 4.7.2 (godotengine.org, лицензия MIT).  Чьи модели, текстуры и анимации использованы
и на каких условиях — в файле «Авторы и лицензии.txt».
'''


def main():
    version = '?'
    for line in open(os.path.join(ROOT, 'project.godot'), encoding='utf-8'):
        if line.startswith('config/version='):
            version = line.split('=', 1)[1].strip().strip('"')
    shutil.rmtree(OUT, ignore_errors=True)
    os.makedirs(OUT)
    subprocess.run([GODOT, '--headless', '--path', ROOT, '--import'], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    r = subprocess.run([GODOT, '--headless', '--path', ROOT, '--export-release', 'Windows Desktop',
                        os.path.join(OUT, NAME + '.exe')], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    files = [NAME + '.exe', NAME + '.console.exe', NAME + '.pck']
    missing = [f for f in files if not os.path.exists(os.path.join(OUT, f))]
    if missing:
        print(r.stdout[-3000:])
        sys.exit('экспорт не удался: нет ' + ', '.join(missing))
    os.makedirs(os.path.dirname(ZIP), exist_ok=True)
    with zipfile.ZipFile(ZIP, 'w', zipfile.ZIP_DEFLATED, compresslevel=9) as z:
        for f in files:
            z.write(os.path.join(OUT, f), NAME + '/' + f)
        z.writestr(NAME + '/Безопасный запуск.bat', SAFE_BAT)
        z.writestr(NAME + '/Запуск с журналом.bat', LOG_BAT)
        z.writestr(NAME + '/Прочти меня.txt', README.format(version=version).replace('\n', '\r\n').encode('utf-8-sig'))
        credits = open(os.path.join(ROOT, 'CREDITS.md'), encoding='utf-8').read()
        z.writestr(NAME + '/Авторы и лицензии.txt', credits.replace('\n', '\r\n').encode('utf-8-sig'))
    size = os.path.getsize(ZIP) / 1048576.0
    print('%s: %.1f МБ, версия %s' % (os.path.relpath(ZIP, ROOT), size, version))
    for f in files:
        print('  %-28s %.1f МБ' % (f, os.path.getsize(os.path.join(OUT, f)) / 1048576.0))
    if size > 95.0:
        print('ВНИМАНИЕ: архив больше 95 МБ — GitHub не примет файл тяжелее 100 МБ')


if __name__ == '__main__':
    main()
