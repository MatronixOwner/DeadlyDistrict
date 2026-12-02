#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Забирает свободные ассеты (CC0) с Poly Haven и ambientCG и складывает в папку relay/.

Запускается сценарием GitHub Actions (.github/workflows/dd2-assets.yml): «песочница», где пишется игра,
до этих сайтов не дотягивается.  Что именно брать, задаётся в списках ниже: имя списка -> правило отбора.
Сам скрипт ничего не решает о лицензиях — оба сайта отдают всё под CC0.

Всё, что скрипт печатает, попадает в relay/<часть>/log.txt: журнал GitHub из песочницы тоже не прочитать.
"""
import io
import json
import os
import re
import sys
import time
import traceback
import urllib.parse
import urllib.request
import zipfile

UA = {'User-Agent': 'DeadlyDistrict2-asset-fetch/1.0 (github.com/MatronixOwner/DeadlyDistrict)'}
OUT = os.environ.get('RELAY', 'relay')
PART = sys.argv[1] if len(sys.argv) > 1 else 'tex'
if PART in ('models2', 'extra'):
    os.environ['DD2_ONLY_NAMED'] = '1'
if PART == 'extra':
    os.environ['DD2_EXTRA'] = '1'


def log(*a):
    print(*a, flush=True)


def get(url, tries=3, timeout=120):
    last = None
    for k in range(tries):
        try:
            req = urllib.request.Request(url, headers=UA)
            with urllib.request.urlopen(req, timeout=timeout) as r:
                return r.read()
        except Exception as e:                      # noqa: BLE001
            last = e
            time.sleep(2 + 3 * k)
    raise RuntimeError('GET %s: %s' % (url, last))


def save(path, data):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, 'wb') as f:
        f.write(data)


def try_(what, fn, *a):
    try:
        return fn(*a)
    except Exception:                               # noqa: BLE001
        log('FAILED:', what)
        log(traceback.format_exc()[-1500:])
        return None


# ----------------------------------------------------------------------
# Poly Haven
# ----------------------------------------------------------------------
PH_TEX = [
    # (сколько взять, обязательные слова в категориях/тегах/имени, запрещённые слова)
    (5, ['asphalt'], []),
    (3, ['road'], ['dirt', 'forest', 'gravel']),
    (6, ['brick'], ['floor']),
    (6, ['concrete'], ['damaged']),
    (6, ['plaster'], []),
    (5, ['pavement'], []),
    (4, ['cobblestone'], []),
    (4, ['roofing'], []),
    (4, ['tiles', 'outdoor'], []),
    (4, ['grass'], []),
    (3, ['metal', 'man made'], ['rust']),
    (3, ['rust'], []),
    (3, ['corrugated'], []),
    (3, ['wood', 'planks'], []),
    (2, ['painted'], []),
    (2, ['gravel'], []),
    (2, ['sand'], []),
    (2, ['dirt'], []),
    (2, ['fabric'], []),
    (2, ['leather'], []),
]
PH_MODELS = [
    (8, ['tree'], ['stump', 'dead', 'log', 'branch', 'root']),
    (5, ['shrub'], []),
    (4, ['bush'], []),
    (4, ['grass'], []),
    (4, ['street'], []),
    (4, ['lamp'], ['desk', 'table', 'ceiling', 'floor lamp', 'chandelier', 'lantern']),
    (3, ['bench'], []),
    (3, ['barrier'], []),
    (3, ['trash'], []),
    (3, ['dumpster'], []),
    (3, ['fence'], []),
    (3, ['sign'], []),
    (2, ['hydrant'], []),
    (2, ['cone'], ['pine']),
    (2, ['bollard'], []),
    (2, ['barrel'], []),
    (2, ['pallet'], []),
    (2, ['crate'], []),
    (2, ['container'], []),
    (2, ['utility'], []),
    (2, ['rock'], ['wall']),
]
PH_HDRI = [
    (2, ['urban', 'night'], []),
    (2, ['urban', 'partly cloudy'], []),
    (2, ['skies', 'clear'], ['night']),
    (2, ['skies', 'overcast'], []),
]
MAX_MODEL = 95 * 1024 * 1024
# модели по именам — то, что отбор по словам пропустил
PH_MODEL_IDS = ['tree_small_02', 'fir_tree_01', 'pine_tree_01', 'island_tree_03', 'utility_box_01', 'utility_box_02',
                'modular_urban_apartments_facade', 'modular_fire_escape', 'rollershutter_door', 'rollershutter_window_01',
                'standing_chalkboard_01', 'CoffeeCart_01', 'covered_car', 'painted_wooden_bench', 'shrub_01', 'shrub_02',
                'shrub_03', 'shrub_04', 'plastic_crate_02', 'jacaranda_tree', 'searsia_burchellii', 'pachira_aquatica_01']


def ph_words(a, key):
    s = ' '.join([key, a.get('name', '')] + list(a.get('categories', [])) + list(a.get('tags', [])))
    return s.lower()


def ph_pick(cat, rules):
    picked = []
    seen = set()
    order = sorted(cat.items(), key=lambda kv: -int(kv[1].get('download_count', 0)))
    for n, need, deny in rules:
        got = 0
        for key, a in order:
            if key in seen:
                continue
            w = ph_words(a, key)
            if all(x in w for x in need) and not any(x in w for x in deny):
                picked.append((key, ' '.join(need)))
                seen.add(key)
                got += 1
                if got >= n:
                    break
        log('  rule %s: %d of %d' % (need, got, n))
    return picked


def ph_thumb(key, folder):
    url = 'https://cdn.polyhaven.com/asset_img/thumbs/%s.png?width=256&height=256' % key
    d = try_('thumb ' + key, get, url)
    if d:
        save(os.path.join(folder, 'thumbs', key + '.png'), d)


def ph_textures():
    folder = os.path.join(OUT, 'ph_tex')
    cat = json.loads(get('https://api.polyhaven.com/assets?t=textures'))
    save(os.path.join(folder, 'catalogue.json'), json.dumps(cat, indent=0).encode())
    log('Poly Haven textures in catalogue:', len(cat))
    total = 0
    for key, why in ph_pick(cat, PH_TEX):
        files = try_('files ' + key, lambda: json.loads(get('https://api.polyhaven.com/files/' + key)))
        if not files:
            continue
        got = []
        for m, short in (('Diffuse', 'diff'), ('nor_gl', 'nor'), ('arm', 'arm'), ('Displacement', 'disp')):
            try:
                url = files[m]['1k']['jpg']['url']
            except Exception:                       # noqa: BLE001
                continue
            d = try_('%s %s' % (key, m), get, url)
            if d:
                save(os.path.join(folder, key, '%s_%s.jpg' % (key, short)), d)
                total += len(d)
                got.append(short)
        ph_thumb(key, folder)
        log('tex %-32s [%s] %s' % (key, why, ' '.join(got)))
    log('Poly Haven textures: %.1f MB' % (total / 1048576.0))


# отдельные модели, которые понадобились позже остальных (часть extra)
PH_EXTRA_IDS = ['service_pistol']


def ph_models():
    folder = os.path.join(OUT, 'ph_models')
    cat = json.loads(get('https://api.polyhaven.com/assets?t=models'))
    save(os.path.join(folder, 'catalogue.json'), json.dumps(cat, indent=0).encode())
    log('Poly Haven models in catalogue:', len(cat))
    total = 0
    ids = PH_EXTRA_IDS if os.environ.get('DD2_EXTRA') == '1' else PH_MODEL_IDS
    picks = [(k, 'by name') for k in ids if k in cat]
    log('by name: %d of %d' % (len(picks), len(ids)))
    if os.environ.get('DD2_ONLY_NAMED') != '1':
        picks += ph_pick(cat, PH_MODELS)
    for key, why in picks:
        files = try_('files ' + key, lambda: json.loads(get('https://api.polyhaven.com/files/' + key)))
        if not files:
            continue
        try:
            g = files['gltf']['1k']['gltf']
        except Exception:                           # noqa: BLE001
            log('model %s: no 1k gltf, keys %s' % (key, list(files)[:8]))
            continue
        inc = g.get('include', {})
        size = int(g.get('size', 0)) + sum(int(v.get('size', 0)) for v in inc.values())
        ph_thumb(key, folder)
        if size > MAX_MODEL:
            log('model %-32s [%s] SKIPPED: %.1f MB' % (key, why, size / 1048576.0))
            continue
        d = try_('gltf ' + key, get, g['url'])
        if not d:
            continue
        save(os.path.join(folder, key, key + '.gltf'), d)
        for rel, v in inc.items():
            dd = try_('%s %s' % (key, rel), get, v['url'])
            if dd:
                save(os.path.join(folder, key, rel), dd)
        total += size
        log('model %-32s [%s] %.1f MB, %d files' % (key, why, size / 1048576.0, len(inc) + 1))
    log('Poly Haven models: %.1f MB' % (total / 1048576.0))


def ph_hdris():
    folder = os.path.join(OUT, 'ph_hdri')
    cat = json.loads(get('https://api.polyhaven.com/assets?t=hdris'))
    save(os.path.join(folder, 'catalogue.json'), json.dumps(cat, indent=0).encode())
    log('Poly Haven HDRIs in catalogue:', len(cat))
    for key, why in ph_pick(cat, PH_HDRI):
        files = try_('files ' + key, lambda: json.loads(get('https://api.polyhaven.com/files/' + key)))
        if not files:
            continue
        try:
            url = files['hdri']['2k']['hdr']['url']
        except Exception:                           # noqa: BLE001
            log('hdri %s: no 2k hdr' % key)
            continue
        d = try_('hdri ' + key, get, url)
        if d:
            save(os.path.join(folder, key + '_2k.hdr'), d)
            ph_thumb(key, folder)
            log('hdri %-32s [%s] %.1f MB' % (key, why, len(d) / 1048576.0))


# ----------------------------------------------------------------------
# ambientCG
# ----------------------------------------------------------------------
ACG = [
    # (приставка идентификатора, сколько взять)
    ('Facade', 12), ('Asphalt', 4), ('Road', 4), ('PavingStones', 5), ('Bricks', 5), ('Concrete', 5),
    ('PaintedPlaster', 4), ('Plaster', 3), ('RoofingTiles', 3), ('Grass', 3), ('Ground', 3), ('Metal', 3),
    ('CorrugatedSteel', 3), ('Tiles', 3), ('PaintedMetal', 2), ('MetalPlates', 2), ('Planks', 2),
    ('Gravel', 2), ('Fabric', 2), ('Leather', 2), ('Rubber', 1), ('Plastic', 2), ('Chainmail', 0),
    ('Fence', 3), ('SheetMetal', 2), ('Windows', 0), ('Door', 0), ('Sign', 0), ('ManholeCover', 3),
    ('RoadLines', 3), ('Leaf', 0), ('LeafSet', 6), ('Foliage', 4), ('Bark', 3), ('SurfaceImperfections', 3),
    ('Scratches', 2), ('Smear', 2), ('Rails', 2), ('Carpet', 1), ('Asphalt', 0), ('TactilePaving', 2),
    ('OfficeCeiling', 2), ('Wallpaper', 2), ('WoodFloor', 2), ('Marble', 1), ('Terrazzo', 1), ('Porcelain', 0),
]


def acg_catalogue(folder):
    items = []
    for off in range(0, 4000, 250):
        url = ('https://ambientcg.com/api/v2/full_json?limit=250&offset=%d&sort=Popular&include=downloadData,tagData'
               % off)
        raw = try_('acg page %d' % off, get, url)
        if not raw:
            break
        save(os.path.join(folder, 'catalogue', 'page_%04d.json' % off), raw)
        try:
            found = json.loads(raw).get('foundAssets', [])
        except Exception:                           # noqa: BLE001
            log('acg page %d: not json' % off)
            break
        if not found:
            break
        items += found
    log('ambientCG assets in catalogue:', len(items))
    return items


def acg_zip_url(a):
    """Ссылка на архив 1K-JPG из описания ассета; если описание устроено иначе — по общему правилу."""
    try:
        cats = a['downloadFolders']['default']['downloadFiletypeCategories']
        for c in cats.values():
            for d in c.get('downloads', []):
                if d.get('attribute') == '1K-JPG':
                    return d.get('fullDownloadPath') or d.get('downloadLink')
    except Exception:                               # noqa: BLE001
        pass
    return 'https://ambientcg.com/get?file=%s_1K-JPG.zip' % a['assetId']


def ambientcg():
    folder = os.path.join(OUT, 'acg')
    items = acg_catalogue(folder)
    index = []
    for a in items:
        index.append('%s | %s | %s | %s' % (a.get('assetId'), a.get('dataType'), a.get('displayCategory'),
                                            ','.join(a.get('tags', [])[:10])))
    save(os.path.join(folder, 'index.txt'), '\n'.join(index).encode())
    total = 0
    for prefix, n in ACG:
        if n <= 0:
            continue
        got = 0
        for a in items:                             # список уже по убыванию популярности
            aid = a.get('assetId', '')
            if not re.match('^' + re.escape(prefix) + r'\d', aid):
                continue
            if a.get('dataType') not in (None, 'Material', 'Decal', 'Atlas'):
                continue
            d = try_('acg ' + aid, get, acg_zip_url(a))
            if not d or d[:2] != b'PK':
                log('acg %s: no 1K-JPG archive' % aid)
                continue
            try:
                z = zipfile.ZipFile(io.BytesIO(d))
                names = z.namelist()
                keep = [x for x in names if re.search(r'_(Color|NormalGL|Roughness|Metalness|Opacity|Emission|'
                                                      r'AmbientOcclusion|Displacement)\.(jpg|png)$', x)]
                for x in keep:
                    save(os.path.join(folder, aid, os.path.basename(x)), z.read(x))
                    total += z.getinfo(x).file_size
                log('acg %-28s %s' % (aid, ' '.join(sorted(re.sub(r'.*_', '', os.path.splitext(x)[0]) for x in keep))))
            except Exception:                       # noqa: BLE001
                log('acg %s: bad archive' % aid)
                continue
            got += 1
            if got >= n:
                break
        log('  prefix %s: %d of %d' % (prefix, got, n))
    log('ambientCG: %.1f MB' % (total / 1048576.0))


# ----------------------------------------------------------------------
# MakeHuman: стандартные ассеты (CC0) для сборки людей
# ----------------------------------------------------------------------
MH_URLS = [
    'http://files.makehumancommunity.org/asset_packs/makehuman_system_assets/makehuman_system_assets_cc0.zip',
    'https://files.makehumancommunity.org/asset_packs/makehuman_system_assets/makehuman_system_assets_cc0.zip',
    'http://download.tuxfamily.org/makehuman/asset_packs/makehuman_system_assets/makehuman_system_assets_cc0.zip',
]


def makehuman():
    folder = os.path.join(OUT, 'mh')
    os.makedirs(folder, exist_ok=True)
    for listing in ('http://files.makehumancommunity.org/asset_packs/',
                    'http://files.makehumancommunity.org/asset_packs/makehuman_system_assets/',
                    'http://download.tuxfamily.org/makehuman/asset_packs/'):
        d = try_('listing ' + listing, get, listing, 1, 40)
        if d:
            save(os.path.join(folder, 'listing_%d.html' % (abs(hash(listing)) % 100000)), d[:200000])
            log('listing ok:', listing, len(d))
    for url in MH_URLS:
        d = try_('mh pack ' + url, get, url, 2, 600)
        if d and d[:2] == b'PK':
            log('MakeHuman system assets: %.1f MB from %s' % (len(d) / 1048576.0, url))
            part = 90 * 1024 * 1024
            for k in range(0, len(d), part):
                save(os.path.join(folder, 'makehuman_system_assets_cc0.zip.%02d' % (k // part)), d[k:k + part])
            try:
                names = zipfile.ZipFile(io.BytesIO(d)).namelist()
                save(os.path.join(folder, 'names.txt'), '\n'.join(names).encode())
            except Exception:                       # noqa: BLE001
                log('mh pack: cannot list')
            return
    log('MakeHuman system assets: NOT FOUND')


PARTS = {
    'tex': [('Poly Haven textures', ph_textures), ('ambientCG', ambientcg)],
    'models': [('Poly Haven models', ph_models), ('Poly Haven HDRIs', ph_hdris)],
    'mh': [('MakeHuman', makehuman)],
    'models2': [('Poly Haven models by name', ph_models)],
    'extra': [('Poly Haven extra models', ph_models)],
}

if __name__ == '__main__':
    t0 = time.time()
    for name, fn in PARTS[PART]:
        log('=== %s' % name)
        try_(name, fn)
    log('DONE %s in %.0f s' % (PART, time.time() - t0))
