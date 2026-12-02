#!/bin/bash
# Кадры из игры без видеокарты (программный Vulkan).  Сначала: bash tools/sandbox/setup.sh
#   bash tools/sandbox/shot.sh ПАПКА "имя:час:x,y,z:tx,ty,tz;..." [кадров] [ширинаxвысота] [ещё ключи игры]
. /home/user/.cache/dd2/env.sh
cd "$(dirname "$0")/../.."
OUT=$1; VIEWS=$2; FRAMES=${3:-10}; SIZE=${4:-1280x720}; shift; shift; shift; shift
timeout 1500 $GODOT --path . --rendering-driver vulkan --audio-driver Dummy --resolution $SIZE -- --shots="$OUT" --views="$VIEWS" --frames=$FRAMES "$@" 2>&1 | grep -v "^$\|xkbcommon\|^Godot Engine\|Vulkan 1" | cut -c1-240
