# Deadly District 2 — чьи материалы использованы

Игра сделана на **Godot Engine 4.7.2** (лицензия MIT, <https://godotengine.org/license>). Сборка для Windows
использует официальные шаблоны экспорта Godot без изменений.

Всё, что не перечислено ниже, — город, дома, дороги, небо, вода, шейдеры, меню, код — написано для этой игры.

## Текстуры (все — CC0, общественное достояние)

| Набор в игре | Исходник |
|---|---|
| asphalt — дороги | ambientCG, [Asphalt031](https://ambientcg.com/a/Asphalt031) |
| yard — дворы | ambientCG, [Asphalt025C](https://ambientcg.com/a/Asphalt025C) |
| paving — тротуары | Poly Haven, [large_floor_tiles_02](https://polyhaven.com/a/large_floor_tiles_02) |
| concrete — бордюры, парапеты, панельные дома | ambientCG, [Concrete034](https://ambientcg.com/a/Concrete034) |
| plaster — штукатурка фасадов | Poly Haven, [painted_plaster_wall](https://polyhaven.com/a/painted_plaster_wall) |
| brick — кирпич фасадов | Poly Haven, [red_brick_03](https://polyhaven.com/a/red_brick_03) |
| grass — газоны | ambientCG, [Grass004](https://ambientcg.com/a/Grass004) |
| roof — кровля | ambientCG, [Gravel043](https://ambientcg.com/a/Gravel043) |
| bark — кора деревьев | ambientCG, [Bark014](https://ambientcg.com/a/Bark014) |
| foliage — ветка с листьями | собрана программой `tools/make_foliage.py` из листьев ambientCG, [LeafSet024](https://ambientcg.com/a/LeafSet024) |

Наборы собирает `tools/make_textures.py`; список с адресами дублируется в `assets/textures/SOURCES.txt`.

## Уличные предметы (Poly Haven, CC0)

Модели упрощены программой `tools/make_props.py` (исходники сделаны для кино и слишком тяжелы для игры),
текстуры уменьшены.

| В игре | Исходник |
|---|---|
| фонарь | [street_lamp_01](https://polyhaven.com/a/street_lamp_01) |
| гидрант | [fire_hydrant](https://polyhaven.com/a/fire_hydrant) |
| урна | [metal_trash_can](https://polyhaven.com/a/metal_trash_can) |
| скамейка | [painted_wooden_bench](https://polyhaven.com/a/painted_wooden_bench) |
| электрический шкаф | [utility_box_01](https://polyhaven.com/a/utility_box_01) |
| мешок с мусором | [trashbag](https://polyhaven.com/a/trashbag) |

## Машины

Модели взяты из набора игры Stunt Rally (<https://github.com/stuntrally/blendfiles>, `cars/*`), где их
собрал CryHam. Что сделано здесь (`tools/convert_cars.py`): модель повёрнута и поставлена на колёса,
салон и колёса упрощены, машина перекрашивается игрой.

| В игре | Исходник | Автор, лицензия |
|---|---|---|
| «Стриж» | Hyundai i20 | ANDREO12, CC-BY 4.0 (<https://sketchfab.com/3d-models/hyundai-i20-c1f8bb74d4ef4ec9aa56a6ad159476c3>) |
| «Фокус» | Ford Focus | Neubi, CC-BY-SA (<https://www.blendswap.com/blends/view/15406>) |
| «БМВ» | BMW M3 GT3 (E92) | Neubi, CC Zero (<https://www.blendswap.com/blends/view/19869>) |

Салон «Стрижа» — работа CryHam (развёртка, запечённое затенение); у «Фокуса» и «БМВ» салоны из тех же
исходников, упрощены программой.

## Люди

Фигуры сделаны параметрически в **MakeHuman** (makehumancommunity.org, лицензия AGPL3, сами модели и
материалы — CC0): шесть персонажей — герой и пять прохожих — собраны программой `tools/make_people.py`,
скелеты приведены к общему профилю (`tools/make_bonemaps.gd`). Анимации — **Universal Animation Library**,
автор **Quaternius**, лицензия CC0 (<https://quaternius.com/packs/universalanimationlibrary.html>); файлы взяты
из <https://github.com/J-Ponzo/gltf-universal-animation-library>.

## Пистолет

Модель **Service Pistol** — Poly Haven, лицензия CC0 (<https://polyhaven.com/a/service-pistol>). Модель
пересобрана под игру (`tools/make_pistol.py`): узлы затвора, курка и спускового крючка разделены, текстуры
вшиты в файл.

## Шрифты

Inter (Rasmus Andersson) и Oswald (The Oswald Project Authors) — SIL Open Font License; тексты лицензии лежат
в `assets/fonts`.

## Звуки

Звуки синтезированы программой `tools/gen_sounds.py` из первой части игры (корень репозитория); выстрел
и щелчок пустого магазина — тем же способом, `tools/make_gun_sounds.py`.

## Инструменты, которые не входят в игру

Blender (как модуль Python `bpy`) — для упрощения моделей; Pillow, NumPy, SciPy — для текстур.
